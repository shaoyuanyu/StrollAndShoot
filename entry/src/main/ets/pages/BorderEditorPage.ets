/**
 * 边框编辑页。
 *
 * 交互：顶栏「保存」导出到相册；下方预设条切换构图；「调整」在页面底部展开
 * 调整面板（**不遮挡照片**，预览区跟着缩到面板上方），改边距 / 圆角 / 底色 /
 * 说明文字 / 字号 / 模糊强度。画布比例不做在这里：裁剪、旋转等属于后续的图片编辑功能。
 *
 * 渲染：Canvas 预览与导出共用 `BorderRenderer`，预览只是把画布按可用区域
 * 等比缩小（`setTransform(scale)`），几何与导出完全同构。
 *
 * 数据：照片来自 `CameraService.loadFullPhoto`（已经按 EXIF 摆正、最长边 3072），
 * 参数与品牌机型从原始 JPEG 的 EXIF 读（`PhotoShootingInfo` + `utils/CameraBrand`），
 * 读不到就退回 PTP 上报的厂商 / 机型。
 *
 * 品牌 Logo 是可选装饰：素材与着色见 `services/BrandLogoStore`，只在识别出品牌
 * 且该品牌有素材时才出现开关。
 */
import { image } from '@kit.ImageKit';
import { common } from '@kit.AbilityKit';
import { ColorMetrics, LengthMetrics, SegmentButtonV2Items, TabSegmentButtonV2 } from '@kit.ArkUI';
import { CameraService, GallerySaveResult } from '../services/CameraService';
import { PhotographerStore } from '../model/PhotographerStore';
import { PhotoShootingInfo } from '../services/PhotoShootingInfo';
import { ShootingInfo } from '../utils/PhotoExifText';
import { BorderComposer } from '../services/BorderComposer';
import { BorderLayout, computeBorderLayout, borderTextColor } from '../model/BorderLayout';
import { drawBorderFrame } from '../services/BorderRenderer';
import {
  BorderAlign,
  BorderOptions,
  BorderPhotoMeta,
  BorderPreset,
  borderOptionsFor,
  borderUsesBlur,
  borderUsesSplitCaption
} from '../model/BorderSpec';
import {
  borderMetaFromData,
  borderOptionsFromData,
  borderRecordToJson,
  parseBorderRecord
} from '../model/BorderRecord';
import type { DownloadRecord } from '../model/PhotoEntry';
import { CameraBrand, detectCameraBrand, parseCameraTitle } from '../utils/CameraBrand';
import { BrandLogoStore } from '../services/BrandLogoStore';
import { PageHeader } from '../components/PageHeader';
import { FontSize, IconSize, Radius } from '../utils/UiTokens';

const TAG = 'BorderEditor';
/** 预设列表的顺序 = 底部条的顺序。预设只区分版式，底色由「底色」一行单独控制。 */
const PRESETS: BorderPreset[] = [
  BorderPreset.Original,
  BorderPreset.Album,
  BorderPreset.Polaroid,
  BorderPreset.Blur
];
/** 四个滑块。@Builder 只传枚举，值 / 区间在构建期直接读 options。 */
enum BorderSlider {
  Margin = 0,
  Radius = 1,
  TextScale = 2,
  Blur = 3
}

/** 说明文字的四个开关。@Builder 只传这个枚举，开关状态在构建期直接读 options。 */
enum BorderToggle {
  Brand = 0,
  Model = 1,
  Params = 2,
  Date = 3,
  Logo = 4,
  Photographer = 5
}

/** 调整面板高度（vp）：面板是页面内的一块，不覆盖预览，预览区自动缩到它上方。 */
const ADJUST_PANEL_HEIGHT = 336;
/** 「调整」入口胶囊的高度（vp）：比预设块（48）小一档，比 40 的标题栏胶囊轻。 */
const ADJUST_CHIP_HEIGHT = 36;
/** 滑块行取值列的宽度（vp）；滑杆吃满标签与取值之间的剩余宽度。 */
const SLIDER_VALUE_WIDTH = 44;
/** 相册照片解码的最长边，与 `CameraService.loadFullPhoto` 的全尺寸上限一致。 */
const LOCAL_DECODE_MAX_EDGE = 3072;

/** 纯色底候选。文字颜色按底色亮度自动切换（见 BorderRenderer.borderTextColor）。 */
const BG_COLORS: string[] = ['#FFFFFF', '#F6F1E7', '#111111', '#2E3238'];
/** 对齐用官方分段按钮，选项文字与顺序和下面的数组一一对应。 */
const ALIGNS: BorderAlign[] = [BorderAlign.Left, BorderAlign.Center, BorderAlign.Right];
const ALIGN_ITEMS: SegmentButtonV2Items = new SegmentButtonV2Items([
  { text: $r('app.string.border_align_left') },
  { text: $r('app.string.border_align_center') },
  { text: $r('app.string.border_align_right') }
]);

@Builder
export function BorderEditorPageBuilder() {
  BorderEditorPage();
}

/** PTP 的 YYYYMMDDThhmmss → 2026-01-10 15:56；解析失败返回空串。 */
function formatPtpDate(raw: string): string {
  if (raw.length < 15) {
    return '';
  }
  const y = raw.substring(0, 4);
  const mo = raw.substring(4, 6);
  const d = raw.substring(6, 8);
  const h = raw.substring(9, 11);
  const mi = raw.substring(11, 13);
  if (y === '' || mo === '' || d === '' || h === '' || mi === '') {
    return '';
  }
  return `${y}-${mo}-${d} ${h}:${mi}`;
}

function baseNameOf(filename: string): string {
  const dot = filename.lastIndexOf('.');
  return dot > 0 ? filename.substring(0, dot) : filename;
}

@ComponentV2
export struct BorderEditorPage {
  private pageInfos: NavPathStack = new NavPathStack();
  private svc: CameraService = CameraService.getInstance();
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  private photo: image.PixelMap | null = null;
  private blurred: image.PixelMap | null = null;
  /** 着色后的品牌 Logo（缓存由 BrandLogoStore 持有，这里只引用）。 */
  private logo: image.PixelMap | null = null;
  /** Logo 的宽高比：布局要按它算贴图矩形，取不到就当没有 Logo。 */
  private logoAspect: number = 0;
  private logoSeq: number = 0;
  private logoBrand: CameraBrand = CameraBrand.Unknown;
  private logoVariantKey: string = '';
  private logoColor: string = '';
  private thumbsSeq: number = 0;
  private handle: number = -1;
  private photoSize: number = 0;
  /** 非空表示这张照片来自「已下载照片」，用相册 URI 作为数据源。 */
  private downloadKey: string = '';
  /** 已有边框成片在图库里的 URI；保存时覆盖它，而不是再建一张。 */
  private borderUri: string = '';
  private filename: string = '';
  private captureDate: string = '';
  private drawTimer: number = -1;
  private blurTimer: number = -1;
  private blurSeq: number = 0;
  private destroyed: boolean = false;

  @Local options: BorderOptions = borderOptionsFor(BorderPreset.Album);
  @Local meta: BorderPhotoMeta = new BorderPhotoMeta();
  @Local layout: BorderLayout = new BorderLayout();
  @Local loading: boolean = true;
  @Local loadFailed: boolean = false;
  @Local saving: boolean = false;
  /** 移除边框正在写图库：防止连点重复覆盖。 */
  private removing: boolean = false;
  @Local adjustOpen: boolean = false;
  /** 拖动抓手下拉时面板的位移（vp），松手回弹或收起。 */
  @Local adjustDragY: number = 0;
  /** 变体选择器直接渲染素材：每个变体一张当前配色的 PixelMap。 */
  @Local logoThumbs: image.PixelMap[] = [];
  @Local photoW: number = 0;
  @Local photoH: number = 0;
  @Local areaW: number = 0;
  @Local areaH: number = 0;

  // ========== 生命周期 ==========

  aboutToDisappear(): void {
    this.destroyed = true;
    if (this.drawTimer >= 0) {
      clearTimeout(this.drawTimer);
      this.drawTimer = -1;
    }
    if (this.blurTimer >= 0) {
      clearTimeout(this.blurTimer);
      this.blurTimer = -1;
    }
    if (this.photo !== null) {
      this.photo.release();
      this.photo = null;
    }
    if (this.blurred !== null) {
      this.blurred.release();
      this.blurred = null;
    }
    this.logo = null;
    BrandLogoStore.clear();
  }

  // ========== 加载 ==========

  private async load(): Promise<void> {
    this.loading = true;
    this.loadFailed = false;
    try {
      if (this.downloadKey !== '') {
        await this.loadFromDownload();
      } else {
        await this.loadFromCamera();
      }
      if (this.destroyed || this.loadFailed) {
        if (!this.destroyed) {
          this.loading = false;
        }
        return;
      }
      // 先取 Logo 再算布局：布局需要 Logo 的宽高比才能留出正确的矩形
      await this.applyLogo();
      if (this.destroyed) {
        return;
      }
      this.rebuildLayout();
      this.loading = false;
      this.scheduleDraw(0);
      this.scheduleBlur(0);
    } catch (_e) {
      if (!this.destroyed) {
        this.loading = false;
        this.loadFailed = true;
      }
    }
  }

  /**
   * 从「已下载照片」进入：数据源是系统图库里应用自己保存的原图。
   *
   * 应用对自己保存的资产默认有读权限，不需要 `READ_IMAGEVIDEO`；解码走与
   * PTP 原图相同的 EXIF 方向校正 + TaskPool 管线。
   */
  private async loadFromDownload(): Promise<void> {
    const record = this.svc.getDownloadRecord(this.downloadKey);
    if (record === null) {
      this.loadFailed = true;
      return;
    }
    this.filename = record.filename;
    this.captureDate = record.captureDate !== undefined ? record.captureDate : '';
    const bytes = await this.svc.readImageBytes(record.localPath);
    if (bytes === null) {
      this.loadFailed = true;
      return;
    }
    const decoded = await this.svc.decodeImageBytes(bytes, LOCAL_DECODE_MAX_EDGE);
    if (decoded === null) {
      this.loadFailed = true;
      return;
    }
    if (this.destroyed) {
      decoded.pixelMap.release();
      return;
    }
    this.photo = decoded.pixelMap;
    this.photoW = decoded.displayW;
    this.photoH = decoded.displayH;
    await this.loadMeta(bytes, record.cameraMake !== undefined ? record.cameraMake : '',
      record.cameraModel !== undefined ? record.cameraModel : '');
    if (this.destroyed) {
      return;
    }
    this.applySavedBorder(record);
  }

  /** 从预览器进入：仍然走 PTP 原图；如果这张已下载过，顺带恢复记录里的边框。 */
  private async loadFromCamera(): Promise<void> {
    const res = await this.svc.loadFullPhoto(this.handle);
    if (this.destroyed) {
      if (res !== null) {
        res.pixelMap.release();
      }
      return;
    }
    if (res === null) {
      this.loadFailed = true;
      return;
    }
    this.photo = res.pixelMap;
    this.photoW = res.displayW;
    this.photoH = res.displayH;
    let bytes: Uint8Array | null = null;
    try {
      bytes = await this.svc.getOriginalBytes(this.handle);
    } catch (_e) {
      bytes = null;
    }
    await this.loadMeta(bytes, this.svc.deviceManufacturer, this.svc.cameraName);
    if (this.destroyed) {
      return;
    }
    // 已下载的照片：记录里有边框就恢复，保存时也写回同一条记录 / 同一张成片。
    if (this.photoSize > 0) {
      const record = this.svc.findDownloadRecordByPhoto(this.filename, this.photoSize);
      if (record !== null) {
        this.downloadKey = record.key;
        this.applySavedBorder(record);
      }
    }
  }

  /**
   * 品牌机型 / 参数 / 日期：EXIF 优先，相机（或下载记录）上报的信息兜底。
   *
   * 相册照片读不到 EXIF 时（模拟相机没有 EXIF），`makeFallback` / `modelFallback`
   * 来自下载时记录下来的厂商型号，保证仍能画出「Nikon Z8」这样的标题。
   */
  private async loadMeta(bytes: Uint8Array | null,
    makeFallback: string, modelFallback: string): Promise<void> {
    const meta = new BorderPhotoMeta();
    meta.baseName = baseNameOf(this.filename);
    meta.date = formatPtpDate(this.captureDate);
    let info: ShootingInfo | null = null;
    if (bytes !== null) {
      try {
        info = await PhotoShootingInfo.read(bytes);
      } catch (_e) {
        info = null;
      }
    }
    // 厂商与型号分别兜底：部分相机只写 Make 不写 Model，反之也有。
    const make = info !== null && info.make !== '' ? info.make : makeFallback;
    const rawModel = info !== null && info.model !== '' ? info.model : modelFallback;
    const brand = detectCameraBrand(make, rawModel);
    const parts = parseCameraTitle(make, rawModel);
    meta.brand = brand;
    meta.logoAvailable = BrandLogoStore.hasLogo(brand);
    meta.brandName = parts.brand;
    meta.modelName = parts.model;
    meta.model = parts.full;
    // 拍摄人是「我的身份」，不是这张照片的属性：一次填在设置页，这里只读。
    meta.photographer = PhotographerStore.getInstance().name;
    if (info !== null) {
      meta.params = info.formatParams();
      if (info.dateTime !== '') {
        meta.date = info.dateTime;
      }
    }
    if (this.destroyed) {
      return;
    }
    this.meta = meta;
  }

  /**
   * 恢复上次保存的边框：选项整体替换，元数据只补空字段。
   *
   * - 相机连接时从预览器进入，EXIF 已经在，快照的元数据只是兜底；
   * - 相机断开、从「已下载照片」进入，快照里的品牌机型 / 参数就是唯一来源。
   */
  private applySavedBorder(record: DownloadRecord): void {
    this.borderUri = record.borderUri !== undefined ? record.borderUri : '';
    const text = record.border !== undefined ? record.border : '';
    const saved = parseBorderRecord(text);
    if (saved === null) {
      return;
    }
    this.options = borderOptionsFromData(saved.options);
    const savedMeta = borderMetaFromData(saved.meta);
    const meta = this.meta;
    if (meta.model === '') {
      meta.model = savedMeta.model;
      meta.brandName = savedMeta.brandName;
      meta.modelName = savedMeta.modelName;
    }
    if (meta.brand === CameraBrand.Unknown) {
      meta.brand = savedMeta.brand;
    }
    if (meta.params === '') {
      meta.params = savedMeta.params;
    }
    if (meta.date === '') {
      meta.date = savedMeta.date;
    }
    meta.logoAvailable = BrandLogoStore.hasLogo(meta.brand);
    if (saved.outputUri !== '') {
      this.borderUri = saved.outputUri;
    }
  }

  /** 当前品牌下选中的 Logo 变体下标（越界时夹回合法范围）。 */
  private logoVariantIndex(): number {
    return BrandLogoStore.clampVariant(this.meta.brand, this.options.logoVariant);
  }

  private setLogoVariant(index: number): void {
    if (this.logoVariantIndex() === index) {
      return;
    }
    const o = this.options;
    o.logoVariant = index;
    this.touched(o, 400);
  }

  /**
   * 按当前品牌、变体与说明文字颜色取品牌 Logo。
   *
   * 同一个「品牌 + 变体 + 颜色」直接命中 `BrandLogoStore` 缓存；只有真的换了才重新
   * 解码/着色。取到后记下宽高比并重算布局（布局要用宽高比给 Logo 留矩形）。
   */
  private async applyLogo(): Promise<void> {
    const color = borderTextColor(this.options);
    const brand = this.meta.brand;
    const variants = BrandLogoStore.variantsOf(brand);
    const wanted = this.options.showBrandLogo && this.meta.logoAvailable && variants.length > 0;
    if (!wanted) {
      const had = this.logo !== null || this.logoAspect > 0;
      this.logo = null;
      this.logoAspect = 0;
      this.logoBrand = CameraBrand.Unknown;
      this.logoVariantKey = '';
      this.logoColor = '';
      if (this.logoThumbs.length > 0) {
        this.logoThumbs = [];
      }
      if (had) {
        this.rebuildLayout();
        this.scheduleDraw(16);
      }
      return;
    }
    const index = BrandLogoStore.clampVariant(brand, this.options.logoVariant);
    const variant = variants[index];
    if (this.logo !== null && this.logoBrand === brand && this.logoVariantKey === variant.key
      && this.logoColor === color) {
      return;
    }
    const seq = ++this.logoSeq;
    let ctx: common.UIAbilityContext | null = null;
    try {
      ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch (_e) {
      ctx = null;
    }
    if (!ctx) {
      return;
    }
    const pm = await BrandLogoStore.get(ctx, brand, index, color);
    if (this.destroyed || seq !== this.logoSeq) {
      return;
    }
    this.logo = pm;
    this.logoBrand = pm !== null ? brand : CameraBrand.Unknown;
    this.logoVariantKey = pm !== null ? variant.key : '';
    this.logoColor = pm !== null ? color : '';
    let aspect = 0;
    if (pm !== null) {
      try {
        const info = pm.getImageInfoSync();
        if (info.size.height > 0) {
          aspect = info.size.width / info.size.height;
        }
      } catch (_e) {
        aspect = 0;
      }
    }
    this.logoAspect = aspect;
    this.rebuildLayout();
    this.scheduleDraw(0);
    await this.refreshLogoThumbs();
  }

  /**
   * 变体选择器用素材本身当选项（不写「字标 / 黄标」这类文字）：
   * 按当前说明文字颜色给每个变体取一张图，铺在对应底色的小块里。
   */
  private async refreshLogoThumbs(): Promise<void> {
    const variants = BrandLogoStore.variantsOf(this.meta.brand);
    const wanted = this.options.showBrandLogo && this.meta.logoAvailable && variants.length > 1;
    if (!wanted) {
      if (this.logoThumbs.length > 0) {
        this.logoThumbs = [];
      }
      return;
    }
    const seq = ++this.thumbsSeq;
    const color = borderTextColor(this.options);
    let ctx: common.UIAbilityContext | null = null;
    try {
      ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch (_e) {
      ctx = null;
    }
    if (!ctx) {
      return;
    }
    const out: image.PixelMap[] = [];
    for (let i = 0; i < variants.length; i++) {
      const pm = await BrandLogoStore.get(ctx, this.meta.brand, i, color);
      if (this.destroyed || seq !== this.thumbsSeq) {
        return;
      }
      if (pm === null) {
        return;
      }
      out.push(pm);
    }
    if (this.destroyed || seq !== this.thumbsSeq) {
      return;
    }
    this.logoThumbs = out;
  }

  /** 变体缩略图的底色：跟随说明文字颜色（模糊底是白字，用深灰块代表）。 */
  private logoThumbBackground(): ResourceColor {
    return borderUsesBlur(this.options) ? '#3A3A3C' : this.options.backgroundColor;
  }

  private ensureLogo(): void {
    this.applyLogo().catch(() => {
      // 取不到素材就只是不画 Logo
    });
  }

  // ========== 布局与绘制 ==========

  private rebuildLayout(): void {
    if (this.photoW <= 0 || this.photoH <= 0) {
      return;
    }
    this.layout = computeBorderLayout(this.photoW, this.photoH, this.options, this.meta,
      this.logoAspect);
    this.scheduleDraw(32);
  }

  /** 预览缩放比：把画布等比放进可用区域。 */
  private previewScale(): number {
    if (this.layout.canvasW <= 0 || this.layout.canvasH <= 0) {
      return 0;
    }
    if (this.areaW <= 0 || this.areaH <= 0) {
      return 0;
    }
    return Math.min(this.areaW / this.layout.canvasW, this.areaH / this.layout.canvasH);
  }

  private previewW(): number {
    const s = this.previewScale();
    return s > 0 ? Math.max(1, this.layout.canvasW * s) : 1;
  }

  private previewH(): number {
    const s = this.previewScale();
    return s > 0 ? Math.max(1, this.layout.canvasH * s) : 1;
  }

  private scheduleDraw(delay: number): void {
    if (this.drawTimer >= 0) {
      clearTimeout(this.drawTimer);
    }
    this.drawTimer = setTimeout(() => {
      this.drawTimer = -1;
      this.draw();
    }, delay);
  }

  private draw(): void {
    if (this.destroyed || this.photo === null || this.layout.canvasW <= 0) {
      return;
    }
    const s = this.previewScale();
    if (s <= 0) {
      return;
    }
    const ctx = this.ctx;
    // 几何按 s 预乘到 vp，字体单位给 vp：不要用 setTransform 缩放画布，
    // Canvas 的字号不跟几何变换走，混用会让说明文字按错误量纲渲染。
    ctx.clearRect(0, 0, this.previewW(), this.previewH());
    drawBorderFrame(ctx, this.layout, this.options, this.photo, this.blurred, this.logo, s, 'vp');
  }

  /** 模糊铺底：按短边降采样后模糊，参数改动做 120ms 防抖。 */
  private scheduleBlur(delay: number): void {
    if (this.blurTimer >= 0) {
      clearTimeout(this.blurTimer);
      this.blurTimer = -1;
    }
    if (!borderUsesBlur(this.options) || this.photo === null) {
      if (this.blurred !== null) {
        this.blurred.release();
        this.blurred = null;
      }
      this.scheduleDraw(16);
      return;
    }
    const seq = ++this.blurSeq;
    this.blurTimer = setTimeout(() => {
      this.blurTimer = -1;
      this.buildBlur(seq);
    }, delay);
  }

  private async buildBlur(seq: number): Promise<void> {
    const photo = this.photo;
    if (photo === null) {
      return;
    }
    const blurred = await BorderComposer.makeBlurredBackdrop(photo,
      Math.min(this.photoW, this.photoH), this.options.blurRadius);
    if (this.destroyed || seq !== this.blurSeq) {
      if (blurred !== null) {
        blurred.release();
      }
      return;
    }
    if (this.blurred !== null) {
      this.blurred.release();
    }
    this.blurred = blurred;
    this.scheduleDraw(16);
  }

  // ========== 选项变更 ==========

  private applyPreset(preset: BorderPreset): void {
    if (this.options.preset === preset) {
      return;
    }
    // 底色只由「底色」一行决定：换样式不把用户选的颜色冲掉，
    // 否则样式（如以前的「黑边」）就会和色块打架。恢复默认才回到白色。
    const next = borderOptionsFor(preset);
    next.backgroundColor = this.options.backgroundColor;
    this.options = next;
    this.rebuildLayout();
    this.scheduleBlur(0);
    this.ensureLogo();
  }

  private touched(options: BorderOptions, delay: number): void {
    this.options = options;
    this.rebuildLayout();
    this.scheduleBlur(delay);
    this.ensureLogo();
  }

  private setMargin(v: number): void {
    const o = this.options;
    o.marginRatio = v;
    this.touched(o, 160);
  }

  private setRadius(v: number): void {
    const o = this.options;
    o.radiusRatio = v;
    this.touched(o, 400);
  }

  private setTextScale(v: number): void {
    const o = this.options;
    o.textScale = v;
    this.touched(o, 400);
  }

  private setBlur(v: number): void {
    const o = this.options;
    o.blurRadius = v;
    this.touched(o, 120);
  }

  private setColor(color: string): void {
    const o = this.options;
    o.backgroundColor = color;
    this.touched(o, 400);
  }

  private setAlign(a: BorderAlign): void {
    if (this.options.align === a) {
      return;
    }
    const o = this.options;
    o.align = a;
    this.touched(o, 400);
  }

  private alignIndex(): number {
    for (let i = 0; i < ALIGNS.length; i++) {
      if (ALIGNS[i] === this.options.align) {
        return i;
      }
    }
    return 0;
  }

  private resetOptions(): void {
    this.options = borderOptionsFor(this.options.preset);
    this.rebuildLayout();
    this.scheduleBlur(0);
    this.ensureLogo();
  }

  // ========== 导出 ==========

  /**
   * 成片标题：机型_原名_border。
   *
   * 用当前照片的机型（不是当前连接的相机）：从「已下载照片」编辑时相机可能已经
   * 断开，或者换了一台。媒体库标题不允许 `[]{}\` 等字符，统一换成下划线。
   */
  private saveTitle(): string {
    const base = this.meta.baseName !== '' ? this.meta.baseName : `photo_${this.handle}`;
    const raw = this.meta.model !== '' ? this.meta.model : '';
    const model = raw.replace(/[\\/:*?"'`<>|{}\[\] ]/g, '_');
    return model !== '' ? `${model}_${base}_border` : `${base}_border`;
  }

  /**
   * 原图标题：与正常下载链路一致（相机名_原名）。
   * 只用于「还没下载、直接加边框」时顺带保存原图。
   */
  private originalTitle(): string {
    const base = this.meta.baseName !== '' ? this.meta.baseName : `photo_${this.handle}`;
    const prefix = this.svc.cameraName.replace(/[\\/:*?"'`<>|{}\[\] ]/g, '_');
    return prefix !== '' ? `${prefix}_${base}` : base;
  }

  private toast(message: ResourceStr): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2400 });
    } catch (_e) {
      // 页面正在退出时 toast 不可用
    }
  }

  private async save(): Promise<void> {
    if (this.saving || this.loading || this.photo === null) {
      return;
    }
    // 原图样式没有边框可存：已有成片就等同「移除边框」，没有就只提示。
    // 否则会把一张无边框的重编码图写成新的成片，记录状态也会自相矛盾。
    if (this.options.preset === BorderPreset.Original) {
      if (this.borderUri !== '') {
        this.confirmRemoveBorder();
      } else {
        this.toast($r('app.string.border_original_no_save'));
      }
      return;
    }
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (!ctx) {
      this.toast($r('app.string.border_save_failed'));
      return;
    }
    this.saving = true;
    let composed: image.PixelMap | null = null;
    try {
      const layout = computeBorderLayout(this.photoW, this.photoH, this.options, this.meta,
        this.logoAspect);
      composed = await BorderComposer.compose(this.photo, layout, this.options, this.blurred,
        this.logo);
      const bytes = await BorderComposer.encodeJpeg(composed);
      const title = this.saveTitle();

      // 还没下载、但来自相机的照片：把原图一起存进图库并补下载记录，
      // 否则只留下成片，之后没有原图可以参考，就再也改不了边框了。
      if (this.downloadKey === '' && this.handle >= 0 && this.photoSize > 0) {
        let original: Uint8Array | null = null;
        try {
          original = await this.svc.getOriginalBytes(this.handle);
        } catch (_e) {
          original = null;
        }
        if (original !== null && original.length > 0) {
          const pair = await this.svc.saveImagesWithOriginal(original, bytes,
            this.originalTitle(), title, this.captureDate, ctx);
          if (this.destroyed) {
            return;
          }
          if (!pair.ok) {
            this.toast($r('app.string.border_save_cancelled'));
            return;
          }
          const key = await this.svc.recordSavedOriginal(pair.originalUri, this.filename,
            this.photoSize, this.captureDate);
          const json = borderRecordToJson(this.options, this.meta, pair.borderUri, title,
            new Date().toISOString());
          await this.svc.updateDownloadBorder(key, json, pair.borderUri);
          this.downloadKey = key;
          this.borderUri = pair.borderUri;
          this.toast($r('app.string.border_saved_with_source'));
          return;
        }
        this.svc.getLog().add(`[${TAG}] 原图读取失败，只保存成片（之后无法再编辑）`);
      }

      // 已有成片就覆盖同一个图库资产：相册里只留一张，不会每改一次多一张。
      const result: GallerySaveResult = await this.svc.saveImageToGallery(
        bytes, title, ctx, this.borderUri);
      if (this.destroyed) {
        return;
      }
      if (!result.ok) {
        this.toast($r('app.string.border_save_cancelled'));
        return;
      }
      // 已下载照片：把这次的选项与成片 URI 写回下载记录，下次打开能继续改。
      if (this.downloadKey !== '') {
        const json = borderRecordToJson(this.options, this.meta, result.uri, title,
          new Date().toISOString());
        await this.svc.updateDownloadBorder(this.downloadKey, json, result.uri);
        this.borderUri = result.uri;
      }
      this.toast(result.replaced
        ? $r('app.string.border_updated')
        : $r('app.string.border_saved'));
    } catch (err) {
      this.svc.getLog().add(`[${TAG}] 导出失败: ${JSON.stringify(err)}`);
      if (!this.destroyed) {
        this.toast($r('app.string.border_save_failed'));
      }
    } finally {
      if (composed !== null) {
        composed.release();
      }
      if (!this.destroyed) {
        this.saving = false;
      }
    }
  }

  /** 移除边框前的确认：系统图库里的成片会被覆盖，无法真正删除。 */
  private confirmRemoveBorder(): void {
    if (this.removing || this.borderUri === '') {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: $r('app.string.border_remove_title'),
      message: $r('app.string.border_remove_message'),
      autoCancel: true,
      primaryButton: {
        value: $r('app.string.common_cancel'),
        action: () => {}
      },
      secondaryButton: {
        value: $r('app.string.border_remove'),
        fontColor: $r('app.color.button_danger'),
        action: () => { this.removeBorder(); }
      }
    });
  }

  /**
   * 移除边框：用无边框原图覆盖同一张成片，再清掉下载记录里的快照。
   *
   * 三方应用无权删除系统图库里的照片（`deleteAssets` 需要 WRITE_IMAGEVIDEO，
   * 实测返回 201），所以只能覆盖。相册里会留下原图 + 一张已被覆盖成原图的成片，
   * 需要用户在系统图库手动删掉多余的一张；确认框里已写明。
   */
  private async removeBorder(): Promise<void> {
    if (this.removing || this.photo === null || this.borderUri === '') {
      return;
    }
    this.removing = true;
    try {
      let original: Uint8Array | null = null;
      if (this.downloadKey !== '') {
        const record = this.svc.getDownloadRecord(this.downloadKey);
        if (record !== null) {
          original = await this.svc.readImageBytes(record.localPath);
        }
      }
      if ((original === null || original.length === 0) && this.handle >= 0) {
        try {
          original = await this.svc.getOriginalBytes(this.handle);
        } catch (_e) {
          original = null;
        }
      }
      if (original === null || original.length === 0) {
        this.toast($r('app.string.border_remove_failed'));
        return;
      }
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (!ctx) {
        this.toast($r('app.string.border_remove_failed'));
        return;
      }
      const buf = original.buffer.slice(
        original.byteOffset, original.byteOffset + original.byteLength) as ArrayBuffer;
      const ok = await this.svc.overwriteGalleryAsset(buf, this.borderUri, ctx);
      if (this.destroyed) {
        return;
      }
      if (!ok) {
        this.toast($r('app.string.border_remove_failed'));
        return;
      }
      if (this.downloadKey !== '') {
        await this.svc.clearDownloadBorder(this.downloadKey);
      }
      this.borderUri = '';
      this.toast($r('app.string.border_removed'));
      this.pageInfos.pop();
    } catch (err) {
      this.svc.getLog().add(`[${TAG}] 移除边框失败: ${JSON.stringify(err)}`);
      if (!this.destroyed) {
        this.toast($r('app.string.border_remove_failed'));
      }
    } finally {
      this.removing = false;
    }
  }

  // ========== 文案 ==========

  private presetLabel(p: BorderPreset): ResourceStr {
    if (p === BorderPreset.Original) {
      return $r('app.string.border_preset_original');
    }
    if (p === BorderPreset.Polaroid) {
      return $r('app.string.border_preset_polaroid');
    }
    if (p === BorderPreset.Blur) {
      return $r('app.string.border_preset_blur');
    }
    return $r('app.string.border_preset_album');
  }

  // ========== 滑块 ==========

  private sliderValue(kind: BorderSlider): number {
    if (kind === BorderSlider.Radius) {
      return this.options.radiusRatio;
    }
    if (kind === BorderSlider.TextScale) {
      return this.options.textScale;
    }
    if (kind === BorderSlider.Blur) {
      return this.options.blurRadius;
    }
    return this.options.marginRatio;
  }

  private sliderMin(kind: BorderSlider): number {
    if (kind === BorderSlider.TextScale) {
      return 0.7;
    }
    if (kind === BorderSlider.Blur) {
      return 4;
    }
    return 0;
  }

  private sliderMax(kind: BorderSlider): number {
    if (kind === BorderSlider.Radius) {
      return 0.08;
    }
    if (kind === BorderSlider.TextScale) {
      return 1.5;
    }
    if (kind === BorderSlider.Blur) {
      return 80;
    }
    return 0.3;
  }

  private sliderStep(kind: BorderSlider): number {
    if (kind === BorderSlider.Radius) {
      return 0.005;
    }
    if (kind === BorderSlider.TextScale) {
      return 0.05;
    }
    if (kind === BorderSlider.Blur) {
      return 2;
    }
    return 0.01;
  }

  private sliderText(kind: BorderSlider): string {
    const v = this.sliderValue(kind);
    if (kind === BorderSlider.TextScale) {
      return `${v.toFixed(2)}×`;
    }
    if (kind === BorderSlider.Blur) {
      return `${Math.round(v)}`;
    }
    return `${Math.round(v * 100)}%`;
  }

  private setSlider(kind: BorderSlider, v: number): void {
    if (kind === BorderSlider.Radius) {
      this.setRadius(v);
    } else if (kind === BorderSlider.TextScale) {
      this.setTextScale(v);
    } else if (kind === BorderSlider.Blur) {
      this.setBlur(v);
    } else {
      this.setMargin(v);
    }
  }

  /**
   * 滑块行：标签、滑杆、取值在同一行。
   *
   * 滑杆紧跟在标签后面、吃满剩余宽度——固定 150vp 时标签与滑杆之间会空出一大截，
   * 既不好看也浪费可拖动的行程。
   */
  @Builder
  SliderRow(label: ResourceStr, kind: BorderSlider) {
    Row() {
      Text(label)
        .fontSize(FontSize.Body)
        .fontColor($r('app.color.text_primary'))
        .maxLines(1)
      Slider({
        value: this.sliderValue(kind),
        min: this.sliderMin(kind),
        max: this.sliderMax(kind),
        step: this.sliderStep(kind)
      })
        .layoutWeight(1)
        .margin({ left: 12, right: 12 })
        .selectedColor($r('app.color.primary'))
        .trackColor($r('app.color.divider'))
        .onChange((v: number) => { this.setSlider(kind, v); })
      Text(this.sliderText(kind))
        .fontSize(FontSize.Caption)
        .fontColor($r('app.color.text_secondary'))
        .width(SLIDER_VALUE_WIDTH)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .height(44)
  }

  /** 对齐：标签与分段按钮同一行，和滑块、开关行同一节奏。 */
  @Builder
  AlignRow() {
    Row() {
      Text($r('app.string.border_align'))
        .fontSize(FontSize.Body)
        .fontColor($r('app.color.text_primary'))
      Column() {
        this.AlignPicker()
      }
      .layoutWeight(1)
      .margin({ left: 12 })
    }
    .width('100%')
    .height(44)
  }

  /** 底色：标签在左、色块在右，和开关行的节奏一致。 */
  @Builder
  ColorRow() {
    Row() {
      Text($r('app.string.border_color'))
        .fontSize(FontSize.Body)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      Row({ space: 12 }) {
        Repeat(BG_COLORS).each((item: RepeatItem<string>) => {
          Row()
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor(item.item)
            .borderWidth(this.options.backgroundColor === item.item ? 2 : 1)
            .borderColor(this.options.backgroundColor === item.item
              ? $r('app.color.primary')
              : $r('app.color.divider'))
            .onClick(() => { this.setColor(item.item); })
        })
      }
    }
    .width('100%')
    .height(44)
  }

  // ========== 预设缩略图 ==========

  /**
   * 预设缩略图：只画版式，**留白部分用当前底色**。
   *
   * 底色已经是独立一行，缩略图再写死白 / 黑就会变成第二处「颜色来源」——
   * 以前同时有「白边」「黑边」两张缩略图，和底色色块重复，选完还会互相打架。
   */
  @Builder
  PresetSwatch(p: BorderPreset) {
    Stack() {
      if (p === BorderPreset.Album) {
        Column() {
          Row().width('100%').height(30)
            .backgroundColor('#94A3B2')
          Row().width('100%').height(14)
            .backgroundColor(this.options.backgroundColor)
        }
        .width(44)
        .height(44)
        .borderRadius(6)
        .clip(true)
      } else if (p === BorderPreset.Polaroid) {
        Column() {
          Row().width('100%').height(24)
            .backgroundColor('#94A3B2')
            .borderRadius(2)
        }
        .width(36)
        .height(30)
        .padding(4)
        .backgroundColor(this.options.backgroundColor)
        .justifyContent(FlexAlign.Start)
        .borderRadius(3)
      } else if (p === BorderPreset.Blur) {
        Stack() {
          Row()
            .width(38)
            .height(28)
            .backgroundColor('#94A3B2')
            .borderRadius(3)
        }
        .width(44)
        .height(44)
        .borderRadius(6)
        .linearGradient({
          angle: 135,
          colors: [['#8A9AA8', 0], ['#C7CFD6', 0.5], ['#6F7C88', 1]]
        })
      } else {
        Row()
          .width(44)
          .height(44)
          .borderRadius(6)
          .backgroundColor('#94A3B2')
      }
    }
    .width(48)
    .height(48)
    .borderRadius(8)
    .borderWidth(1)
    .borderColor($r('app.color.divider'))
    .clip(true)
  }

  @Builder
  PresetTile(p: BorderPreset) {
    Column({ space: 6 }) {
      this.PresetSwatch(p)
      Text(this.presetLabel(p))
        .fontSize(FontSize.Micro)
        .fontColor(this.options.preset === p
          ? $r('app.color.primary')
          : $r('app.color.text_secondary'))
        .maxLines(1)
    }
    .padding({ left: 6, right: 6, top: 6, bottom: 6 })
    .borderRadius(Radius.Chip)
    .backgroundColor(this.options.preset === p
      ? $r('app.color.primary_soft')
      : Color.Transparent)
    .onClick(() => { this.applyPreset(p); })
  }

  // ========== 调整面板 ==========

  /**
   * 说明文字开关行。
   *
   * **不要把开关状态当参数传进来**：`@Builder` 的值参数在父级重绘时不会刷新，
   * 「恢复默认」把 `showBrandLogo` 改回 true 后，开关会停在旧位置（2026-11-17 实测）。
   * 这里只在构建期直接读 `this.options`，并用枚举区分是哪一行。
   */
  @Builder
  ToggleRow(label: ResourceStr, kind: BorderToggle) {
    Row() {
      Text(label)
        .fontSize(FontSize.Body)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.toggleValue(kind) })
        .selectedColor($r('app.color.primary'))
        .onChange((v: boolean) => { this.setToggle(kind, v); })
    }
    .width('100%')
    .height(44)
  }

  private closeAdjust(): void {
    this.adjustDragY = 0;
    this.adjustOpen = false;
  }

  private toggleValue(kind: BorderToggle): boolean {
    if (kind === BorderToggle.Brand) {
      return this.options.showBrandName;
    }
    if (kind === BorderToggle.Params) {
      return this.options.showParams;
    }
    if (kind === BorderToggle.Date) {
      return this.options.showDate;
    }
    if (kind === BorderToggle.Logo) {
      return this.options.showBrandLogo;
    }
    if (kind === BorderToggle.Photographer) {
      return this.options.showPhotographer;
    }
    return this.options.showModel;
  }

  private setToggle(kind: BorderToggle, v: boolean): void {
    const o = this.options;
    if (kind === BorderToggle.Brand) {
      o.showBrandName = v;
    } else if (kind === BorderToggle.Params) {
      o.showParams = v;
    } else if (kind === BorderToggle.Date) {
      o.showDate = v;
    } else if (kind === BorderToggle.Logo) {
      o.showBrandLogo = v;
    } else if (kind === BorderToggle.Photographer) {
      o.showPhotographer = v;
    } else {
      o.showModel = v;
    }
    this.touched(o, 400);
  }

  /** 对齐分段按钮（只有单栏样式用得到）。 */
  @Builder
  AlignPicker() {
    TabSegmentButtonV2({
      items: ALIGN_ITEMS,
      selectedIndex: this.alignIndex(),
      $selectedIndex: (index: number) => {
        const a = ALIGNS[index];
        if (a !== undefined) {
          this.setAlign(a);
        }
      },
      itemFontSize: LengthMetrics.fp(FontSize.Section),
      itemSelectedFontSize: LengthMetrics.fp(FontSize.Section),
      itemFontWeight: FontWeight.Regular,
      itemSelectedFontWeight: FontWeight.Medium,
      itemFontColor: ColorMetrics.resourceColor($r('app.color.text_secondary')),
      itemSelectedFontColor: ColorMetrics.resourceColor($r('app.color.primary')),
      itemPadding: {
        top: LengthMetrics.vp(0),
        bottom: LengthMetrics.vp(0),
        start: LengthMetrics.vp(4),
        end: LengthMetrics.vp(4)
      },
      itemMinHeight: LengthMetrics.vp(32),
      itemBorderRadius: LengthMetrics.vp(16),
      buttonMinHeight: LengthMetrics.vp(40),
      buttonPadding: LengthMetrics.vp(4),
      buttonBorderRadius: LengthMetrics.vp(20),
      buttonBackgroundColor: ColorMetrics.resourceColor($r('app.color.control_track')),
      itemSelectedBackgroundColor: ColorMetrics.resourceColor($r('app.color.bg_surface')),
      enableStateAnimation: true
    })
      .width('100%')
  }

  /**
   * 调整面板：页面底部的一块实体区域，不是半模态。
   *
   * 半模态（`bindSheet` MEDIUM）会盖住页面下半屏、还带一层遮罩，照片正好在那一带，
   * 等于闭着眼睛调参数。这里改成页面内的面板：面板占多高，预览区就缩多少，
   * 照片始终完整可见、不被压暗，预设条也留在面板上方可以随时切换。
   */
  @Builder
  AdjustPanel() {
    Column() {
      // 抓手：跟系统半模态的拖动条同一视觉语言，点一下或向下拖都能收起。
      // 面板不放标题：页面顶部已经有「边框 / 保存」，再来一行「调整边框 / 收起」
      // 会和它抢注意力，也把有限的高度浪费在重复的标题上。
      Column() {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor($r('app.color.divider'))
      }
      .width('100%')
      .height(24)
      .justifyContent(FlexAlign.Center)
      .onClick(() => { this.closeAdjust(); })
      .gesture(
        PanGesture({ distance: 4 })
          .onActionUpdate((e: GestureEvent) => {
            this.adjustDragY = Math.max(0, e.offsetY);
          })
          .onActionEnd((e: GestureEvent) => {
            const close = e.offsetY > 48;
            this.adjustDragY = 0;
            if (close) {
              this.adjustOpen = false;
            }
          })
          .onActionCancel(() => { this.adjustDragY = 0; })
      )

      Scroll() {
        Column() {
          if (this.options.preset === BorderPreset.Original) {
            // 原图样式不产生任何留白，所有参数都不参与渲染：直接说清楚，别摆一堆空控件
            Text($r('app.string.border_original_hint'))
              .fontSize(FontSize.Body)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
              .textAlign(TextAlign.Center)
              .margin({ top: 48, bottom: 24 })
          } else {
            // 边距 / 圆角
            this.SliderRow($r('app.string.border_margin'), BorderSlider.Margin)
            this.SliderRow($r('app.string.border_radius'), BorderSlider.Radius)

            // 底色 / 模糊强度
            if (!borderUsesBlur(this.options)) {
              this.ColorRow()
            }
            if (borderUsesBlur(this.options)) {
              this.SliderRow($r('app.string.border_blur_strength'), BorderSlider.Blur)
            }

            // 字号 / 对齐 / 内容开关 / Logo 变体
            this.SliderRow($r('app.string.border_text_scale'), BorderSlider.TextScale)
            // 对齐只影响单栏样式，画册样式固定左右双栏
            if (!borderUsesSplitCaption(this.options)) {
              this.AlignRow()
            }
            // 品牌名与机型分开开关：品牌名默认关，品牌靠 Logo 表达
            this.ToggleRow($r('app.string.border_info_brand'), BorderToggle.Brand)
            this.ToggleRow($r('app.string.border_info_model'), BorderToggle.Model)
            this.ToggleRow($r('app.string.border_info_params'), BorderToggle.Params)
            this.ToggleRow($r('app.string.border_info_date'), BorderToggle.Date)
            // 拍摄人：名字来自设置页，没设置就整行不出现（和品牌 Logo 同一套规矩）
            if (this.meta.photographer !== '') {
              this.ToggleRow($r('app.string.border_info_photographer'), BorderToggle.Photographer)
            }
            // 品牌 Logo：认不出品牌或没有素材时整行不出现，避免开了也是一片空白
            if (this.meta.logoAvailable) {
              this.ToggleRow($r('app.string.border_info_logo'), BorderToggle.Logo)
              // 同一品牌有多个 Logo（尼康字标 / 黄标、徕卡单色 / 红标）时，
              // 直接把素材本身铺成选项：用户看的是图，不是「字标 / 黄标」这种字。
              if (this.options.showBrandLogo && this.logoThumbs.length > 1) {
                Row({ space: 10 }) {
                  Repeat(this.logoThumbs).each((item: RepeatItem<image.PixelMap>) => {
                    Stack() {
                      Image(item.item)
                        .width('100%')
                        .height('100%')
                        .objectFit(ImageFit.Contain)
                    }
                    .width(64)
                    .height(48)
                    .padding(6)
                    .borderRadius(10)
                    .backgroundColor(this.logoThumbBackground())
                    .borderWidth(this.logoVariantIndex() === item.index ? 2 : 1)
                    .borderColor(this.logoVariantIndex() === item.index
                      ? $r('app.color.primary')
                      : $r('app.color.divider'))
                    .clip(true)
                    .onClick(() => { this.setLogoVariant(item.index); })
                  })
                }
                .width('100%')
                .padding({ top: 2, bottom: 6 })
              }
            }

            // ===== 恢复默认：轻量文字链接，不是通栏假按钮 =====
            // 通栏 + 分隔线 + 居中的灰字整条铺满，看起来像一行「被禁用的设置项」；
            // 收成一枚居中的「图标 + 文字」链接，视觉重量和这行操作相称。
            Row() {
              Button() {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.arrow_counterclockwise'))
                    .fontSize(IconSize.Body)
                    .fontColor([$r('app.color.text_secondary')])
                  Text($r('app.string.border_reset'))
                    .fontSize(FontSize.Section)
                    .fontColor($r('app.color.text_secondary'))
                }
              }
              .height(40)
              .padding({ left: 12, right: 12 })
              .backgroundColor(Color.Transparent)
              .onClick(() => { this.resetOptions(); })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .margin({ top: 8, bottom: 4 })

            // 移除边框只在这张照片已经有成片时出现；同样收成轻量文字链接。
            if (this.borderUri !== '') {
              Row() {
                Button() {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.trash'))
                      .fontSize(IconSize.Body)
                      .fontColor([$r('app.color.button_danger')])
                    Text($r('app.string.border_remove'))
                      .fontSize(FontSize.Section)
                      .fontColor($r('app.color.button_danger'))
                  }
                }
                .height(40)
                .padding({ left: 12, right: 12 })
                .backgroundColor(Color.Transparent)
                .onClick(() => { this.confirmRemoveBorder(); })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .margin({ bottom: 8 })
            }
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 20, right: 20, top: 4, bottom: 20 })
      }
      // 滚动条要在面板的最右缘：横向内边距放在内容里，Scroll 本身铺满整行。
      // 以前内边距在外层 Column 上，滚动条被推到离边缘 20vp 的地方，很扎眼。
      .width('100%')
      .layoutWeight(1)
      // 面板内容比一屏长，滚动时给一条细滚动条提示还有内容（默认那条太粗，压窄压淡）
      .scrollBar(BarState.Auto)
      .scrollBarWidth(2)
      .scrollBarColor($r('app.color.divider'))
    }
    .width('100%')
    .height(ADJUST_PANEL_HEIGHT)
    .padding({ top: 4 })
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius({ topLeft: Radius.Card, topRight: Radius.Card })
    .translate({ y: this.adjustDragY })
  }

  // ========== 主布局 ==========

  build() {
    NavDestination() {
      Column() {
        PageHeader({
          title: $r('app.string.border_title'),
          subtitle: this.meta.model !== '' ? this.meta.model : this.filename,
          actionText: this.saving
            ? $r('app.string.border_action_saving')
            : $r('app.string.border_action_save'),
          onBack: () => { this.pageInfos.pop(); },
          onAction: () => { this.save(); }
        })

        // 预览区
        Stack() {
          Canvas(this.ctx)
            .width(this.previewW())
            .height(this.previewH())
            .onReady(() => { this.draw(); })
            .shadow({ radius: 20, color: 'rgba(0, 0, 0, 0.16)', offsetY: 6 })

          if (this.loading) {
            Column({ space: 12 }) {
              LoadingProgress()
                .width(36)
                .height(36)
                .color($r('app.color.primary'))
              Text($r('app.string.border_loading'))
                .fontSize(FontSize.Caption)
                .fontColor($r('app.color.text_secondary'))
            }
          } else if (this.loadFailed) {
            Column({ space: 12 }) {
              Text($r('app.string.border_load_failed'))
                .fontSize(FontSize.Body)
                .fontColor($r('app.color.text_secondary'))
              Button($r('app.string.border_retry'))
                .height(36)
                .fontSize(FontSize.Caption)
                .backgroundColor($r('app.color.primary_soft'))
                .fontColor($r('app.color.primary'))
                .onClick(() => { this.load(); })
            }
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
        .onAreaChange((_old: Area, now: Area) => {
          const w = Number(now.width);
          const h = Number(now.height);
          if (Math.abs(w - this.areaW) > 0.5 || Math.abs(h - this.areaH) > 0.5) {
            this.areaW = Math.max(1, w - 32);
            this.areaH = Math.max(1, h - 16);
            this.scheduleDraw(16);
          }
        })

        // 预设条
        Scroll() {
          Row({ space: 6 }) {
            Repeat(PRESETS).each((item: RepeatItem<BorderPreset>) => {
              this.PresetTile(item.item)
            })
          }
          .padding({ left: 16, right: 16 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')

        // 调整：展开后是页面内的面板，预览区跟着缩到面板上方，不会盖住照片
        if (this.adjustOpen) {
          this.AdjustPanel()
        } else {
          // 入口做成一枚居中的小胶囊，不用通栏大按钮：整条白底通栏压在小尺寸
          // 预设块下面太重，和这一屏的节奏不搭（2026-11-17 用户反馈「太大、不协调」）。
          // 带一个滑块图标，避免「一枚孤零零的白药丸」看不出是参数入口。
          Row() {
            Button() {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
                  .fontSize(IconSize.Body)
                  .fontColor([$r('app.color.text_primary')])
                Text($r('app.string.border_adjust'))
                  .fontSize(FontSize.Section)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.text_primary'))
              }
            }
            .height(ADJUST_CHIP_HEIGHT)
            .padding({ left: 16, right: 18 })
            .backgroundColor($r('app.color.bg_surface'))
            .onClick(() => { this.adjustOpen = true; })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ top: 8, bottom: 22 })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.bg_page'))
    }
    .hideTitleBar(true)
    .backgroundColor($r('app.color.bg_page'))
    .onReady((context: NavDestinationContext) => {
      this.pageInfos = context.pathStack;
      const param = context.pathInfo?.param as Record<string, Object> | undefined;
      if (param !== undefined && param !== null) {
        const handle = param['handle'] as number;
        const size = param['size'] as number;
        const filename = param['filename'] as string;
        const captureDate = param['captureDate'] as string;
        const downloadKey = param['downloadKey'] as string;
        this.handle = handle !== undefined ? handle : -1;
        this.photoSize = size !== undefined ? size : 0;
        this.filename = filename !== undefined ? filename : '';
        this.captureDate = captureDate !== undefined ? captureDate : '';
        this.downloadKey = downloadKey !== undefined ? downloadKey : '';
      }
      this.load();
    })
  }
}
