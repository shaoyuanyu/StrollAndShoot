/**
 * 照片预览器里「走走拍拍」的**一页**：只负责一张照片的原图 / 边框内容。
 *
 * 标题栏、左右翻页、底部缩略图条与操作栏都由 `PhotoViewerScreen` 统一承载，
 * 所以这里不再是整页，而是 Swiper 里的一页。缩放仍走共享的 `ZoomableImage`。
 *
 * 边框不落盘：选中「边框」时用原图 + 参数实时渲染。只有当前页会真正解码，
 * 被 Swiper 预缓存的相邻页只显示文件级预览，避免同时持有 6 张大图。
 */
import { image } from '@kit.ImageKit';
import { common } from '@kit.AbilityKit';
import { CameraService } from '../services/CameraService';
import { BorderWorkRenderer } from '../services/BorderWorkRenderer';
import { BorderThumbCache } from '../services/BorderThumbCache';
import { SavedThumbCache } from '../services/SavedThumbCache';
import { PhotoWorkService } from '../services/PhotoWorkService';
import { DownloadRecord } from '../model/PhotoEntry';
import { ZoomableImage } from '../components/ZoomableImage';
import { FontSize, IconSize } from '../utils/UiTokens';
import { ThemeColor } from '../utils/ThemeColor';

export const SAVED_TAB_ORIGINAL = 0;
export const SAVED_TAB_BORDER = 1;

const PREVIEW_MAX_EDGE = 1600;

export const EMPTY_SAVED_RECORD: DownloadRecord = {
  key: '',
  filename: '',
  size: 0,
  localPath: '',
  downloadDate: ''
};

@ComponentV2
export struct SavedPhotoPage {
  /** 稳定的记录键；记录内容（边框参数等）由页面按需重新读取，避免 Swiper 复用旧对象。 */
  @Param downloadKey: string = '';
  /** 当前页签（0 原图 / 1 边框），由预览器统一持有，翻页时跟随当前照片。 */
  @Param selected: number = SAVED_TAB_ORIGINAL;
  /** 是否是主 Swiper 当前页：只有当前页解码大图。 */
  @Param active: boolean = false;
  /** 从边框编辑页返回等场景 +1，强制重新读取原图 / 重新渲染边框。 */
  @Param refreshVersion: number = 0;

  @Event onZoomChange: (zoomed: boolean) => void = () => {};
  @Event onGestureStart: () => void = () => {};
  @Event onGestureEnd: () => void = () => {};
  @Event onPinchState: (active: boolean) => void = () => {};

  private svc: CameraService = CameraService.getInstance();
  private destroyed: boolean = false;
  private originalLoading: boolean = false;
  private borderLoading: boolean = false;
  /** 原图 / 边框各自的请求序号：页面失活或换图后旧结果必须丢弃。 */
  private originalSeq: number = 0;
  private borderSeq: number = 0;
  private loadedKey: string = '';
  private loadedPath: string = '';
  private loadedBorder: string = '';
  private originalW: number = 1;
  private originalH: number = 1;
  private borderW: number = 1;
  private borderH: number = 1;

  /** 记录来自 CameraService 的注册表（编辑保存是原地改字段），每次刷新重新取。 */
  @Local record: DownloadRecord = EMPTY_SAVED_RECORD;
  @Local originalPms: image.PixelMap[] = [];
  @Local borderPms: image.PixelMap[] = [];
  /** 网格已经生成好的 480px 边框小图：高分辨率渲染完成前先顶上来。 */
  @Local previewUri: string = '';
  /** 是否已经查过边框小图缓存：查之前先别急着解原图大图。 */
  @Local previewChecked: boolean = false;
  /** 无边框照片的 480px 缩略图：原图解码完成前先顶上来。 */
  @Local plainPreviewUri: string = '';
  @Local viewW: number = 1;
  @Local viewH: number = 1;
  /** 换版本 / 换图时 +1，让 ZoomableImage 复位到 1x。 */
  @Local pageKey: number = 0;

  aboutToAppear(): void {
    this.resolveRecord();
    this.loadPlainPreview();
    if (!this.active) {
      // 非当前页不解原图，只尝试拿缓存小图，供左右滑时预览。
      this.loadPreview();
      return;
    }
    this.sync(false);
  }

  aboutToDisappear(): void {
    this.destroyed = true;
    this.invalidate();
    this.releaseAll();
  }

  @Monitor('active')
  onActiveChanged(): void {
    if (!this.active) {
      // 离开当前页：丢弃解码结果并释放大图，Swiper 缓存里只留文件预览。
      this.invalidate();
      this.releaseAll();
      return;
    }
    this.pageKey++;
    // 重新变为当前页时再查一次缓存：期间网格可能已经生成边框小图。
    this.previewChecked = false;
    this.sync(false);
  }

  @Monitor('selected')
  onSelectedChanged(): void {
    this.pageKey++;
    if (this.active) {
      this.sync(false);
    }
  }

  @Monitor('refreshVersion')
  onRefreshRequest(): void {
    if (this.active) {
      this.sync(true);
    }
  }

  /** 当前页真正要显示的版本：没有边框时即使页签停在边框也退回原图。 */
  private effectiveSelected(): number {
    return this.selected === SAVED_TAB_BORDER && this.hasBorder()
      ? SAVED_TAB_BORDER : SAVED_TAB_ORIGINAL;
  }

  private hasBorder(): boolean {
    return PhotoWorkService.hasBorder(this.record);
  }

  private invalidate(): void {
    this.originalSeq++;
    this.borderSeq++;
  }

  private releaseOriginal(): void {
    for (const pm of this.originalPms) {
      try { pm.release(); } catch (_e) { /* ignore */ }
    }
    this.originalPms = [];
  }

  private releaseBorder(): void {
    for (const pm of this.borderPms) {
      try { pm.release(); } catch (_e) { /* ignore */ }
    }
    this.borderPms = [];
  }

  private releaseAll(): void {
    this.releaseOriginal();
    this.releaseBorder();
  }

  /** 当前可画的 PixelMap（没有解码完成时返回 null，由文件预览兜底）。 */
  private shownPm(): image.PixelMap | null {
    if (this.effectiveSelected() === SAVED_TAB_BORDER) {
      return this.borderPms.length > 0 ? this.borderPms[0] : null;
    }
    return this.originalPms.length > 0 ? this.originalPms[0] : null;
  }

  private loadingNow(): boolean {
    return this.effectiveSelected() === SAVED_TAB_BORDER
      ? this.borderLoading : this.originalLoading;
  }

  private applyView(w: number, h: number): void {
    this.viewW = w > 0 ? w : 1;
    this.viewH = h > 0 ? h : 1;
    this.pageKey++;
  }

  /** 从注册表重新取记录：边框编辑保存是原地改字段，不能依赖 Swiper 里的旧对象。 */
  private resolveRecord(): void {
    const found = this.svc.getDownloadRecord(this.downloadKey);
    const next = found !== null ? found : EMPTY_SAVED_RECORD;
    if (this.record !== next) {
      this.record = next;
    }
  }

  /**
   * 把页面状态对齐到「当前记录 + 当前页签」。
   *
   * force=true 用在编辑返回 / 记录刷新：边框参数可能已经变了，必须重新渲染。
   */
  private sync(force: boolean): void {
    if (!this.active || this.destroyed) {
      return;
    }
    this.resolveRecord();
    if (this.record.key === '') {
      return;
    }
    const borderText = this.record.border !== undefined ? this.record.border : '';
    if (this.loadedKey !== this.record.key || this.loadedPath !== this.record.localPath ||
        this.loadedBorder !== borderText) {
      // 换记录 / 换文件 / 边框参数变了：进行中的解码也必须作废，否则旧图会落到新记录上。
      this.invalidate();
      this.releaseAll();
      this.loadedKey = this.record.key;
      this.loadedPath = this.record.localPath;
      this.loadedBorder = borderText;
      this.originalW = 1;
      this.originalH = 1;
      this.borderW = 1;
      this.borderH = 1;
      this.previewUri = '';
      this.previewChecked = false;
      this.plainPreviewUri = '';
      this.pageKey++;
    }
    if (force) {
      // 编辑返回后即使序列化结果相同也要重新渲染（比如换回同一套参数前先被改过）。
      this.invalidate();
      this.loadedBorder = borderText;
    }
    this.loadPlainPreview();
    const sel = this.effectiveSelected();
    if (sel === SAVED_TAB_BORDER) {
      // 先用网格已经生成的 480px 边框小图顶上，再等高分辨率渲染。
      this.loadPreview();
      if (this.borderPms.length > 0 && !force) {
        this.applyView(this.borderW, this.borderH);
      } else {
        if (force) {
          this.releaseBorder();
        }
        this.loadBorder();
      }
    } else {
      if (this.originalPms.length > 0 && !force) {
        this.applyView(this.originalW, this.originalH);
      } else {
        if (force) {
          this.releaseOriginal();
        }
        this.loadOriginal();
      }
    }
  }

  /**
   * 原图解码：与边框预览共用 CameraService 的 EXIF 方向 + TaskPool 管线。
   *
   * 串行重试：一次 refresh 可能在上一轮读取途中推进序号，旧结果被丢弃后
   * 如果直接 return，页面会永远停在文件预览上。
   */
  private async loadOriginal(): Promise<void> {
    if (this.originalLoading || this.originalPms.length > 0) {
      return;
    }
    this.originalLoading = true;
    try {
      while (!this.destroyed && this.active && this.effectiveSelected() === SAVED_TAB_ORIGINAL) {
        if (this.record.localPath === '') {
          return;
        }
        const seq = ++this.originalSeq;
        const bytes = await this.svc.readImageBytes(this.record.localPath);
        if (bytes === null) {
          return;
        }
        const decoded = await this.svc.decodeImageBytes(bytes, PREVIEW_MAX_EDGE);
        if (decoded === null) {
          return;
        }
        if (this.destroyed || !this.active || seq !== this.originalSeq ||
            this.effectiveSelected() !== SAVED_TAB_ORIGINAL) {
          decoded.pixelMap.release();
          continue;
        }
        this.releaseOriginal();
        this.originalPms = [decoded.pixelMap];
        this.originalW = decoded.displayW;
        this.originalH = decoded.displayH;
        this.applyView(this.originalW, this.originalH);
        return;
      }
    } finally {
      this.originalLoading = false;
    }
  }

  /**
   * 立刻取网格已经缓存好的 480px 边框小图，作为高分辨率渲染前的占位。
   *
   * 这里只读缓存、不调用 `ensure()`：主图正在渲染 1600px 边框，再排几张
   * 480px 合成会和它抢 CPU，反而更慢。网格可见的格子通常已经生成过小图。
   */
  private async loadPreview(): Promise<void> {
    if (this.destroyed || this.previewUri !== '' ||
        !this.hasBorder() || this.borderPms.length > 0 ||
        this.effectiveSelected() !== SAVED_TAB_BORDER) {
      return;
    }
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (!ctx) {
      return;
    }
    const uri = await BorderThumbCache.getInstance().cachedUri(this.record, ctx);
    if (!this.destroyed && this.borderPms.length === 0 &&
        this.effectiveSelected() === SAVED_TAB_BORDER) {
      if (uri !== '' && this.previewUri === '') {
        this.previewUri = uri;
      }
      this.previewChecked = true;
    }
  }

  /** 无边框照片的缩略图缓存：让原图页也有便宜预览。 */
  private async loadPlainPreview(): Promise<void> {
    if (this.destroyed || this.plainPreviewUri !== '' ||
        this.record.localPath === '') {
      return;
    }
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (!ctx) {
      return;
    }
    const uri = await SavedThumbCache.getInstance().cachedUri(this.record, ctx);
    if (!this.destroyed && uri !== '' && this.plainPreviewUri === '') {
      this.plainPreviewUri = uri;
    }
  }

  /** 边框实时渲染。onReady / onShown 的刷新与切换页签都会推进序号。 */
  private async loadBorder(): Promise<void> {
    if (this.borderLoading) {
      return;
    }
    this.borderLoading = true;
    try {
      while (!this.destroyed && this.active && this.effectiveSelected() === SAVED_TAB_BORDER) {
        if (!this.hasBorder()) {
          return;
        }
        const seq = ++this.borderSeq;
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
        if (!ctx) {
          return;
        }
        const pm = await BorderWorkRenderer.renderPreview(
          this.record, ctx, PREVIEW_MAX_EDGE);
        if (this.destroyed) {
          if (pm !== null) { pm.release(); }
          return;
        }
        if (!this.active || seq !== this.borderSeq ||
            this.effectiveSelected() !== SAVED_TAB_BORDER) {
          if (pm !== null) { pm.release(); }
          continue;
        }
        if (pm === null) {
          return;
        }
        this.releaseBorder();
        this.borderPms = [pm];
        try {
          const info = pm.getImageInfoSync();
          this.borderW = info.size.width;
          this.borderH = info.size.height;
        } catch (_e) {
          // 拿不到尺寸时保留上一张的几何，避免缩放层除零
        }
        this.applyView(this.borderW, this.borderH);
        return;
      }
    } finally {
      this.borderLoading = false;
    }
  }

  build() {
    Stack() {
      // 预览层**始终垫在 ZoomableImage 下面**：高分辨率 PixelMap 到达时
      // 只会在上面出现，不会先把小图节点拆掉，避免预览器切图时闪白。
      if (this.effectiveSelected() === SAVED_TAB_BORDER && this.previewUri !== '') {
        Image(this.previewUri)
          .orientation(ImageRotateOrientation.AUTO)
          .draggable(false)
          .hitTestBehavior(HitTestMode.None)
          .objectFit(ImageFit.Contain)
          .width('100%')
          .height('100%')
      } else if (this.plainPreviewUri !== '') {
        Image(this.plainPreviewUri)
          .orientation(ImageRotateOrientation.AUTO)
          .draggable(false)
          .hitTestBehavior(HitTestMode.None)
          .objectFit(ImageFit.Contain)
          .width('100%')
          .height('100%')
      } else if (this.effectiveSelected() === SAVED_TAB_BORDER &&
                 !this.previewChecked && this.active) {
        // 当前页正在查缓存（通常几毫秒）：先空着，别急着解原图大图。
        Column()
          .width('100%')
          .height('100%')
      } else if (this.shownPm() === null && this.active && this.record.localPath !== '') {
        // 实在没有缓存小图时才退回原文件解码；一旦高分辨率 PixelMap 到位，
        // 这个全图节点会被移除（只有首次无缓存的照片会走这条）。
        Image(this.record.localPath)
          .orientation(ImageRotateOrientation.AUTO)
          .draggable(false)
          .objectFit(ImageFit.Contain)
          .width('100%')
          .height('100%')
      }

      if (this.shownPm() !== null) {
        ZoomableImage({
          pixelMap: this.shownPm(),
          photoW: this.viewW,
          photoH: this.viewH,
          pageKey: this.pageKey,
          onZoomChange: (zoomed: boolean) => { this.onZoomChange(zoomed); },
          onGestureStart: () => { this.onGestureStart(); },
          onGestureEnd: () => { this.onGestureEnd(); },
          onPinchState: (active: boolean) => { this.onPinchState(active); }
        })
      }

      // 只有连文件级占位都没有时才显示转圈；正常路径已经有便宜预览，
      // 再盖一层 LoadingProgress 反而显得慢。
      if (this.shownPm() === null && this.loadingNow() &&
          this.previewUri === '' && this.record.localPath === '') {
        Column({ space: 8 }) {
          LoadingProgress()
            .width(IconSize.Empty)
            .height(IconSize.Empty)
            .color(ThemeColor.fill())
          Text($r('app.string.work_loading'))
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.text_secondary'))
        }
      }
    }
    .width('100%')
    .height('100%')
  }
}
