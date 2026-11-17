/**
 * 尼康云创（Nikon Imaging Cloud）客户端。
 *
 * 负责三件事：
 *  1. 尼康账号登录：账号密码走 Keycloak 的 password grant；短信验证码走
 *     Keycloak 的网页登录表单（GET authorize → POST 手机号/验证码 → 拿 302 code
 *     → 换 token）。cookie 由同一个 HttpRequest 实例自动维护。
 *  2. 拉取色彩方案：CWP 的 /bff/recipe、/bff/recipe/published、
 *     /bff/recipe/camera，以及 IR 的 /info/userinfo。
 *  3. 把服务端字段转换成页面直接可用的 NikonRecipe / NikonCamera 结构。
 *
 * 该功能目前只在调试包开放；离线演示模式不发起任何网络请求。
 */
import { http } from '@kit.NetworkKit';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util, buffer } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { MockPtpDevice } from '../debug/MockPtpDevice';
import { NikonCloudMock } from '../debug/NikonCloudMock';
import {
  NikonBookRaw,
  NikonCamera,
  NikonCameraPageRaw,
  NikonCameraRaw,
  NikonCameraSlot,
  NikonCloudState,
  NikonCloudUser,
  NikonFirmwareRaw,
  NikonHomeRaw,
  NikonRecipe,
  NikonRecipeBook,
  NikonRecipeIndexRaw,
  NikonRecipeParamRaw,
  NikonRecipeRaw,
  NikonShootingInfoRaw,
  NikonSyncRaw,
  NikonTokenRaw,
  NikonUserInfoRaw
} from '../model/NikonCloudModels';

const TAG = 'NikonCloud';
const DOMAIN = 0x0000;

const AUTH_BASE = 'https://auth.accounts.cld.nikon.com.cn/auth';
const REALM = 'user';
const CLIENT_ID = 'c0004';
const REDIRECT_URI = 'https://www.accounts.cld.nikon.com.cn/nic/sso/login';
const TOKEN_URL = `${AUTH_BASE}/realms/${REALM}/protocol/openid-connect/token`;
const AUTH_URL = `${AUTH_BASE}/realms/${REALM}/protocol/openid-connect/auth`;
const USERINFO_URL = `${AUTH_BASE}/realms/${REALM}/protocol/openid-connect/userinfo`;
const CWP_BASE = 'https://api.user.cwp.imagingcloud.nikon.com.cn';
const IR_BASE = 'https://api.user.ir.imagingcloud.nikon.com.cn';
const WEB_BASE = 'https://imagingcloud.nikon.com.cn';

const PREFS_NAME = 'nikon_cloud';
const KEY_ACCESS = 'access_token';
const KEY_REFRESH = 'refresh_token';
const KEY_EXPIRES = 'expires_at';
const KEY_GUID = 'guid';
const KEY_NAME = 'display_name';
const KEY_EMAIL = 'email';
const KEY_PHONE = 'phone';
const KEY_COUNTRY = 'country';
const KEY_LANG = 'language';
const KEY_MOCK = 'mock_mode';

const ERR_NETWORK = '网络连接失败，请检查网络后重试';
const ERR_SESSION = '登录已过期，请重新登录';
const ERR_CREDENTIALS = '尼康账号或密码错误';
const ERR_INVALID_PHONE = '请输入 11 位手机号';
const ERR_INVALID_CODE = '请输入 6 位验证码';
const ERR_SMS_NEED_CODE = '请先获取短信验证码';
const ERR_SMS_EXPIRED = '验证码会话已过期，请重新获取';
const ERR_LOAD = '加载失败，请重试';
const ERR_REMOVE = '移除失败，请重试';
const ERR_SAVE = '保存失败，请重试';
const ERR_DELETE_SAVED = '删除已保存方案失败，请重试';
const ERR_IMPORT = '导入相机失败，请重试';
const ERR_SAVE_LIMIT = '已保存方案已达 999 条上限';
const ERR_SLOT_FULL = '相机槽位已满';
const ERR_NO_CAMERA = '没有可用的相机';

/** 公开方案保存成本地方案时，服务端的 createdBy=2（公开方案）。 */
const CREATED_BY_RELEASE = 2;
const CAMERA_SLOT_COUNT = 9;

interface HttpResult {
  code: number;
  body: string;
  header: Record<string, Object>;
  cookies: string;
}

interface RecipeIndexRequest {
  filter: RecipeFilterRequest;
  country: string;
  lang_code: string;
}

interface RecipeFilterRequest {
  tag_id: string | null;
}

interface CameraPageRequest {
  country: string;
}

interface ReleaseRequest {
  ownerUserId: string;
  bookId: string;
  sortType: number;
  lang_code: string;
  country: string;
}

interface ReleaseResponse {
  error_code?: string;
  authority?: number;
  recipe?: NikonRecipeRaw[];
  recipe_book?: NikonBookRaw[];
  camera?: NikonCameraRaw[];
  accessed_recipes?: string[];
  accessed_creators?: string[];
  is_new?: boolean;
}

interface HomeRequest {
  lang_code: string;
  country: string;
}

/** 公开方案保存成本地方案（POST /localrecipe）。 */
interface SaveLocalRecipeRequest {
  name: string;
  createdBy: number;
  resourceId: string;
}

/** 删除本地方案（PUT /localrecipe）。 */
interface DeleteLocalRecipesRequest {
  recipeIds: string[];
}

/** 把方案加入相机槽位（POST /camera 或 /release/camera）。 */
interface CameraRecipesRequest {
  recipeIds: string[];
}

interface CameraOrderItem {
  slotNo: number;
  recipeId: string;
}

/** 调整相机槽位顺序（PATCH /camera）。 */
interface CameraOrderRequest {
  recipes: CameraOrderItem[];
}

/** 一次短信登录的会话：同一个 HttpRequest 自动共享 cookie。 */
class SmsFlow {
  request: http.HttpRequest = http.createHttp();
  action: string = '';
  verifier: string = '';
  state: string = '';
  phone: string = '';

  destroy(): void {
    try {
      this.request.destroy();
    } catch (_e) {
      // ignore
    }
  }
}

function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(() => { resolve(); }, ms);
  });
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

/** 服务端时间串 / 秒级时间戳统一显示成 YYYY-MM-DD HH:mm。 */
function formatCloudDate(raw: string): string {
  if (raw === '') return '';
  let s = raw.trim();
  if (/^\d{10,13}$/.test(s)) {
    const n = parseInt(s, 10);
    const d = new Date(s.length <= 10 ? n * 1000 : n);
    return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())} ` +
      `${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
  }
  s = s.replace('T', ' ');
  return s.length >= 16 ? s.substring(0, 16) : s;
}

function nowText(): string {
  const d = new Date();
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())} ` +
    `${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
}

function resolveImageUrl(url: string): string {
  if (url === '') return '';
  if (url.startsWith('http://') || url.startsWith('https://')) return url;
  if (url.startsWith('//')) return `https:${url}`;
  if (url.startsWith('/')) return `${WEB_BASE}${url}`;
  return url;
}

function cleanText(raw: string): string {
  let s = raw;
  s = s.replace(/<br\s*\/?>/gi, ' ');
  s = s.replace(/<\/*l>/gi, '');
  s = s.replace(/<[^>]+>/g, '');
  s = s.replace(/&amp;/g, '&');
  s = s.replace(/&lt;/g, '<');
  s = s.replace(/&gt;/g, '>');
  s = s.replace(/&quot;/g, '"');
  s = s.replace(/&#39;/g, '\'');
  s = s.replace(/\s+/g, ' ');
  return s.trim();
}

function formEncode(pairs: Array<[string, string]>): string {
  const parts: string[] = [];
  for (const pair of pairs) {
    parts.push(`${encodeURIComponent(pair[0])}=${encodeURIComponent(pair[1])}`);
  }
  return parts.join('&');
}

function queryParam(url: string, key: string): string {
  const m = url.match(new RegExp(`[?&]${key}=([^&]+)`));
  if (!m || m[1] === undefined) return '';
  try {
    return decodeURIComponent(m[1]);
  } catch (_e) {
    return m[1];
  }
}

function parseFormAction(html: string): string {
  const m = html.match(/action="([^"]+)"/);
  if (!m || m[1] === undefined) return '';
  return m[1].replace(/&amp;/g, '&');
}

function parseFormError(html: string): string {
  const m = html.match(/class="login-box__error"[^>]*>([\s\S]*?)<\/div>/);
  if (m && m[1] !== undefined) {
    const text = cleanText(m[1]);
    if (text !== '') return text;
  }
  // 主题有时把错误放在标题/文本框里；这里只兜底识别最关键的几条。
  if (html.includes('手机号格式不正确')) return '手机号格式不正确';
  if (html.includes('验证码不正确') || html.includes('验证码错误')) return '验证码不正确';
  if (html.includes('验证码已失效') || html.includes('验证码已过期')) return ERR_SMS_EXPIRED;
  return '';
}

function headerValue(header: Record<string, Object>, name: string): string {
  const lower = name.toLowerCase();
  for (const key of Object.keys(header)) {
    if (key.toLowerCase() !== lower) continue;
    const value = header[key];
    if (typeof value === 'string') return value;
    if (Array.isArray(value)) {
      const arr = value as Object[];
      if (arr.length > 0) return `${arr[0]}`;
    }
  }
  return '';
}

function paletteFor(seed: string, index: number): string[] {
  const palettes: string[][] = [
    ['#0E7C86', '#F29E4C'],
    ['#FF2E88', '#1B1464'],
    ['#1B3B6F', '#F2C14E'],
    ['#A47148', '#E8D5B7'],
    ['#F7D9AA', '#8EC5C8'],
    ['#D98032', '#FFD166'],
    ['#D8A7B1', '#B5838D'],
    ['#8B1E3F', '#E76F51'],
    ['#5B2A86', '#F2C14E'],
    ['#264653', '#E9C46A'],
    ['#2A6F97', '#F4A261'],
    ['#3A6B7E', '#D9E4E8']
  ];
  let hash = index;
  for (let i = 0; i < seed.length; i++) {
    hash = (hash * 31 + seed.charCodeAt(i)) % 997;
  }
  return palettes[hash % palettes.length];
}

function formatParamName(param: NikonRecipeParamRaw): string {
  const name = (param.name ?? '').trim();
  const value = param.param === undefined ? '' : `${param.param}`;
  if (name === '' || name.startsWith('ID-')) return value;
  return value === '' ? name : `${name}：${value}`;
}

function mapShootingInfo(info: NikonShootingInfoRaw | undefined): string {
  if (!info) return '';
  const parts: string[] = [];
  if (info.time) parts.push(`时间 ${formatCloudDate(info.time)}`);
  if (info.lens) parts.push(`镜头 ${info.lens}`);
  if (info.focal_length) parts.push(`焦距 ${info.focal_length}`);
  if (info.shutter_speed) parts.push(`快门 ${info.shutter_speed}`);
  if (info.aperture) parts.push(`光圈 ${info.aperture}`);
  if (info.iso) parts.push(`ISO ${info.iso}`);
  if (info.location) parts.push(`地点 ${info.location}`);
  return parts.join(' · ');
}

@ObservedV2
export class NikonCloudService {
  private static instance_: NikonCloudService | null = null;

  @Trace state: NikonCloudState = 'loggedOut';
  @Trace user: NikonCloudUser | null = null;
  @Trace mockMode: boolean = false;
  @Trace authBusy: boolean = false;
  @Trace loginError: string = '';
  @Trace dataBusy: boolean = false;
  /** 保存、删除、导入相机等写操作的互斥状态。 */
  @Trace actionBusy: boolean = false;
  @Trace actionError: string = '';
  @Trace lastUpdated: string = '';

  @Trace recipes: NikonRecipe[] = [];
  @Trace libraryTitle: string = '创意色彩灵感库';
  @Trace books: NikonRecipeBook[] = [];
  @Trace selectedBookId: string = '';
  @Trace savedRecipes: NikonRecipe[] = [];
  @Trace homeCameras: NikonCamera[] = [];
  @Trace cameras: NikonCamera[] = [];
  @Trace selectedCameraId: string = '';
  @Trace slots: NikonCameraSlot[] = [];

  @Trace recipesError: string = '';
  @Trace savedError: string = '';
  @Trace camerasError: string = '';

  private accessToken: string = '';
  private refreshToken: string = '';
  private expiresAt: number = 0;
  private store: preferences.Preferences | null = null;
  private initialized: boolean = false;
  private smsFlow: SmsFlow | null = null;
  /** 相机页返回的 recipe 池，用于把 recipeIds 还原成方案。 */
  private cameraRecipePool: NikonRecipe[] = [];
  private cameraSyncPool: NikonSyncRaw[] = [];

  static getInstance(): NikonCloudService {
    if (NikonCloudService.instance_ === null) {
      NikonCloudService.instance_ = new NikonCloudService();
    }
    return NikonCloudService.instance_;
  }

  /** 页面 aboutToAppear 调用；重复调用无副作用。 */
  init(context: common.Context): void {
    if (this.initialized) return;
    this.initialized = true;
    try {
      this.store = preferences.getPreferencesSync(context, { name: PREFS_NAME });
    } catch (e) {
      hilog.error(DOMAIN, TAG, `prefs init failed: ${(e as BusinessError).message}`);
    }
    this.loadSession();
    this.mockMode = this.readBool(KEY_MOCK, true) && MockPtpDevice.isDebugBuild();
    if (this.mockMode) {
      this.state = 'loggedOut';
      return;
    }
    if (this.accessToken === '' && this.refreshToken === '') {
      this.state = 'loggedOut';
      return;
    }
    this.restoreSession();
  }

  // ---------------------------------------------------------------------------
  // 登录
  // ---------------------------------------------------------------------------

  /** 账号 + 密码。调试包的离线演示模式直接进入示例数据。 */
  async loginWithPassword(username: string, password: string): Promise<void> {
    if (this.mockMode) {
      await this.enterDemo();
      return;
    }
    if (username.trim() === '' || password === '') {
      this.loginError = '请输入尼康账号和密码';
      return;
    }
    this.authBusy = true;
    this.loginError = '';
    try {
      const body = formEncode([
        ['grant_type', 'password'],
        ['client_id', CLIENT_ID],
        ['username', username.trim()],
        ['password', password],
        ['scope', 'openid']
      ]);
      const res = await this.postForm(TOKEN_URL, body);
      if (res.code !== 200) {
        this.loginError = this.mapAuthError(res.body, res.code);
        return;
      }
      const token = JSON.parse(res.body) as NikonTokenRaw;
      if (!this.applyTokens(token)) {
        this.loginError = '登录失败，请稍后重试';
        return;
      }
      await this.afterLogin(username.trim());
    } catch (e) {
      this.loginError = this.mapNetworkError(e);
    } finally {
      this.authBusy = false;
    }
  }

  /** 发送短信验证码；成功后保留 action，供 loginWithSms 复用。 */
  async sendSmsCode(phone: string): Promise<boolean> {
    if (this.mockMode) {
      await sleep(250);
      return true;
    }
    if (!/^1\d{10}$/.test(phone)) {
      this.loginError = ERR_INVALID_PHONE;
      return false;
    }
    this.authBusy = true;
    this.loginError = '';
    if (this.smsFlow !== null) {
      this.smsFlow.destroy();
      this.smsFlow = null;
    }
    const flow = new SmsFlow();
    flow.request.enableAutoCookie(true);
    this.smsFlow = flow;
    try {
      flow.verifier = this.randomString(48);
      flow.state = this.randomString(16);
      const challenge = await this.sha256Base64Url(flow.verifier);
      const authUrl = `${AUTH_URL}?client_id=${encodeURIComponent(CLIENT_ID)}` +
        `&redirect_uri=${encodeURIComponent(REDIRECT_URI)}` +
        `&state=${encodeURIComponent(flow.state)}` +
        `&response_mode=query&response_type=code&scope=openid` +
        `&nonce=${encodeURIComponent(flow.state)}` +
        `&code_challenge=${encodeURIComponent(challenge)}&code_challenge_method=S256`;
      const getRes = await this.send(authUrl, http.RequestMethod.GET,
        { 'Accept': 'text/html,application/xhtml+xml' }, '', 0, flow.request);
      if (getRes.code !== 200) {
        this.loginError = `无法打开尼康登录页（HTTP ${getRes.code}）`;
        return false;
      }
      flow.action = parseFormAction(getRes.body);
      if (flow.action === '') {
        this.loginError = '尼康登录页结构已变化，暂时无法短信登录';
        return false;
      }
      const body = formEncode([
        ['phoneNumber', phone],
        ['sendCode', '1'],
        ['codeSent', 'false'],
        ['backToPasswordLogin', '']
      ]);
      const postRes = await this.send(flow.action, http.RequestMethod.POST,
        this.formHeaders(), body, 0, flow.request);
      if (postRes.code >= 400) {
        this.loginError = `发送验证码失败（HTTP ${postRes.code}）`;
        return false;
      }
      const err = parseFormError(postRes.body);
      if (err !== '') {
        this.loginError = err;
        return false;
      }
      const nextAction = parseFormAction(postRes.body);
      if (nextAction !== '') flow.action = nextAction;
      flow.phone = phone;
      hilog.info(DOMAIN, TAG, 'sms code requested');
      return true;
    } catch (e) {
      this.loginError = this.mapNetworkError(e);
      return false;
    } finally {
      this.authBusy = false;
    }
  }

  /** 手机号 + 短信验证码。需要先成功调用 sendSmsCode。 */
  async loginWithSms(phone: string, code: string): Promise<void> {
    if (this.mockMode) {
      await this.enterDemo();
      return;
    }
    if (!/^1\d{10}$/.test(phone)) {
      this.loginError = ERR_INVALID_PHONE;
      return;
    }
    if (!/^\d{6}$/.test(code)) {
      this.loginError = ERR_INVALID_CODE;
      return;
    }
    const flow = this.smsFlow;
    if (flow === null || flow.phone !== phone || flow.action === '') {
      this.loginError = ERR_SMS_NEED_CODE;
      return;
    }
    this.authBusy = true;
    this.loginError = '';
    try {
      const body = formEncode([
        ['phoneNumber', phone],
        ['smsCode', code],
        ['codeSent', 'true'],
        ['backToPasswordLogin', '']
      ]);
      const res = await this.send(flow.action, http.RequestMethod.POST,
        this.formHeaders(), body, 0, flow.request);
      if (res.code === 301 || res.code === 302 || res.code === 303 || res.code === 307 || res.code === 308) {
        const location = headerValue(res.header, 'location');
        const codeValue = queryParam(location, 'code');
        if (codeValue === '') {
          this.loginError = '验证码登录未返回授权码，请重试';
          return;
        }
        const token = await this.exchangeCode(codeValue, flow.verifier);
        if (token === null || !this.applyTokens(token)) {
          this.loginError = this.loginError === '' ? '验证码登录失败，请重试' : this.loginError;
          return;
        }
        await this.afterLogin(phone);
      } else {
        const err = parseFormError(res.body);
        this.loginError = err !== '' ? err : '验证码不正确或已过期';
      }
    } catch (e) {
      this.loginError = this.mapNetworkError(e);
    } finally {
      this.authBusy = false;
      flow.destroy();
      if (this.smsFlow === flow) this.smsFlow = null;
    }
  }

  /** 进入离线演示（不联网）。 */
  async enterDemo(): Promise<void> {
    this.authBusy = true;
    await sleep(200);
    this.user = NikonCloudMock.user();
    this.mockMode = true;
    this.writeBool(KEY_MOCK, true);
    this.loadMockData();
    this.state = 'ready';
    this.loginError = '';
    this.authBusy = false;
  }

  /** 退出登录；演示模式下只回到登录页，不删除已保存的真实会话。 */
  logout(): void {
    if (!this.mockMode) this.clearSession();
    this.disposeSmsFlow();
    this.clearData();
    this.user = null;
    this.state = 'loggedOut';
    this.loginError = '';
  }

  /** 切换离线演示模式；关闭时尝试恢复已保存的真实会话。 */
  setMockMode(on: boolean): void {
    if (!MockPtpDevice.isDebugBuild()) return;
    if (this.mockMode === on) return;
    this.mockMode = on;
    this.writeBool(KEY_MOCK, on);
    this.disposeSmsFlow();
    this.clearData();
    this.user = null;
    this.state = 'loggedOut';
    this.loginError = '';
    if (!on) {
      this.loadSession();
      if (this.accessToken !== '' || this.refreshToken !== '') {
        this.restoreSession();
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 数据加载
  // ---------------------------------------------------------------------------

  async reloadAll(): Promise<void> {
    if (this.mockMode) {
      this.loadMockData();
      this.lastUpdated = nowText();
      return;
    }
    this.dataBusy = true;
    await this.loadRecipes();
    await this.loadSaved();
    await this.loadHome();
    await this.loadCameras();
    this.dataBusy = false;
    this.lastUpdated = nowText();
  }

  /** 创意色彩灵感库：尼康官方公开方案，ownerUserId 固定为 nikon。 */
  async loadRecipes(): Promise<void> {
    if (this.mockMode) return;
    this.recipesError = '';
    const token = await this.ensureAccessToken();
    if (token === '') {
      this.recipesError = ERR_SESSION;
      this.onSessionExpired();
      return;
    }
    try {
      const req: ReleaseRequest = {
        ownerUserId: 'nikon',
        bookId: '',
        sortType: 0,
        lang_code: this.lang(),
        country: this.country()
      };
      const res = await this.postCwp('/bff/authed/recipe/release', JSON.stringify(req), token);
      if (res.code === 401) {
        this.recipesError = ERR_SESSION;
        this.onSessionExpired();
        return;
      }
      if (res.code !== 200) {
        this.recipesError = `加载创意色彩灵感库失败（HTTP ${res.code}）`;
        return;
      }
      const raw = JSON.parse(res.body) as ReleaseResponse;
      if (raw.error_code) {
        this.recipesError = this.mapServerError(raw.error_code);
        return;
      }
      const list = raw.recipe === undefined ? [] : raw.recipe;
      this.recipes = this.mapRecipeList(list);
      const book = raw.recipe_book === undefined ? [] : raw.recipe_book;
      this.libraryTitle = book.length > 0
        ? (book[0].label === undefined || book[0].label === '' ? '创意色彩灵感库' : book[0].label)
        : '创意色彩灵感库';
    } catch (e) {
      this.recipesError = this.mapNetworkError(e);
    }
  }

  /** 本账号已保存的方案：/bff/recipe 的 localRecipes。 */
  async loadSaved(): Promise<void> {
    if (this.mockMode) return;
    this.savedError = '';
    const token = await this.ensureAccessToken();
    if (token === '') {
      this.savedError = ERR_SESSION;
      this.onSessionExpired();
      return;
    }
    try {
      const req: RecipeIndexRequest = {
        filter: { tag_id: null },
        country: this.country(),
        lang_code: this.lang()
      };
      const res = await this.postCwp('/bff/recipe', JSON.stringify(req), token);
      if (res.code === 401) {
        this.savedError = ERR_SESSION;
        this.onSessionExpired();
        return;
      }
      if (res.code !== 200) {
        this.savedError = `加载已保存方案失败（HTTP ${res.code}）`;
        return;
      }
      const raw = JSON.parse(res.body) as NikonRecipeIndexRaw;
      if (raw.error_code) {
        this.savedError = this.mapServerError(raw.error_code);
        return;
      }
      const recipeList = raw.localRecipes === undefined ? [] : raw.localRecipes;
      this.savedRecipes = this.mapRecipeList(recipeList);
      const bookList = raw.books === undefined ? [] : raw.books;
      this.books = bookList.map((b: NikonBookRaw) => this.mapBook(b));
      // 空字符串代表「全部方案」；只有选中的方案册仍在返回列表里才保留。
      if (this.selectedBookId !== '') {
        let exists = false;
        for (const book of this.books) {
          if (book.id === this.selectedBookId) exists = true;
        }
        if (!exists) this.selectedBookId = '';
      }
    } catch (e) {
      this.savedError = this.mapNetworkError(e);
    }
  }

  async selectBook(bookId: string): Promise<void> {
    if (this.selectedBookId === bookId) return;
    this.selectedBookId = bookId;
    if (this.mockMode) {
      this.savedRecipes = this.mockBookRecipes(bookId);
      return;
    }
    await this.loadSaved();
  }

  async loadHome(): Promise<void> {
    if (this.mockMode) return;
    const token = await this.ensureAccessToken();
    if (token === '') return;
    try {
      const req: HomeRequest = {
        lang_code: this.lang(),
        country: this.country()
      };
      const res = await this.postCwp('/bff/home', JSON.stringify(req), token);
      if (res.code !== 200) return;
      const raw = JSON.parse(res.body) as NikonHomeRaw;
      const list = raw.camera === undefined ? [] : raw.camera;
      this.homeCameras = list.map((c: NikonCameraRaw) => this.mapCamera(c, undefined, false));
    } catch (_e) {
      // 首页相机失败不影响色彩方案主流程
    }
  }

  async loadCameras(): Promise<void> {
    if (this.mockMode) return;
    this.camerasError = '';
    const token = await this.ensureAccessToken();
    if (token === '') {
      this.camerasError = ERR_SESSION;
      this.onSessionExpired();
      return;
    }
    try {
      const req: CameraPageRequest = { country: this.country() };
      const res = await this.postCwp('/bff/recipe/camera', JSON.stringify(req), token);
      if (res.code === 401) {
        this.camerasError = ERR_SESSION;
        this.onSessionExpired();
        return;
      }
      if (res.code !== 200) {
        this.camerasError = `加载照相机失败（HTTP ${res.code}）`;
        return;
      }
      const raw = JSON.parse(res.body) as NikonCameraPageRaw;
      if (raw.error_code) {
        this.camerasError = this.mapServerError(raw.error_code);
        return;
      }
      const recipes = raw.recipe === undefined ? [] : raw.recipe;
      this.cameraRecipePool = this.mapRecipeList(recipes);
      this.cameraSyncPool = raw.sync === undefined ? [] : raw.sync;
      const cameraList = raw.camera === undefined ? [] : raw.camera;
      this.cameras = cameraList.map((c: NikonCameraRaw) => this.mapCamera(c, this.findSync(c), true));
      if (this.cameras.length === 0) {
        this.selectedCameraId = '';
        this.slots = [];
        return;
      }
      let exists = false;
      for (const camera of this.cameras) {
        if (camera.deviceId === this.selectedCameraId) exists = true;
      }
      if (!exists) this.selectedCameraId = this.cameras[0].deviceId;
      this.rebuildSlots();
    } catch (e) {
      this.camerasError = this.mapNetworkError(e);
    }
  }

  selectCamera(deviceId: string): void {
    this.selectedCameraId = deviceId;
    if (this.mockMode) {
      const camera = this.findCamera(deviceId);
      this.slots = camera === null ? [] : NikonCloudMock.slots(camera, this.recipes);
      return;
    }
    this.rebuildSlots();
  }

  /** 从相机上移除一个色彩方案（仅真实登录可用）。 */
  async removeCameraRecipe(recipeId: string): Promise<boolean> {
    if (this.actionBusy) return false;
    this.actionError = '';
    const camera = this.findCamera(this.selectedCameraId);
    if (camera === null) return false;
    if (this.mockMode) {
      const ids: string[] = [];
      for (const id of camera.recipeIds) {
        if (id !== recipeId) ids.push(id);
      }
      camera.recipeIds = ids;
      this.replaceCamera(camera);
      const updated = this.findCamera(camera.deviceId);
      this.slots = updated === null ? [] : NikonCloudMock.slots(updated, this.recipes);
      return true;
    }
    const token = await this.ensureAccessToken();
    if (token === '') {
      this.onSessionExpired();
      return false;
    }
    const guid = this.user === null ? '' : this.user.guid;
    if (guid === '') return false;
    this.actionBusy = true;
    try {
      const headers = this.writeHeaders(token);
      const localUrl = `${IR_BASE}/camera/${encodeURIComponent(guid)}/` +
        `${encodeURIComponent(camera.deviceId)}/${encodeURIComponent(recipeId)}`;
      let res = await this.send(localUrl, http.RequestMethod.DELETE, headers, '', 10);
      if (res.code === 401) {
        this.onSessionExpired();
        return false;
      }
      // 从公开方案详情直接导入的槽位要用 /release/camera 删除；
      // 相机页接口 /camera 对这类槽位可能返回 404，失败时自动回退。
      if (res.code < 200 || res.code >= 300) {
        const releaseUrl = `${IR_BASE}/release/camera/${encodeURIComponent(guid)}/` +
          `${encodeURIComponent(camera.deviceId)}/${encodeURIComponent(recipeId)}`;
        res = await this.send(releaseUrl, http.RequestMethod.DELETE, headers, '', 10);
      }
      if (res.code === 401) {
        this.onSessionExpired();
        return false;
      }
      if (res.code < 200 || res.code >= 300) {
        this.actionError = `${ERR_REMOVE}（HTTP ${res.code}）`;
        return false;
      }
      const ids: string[] = [];
      for (const id of camera.recipeIds) {
        if (id !== recipeId) ids.push(id);
      }
      camera.recipeIds = ids;
      this.replaceCamera(camera);
      this.rebuildSlots();
      return true;
    } catch (e) {
      this.actionError = this.mapNetworkError(e);
      return false;
    } finally {
      this.actionBusy = false;
    }
  }

  /**
   * 把公开方案保存成自己的本地方案（网页上的「保存到我的方案」）。
   * 这不会碰相机，只是 POST /localrecipe 创建一份副本。
   */
  async saveReleaseRecipe(recipe: NikonRecipe): Promise<boolean> {
    if (this.actionBusy) return false;
    this.actionError = '';
    if (this.findSavedCopy(recipe) !== null) return true;

    if (this.mockMode) {
      const copy: NikonRecipe = {
        id: `${recipe.id}-saved`,
        name: recipe.name,
        creator: '我',
        creatorKind: 'mine',
        imageUrl: recipe.imageUrl,
        description: recipe.description,
        dateText: recipe.dateText,
        dataStatus: 4,
        resourceId: recipe.id,
        createdBy: CREATED_BY_RELEASE,
        pictureControlName: recipe.pictureControlName,
        colors: recipe.colors,
        params: recipe.params,
        shootingInfo: recipe.shootingInfo
      };
      this.savedRecipes = [copy, ...this.savedRecipes];
      return true;
    }

    const token = await this.ensureAccessToken();
    if (token === '') {
      this.onSessionExpired();
      return false;
    }
    const guid = this.user === null ? '' : this.user.guid;
    if (guid === '') return false;

    this.actionBusy = true;
    try {
      const req: SaveLocalRecipeRequest = {
        name: recipe.name,
        createdBy: CREATED_BY_RELEASE,
        resourceId: recipe.id
      };
      const res = await this.send(
        `${IR_BASE}/localrecipe/${encodeURIComponent(guid)}`,
        http.RequestMethod.POST,
        this.writeHeaders(token),
        JSON.stringify(req),
        10
      );
      if (res.code === 401) {
        this.onSessionExpired();
        return false;
      }
      if (res.code === 413) {
        this.actionError = ERR_SAVE_LIMIT;
        return false;
      }
      if (res.code < 200 || res.code >= 300) {
        this.actionError = `${ERR_SAVE}（HTTP ${res.code}）`;
        return false;
      }
      await this.loadSaved();
      return true;
    } catch (e) {
      this.actionError = this.mapNetworkError(e);
      return false;
    } finally {
      this.actionBusy = false;
    }
  }

  /** 删除一份「已保存」的本地方案；不会删除相机上已经同步的那一份。 */
  async deleteSavedRecipe(recipeId: string): Promise<boolean> {
    if (this.actionBusy) return false;
    this.actionError = '';

    if (this.mockMode) {
      const next: NikonRecipe[] = [];
      for (const saved of this.savedRecipes) {
        if (saved.id !== recipeId && saved.resourceId !== recipeId) next.push(saved);
      }
      this.savedRecipes = next;
      return true;
    }

    const token = await this.ensureAccessToken();
    if (token === '') {
      this.onSessionExpired();
      return false;
    }
    const guid = this.user === null ? '' : this.user.guid;
    if (guid === '') return false;

    this.actionBusy = true;
    try {
      const req: DeleteLocalRecipesRequest = { recipeIds: [recipeId] };
      const res = await this.send(
        `${IR_BASE}/localrecipe/${encodeURIComponent(guid)}`,
        http.RequestMethod.PUT,
        this.writeHeaders(token),
        JSON.stringify(req),
        10
      );
      if (res.code === 401) {
        this.onSessionExpired();
        return false;
      }
      if (res.code < 200 || res.code >= 300) {
        this.actionError = `${ERR_DELETE_SAVED}（HTTP ${res.code}）`;
        return false;
      }
      await this.loadSaved();
      return true;
    } catch (e) {
      this.actionError = this.mapNetworkError(e);
      return false;
    } finally {
      this.actionBusy = false;
    }
  }

  /**
   * 把方案标记为「待导入相机」。
   *
   * 公开方案走 /release/camera；本地方案走 /camera。真正的同步发生在相机
   * 联网后，App 只负责在尼康服务器上排进槽位。
   */
  async addRecipeToCamera(recipe: NikonRecipe, camera: NikonCamera,
    releaseSource: boolean): Promise<boolean> {
    if (this.actionBusy) return false;
    this.actionError = '';
    if (this.hasRecipeInCamera(camera, recipe)) return true;
    if (camera.recipeIds.length >= CAMERA_SLOT_COUNT) {
      this.actionError = ERR_SLOT_FULL;
      return false;
    }

    if (this.mockMode) {
      let exists = false;
      for (const item of this.cameraRecipePool) {
        if (item.id === recipe.id) exists = true;
      }
      if (!exists) this.cameraRecipePool = [...this.cameraRecipePool, recipe];
      const ids: string[] = [];
      for (const id of camera.recipeIds) ids.push(id);
      ids.push(recipe.id);
      camera.recipeIds = ids;
      this.replaceCamera(camera);
      this.rebuildSlots();
      return true;
    }

    const token = await this.ensureAccessToken();
    if (token === '') {
      this.onSessionExpired();
      return false;
    }
    const guid = this.user === null ? '' : this.user.guid;
    if (guid === '') return false;

    this.actionBusy = true;
    try {
      const base = releaseSource ? `${IR_BASE}/release/camera` : `${IR_BASE}/camera`;
      const req: CameraRecipesRequest = { recipeIds: [recipe.id] };
      const res = await this.send(
        `${base}/${encodeURIComponent(guid)}/${encodeURIComponent(camera.deviceId)}`,
        http.RequestMethod.POST,
        this.writeHeaders(token),
        JSON.stringify(req),
        10
      );
      if (res.code === 401) {
        this.onSessionExpired();
        return false;
      }
      if (res.code === 413) {
        this.actionError = ERR_SLOT_FULL;
        return false;
      }
      if (res.code < 200 || res.code >= 300) {
        this.actionError = `${ERR_IMPORT}（HTTP ${res.code}）`;
        return false;
      }
      await this.loadCameras();
      return true;
    } catch (e) {
      this.actionError = this.mapNetworkError(e);
      return false;
    } finally {
      this.actionBusy = false;
    }
  }

  /** 上移/下移相机上的一个方案；delta 只取 -1 或 +1。 */
  async moveCameraRecipe(recipeId: string, delta: number): Promise<boolean> {
    if (this.actionBusy) return false;
    this.actionError = '';
    const camera = this.findCamera(this.selectedCameraId);
    if (camera === null) return false;

    const ids: string[] = [];
    for (const id of camera.recipeIds) ids.push(id);
    const from = ids.indexOf(recipeId);
    const to = from + delta;
    if (from < 0 || to < 0 || to >= ids.length) return false;
    const moved = ids[from];
    ids[from] = ids[to];
    ids[to] = moved;

    if (this.mockMode) {
      camera.recipeIds = ids;
      this.replaceCamera(camera);
      this.rebuildSlots();
      return true;
    }

    const token = await this.ensureAccessToken();
    if (token === '') {
      this.onSessionExpired();
      return false;
    }
    const guid = this.user === null ? '' : this.user.guid;
    if (guid === '') return false;

    this.actionBusy = true;
    try {
      const order: CameraOrderItem[] = [];
      for (let i = 0; i < ids.length; i++) {
        order.push({ slotNo: i + 1, recipeId: ids[i] });
      }
      const req: CameraOrderRequest = { recipes: order };
      const res = await this.send(
        `${IR_BASE}/camera/${encodeURIComponent(guid)}/${encodeURIComponent(camera.deviceId)}`,
        http.RequestMethod.PATCH,
        this.writeHeaders(token),
        JSON.stringify(req),
        10
      );
      if (res.code === 401) {
        this.onSessionExpired();
        return false;
      }
      if (res.code < 200 || res.code >= 300) {
        this.actionError = `调整顺序失败（HTTP ${res.code}）`;
        return false;
      }
      camera.recipeIds = ids;
      this.replaceCamera(camera);
      this.rebuildSlots();
      return true;
    } catch (e) {
      this.actionError = this.mapNetworkError(e);
      return false;
    } finally {
      this.actionBusy = false;
    }
  }

  /** 某个方案是否已经在这台相机的槽位里（兼容公开 ID 与本地副本 ID）。 */
  hasRecipeInCamera(camera: NikonCamera, recipe: NikonRecipe): boolean {
    for (const id of camera.recipeIds) {
      if (id === recipe.id) return true;
      if (recipe.resourceId !== undefined && recipe.resourceId !== '' &&
        id === recipe.resourceId) return true;
    }
    return false;
  }

  /** 找到公开方案在「已保存」里的本地副本。 */
  findSavedCopy(recipe: NikonRecipe): NikonRecipe | null {
    for (const saved of this.savedRecipes) {
      if (saved.id === recipe.id) return saved;
      if (recipe.resourceId !== undefined && recipe.resourceId !== '' &&
        saved.id === recipe.resourceId) return saved;
      if (saved.resourceId !== undefined && saved.resourceId !== '') {
        if (saved.resourceId === recipe.id) return saved;
        if (recipe.resourceId !== undefined && saved.resourceId === recipe.resourceId) return saved;
      }
      // 服务端的 localRecipes 副本不返回 resource_id / created_by，只保留
      // 复制时的 name；同名兜底让「保存」按钮在刷新后仍能显示已保存。
      if (saved.name === recipe.name) return saved;
    }
    return null;
  }

  /** 相机还能放几个方案。 */
  cameraFreeSlots(camera: NikonCamera): number {
    const free = CAMERA_SLOT_COUNT - camera.recipeIds.length;
    return free < 0 ? 0 : free;
  }

  // ---------------------------------------------------------------------------
  // 会话与 token
  // ---------------------------------------------------------------------------

  private async restoreSession(): Promise<void> {
    this.state = 'loading';
    const ok = await this.ensureAccessToken();
    if (!ok) {
      this.clearSession();
      this.user = null;
      this.state = 'loggedOut';
      this.loginError = ERR_SESSION;
      return;
    }
    const info = await this.fetchUserInfo('');
    if (info === null) {
      this.clearSession();
      this.user = null;
      this.state = 'loggedOut';
      this.loginError = ERR_SESSION;
      return;
    }
    this.user = info;
    this.state = 'ready';
    await this.reloadAll();
  }

  private async afterLogin(phone: string): Promise<void> {
    const info = await this.fetchUserInfo(phone);
    if (info === null) {
      this.clearSession();
      this.user = null;
      this.state = 'loggedOut';
      this.loginError = '登录成功，但读取尼康账号信息失败，请重试';
      return;
    }
    this.user = info;
    this.state = 'ready';
    await this.reloadAll();
  }

  private async fetchUserInfo(phone: string): Promise<NikonCloudUser | null> {
    const token = await this.ensureAccessToken();
    if (token === '') return null;
    try {
      const res = await this.send(USERINFO_URL, http.RequestMethod.GET, {
        'Authorization': `Bearer ${token}`,
        'Accept': 'application/json',
        'Accept-Language': this.lang()
      }, '', 10);
      if (res.code === 401) return null;
      if (res.code !== 200) {
        this.loginError = `读取账号信息失败（HTTP ${res.code}）`;
        return null;
      }
      const raw = JSON.parse(res.body) as NikonUserInfoRaw;
      const guid = raw.guid === undefined || raw.guid === '' ? (raw.sub ?? '') : raw.guid;
      if (guid === '') {
        this.loginError = '尼康账号信息里缺少用户标识';
        return null;
      }
      let displayName = raw.name ?? '';
      if (displayName === '') displayName = raw.preferred_username ?? '';
      if (displayName === '') displayName = raw.email ?? '';
      if (displayName === '') displayName = phone !== '' ? phone : guid;
      return {
        guid: guid,
        displayName: displayName,
        email: raw.email ?? '',
        countryCode: raw.countryCode === undefined || raw.countryCode === '' ? 'CN' : raw.countryCode,
        languageCode: raw.languageCode === undefined || raw.languageCode === '' ? 'zh-cn' : raw.languageCode,
        phone: phone !== '' ? phone : (raw.phone ?? ''),
        demo: false
      };
    } catch (e) {
      this.loginError = this.mapNetworkError(e);
      return null;
    }
  }

  private async ensureAccessToken(): Promise<string> {
    if (this.mockMode) return 'mock';
    const now = Math.floor(Date.now() / 1000);
    if (this.accessToken !== '' && this.expiresAt > now + 60) {
      return this.accessToken;
    }
    if (this.refreshToken === '') {
      return this.accessToken;
    }
    try {
      const body = formEncode([
        ['grant_type', 'refresh_token'],
        ['client_id', CLIENT_ID],
        ['refresh_token', this.refreshToken]
      ]);
      const res = await this.postForm(TOKEN_URL, body);
      if (res.code !== 200) return '';
      const token = JSON.parse(res.body) as NikonTokenRaw;
      if (!this.applyTokens(token)) return '';
      return this.accessToken;
    } catch (_e) {
      return '';
    }
  }

  private async exchangeCode(code: string, verifier: string): Promise<NikonTokenRaw | null> {
    const body = formEncode([
      ['grant_type', 'authorization_code'],
      ['client_id', CLIENT_ID],
      ['redirect_uri', REDIRECT_URI],
      ['code', code],
      ['code_verifier', verifier],
      ['scope', 'openid']
    ]);
    const res = await this.postForm(TOKEN_URL, body);
    if (res.code !== 200) {
      this.loginError = this.mapAuthError(res.body, res.code);
      return null;
    }
    return JSON.parse(res.body) as NikonTokenRaw;
  }

  private applyTokens(token: NikonTokenRaw): boolean {
    const access = token.access_token;
    if (access === undefined || access === '') return false;
    this.accessToken = access;
    if (token.refresh_token !== undefined && token.refresh_token !== '') {
      this.refreshToken = token.refresh_token;
    }
    const expiresIn = token.expires_in === undefined ? 300 : token.expires_in;
    this.expiresAt = Math.floor(Date.now() / 1000) + expiresIn;
    this.saveSession();
    return true;
  }

  private onSessionExpired(): void {
    if (this.mockMode) return;
    this.clearSession();
    this.user = null;
    this.state = 'loggedOut';
    this.loginError = ERR_SESSION;
    this.clearData();
  }

  // ---------------------------------------------------------------------------
  // 映射
  // ---------------------------------------------------------------------------

  private mapRecipeList(list: NikonRecipeRaw[]): NikonRecipe[] {
    const result: NikonRecipe[] = [];
    for (let i = 0; i < list.length; i++) {
      result.push(this.mapRecipe(list[i], i));
    }
    return result;
  }

  private mapRecipe(raw: NikonRecipeRaw, index: number): NikonRecipe {
    const id = raw.id ?? `recipe-${index}`;
    let name = cleanText(raw.name ?? '');
    if (name === '') name = `色彩方案 ${index + 1}`;
    const creatorRaw = raw.creator;
    let creator = 'Nikon';
    let creatorKind = 'nikon';
    if (typeof creatorRaw === 'string') {
      if (creatorRaw === 'myself') {
        creator = '我';
        creatorKind = 'mine';
      } else if (creatorRaw === 'other' || creatorRaw === '') {
        creator = '其他创作者';
        creatorKind = 'other';
      } else {
        creator = creatorRaw;
        creatorKind = 'other';
      }
    } else if (typeof creatorRaw === 'number') {
      if (creatorRaw === 1) {
        creator = '我';
        creatorKind = 'mine';
      } else {
        creator = '其他创作者';
        creatorKind = 'other';
      }
    }
    let rawImage = '';
    if (typeof raw.img === 'string') {
      rawImage = raw.img;
    } else if (raw.img !== undefined) {
      rawImage = raw.img.url ?? '';
    }
    if (rawImage === '' && raw.image !== undefined) rawImage = raw.image.url ?? '';
    const imageUrl = resolveImageUrl(rawImage);
    const description = cleanText(raw.description ?? raw.caption ?? raw.comment ?? '');
    const dataStatus = raw.dataStatus === undefined
      ? (raw.data_status === undefined ? 0 : raw.data_status) : raw.dataStatus;
    const dateRaw = raw.public_date ?? raw.registration_date ?? raw.modifyDate ??
      raw.modifying_date ?? raw.creation_date ?? '';
    const pcName = raw.pictureControlName ?? raw.picture_controll_name ?? '';
    const resourceId = raw.resourceId ?? raw.resource_id ?? '';
    const createdBy = raw.createdBy === undefined
      ? (raw.created_by === undefined ? 0 : raw.created_by) : raw.createdBy;
    const params: string[] = [];
    const settings = raw.picture_controll_setting;
    if (settings !== undefined) {
      for (const setting of settings) {
        const text = formatParamName(setting);
        if (text !== '' && params.length < 8) params.push(text);
      }
    }
    const colors = raw.picture_controll_color_setting;
    if (colors !== undefined) {
      for (const setting of colors) {
        const text = formatParamName(setting);
        if (text !== '' && params.length < 8) params.push(text);
      }
    }
    return {
      id: id,
      name: name,
      creator: creator,
      creatorKind: creatorKind,
      imageUrl: imageUrl,
      description: description,
      dateText: formatCloudDate(dateRaw),
      dataStatus: dataStatus,
      resourceId: resourceId,
      createdBy: createdBy,
      pictureControlName: pcName,
      colors: paletteFor(`${id}${name}`, index),
      params: params,
      shootingInfo: mapShootingInfo(raw.shooting_information)
    };
  }

  private mapBook(raw: NikonBookRaw): NikonRecipeBook {
    const name = cleanText(raw.name ?? raw.label ?? '未命名方案册');
    const publicSetting = raw.publicSetting === undefined
      ? (raw.public_setting === undefined ? 0 : raw.public_setting) : raw.publicSetting;
    return {
      id: raw.id ?? name,
      name: name,
      publicSetting: publicSetting,
      count: raw.count ?? 0
    };
  }

  private mapCamera(raw: NikonCameraRaw, sync: NikonSyncRaw | undefined,
    withRecipes: boolean): NikonCamera {
    const deviceId = raw.deviceId ?? raw.device_id ??
      `${raw.num === undefined ? (raw.id === undefined ? '' : raw.id) : raw.num}`;
    const syncStatus = sync === undefined ? 0 : (sync.status ?? 0);
    const syncDate = sync === undefined ? '' : formatCloudDate(sync.date ?? '');
    const firmware: NikonFirmwareRaw = raw.firmware === undefined ? {} : raw.firmware;
    return {
      deviceId: deviceId,
      name: raw.name ?? 'Nikon 相机',
      serialNo: raw.serial_no ?? raw.serialNo ?? '',
      imageUrl: resolveImageUrl(raw.image?.url ?? raw.url ?? ''),
      connectionState: raw.connection_state ?? '',
      firmwareVersion: firmware.version ?? '',
      firmwareLatest: firmware.version_latest ?? '',
      purchaseDate: formatCloudDate(raw.purchase_date ?? ''),
      registrationDate: formatCloudDate(raw.registration_date ?? ''),
      lastConnection: formatCloudDate(raw.last_connection_time ?? ''),
      recipeIds: withRecipes ? (raw.recipeIds ?? raw.recipe_ids ?? []) : [],
      syncStatus: syncStatus,
      syncDate: syncDate
    };
  }

  private findSync(raw: NikonCameraRaw): NikonSyncRaw | undefined {
    const deviceId = raw.deviceId ?? raw.device_id ??
      `${raw.num === undefined ? (raw.id === undefined ? '' : raw.id) : raw.num}`;
    for (const sync of this.cameraSyncPool) {
      if (sync.deviceId === deviceId) return sync;
    }
    return undefined;
  }

  private rebuildSlots(): void {
    const camera = this.findCamera(this.selectedCameraId);
    if (camera === null) {
      this.slots = [];
      return;
    }
    const slots: NikonCameraSlot[] = [];
    for (let i = 0; i < 9; i++) {
      const recipeId = camera.recipeIds[i];
      let found: NikonRecipe | null = null;
      for (const recipe of this.cameraRecipePool) {
        if (recipe.id === recipeId) {
          found = recipe;
          break;
        }
      }
      if (found === null) {
        // 相机页的 recipe 池偶尔缺项；回退到灵感库里的同 id 方案。
        for (const recipe of this.recipes) {
          if (recipe.id === recipeId) {
            found = recipe;
            break;
          }
        }
      }
      slots.push({ index: i, recipe: found });
    }
    this.slots = slots;
  }

  private findCamera(deviceId: string): NikonCamera | null {
    for (const camera of this.cameras) {
      if (camera.deviceId === deviceId) return camera;
    }
    return null;
  }

  private replaceCamera(updated: NikonCamera): void {
    const next: NikonCamera[] = [];
    for (const camera of this.cameras) {
      next.push(camera.deviceId === updated.deviceId ? updated : camera);
    }
    this.cameras = next;
  }

  // ---------------------------------------------------------------------------
  // 离线演示
  // ---------------------------------------------------------------------------

  private loadMockData(): void {
    this.recipes = NikonCloudMock.recipes();
    this.libraryTitle = '创意色彩灵感库';
    this.books = NikonCloudMock.books();
    this.selectedBookId = '';
    this.savedRecipes = this.mockBookRecipes('');
    this.homeCameras = NikonCloudMock.cameras();
    this.cameras = NikonCloudMock.cameras();
    this.selectedCameraId = this.cameras.length > 0 ? this.cameras[0].deviceId : '';
    const camera = this.findCamera(this.selectedCameraId);
    this.slots = camera === null ? [] : NikonCloudMock.slots(camera, this.recipes);
    this.recipesError = '';
    this.savedError = '';
    this.camerasError = '';
    this.lastUpdated = nowText();
  }

  private mockBookRecipes(bookId: string): NikonRecipe[] {
    const ids = NikonCloudMock.bookRecipeIds(bookId);
    const all = NikonCloudMock.recipes();
    const result: NikonRecipe[] = [];
    for (const id of ids) {
      for (const recipe of all) {
        if (recipe.id === id) {
          result.push(recipe);
          break;
        }
      }
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // HTTP / 工具
  // ---------------------------------------------------------------------------

  private async send(url: string, method: http.RequestMethod,
    headers: Record<string, string>, body: string, maxRedirects: number,
    sharedRequest?: http.HttpRequest): Promise<HttpResult> {
    const request = sharedRequest === undefined ? http.createHttp() : sharedRequest;
    const options: http.HttpRequestOptions = {
      method: method,
      header: headers,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 15000,
      readTimeout: 20000,
      usingCache: false,
      maxRedirects: maxRedirects
    };
    if (body !== '') options.body = body;
    try {
      const response = await request.request(url, options);
      const result: HttpResult = {
        code: response.responseCode,
        body: typeof response.result === 'string' ? response.result : '',
        header: response.header as Record<string, Object>,
        cookies: response.cookies
      };
      return result;
    } finally {
      if (sharedRequest === undefined) {
        try {
          request.destroy();
        } catch (_e) {
          // ignore
        }
      }
    }
  }

  private writeHeaders(token: string): Record<string, string> {
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': `Bearer ${token}`
    };
  }

  private formHeaders(): Record<string, string> {
    return {
      'Content-Type': 'application/x-www-form-urlencoded',
      'Accept': 'text/html,application/xhtml+xml'
    };
  }

  private async postForm(url: string, body: string): Promise<HttpResult> {
    return this.send(url, http.RequestMethod.POST, this.formHeaders(), body, 10);
  }

  private async postCwp(path: string, body: string, token: string): Promise<HttpResult> {
    return this.send(`${CWP_BASE}${path}`, http.RequestMethod.POST, {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'access_token': token
    }, body, 10);
  }

  private mapAuthError(body: string, code: number): string {
    try {
      const raw = JSON.parse(body) as NikonTokenRaw;
      const desc = raw.error_description ?? '';
      if (desc.includes('Invalid user credentials')) return ERR_CREDENTIALS;
      if (desc.includes('Account is disabled')) return '尼康账号已被停用';
      if (desc.includes('Account is not fully set up')) return '尼康账号尚未完成初始设置';
      if (desc.includes('Code not valid') || desc.includes('invalid_grant')) return '验证码不正确或已过期';
      if (raw.error === 'unauthorized_client') return '当前账号未开通该登录方式';
      if (desc !== '') return desc;
    } catch (_e) {
      // fall through
    }
    return code === 401 ? ERR_CREDENTIALS : '登录失败，请稍后重试';
  }

  private mapServerError(code: string): string {
    if (code === 'E01_0451') return '当前账号访问受限，无法使用该功能';
    if (code === 'E01_0401') return ERR_SESSION;
    return `服务返回错误（${code}）`;
  }

  private mapNetworkError(err: Object): string {
    const e = err as BusinessError;
    if (e.code === 2300028) return '网络请求超时，请重试';
    if (e.code === 2300006) return '无法解析服务器地址，请检查网络';
    if (e.code === 2300007) return '无法连接尼康服务器，请检查网络';
    hilog.error(DOMAIN, TAG, `network error: ${e.code} ${e.message}`);
    return ERR_NETWORK;
  }

  private randomString(byteLength: number): string {
    const random = cryptoFramework.createRandom();
    const blob = random.generateRandomSync(byteLength);
    const helper = new util.Base64Helper();
    return helper.encodeToStringSync(blob.data, util.Type.BASIC_URL_SAFE)
      .replace(/=/g, '');
  }

  private async sha256Base64Url(input: string): Promise<string> {
    const md = cryptoFramework.createMd('SHA256');
    const source = new Uint8Array(buffer.from(input, 'utf-8').buffer);
    await md.update({ data: source });
    const digest = await md.digest();
    const helper = new util.Base64Helper();
    return helper.encodeToStringSync(digest.data, util.Type.BASIC_URL_SAFE)
      .replace(/=/g, '');
  }

  private country(): string {
    return this.user === null ? 'CN' : this.user.countryCode;
  }

  private lang(): string {
    return this.user === null ? 'zh-cn' : this.user.languageCode;
  }

  // ---------------------------------------------------------------------------
  // 持久化
  // ---------------------------------------------------------------------------

  private readString(key: string, def: string): string {
    if (this.store === null) return def;
    try {
      const value = this.store.getSync(key, def);
      return typeof value === 'string' ? value : def;
    } catch (_e) {
      return def;
    }
  }

  private readBool(key: string, def: boolean): boolean {
    if (this.store === null) return def;
    try {
      const value = this.store.getSync(key, def);
      return typeof value === 'boolean' ? value : def;
    } catch (_e) {
      return def;
    }
  }

  private writeString(key: string, value: string): void {
    if (this.store === null) return;
    try {
      this.store.putSync(key, value);
      this.store.flushSync();
    } catch (_e) {
      // ignore
    }
  }

  private writeBool(key: string, value: boolean): void {
    if (this.store === null) return;
    try {
      this.store.putSync(key, value);
      this.store.flushSync();
    } catch (_e) {
      // ignore
    }
  }

  private loadSession(): void {
    this.accessToken = this.readString(KEY_ACCESS, '');
    this.refreshToken = this.readString(KEY_REFRESH, '');
    this.expiresAt = parseInt(this.readString(KEY_EXPIRES, '0'), 10);
    const guid = this.readString(KEY_GUID, '');
    if (guid !== '') {
      this.user = {
        guid: guid,
        displayName: this.readString(KEY_NAME, guid),
        email: this.readString(KEY_EMAIL, ''),
        countryCode: this.readString(KEY_COUNTRY, 'CN'),
        languageCode: this.readString(KEY_LANG, 'zh-cn'),
        phone: this.readString(KEY_PHONE, ''),
        demo: false
      };
    }
  }

  private saveSession(): void {
    this.writeString(KEY_ACCESS, this.accessToken);
    this.writeString(KEY_REFRESH, this.refreshToken);
    this.writeString(KEY_EXPIRES, `${this.expiresAt}`);
    if (this.user !== null) {
      this.writeString(KEY_GUID, this.user.guid);
      this.writeString(KEY_NAME, this.user.displayName);
      this.writeString(KEY_EMAIL, this.user.email);
      this.writeString(KEY_PHONE, this.user.phone);
      this.writeString(KEY_COUNTRY, this.user.countryCode);
      this.writeString(KEY_LANG, this.user.languageCode);
    }
  }

  private disposeSmsFlow(): void {
    if (this.smsFlow !== null) {
      this.smsFlow.destroy();
      this.smsFlow = null;
    }
  }

  private clearSession(): void {
    this.accessToken = '';
    this.refreshToken = '';
    this.expiresAt = 0;
    if (this.store === null) return;
    try {
      this.store.deleteSync(KEY_ACCESS);
      this.store.deleteSync(KEY_REFRESH);
      this.store.deleteSync(KEY_EXPIRES);
      this.store.deleteSync(KEY_GUID);
      this.store.deleteSync(KEY_NAME);
      this.store.deleteSync(KEY_EMAIL);
      this.store.deleteSync(KEY_PHONE);
      this.store.deleteSync(KEY_COUNTRY);
      this.store.deleteSync(KEY_LANG);
      this.store.flushSync();
    } catch (_e) {
      // ignore
    }
  }

  private clearData(): void {
    this.recipes = [];
    this.libraryTitle = '创意色彩灵感库';
    this.books = [];
    this.selectedBookId = '';
    this.savedRecipes = [];
    this.homeCameras = [];
    this.cameras = [];
    this.selectedCameraId = '';
    this.slots = [];
    this.cameraRecipePool = [];
    this.cameraSyncPool = [];
    this.recipesError = '';
    this.savedError = '';
    this.camerasError = '';
    this.lastUpdated = '';
  }
}
