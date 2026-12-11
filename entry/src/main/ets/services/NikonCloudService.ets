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
  NikonAccessCodeRaw,
  NikonBookRaw,
  NikonCamera,
  NikonCameraPageRaw,
  NikonCameraRaw,
  NikonCameraSettingRaw,
  NikonCameraSlot,
  NikonCloudState,
  NikonCloudUser,
  NikonFirmwareRaw,
  NikonHomeRaw,
  NikonRecipe,
  NikonRecipeBook,
  NikonRecipeDetailRaw,
  NikonRecipeIndexRaw,
  NikonRecipeParamRaw,
  NikonRecipeRaw,
  NikonRecipeSetting,
  NikonReleaseDetailRaw,
  NikonReleaseExifRaw,
  NikonReleasePictureControlRaw,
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
const ERR_NAME_EMPTY = '请输入名称';
const ERR_RENAME = '重命名失败，请重试';
const ERR_BOOK = '方案册操作失败，请重试';
const ERR_REPLACE = '替换槽位失败，请重试';
const ERR_ALREADY_ON_CAMERA = '该方案已在相机上';
const ERR_ACCESS_CODE = '暂时取不到访问码，请稍后重试';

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

/** 详情接口的筛选条件；留空表示按方案 ID 直接取详情。 */
interface RecipeDetailFilter {
  creator?: string;
  picturecontrol?: string;
  cameras?: string;
}

interface RecipeDetailRequest {
  country: string;
  recipeId: string;
  filter: RecipeDetailFilter;
  isPagenation: string;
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

/** 重命名本地方案（PATCH /localrecipe/{guid}/{recipeId}）。 */
interface RenameLocalRecipeRequest {
  recipeName: string;
}

/** 新建方案册（POST /publicbook/{userId}）。 */
interface BookNameRequest {
  name: string;
}

/** 重命名方案册（PATCH /publicbook/{userId}/{bookId}）。 */
interface BookUpdateRequest {
  name: string;
  publicSetting: number;
}

/** 把方案移入方案册（POST /publicrecipe/{userId}）。 */
interface BookRecipesRequest {
  bookId: string;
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

/** 概要/详情/备注保留段落换行，只清理 HTML 与多余空白。 */
function cleanMultiline(raw: string): string {
  let s = raw.replace(/\r\n/g, '\n');
  s = s.replace(/<br\s*\/?>/gi, '\n');
  s = s.replace(/<\/*l>/gi, '');
  s = s.replace(/<[^>]+>/g, '');
  s = s.replace(/&amp;/g, '&');
  s = s.replace(/&lt;/g, '<');
  s = s.replace(/&gt;/g, '>');
  s = s.replace(/&quot;/g, '"');
  s = s.replace(/&#39;/g, '\'');
  s = s.replace(/[ \t]+/g, ' ');
  s = s.replace(/\n{3,}/g, '\n\n');
  return s.trim();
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

/** 优化校准参数 id → 中文名；详情接口通常只回 id。 */
const PARAM_LABELS: Map<string, string> = new Map<string, string>([
  ['sharpening', '锐化'],
  ['midRangeSharpening', '中等锐化'],
  ['clarity', '清晰度'],
  ['contrast', '对比度'],
  ['brightness', '亮度'],
  ['saturation', '饱和度'],
  ['hue', '色相'],
  ['filter_effects', '滤镜效果'],
  ['filterEffect', '滤镜效果'],
  ['pcFilterEffect', '滤镜效果'],
  ['toning', '调色'],
  ['pcToning', '调色'],
  ['toningSaturation', '调色密度'],
  ['effectLevel', '效果级别'],
  ['highlight', '亮部'],
  ['shadow', '阴影'],
  ['whiteLevel', '白电平'],
  ['blackLevel', '黑电平']
]);

/** 详情接口有时直接回 i18n ID。 */
const PARAM_WID_LABELS: Map<string, string> = new Map<string, string>([
  ['ID-NC-VF0505_WID0564', '锐化'],
  ['ID-NC-VF0505_WID0565', '中等锐化'],
  ['ID-NC-VF0505_WID0566', '清晰度'],
  ['ID-NC-VF0505_WID0567', '对比度'],
  ['ID-NC-VF0505_WID0568', '亮度'],
  ['ID-NC-VF0505_WID0569', '饱和度'],
  ['ID-NC-VF0505_WID0570', '色相'],
  ['ID-NC-VF0505_WID0571', '滤镜效果'],
  ['ID-NC-VF0505_WID0572', '调色'],
  ['ID-NC-VF0505_WID0573', '调色密度'],
  ['ID-NC-VF0505_WID0574', '效果级别'],
  ['ID-NC-VF0505_WID0576', '对比度'],
  ['ID-NC-VF0505_WID0577', '亮部'],
  ['ID-NC-VF0505_WID0578', '阴影'],
  ['ID-NC-VF0505_WID0579', '白电平'],
  ['ID-NC-VF0505_WID0580', '黑电平'],
  ['ID-NC-VF0505_WID0581', '饱和度'],
  ['ID-NC-VF0506_WID0651', '对比度'],
  ['ID-NC-VF0506_WID0652', '亮部'],
  ['ID-NC-VF0506_WID0653', '阴影'],
  ['ID-NC-VF0506_WID0654', '白电平'],
  ['ID-NC-VF0506_WID0655', '黑电平'],
  ['ID-NC-VF0506_WID0656', '饱和度'],
  ['ID-NC-VF0512_WID0850', '锐化'],
  ['ID-NC-VF0512_WID0851', '中等锐化'],
  ['ID-NC-VF0512_WID0852', '清晰度'],
  ['ID-NC-VF0512_WID0853', '对比度'],
  ['ID-NC-VF0512_WID0854', '亮度'],
  ['ID-NC-VF0512_WID0855', '饱和度'],
  ['ID-NC-VF0512_WID0856', '色相'],
  ['ID-NC-VF0512_WID0857', '滤镜效果'],
  ['ID-NC-VF0512_WID0858', '调色'],
  ['ID-NC-VF0512_WID0859', '调色密度'],
  ['ID-NC-VF0512_WID0860', '效果级别'],
  ['ID-NC-VF0512_WID0861', '亮部'],
  ['ID-NC-VF0512_WID0862', '阴影'],
  ['ID-NC-VF0512_WID0863', '白电平'],
  ['ID-NC-VF0512_WID0864', '黑电平'],
  ['ID-NC-VF0512_WID0865', '饱和度']
]);

const FILTER_EFFECT_VALUES: Map<string, string> = new Map<string, string>([
  ['0', '关闭'],
  ['1', '黄'],
  ['2', '橙'],
  ['3', '红'],
  ['4', '绿'],
  ['-', '-']
]);

const TONING_VALUES: Map<string, string> = new Map<string, string>([
  ['0', '黑白'],
  ['1', '深褐'],
  ['2', '蓝晒'],
  ['3', '红'],
  ['4', '黄'],
  ['5', '绿'],
  ['6', '蓝绿'],
  ['7', '蓝'],
  ['8', '紫蓝'],
  ['9', '红紫'],
  ['-', '-']
]);

const EXPOSURE_PROGRAM_VALUES: Map<string, string> = new Map<string, string>([
  ['0', 'AUTO/SCENE'],
  ['1', 'M'],
  ['2', 'P'],
  ['3', 'A'],
  ['4', 'S']
]);

const WHITE_BALANCE_VALUES: Map<string, string> = new Map<string, string>([
  ['AUTO', '自动'],
  ['AUTO1', '自动1'],
  ['AUTO2', '自动2'],
  ['AUTO0', '自动0'],
  ['NATURAL AUTO', '自然光自动适应'],
  ['INCANDESCENT', '白炽灯'],
  ['FLUORESCENT', '荧光灯'],
  ['SUNNY', '晴天'],
  ['FLASH', '闪光灯'],
  ['SHADE', '背阴'],
  ['CLOUDY', '阴天'],
  ['SODIUM LAMP', '钠汽灯'],
  ['WARM WHT FL', '暖白色荧光灯'],
  ['WHITE FL', '白色荧光灯'],
  ['COOL WHT FL', '冷白色荧光灯'],
  ['DAY WHITE FL', '昼白色荧光灯'],
  ['DAYLIGHT FL', '白昼荧光灯'],
  ['MERCURY LAMP', '高色温汞汽灯'],
  ['PRESET', '手动预设'],
  ['PRESET0', '手动预设 d-0'],
  ['PRESET1', '手动预设 d-1'],
  ['PRESET2', '手动预设 d-2'],
  ['PRESET3', '手动预设 d-3'],
  ['PRESET4', '手动预设 d-4'],
  ['PRESET5', '手动预设 d-5'],
  ['PRESET6', '手动预设 d-6']
]);

const AF_MODE_VALUES: Map<string, string> = new Map<string, string>([
  ['MANUAL', 'MF'],
  ['AF-A', 'AF-A'],
  ['AF-S', 'AF-S'],
  ['AF-C', 'AF-C'],
  ['AF-F', 'AF-F'],
  ['FSHIFT', '全时伺服']
]);

const AF_PRIORITY_VALUES: Map<string, string> = new Map<string, string>([
  ['1', '释放'],
  ['2', '对焦'],
  ['3', '释放+对焦'],
  ['4', '对焦+释放']
]);

const SUBJECT_VALUES: Map<string, string> = new Map<string, string>([
  ['1', '拍摄对象侦测关闭'],
  ['2', '自动'],
  ['3', '人物'],
  ['4', '动物'],
  ['5', '交通工具'],
  ['6', '鸟类'],
  ['7', '飞机']
]);

const METERING_VALUES: Map<string, string> = new Map<string, string>([
  ['2', '中央重点测光'],
  ['3', '点测光'],
  ['5', '矩阵测光'],
  ['255', '亮部重点测光']
]);

const ACTIVE_D_LIGHTING_VALUES: Map<string, string> = new Map<string, string>([
  ['0', '关闭'],
  ['1', '低'],
  ['3', '标准'],
  ['5', '高'],
  ['7', '高+'],
  ['8', '高1'],
  ['9', '高2'],
  ['65535', '自动'],
  ['-1', '自动']
]);

const FLASH_VALUES: Map<string, string> = new Map<string, string>([
  ['1', '内置闪光灯'],
  ['2', '另购闪光灯']
]);

const SKIN_VALUES: Map<string, string> = new Map<string, string>([
  ['0', '关闭'],
  ['1', '低'],
  ['2', '标准'],
  ['3', '高']
]);

/** AF 区域模式是两位十六进制段码，直接展示不友好。 */
const AF_AREA_VALUES: Map<string, string> = new Map<string, string>([
  ['00_00', '单点AF'],
  ['00_01', '动态区域AF(所有对焦点)'],
  ['00_02', '动态区域AF(最近拍摄对象优先)'],
  ['00_03', '群组动态AF'],
  ['00_04', '动态区域AF(9对焦点)'],
  ['00_05', '动态区域AF(21对焦点)'],
  ['00_06', '动态区域AF(51对焦点)'],
  ['00_07', '动态区域AF(51对焦点，3D)'],
  ['00_08', '自动区域AF'],
  ['00_09', '动态区域AF(3D)'],
  ['00_0a', '单点AF(中央宽)'],
  ['00_0b', '动态区域AF(中央宽)'],
  ['00_0c', '动态区域AF(中央宽，3D)'],
  ['00_0d', '群组区域AF'],
  ['00_80', '单点AF'],
  ['00_81', '自动区域AF'],
  ['00_82', '对象跟踪AF'],
  ['00_83', '脸部优先AF'],
  ['00_c0', '微点AF'],
  ['00_c1', '单点AF'],
  ['00_c2', '动态区域AF'],
  ['00_c3', '宽区域AF(S)'],
  ['00_c4', '宽区域AF(L)'],
  ['00_c5', '自动区域AF'],
  ['00_c6', '自动区域AF'],
  ['00_c7', '自动区域AF'],
  ['00_c8', '标准区域AF'],
  ['00_c9', '宽区域AF'],
  ['00_ca', '脸部优先AF'],
  ['00_cb', '对象跟踪AF'],
  ['00_cc', '动态区域AF(S)'],
  ['00_cd', '动态区域AF(M)'],
  ['00_ce', '动态区域AF(L)'],
  ['00_cf', '3D跟踪'],
  ['00_d0', '宽区域AF(C)'],
  ['01_00', '对比侦测自动对焦'],
  ['01_01', '标准区域AF'],
  ['01_02', '宽区域AF'],
  ['01_03', '脸部优先AF'],
  ['01_04', '对象跟踪AF'],
  ['01_80', '单点AF'],
  ['01_81', '自动区域AF'],
  ['01_82', '对象跟踪AF'],
  ['01_83', '脸部优先AF'],
  ['01_c0', '微点AF'],
  ['01_c1', '单点AF'],
  ['01_c2', '动态区域AF'],
  ['01_c3', '宽区域AF(S)'],
  ['01_c4', '宽区域AF(L)'],
  ['01_c5', '自动区域AF'],
  ['01_c6', '自动区域AF'],
  ['01_c7', '自动区域AF'],
  ['01_c8', '标准区域AF'],
  ['01_c9', '宽区域AF'],
  ['01_ca', '脸部优先AF'],
  ['01_cb', '对象跟踪AF'],
  ['01_cc', '动态区域AF(S)'],
  ['01_cd', '动态区域AF(M)'],
  ['01_ce', '动态区域AF(L)'],
  ['01_cf', '3D跟踪'],
  ['01_d0', '宽区域AF(C)'],
  ['02_c0', '微点AF'],
  ['02_c1', '单点AF'],
  ['02_c2', '动态区域AF'],
  ['02_c3', '宽区域AF(S)'],
  ['02_c4', '宽区域AF(L)'],
  ['02_c5', '自动区域AF'],
  ['02_c6', '自动区域AF'],
  ['02_c7', '自动区域AF'],
  ['02_c8', '标准区域AF'],
  ['02_c9', '宽区域AF'],
  ['02_ca', '脸部优先AF'],
  ['02_cb', '对象跟踪AF'],
  ['02_cc', '动态区域AF(S)'],
  ['02_cd', '动态区域AF(M)'],
  ['02_ce', '动态区域AF(L)'],
  ['02_cf', '3D跟踪'],
  ['02_d0', '宽区域AF(C)']
]);

/** 取字符串/数字字段的展示文本。 */
function textOf(value: string | number | undefined): string {
  if (value === undefined) return '';
  return `${value}`.trim();
}

/** 查表；没命中时返回空串。 */
function lookupLabel(map: Map<string, string>, key: string): string {
  const value = map.get(key);
  return value === undefined ? '' : value;
}

/** 查表；没命中时保留原值。 */
function labelOrRaw(map: Map<string, string>, key: string): string {
  const label = lookupLabel(map, key);
  return label === '' ? key : label;
}

/** 参数名优先用服务端给的 name；只有 id 时按常见键或 i18n ID 翻译。 */
function paramLabel(param: NikonRecipeParamRaw): string {
  const name = (param.name ?? '').trim();
  if (name !== '' && !name.startsWith('ID-')) return name;
  const id = (param.id ?? '').trim();
  if (id === '') return '';
  const direct = lookupLabel(PARAM_LABELS, id);
  if (direct !== '') return direct;
  const wid = lookupLabel(PARAM_WID_LABELS, id);
  if (wid !== '') return wid;
  if (!id.startsWith('ID-')) return id;
  return '';
}

/** 参数值：滤镜效果、调色这类代码值转成可读文本。 */
function paramValue(param: NikonRecipeParamRaw): string {
  const value = textOf(param.param);
  if (value === '') return '';
  const phys = param.phys ?? '';
  if (phys === 'filter_effects' || phys === 'filterEffect' || phys === 'pcFilterEffect') {
    return labelOrRaw(FILTER_EFFECT_VALUES, value);
  }
  if (phys === 'toning' || phys === 'pcToning') {
    return labelOrRaw(TONING_VALUES, value);
  }
  return value;
}

function mapParamSettings(list: NikonRecipeParamRaw[] | undefined): NikonRecipeSetting[] {
  const result: NikonRecipeSetting[] = [];
  if (list === undefined) return result;
  for (const param of list) {
    // 调色密度由 toningSaturation 单独处理，混在色值列表里会重复。
    if (param.phys === 'toningSaturation') continue;
    const value = paramValue(param);
    if (value === '') continue;
    result.push({ label: paramLabel(param), value: value });
  }
  return result;
}

const PICTURE_CONTROL_BASE_VALUES: Map<string, string> = new Map<string, string>([
  ['STANDARD', '标准'],
  ['NEUTRAL', '自然'],
  ['VIVID', '鲜艳'],
  ['MONOCHROME', '单色'],
  ['LANDSCAPE', '风景'],
  ['PORTRAIT', '人像'],
  ['FLAT', '平面'],
  ['AUTO', '自动'],
  ['RICH TONE PORTRAIT', '丰富色调人像'],
  ['FLAT MONOCHROME', '平面单色'],
  ['DEEPTONE MONOCHROME', '深色调单色'],
  ['DREAM', '梦幻'],
  ['MORNING', '清晨'],
  ['POP', '流行'],
  ['SUNDAY', '星期天'],
  ['SOMBER', '低沉'],
  ['DRAMA', '戏剧'],
  ['SILENCE', '静寂'],
  ['BLEACH', '漂白'],
  ['MELANCHOLIC', '忧郁'],
  ['PURE', '纯净'],
  ['DENIM', '牛仔布'],
  ['TOY', '玩具'],
  ['SEPIA', '棕褐色'],
  ['BLUE', '蓝色'],
  ['RED', '红色'],
  ['PINK', '粉色'],
  ['CHARCOAL', '木炭'],
  ['GRAPHITE', '石墨'],
  ['BINARY', '双色'],
  ['CARBON', '黑碳'],
  ['HLG', 'HLG'],
  ['N-LOG', 'N-LOG'],
  ['STANDARD(HLG)', '标准（HLG）'],
  ['FLAT(HLG)', '平面（HLG）'],
  ['MONOCHROME(HLG)', '单色（HLG）'],
  ['FLEXIBLE COLOR', '灵活颜色']
]);

/** gamma 是灵活颜色里的「跟随原始曲线」。 */
function releaseValue(raw: string | undefined): string {
  const value = (raw ?? '').trim();
  if (value === 'gamma' || value === 'GAMMA') return '自定义曲线';
  return value;
}

function mapReleasePictureControl(raw: NikonReleasePictureControlRaw | undefined): NikonRecipeSetting[] {
  const result: NikonRecipeSetting[] = [];
  if (raw === undefined) return result;
  const baseName = (raw.baseName ?? '').trim().toUpperCase();
  pushField(result, '原始优化校准', labelOrRaw(PICTURE_CONTROL_BASE_VALUES, baseName));
  pushField(result, '快速锐化', releaseValue(raw.quickSharp));
  pushField(result, '锐化', releaseValue(raw.sharpening));
  pushField(result, '中等锐化', releaseValue(raw.middleRangeSharp));
  pushField(result, '清晰度', releaseValue(raw.clarity));
  if (baseName !== 'FLEXIBLE COLOR') {
    pushField(result, '效果级别', releaseValue(raw.effectLevel));
  }
  return result;
}

function mapReleaseColorSettings(raw: NikonReleasePictureControlRaw | undefined): NikonRecipeSetting[] {
  const result: NikonRecipeSetting[] = [];
  if (raw === undefined) return result;
  const flexible = (raw.baseName ?? '').trim().toUpperCase() === 'FLEXIBLE COLOR';
  if (flexible) {
    pushField(result, '对比度', releaseValue(raw.contrast));
    pushField(result, '亮部', releaseValue(raw.highlight));
    pushField(result, '阴影', releaseValue(raw.shadow));
    pushField(result, '白电平', releaseValue(raw.whiteLevel));
    pushField(result, '黑电平', releaseValue(raw.blackLevel));
    pushField(result, '饱和度', releaseValue(raw.saturation));
  } else {
    pushField(result, '对比度', releaseValue(raw.contrast));
    pushField(result, '亮度', releaseValue(raw.brightness));
    pushField(result, '饱和度', releaseValue(raw.saturation));
    pushField(result, '色相', releaseValue(raw.hue));
    pushField(result, '滤镜效果', labelOrRaw(FILTER_EFFECT_VALUES, releaseValue(raw.filterEffect)));
    pushField(result, '调色', labelOrRaw(TONING_VALUES, releaseValue(raw.toning)));
  }
  return result;
}

function mapReleaseExifSettings(exif: NikonReleaseExifRaw | undefined): NikonRecipeSetting[] {
  const result: NikonRecipeSetting[] = [];
  if (exif === undefined) return result;
  pushField(result, '曝光模式',
    labelOrRaw(EXPOSURE_PROGRAM_VALUES, (exif.exposureProgram ?? '').trim()));
  pushField(result, '快门速度', (exif.exposureTime ?? exif.shutterSpeed ?? '').trim());
  pushField(result, '光圈', (exif.fNumber ?? exif.aperture ?? '').trim());
  pushField(result, 'ISO 感光度', (exif.iso ?? '').trim());
  pushField(result, '曝光补偿', (exif.exposureBiasValue ?? '').trim());
  pushField(result, '对焦模式', labelOrRaw(AF_MODE_VALUES, (exif.focusMode ?? '').trim()));
  pushField(result, 'AF 区域模式',
    labelOrRaw(AF_AREA_VALUES, (exif.afAreaMode ?? '').trim().toLowerCase()));
  pushField(result, '拍摄对象识别',
    labelOrRaw(SUBJECT_VALUES, (exif.afSubjectDetection ?? '').trim()));
  pushField(result, 'AF 优先',
    labelOrRaw(AF_PRIORITY_VALUES, (exif.afPrioritySelection ?? '').trim()));
  pushField(result, '测光', labelOrRaw(METERING_VALUES, (exif.meteringMode ?? '').trim()));
  pushField(result, '白平衡', labelOrRaw(WHITE_BALANCE_VALUES, (exif.whiteBalance ?? '').trim()));
  pushField(result, '动态 D-Lighting',
    labelOrRaw(ACTIVE_D_LIGHTING_VALUES, (exif.activeDLighting ?? '').trim()));
  pushField(result, '皮肤柔和', labelOrRaw(SKIN_VALUES, (exif.skinSoftening ?? '').trim()));
  pushField(result, '调整人像形象', portraitValue((exif.portraitImpressionBalance ?? '').trim()));
  return result;
}

/** 公开方案详情里的设定是 { i18nID: value } 对象。 */
function mapReleaseSettingObject(raw: Record<string, string> | undefined): NikonRecipeSetting[] {
  const result: NikonRecipeSetting[] = [];
  if (raw === undefined) return result;
  for (const key of Object.keys(raw)) {
    let value = `${raw[key]}`.trim();
    if (value === '' || value === '-') continue;
    let label = lookupLabel(PARAM_WID_LABELS, key);
    if (label === '') label = lookupLabel(PARAM_LABELS, key);
    if (label === '') label = key.startsWith('ID-') ? '参数' : key;
    if (label === '滤镜效果') value = labelOrRaw(FILTER_EFFECT_VALUES, value);
    if (label === '调色') value = labelOrRaw(TONING_VALUES, value);
    result.push({ label: label, value: value });
  }
  return result;
}

/** 只把有值的字段推进列表；空值与占位符「-」不占一行。 */
function pushField(list: NikonRecipeSetting[], label: string, value: string): void {
  const text = value.trim();
  if (text === '' || text === '-') return;
  list.push({ label: label, value: text });
}

function mapShootingFields(info: NikonShootingInfoRaw | undefined): NikonRecipeSetting[] {
  const result: NikonRecipeSetting[] = [];
  if (info === undefined) return result;
  pushField(result, '机身', (info.camera ?? '').trim());
  pushField(result, '镜头', (info.lens ?? '').trim());
  pushField(result, '焦距', (info.focal_length ?? '').trim());
  pushField(result, '时间', formatCloudDate(info.time ?? ''));
  pushField(result, '地点', (info.place ?? info.location ?? '').trim());
  pushField(result, '快门', (info.shutter_speed ?? '').trim());
  pushField(result, '光圈', (info.aperture ?? '').trim());
  pushField(result, 'ISO', (info.iso ?? '').trim());
  return result;
}

/** 「调整人像形象」是 "模式,色相,亮度" 三段值。 */
function portraitValue(raw: string): string {
  if (raw === '' || raw === '0') return '';
  const parts = raw.split(',');
  if (parts.length < 3) return raw;
  return `模式 ${parts[0].trim()}，色相 ${parts[1].trim()}，亮度 ${parts[2].trim()}`;
}

function mapCameraSettings(raw: NikonCameraSettingRaw | undefined): NikonRecipeSetting[] {
  const result: NikonRecipeSetting[] = [];
  if (raw === undefined) return result;
  const exposure = textOf(raw.exposure_program);
  pushField(result, '曝光模式', exposure === '' ? '' : labelOrRaw(EXPOSURE_PROGRAM_VALUES, exposure));
  pushField(result, 'ISO 感光度', textOf(raw.iso_sensitivity));
  pushField(result, '快门速度', textOf(raw.shutter_speed));
  pushField(result, '光圈', textOf(raw.aperture));
  const compensation = textOf(raw.exposure_compensation);
  pushField(result, '曝光补偿', compensation === '' ? '' : `${compensation} EV`);

  const af = raw.af_setting;
  if (af !== undefined) {
    pushField(result, '对焦模式', labelOrRaw(AF_MODE_VALUES, af.af_mode ?? ''));
    pushField(result, 'AF 优先', labelOrRaw(AF_PRIORITY_VALUES, textOf(af.af_priority)));
    const area = (af.af_area_mode ?? '').toLowerCase();
    pushField(result, 'AF 区域模式', area === '' ? '' : labelOrRaw(AF_AREA_VALUES, area));
    pushField(result, '拍摄对象识别',
      labelOrRaw(SUBJECT_VALUES, textOf(af.object_recognition_preference)));
  }

  pushField(result, '动态 D-Lighting',
    labelOrRaw(ACTIVE_D_LIGHTING_VALUES, textOf(raw.active_d_lighting)));
  pushField(result, '测光', labelOrRaw(METERING_VALUES, textOf(raw.metering)));
  pushField(result, '白平衡', labelOrRaw(WHITE_BALANCE_VALUES, raw.wb_setting ?? ''));
  pushField(result, '皮肤柔和',
    labelOrRaw(SKIN_VALUES, textOf(raw.beautiful_skin_effect)));
  pushField(result, '调整人像形象',
    portraitValue(textOf(raw.character_impression_adjustment)));
  pushField(result, '闪光灯', labelOrRaw(FLASH_VALUES, textOf(raw.flash)));
  return result;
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
  /** 方案详情（概要/详情/拍摄设置）的加载错误。 */
  @Trace detailError: string = '';
  /** 相机绑定用的访问码（在相机端输入）。 */
  @Trace accessCode: string = '';
  @Trace accessCodeBusy: boolean = false;
  @Trace accessCodeError: string = '';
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
  /** 详情接口结果按方案 ID 缓存；列表里的字段不完整，详情只补一次。 */
  private detailCache: Map<string, NikonRecipe> = new Map();
  /** IR 侧用户 ID；公开方案详情路径要用它，取不到时退回 guid。 */
  private nikonUserId: string = '';
  private cameraSyncPool: NikonSyncRaw[] = [];
  /** /bff/home 里的访问码，access_code 接口失败时兜底。 */
  private homeAccessCode: string = '';
  /** 离线演示里方案册与方案的归属关系；只用于 mock。 */
  private mockBookMembers: Map<string, string[]> = new Map();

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

  /**
   * 拉取单个方案的详情。
   *
   * 列表接口（/bff/authed/recipe/release、/bff/recipe）只给封面和名称；
   * 官网详情页的「概要 / 详情 / 备注」、完整优化校准参数与拍摄设置都来自
   * POST /bff/recipe/detail。这里按 ID 缓存，失败时保留列表数据并让页面提示。
   */
  async loadRecipeDetail(fallback: NikonRecipe, releaseSource: boolean): Promise<NikonRecipe | null> {
    this.detailError = '';
    if (this.mockMode) return NikonCloudMock.detail(fallback);
    const cached = this.detailCache.get(fallback.id);
    if (cached !== undefined) return this.mergeRecipeStatus(cached, fallback);

    const token = await this.ensureAccessToken();
    if (token === '') {
      this.detailError = ERR_SESSION;
      this.onSessionExpired();
      return null;
    }
    try {
      let res: HttpResult;
      if (releaseSource) {
        res = await this.fetchReleaseDetail(fallback.id, token);
      } else {
        const filter: RecipeDetailFilter = {};
        const req: RecipeDetailRequest = {
          country: this.country(),
          recipeId: fallback.id,
          filter: filter,
          isPagenation: 'false'
        };
        res = await this.postCwp('/bff/recipe/detail', JSON.stringify(req), token);
      }
      if (res.code === 401) {
        this.detailError = ERR_SESSION;
        this.onSessionExpired();
        return null;
      }
      if (res.code !== 200) {
        this.detailError = `加载方案详情失败（HTTP ${res.code}）`;
        return null;
      }
      if (releaseSource) {
        const release = JSON.parse(res.body) as NikonReleaseDetailRaw;
        if (release.error_code !== undefined && release.error_code !== '') {
          this.detailError = this.mapServerError(release.error_code);
          return null;
        }
        if (release.id === undefined && release.name === undefined) {
          this.detailError = '方案详情为空';
          return null;
        }
        const releaseMapped = this.mapReleaseDetail(release, fallback);
        this.detailCache.set(fallback.id, releaseMapped);
        return this.mergeRecipeStatus(releaseMapped, fallback);
      }
      const raw = JSON.parse(res.body) as NikonRecipeDetailRaw;
      if (raw.error_code !== undefined && raw.error_code !== '') {
        this.detailError = this.mapServerError(raw.error_code);
        return null;
      }
      if (raw.recipe === undefined) {
        this.detailError = '方案详情为空';
        return null;
      }
      const mapped = this.mapRecipeDetail(raw.recipe, fallback, raw.short_url ?? '');
      this.detailCache.set(fallback.id, mapped);
      return this.mergeRecipeStatus(mapped, fallback);
    } catch (e) {
      this.detailError = this.mapNetworkError(e);
      return null;
    }
  }

  /** IR /info/userinfo 里的 nikonUserId；公开方案详情路径要用它。 */
  private async ensureNikonUserId(token: string): Promise<string> {
    if (this.nikonUserId !== '') return this.nikonUserId;
    try {
      const res = await this.send(`${IR_BASE}/info/userinfo`, http.RequestMethod.GET, {
        'Accept': 'application/json',
        'Accept-Language': this.lang(),
        'Authorization': `Bearer ${token}`
      }, '', 10);
      if (res.code === 200) {
        const raw = JSON.parse(res.body) as NikonUserInfoRaw;
        if (raw.nikonUserId !== undefined && raw.nikonUserId !== '') {
          this.nikonUserId = raw.nikonUserId;
        }
      }
    } catch (_e) {
      // 取不到时退回 Keycloak guid，不影响本地方案详情。
    }
    if (this.nikonUserId !== '') return this.nikonUserId;
    return this.user === null ? '' : this.user.guid;
  }

  /** 灵感库公开方案走 IR 的 publicrecipe，不是 CWP 的 /bff/recipe/detail。 */
  private async fetchReleaseDetail(recipeId: string, token: string): Promise<HttpResult> {
    const userId = await this.ensureNikonUserId(token);
    const url = `${IR_BASE}/publicrecipe/${encodeURIComponent(userId)}/` +
      `${encodeURIComponent(recipeId)}?sortType=0&isPagenation=false`;
    const headers: Record<string, string> = {
      'Accept': 'application/json',
      'Accept-Language': this.lang(),
      'Authorization': `Bearer ${token}`
    };
    return this.send(url, http.RequestMethod.GET, headers, '', 10);
  }

  /**
   * 公开方案的详情响应是扁平结构（thumbnail / recipeOutline / pictureControlSetting），
   * 与本地方案的 {recipe:{...}} 完全不同，单独映射。
   */
  private mapReleaseDetail(raw: NikonReleaseDetailRaw, fallback: NikonRecipe): NikonRecipe {
    const outline = cleanMultiline(raw.recipeOutline ?? '');
    const detail = cleanMultiline(raw.recipeDetail ?? '');
    const settings = mapReleasePictureControl(raw.pictureControl);
    const extraSettings = mapReleaseSettingObject(raw.pictureControlSetting);
    for (const item of extraSettings) settings.push(item);
    const colorSettings = mapReleaseColorSettings(raw.pictureControl);
    const extraColors = mapReleaseSettingObject(raw.pictureControlColorSetting);
    for (const item of extraColors) colorSettings.push(item);
    const shootingFields: NikonRecipeSetting[] = [];
    pushField(shootingFields, '机身', raw.camera ?? '');
    pushField(shootingFields, '镜头', raw.lens ?? '');
    if (raw.exif !== undefined) {
      pushField(shootingFields, '焦距', raw.exif.focalLength ?? '');
    }
    pushField(shootingFields, '时间', formatCloudDate(raw.shootingDate ?? ''));
    pushField(shootingFields, '地点', raw.shootingLocation ?? '');
    const imageUrl = resolveImageUrl(raw.thumbnail ?? '');
    const creatorName = cleanText(raw.creatorName ?? '');
    return {
      id: raw.id === undefined || raw.id === '' ? fallback.id : raw.id,
      name: raw.name === undefined || raw.name === '' ? fallback.name : cleanText(raw.name),
      creator: creatorName === '' ? fallback.creator : creatorName,
      creatorKind: creatorName === '' ? fallback.creatorKind
        : (creatorName === 'Nikon' ? 'nikon' : 'other'),
      imageUrl: imageUrl === '' ? fallback.imageUrl : imageUrl,
      description: outline === '' ? fallback.description : outline,
      outline: outline,
      detail: detail,
      memo: cleanMultiline(raw.recipeMemo ?? ''),
      dateText: raw.publicDate === undefined || raw.publicDate === ''
        ? fallback.dateText : formatCloudDate(raw.publicDate),
      dataStatus: fallback.dataStatus,
      resourceId: fallback.resourceId,
      createdBy: fallback.createdBy,
      pictureControlName: raw.pictureControlName === undefined || raw.pictureControlName === ''
        ? fallback.pictureControlName : raw.pictureControlName,
      colors: fallback.colors,
      settings: settings,
      colorSettings: colorSettings,
      cameraSettings: mapReleaseExifSettings(raw.exif),
      shootingFields: shootingFields,
      shortUrl: fallback.shortUrl
    };
  }

  /**
   * 详情对象按当前列表状态覆盖 dataStatus / resourceId / createdBy。
   * 缓存里的详情可能是在保存/导入之前拉取的，状态要以列表为准。
   */
  private mergeRecipeStatus(detail: NikonRecipe, fallback: NikonRecipe): NikonRecipe {
    return {
      id: detail.id,
      name: detail.name,
      creator: detail.creator,
      creatorKind: detail.creatorKind,
      imageUrl: detail.imageUrl,
      description: detail.description,
      outline: detail.outline,
      detail: detail.detail,
      memo: detail.memo,
      dateText: detail.dateText,
      dataStatus: fallback.dataStatus,
      resourceId: fallback.resourceId,
      createdBy: fallback.createdBy,
      pictureControlName: detail.pictureControlName,
      colors: detail.colors,
      settings: detail.settings,
      colorSettings: detail.colorSettings,
      cameraSettings: detail.cameraSettings,
      shootingFields: detail.shootingFields,
      shortUrl: detail.shortUrl !== '' ? detail.shortUrl : fallback.shortUrl
    };
  }

  private mapRecipeDetail(raw: NikonRecipeRaw, fallback: NikonRecipe,
    shortUrl: string): NikonRecipe {
    const base = this.mapRecipe(raw, 0);
    const hasStatus = raw.data_status !== undefined || raw.dataStatus !== undefined;
    const rawCreatedBy = raw.createdBy ?? raw.created_by;
    const creator = base.creator === '其他创作者' ? fallback.creator : base.creator;
    const creatorKind = creator === fallback.creator ? fallback.creatorKind : base.creatorKind;
    return {
      id: raw.id === undefined || raw.id === '' ? fallback.id : base.id,
      name: raw.name === undefined || raw.name.trim() === '' ? fallback.name : base.name,
      creator: creator,
      creatorKind: creatorKind,
      imageUrl: base.imageUrl === '' ? fallback.imageUrl : base.imageUrl,
      description: base.description === '' ? fallback.description : base.description,
      outline: base.outline,
      detail: base.detail,
      memo: base.memo,
      dateText: base.dateText === '' ? fallback.dateText : base.dateText,
      dataStatus: hasStatus ? base.dataStatus : fallback.dataStatus,
      resourceId: base.resourceId === undefined || base.resourceId === ''
        ? fallback.resourceId : base.resourceId,
      createdBy: rawCreatedBy === undefined ? fallback.createdBy : rawCreatedBy,
      pictureControlName: base.pictureControlName === ''
        ? fallback.pictureControlName : base.pictureControlName,
      colors: fallback.colors,
      settings: base.settings,
      colorSettings: base.colorSettings,
      cameraSettings: base.cameraSettings,
      shootingFields: base.shootingFields,
      shortUrl: shortUrl !== ''
        ? shortUrl
        : (base.shortUrl !== '' ? base.shortUrl : fallback.shortUrl)
    };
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
      if (raw.accessCode !== undefined && raw.accessCode !== '') {
        this.homeAccessCode = raw.accessCode;
      }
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
        outline: recipe.outline,
        detail: recipe.detail,
        memo: recipe.memo,
        dateText: recipe.dateText,
        dataStatus: 4,
        resourceId: recipe.id,
        createdBy: CREATED_BY_RELEASE,
        pictureControlName: recipe.pictureControlName,
        colors: recipe.colors,
        settings: recipe.settings,
        colorSettings: recipe.colorSettings,
        cameraSettings: recipe.cameraSettings,
        shootingFields: recipe.shootingFields,
        shortUrl: recipe.shortUrl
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
   * 给已保存的方案改名（网页详情页的「名称」输入框）。
   * 走 PATCH /localrecipe/{guid}/{recipeId}，请求体只有 recipeName。
   */
  async renameSavedRecipe(recipeId: string, name: string): Promise<boolean> {
    const trimmed = name.trim();
    if (trimmed === '') {
      this.actionError = ERR_NAME_EMPTY;
      return false;
    }
    if (this.actionBusy) return false;
    this.actionError = '';

    if (this.mockMode) {
      const next: NikonRecipe[] = [];
      for (const saved of this.savedRecipes) {
        if (saved.id === recipeId || saved.resourceId === recipeId) {
          const copy: NikonRecipe = {
            id: saved.id, name: trimmed, creator: saved.creator,
            creatorKind: saved.creatorKind, imageUrl: saved.imageUrl,
            description: saved.description, outline: saved.outline,
            detail: saved.detail, memo: saved.memo, dateText: saved.dateText,
            dataStatus: saved.dataStatus, resourceId: saved.resourceId,
            createdBy: saved.createdBy, pictureControlName: saved.pictureControlName,
            colors: saved.colors, settings: saved.settings,
            colorSettings: saved.colorSettings, cameraSettings: saved.cameraSettings,
            shootingFields: saved.shootingFields, shortUrl: saved.shortUrl
          };
          next.push(copy);
        } else {
          next.push(saved);
        }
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
      const req: RenameLocalRecipeRequest = { recipeName: trimmed };
      const res = await this.send(
        `${IR_BASE}/localrecipe/${encodeURIComponent(guid)}/${encodeURIComponent(recipeId)}`,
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
        this.actionError = `${ERR_RENAME}（HTTP ${res.code}）`;
        return false;
      }
      this.detailCache.clear();
      await this.loadSaved();
      return true;
    } catch (e) {
      this.actionError = this.mapNetworkError(e);
      return false;
    } finally {
      this.actionBusy = false;
    }
  }

  // ---------------------------------------------------------------------------
  // 方案册（publicbook / publicrecipe）
  // ---------------------------------------------------------------------------

  /** 新建方案册；网页上的「新建方案册」。 */
  async createBook(name: string): Promise<boolean> {
    const trimmed = name.trim();
    if (trimmed === '') {
      this.actionError = ERR_NAME_EMPTY;
      return false;
    }
    if (this.actionBusy) return false;
    this.actionError = '';

    if (this.mockMode) {
      const id = `mock-book-${Date.now()}`;
      const created: NikonRecipeBook = {
        id: id, name: trimmed, publicSetting: 0, count: 0
      };
      this.books = [...this.books, created];
      this.mockBookMembers.set(id, []);
      return true;
    }

    const token = await this.ensureAccessToken();
    if (token === '') {
      this.onSessionExpired();
      return false;
    }
    const userId = await this.ensureNikonUserId(token);
    if (userId === '') return false;

    this.actionBusy = true;
    try {
      const req: BookNameRequest = { name: trimmed };
      const res = await this.send(
        `${IR_BASE}/publicbook/${encodeURIComponent(userId)}`,
        http.RequestMethod.POST,
        this.writeHeaders(token),
        JSON.stringify(req),
        10
      );
      if (res.code === 401) {
        this.onSessionExpired();
        return false;
      }
      if (res.code < 200 || res.code >= 300) {
        this.actionError = `${ERR_BOOK}（HTTP ${res.code}）`;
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

  /** 重命名方案册；publicSetting 原样带回，避免顺手改了公开/私有状态。 */
  async renameBook(book: NikonRecipeBook, name: string): Promise<boolean> {
    const trimmed = name.trim();
    if (trimmed === '') {
      this.actionError = ERR_NAME_EMPTY;
      return false;
    }
    if (this.actionBusy) return false;
    this.actionError = '';

    if (this.mockMode) {
      const next: NikonRecipeBook[] = [];
      for (const item of this.books) {
        if (item.id === book.id) {
          next.push({
            id: item.id, name: trimmed, publicSetting: item.publicSetting, count: item.count
          });
        } else {
          next.push(item);
        }
      }
      this.books = next;
      return true;
    }

    const token = await this.ensureAccessToken();
    if (token === '') {
      this.onSessionExpired();
      return false;
    }
    const userId = await this.ensureNikonUserId(token);
    if (userId === '') return false;

    this.actionBusy = true;
    try {
      const req: BookUpdateRequest = {
        name: trimmed, publicSetting: book.publicSetting
      };
      const res = await this.send(
        `${IR_BASE}/publicbook/${encodeURIComponent(userId)}/${encodeURIComponent(book.id)}`,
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
        this.actionError = `${ERR_BOOK}（HTTP ${res.code}）`;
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

  /** 删除方案册；册内方案本身仍留在「全部方案」里。 */
  async deleteBook(book: NikonRecipeBook): Promise<boolean> {
    if (this.actionBusy) return false;
    this.actionError = '';

    if (this.mockMode) {
      const next: NikonRecipeBook[] = [];
      for (const item of this.books) {
        if (item.id !== book.id) next.push(item);
      }
      this.books = next;
      this.mockBookMembers.delete(book.id);
      if (this.selectedBookId === book.id) {
        this.selectedBookId = '';
        this.savedRecipes = this.mockBookRecipes('');
      }
      return true;
    }

    const token = await this.ensureAccessToken();
    if (token === '') {
      this.onSessionExpired();
      return false;
    }
    const userId = await this.ensureNikonUserId(token);
    if (userId === '') return false;

    this.actionBusy = true;
    try {
      const res = await this.send(
        `${IR_BASE}/publicbook/${encodeURIComponent(userId)}/` +
          `${encodeURIComponent(book.id)}/`,
        http.RequestMethod.DELETE,
        this.writeHeaders(token),
        '',
        10
      );
      if (res.code === 401) {
        this.onSessionExpired();
        return false;
      }
      if (res.code < 200 || res.code >= 300) {
        this.actionError = `${ERR_BOOK}（HTTP ${res.code}）`;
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

  /** 把一份已保存的方案移入方案册；网页上「添加到方案册」。 */
  async addRecipeToBook(recipe: NikonRecipe, book: NikonRecipeBook): Promise<boolean> {
    if (this.actionBusy) return false;
    this.actionError = '';

    if (this.mockMode) {
      const members = this.mockBookMembers.get(book.id);
      const ids = members === undefined ? [] : members;
      if (ids.indexOf(recipe.id) < 0) {
        const next = [...ids, recipe.id];
        this.mockBookMembers.set(book.id, next);
        this.bumpMockBookCount(book.id, next.length);
        if (this.selectedBookId === book.id) {
          this.savedRecipes = [recipe, ...this.savedRecipes];
        }
      }
      return true;
    }

    const token = await this.ensureAccessToken();
    if (token === '') {
      this.onSessionExpired();
      return false;
    }
    const userId = await this.ensureNikonUserId(token);
    if (userId === '') return false;

    this.actionBusy = true;
    try {
      const req: BookRecipesRequest = { bookId: book.id, recipeIds: [recipe.id] };
      const res = await this.send(
        `${IR_BASE}/publicrecipe/${encodeURIComponent(userId)}`,
        http.RequestMethod.POST,
        this.writeHeaders(token),
        JSON.stringify(req),
        10
      );
      if (res.code === 401) {
        this.onSessionExpired();
        return false;
      }
      if (res.code < 200 || res.code >= 300) {
        this.actionError = `${ERR_BOOK}（HTTP ${res.code}）`;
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

  private bumpMockBookCount(bookId: string, count: number): void {
    const next: NikonRecipeBook[] = [];
    for (const item of this.books) {
      if (item.id === bookId) {
        next.push({
          id: item.id, name: item.name, publicSetting: item.publicSetting, count: count
        });
      } else {
        next.push(item);
      }
    }
    this.books = next;
  }

  // ---------------------------------------------------------------------------
  // 相机绑定
  // ---------------------------------------------------------------------------

  /**
   * 取相机绑定用的访问码。
   *
   * 尼康云创的相机注册发生在相机端：App 只展示访问码，用户在相机的
   * 「连接到智能设备 → 尼康影像云」里输入后，相机会自己注册到账号下。
   */
  async loadAccessCode(): Promise<void> {
    if (this.accessCodeBusy) return;
    this.accessCodeError = '';
    if (this.mockMode) {
      this.accessCode = '4821 9376';
      return;
    }
    this.accessCodeBusy = true;
    try {
      const token = await this.ensureAccessToken();
      if (token === '') {
        this.accessCodeError = ERR_SESSION;
        this.onSessionExpired();
        return;
      }
      const url = `${CWP_BASE}/access_code?country=${encodeURIComponent(this.country())}`;
      const res = await this.send(url, http.RequestMethod.GET, {
        'Accept': 'application/json',
        'access_token': token
      }, '', 10);
      if (res.code === 401) {
        this.accessCodeError = ERR_SESSION;
        this.onSessionExpired();
        return;
      }
      if (res.code === 200) {
        const raw = JSON.parse(res.body) as NikonAccessCodeRaw;
        if (raw.error_code !== undefined && raw.error_code !== '') {
          this.accessCodeError = this.mapServerError(raw.error_code);
          return;
        }
        const code = raw.access_code ?? '';
        if (code !== '') {
          this.accessCode = code;
          return;
        }
      }
      if (this.homeAccessCode !== '') {
        this.accessCode = this.homeAccessCode;
        return;
      }
      this.accessCodeError = ERR_ACCESS_CODE;
    } catch (e) {
      this.accessCodeError = this.mapNetworkError(e);
    } finally {
      this.accessCodeBusy = false;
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

  /** 把相机槽位按 ids 的顺序写回服务端（slotNo 从 1 开始）。 */
  private async patchCameraOrder(token: string, guid: string,
    camera: NikonCamera, ids: string[]): Promise<boolean> {
    const order: CameraOrderItem[] = [];
    for (let i = 0; i < ids.length; i++) {
      order.push({ slotNo: i + 1, recipeId: ids[i] });
    }
    const req: CameraOrderRequest = { recipes: order };
    try {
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
      return true;
    } catch (e) {
      this.actionError = this.mapNetworkError(e);
      return false;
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
      if (!await this.patchCameraOrder(token, guid, camera, ids)) return false;
      camera.recipeIds = ids;
      this.replaceCamera(camera);
      this.rebuildSlots();
      return true;
    } finally {
      this.actionBusy = false;
    }
  }

  /**
   * 用一个方案替换相机上已有的槽位。
   *
   * 9 个槽位满时服务端也要求先删再导，所以按「删除原方案 → 添加新方案 →
   * 按原槽位重排」三步做。删除成功、添加失败时槽位会空出来，明确提示，
   * 不假装成功。
   */
  async replaceCameraRecipe(recipe: NikonRecipe, camera: NikonCamera,
    slotRecipeId: string, releaseSource: boolean): Promise<boolean> {
    if (this.actionBusy) return false;
    this.actionError = '';
    if (this.hasRecipeInCamera(camera, recipe)) {
      this.actionError = ERR_ALREADY_ON_CAMERA;
      return false;
    }
    const slotIndex = camera.recipeIds.indexOf(slotRecipeId);
    if (slotIndex < 0) {
      this.actionError = ERR_REPLACE;
      return false;
    }

    if (this.mockMode) {
      const ids: string[] = [];
      for (const id of camera.recipeIds) {
        ids.push(id === slotRecipeId ? recipe.id : id);
      }
      camera.recipeIds = ids;
      let exists = false;
      for (const item of this.cameraRecipePool) {
        if (item.id === recipe.id) exists = true;
      }
      if (!exists) this.cameraRecipePool = [...this.cameraRecipePool, recipe];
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
      const headers = this.writeHeaders(token);
      const deviceUrl = `${IR_BASE}/camera/${encodeURIComponent(guid)}/` +
        `${encodeURIComponent(camera.deviceId)}`;
      const releaseDeviceUrl = `${IR_BASE}/release/camera/${encodeURIComponent(guid)}/` +
        `${encodeURIComponent(camera.deviceId)}`;
      const before: string[] = [];
      for (const id of camera.recipeIds) before.push(id);

      // 1. 删除原槽位；公开方案直导与本地导入的删除路径不同，失败时换另一条。
      let res = await this.send(`${deviceUrl}/${encodeURIComponent(slotRecipeId)}`,
        http.RequestMethod.DELETE, headers, '', 10);
      if (res.code === 401) {
        this.onSessionExpired();
        return false;
      }
      if (res.code < 200 || res.code >= 300) {
        res = await this.send(`${releaseDeviceUrl}/${encodeURIComponent(slotRecipeId)}`,
          http.RequestMethod.DELETE, headers, '', 10);
      }
      if (res.code === 401) {
        this.onSessionExpired();
        return false;
      }
      if (res.code < 200 || res.code >= 300) {
        this.actionError = `${ERR_REPLACE}（HTTP ${res.code}）`;
        return false;
      }

      // 2. 添加新方案。
      const addBase = releaseSource ? `${IR_BASE}/release/camera` : `${IR_BASE}/camera`;
      const addUrl = `${addBase}/${encodeURIComponent(guid)}/` +
        `${encodeURIComponent(camera.deviceId)}`;
      const req: CameraRecipesRequest = { recipeIds: [recipe.id] };
      res = await this.send(addUrl, http.RequestMethod.POST, headers,
        JSON.stringify(req), 10);
      if (res.code === 401) {
        this.onSessionExpired();
        return false;
      }
      if (res.code < 200 || res.code >= 300) {
        // 与删除一样，公开方案直导和本地导入的添加路径不同；换另一条重试。
        const altBase = releaseSource ? `${IR_BASE}/camera` : `${IR_BASE}/release/camera`;
        const altUrl = `${altBase}/${encodeURIComponent(guid)}/` +
          `${encodeURIComponent(camera.deviceId)}`;
        res = await this.send(altUrl, http.RequestMethod.POST, headers,
          JSON.stringify(req), 10);
        if (res.code === 401) {
          this.onSessionExpired();
          return false;
        }
      }
      if (res.code < 200 || res.code >= 300) {
        this.actionError = '原方案已移除，但新方案添加失败，请刷新后重试';
        await this.loadCameras();
        return false;
      }

      // 3. 服务端会追加到末尾；找出实际写入的 ID 并放回原槽位。
      await this.loadCameras();
      const updated = this.findCamera(camera.deviceId);
      if (updated !== null) {
        let newId = '';
        for (const id of updated.recipeIds) {
          if (before.indexOf(id) < 0) {
            newId = id;
            break;
          }
        }
        if (newId !== '') {
          const ids: string[] = [];
          for (const id of updated.recipeIds) {
            if (id !== newId) ids.push(id);
          }
          const target = slotIndex <= ids.length ? slotIndex : ids.length;
          ids.splice(target, 0, newId);
          if (await this.patchCameraOrder(token, guid, updated, ids)) {
            await this.loadCameras();
          }
        }
      }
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
    return {
      id: id,
      name: name,
      creator: creator,
      creatorKind: creatorKind,
      imageUrl: imageUrl,
      description: description,
      outline: cleanMultiline(raw.outline ?? ''),
      detail: cleanMultiline(raw.detail ?? ''),
      memo: cleanMultiline(raw.memo ?? ''),
      dateText: formatCloudDate(dateRaw),
      dataStatus: dataStatus,
      resourceId: resourceId,
      createdBy: createdBy,
      pictureControlName: pcName,
      colors: paletteFor(`${id}${name}`, index),
      settings: mapParamSettings(raw.picture_controll_setting),
      colorSettings: mapParamSettings(raw.picture_controll_color_setting),
      cameraSettings: mapCameraSettings(raw.camera_setting),
      shootingFields: mapShootingFields(raw.shooting_information),
      shortUrl: raw.short_url ?? ''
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

  /** 某台相机的 9 个槽位；不依赖当前选中的相机。 */
  cameraSlots(camera: NikonCamera): NikonCameraSlot[] {
    const slots: NikonCameraSlot[] = [];
    for (let i = 0; i < CAMERA_SLOT_COUNT; i++) {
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
    return slots;
  }

  private rebuildSlots(): void {
    const camera = this.findCamera(this.selectedCameraId);
    this.slots = camera === null ? [] : this.cameraSlots(camera);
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
    this.mockBookMembers = new Map();
    for (const book of this.books) {
      this.mockBookMembers.set(book.id, NikonCloudMock.bookRecipeIds(book.id));
    }
    this.mockBookMembers.set('', NikonCloudMock.bookRecipeIds(''));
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
    const stored = this.mockBookMembers.get(bookId);
    const ids = stored === undefined ? NikonCloudMock.bookRecipeIds(bookId) : stored;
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
    this.detailCache.clear();
    this.nikonUserId = '';
    this.homeAccessCode = '';
    this.mockBookMembers = new Map();
    this.accessCode = '';
    this.accessCodeBusy = false;
    this.accessCodeError = '';
    this.detailError = '';
    this.recipesError = '';
    this.savedError = '';
    this.camerasError = '';
    this.lastUpdated = '';
  }
}
