/**
 * 应用相册里的一张照片：原图 / 边框两版。
 *
 * 边框版本不落盘，选中「边框」时用原图 + 参数实时渲染；分享与存系统相册也走
 * 同一条渲染管线。这样系统相册默认只放原图，应用里仍然能看、能分享、能按需保存。
 */
import { image } from '@kit.ImageKit';
import { common } from '@kit.AbilityKit';
import { ColorMetrics, LengthMetrics, SegmentButtonV2Items, TabSegmentButtonV2 } from '@kit.ArkUI';
import { CameraService } from '../services/CameraService';
import { BorderWorkRenderer } from '../services/BorderWorkRenderer';
import { PhotoWorkService } from '../services/PhotoWorkService';
import { DownloadRecord } from '../model/PhotoEntry';
import { PageHeader } from '../components/PageHeader';
import { WindowUtils } from '../utils/WindowUtils';
import { FontSize, IconSize, Radius } from '../utils/UiTokens';

const TAB_ORIGINAL = 0;
const TAB_BORDER = 1;
const PREVIEW_MAX_EDGE = 1600;

const WORK_ITEMS: SegmentButtonV2Items = new SegmentButtonV2Items([
  { text: $r('app.string.work_original') },
  { text: $r('app.string.work_border') }
]);

@Builder
export function PhotoWorkPageBuilder() {
  PhotoWorkPage();
}

@ComponentV2
export struct PhotoWorkPage {
  private pageInfos: NavPathStack = new NavPathStack();
  private svc: CameraService = CameraService.getInstance();
  private downloadKey: string = '';
  private destroyed: boolean = false;
  /** 边框预览的序号：编辑返回后旧渲染不能覆盖新参数。 */
  private borderSeq: number = 0;

  @Local record: DownloadRecord | null = null;
  @Local selected: number = TAB_ORIGINAL;
  /** 用数组持有 PixelMap：单个 @Local PixelMap 会被编译器收成 never，数组与 BorderEditor 的 logoThumbs 同路。 */
  @Local borderPms: image.PixelMap[] = [];
  @Local borderLoading: boolean = false;
  @Local busy: boolean = false;

  aboutToDisappear(): void {
    this.destroyed = true;
    this.releaseBorder();
  }

  private bottomSafeVp(): number {
    const px = WindowUtils.navigationIndicatorHeightPx;
    return px > 0 ? this.getUIContext().px2vp(px) : 0;
  }

  private hasBorder(): boolean {
    const r = this.record;
    return r !== null && PhotoWorkService.hasBorder(r);
  }

  private refresh(): void {
    const list = this.svc.getDownloadRecords();
    let found: DownloadRecord | null = null;
    for (const r of list) {
      if (r.key === this.downloadKey) {
        found = r;
        break;
      }
    }
    this.record = found;
    this.borderSeq++;
    if (found === null) {
      this.releaseBorder();
      return;
    }
    if (!PhotoWorkService.hasBorder(found) && this.selected === TAB_BORDER) {
      this.selected = TAB_ORIGINAL;
    }
    this.releaseBorder();
    if (this.selected === TAB_BORDER) {
      this.loadBorder();
    }
  }

  private releaseBorder(): void {
    for (const pm of this.borderPms) {
      try { pm.release(); } catch (_e) { /* ignore */ }
    }
    this.borderPms = [];
  }

  private async loadBorder(): Promise<void> {
    const record = this.record;
    if (record === null || this.borderLoading || this.borderPms.length > 0 ||
        !PhotoWorkService.hasBorder(record)) {
      return;
    }
    const seq = ++this.borderSeq;
    this.borderLoading = true;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (!ctx) {
        return;
      }
      const pm = await BorderWorkRenderer.renderPreview(record, ctx, PREVIEW_MAX_EDGE);
      if (this.destroyed || this.selected !== TAB_BORDER || seq !== this.borderSeq) {
        if (pm !== null) {
          pm.release();
        }
        return;
      }
      if (pm === null) {
        this.toast($r('app.string.work_render_failed'));
        return;
      }
      this.releaseBorder();
      this.borderPms = [pm];
    } finally {
      this.borderLoading = false;
    }
  }

  private select(index: number): void {
    if (this.selected === index) {
      return;
    }
    this.selected = index;
    if (index === TAB_BORDER) {
      this.loadBorder();
    }
  }

  private openEditor(): void {
    const record = this.record;
    if (record === null || this.busy) {
      return;
    }
    const param: Record<string, Object> = {};
    param['downloadKey'] = record.key;
    param['filename'] = record.filename;
    param['size'] = record.size;
    param['captureDate'] = record.captureDate !== undefined ? record.captureDate : '';
    this.pageInfos.pushPath({ name: 'BorderEditorPage', param: param });
  }

  private async share(): Promise<void> {
    const record = this.record;
    if (record === null || this.busy) {
      return;
    }
    this.busy = true;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (!ctx) {
        return;
      }
      this.toast($r('app.string.work_share_preparing'));
      const ok = await PhotoWorkService.share(record, this.selected === TAB_BORDER, ctx);
      if (!this.destroyed && !ok) {
        this.toast($r('app.string.work_share_failed'));
      }
    } finally {
      if (!this.destroyed) {
        this.busy = false;
      }
    }
  }

  private async saveBorder(): Promise<void> {
    const record = this.record;
    if (record === null || this.busy || !PhotoWorkService.hasBorder(record)) {
      return;
    }
    this.busy = true;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (!ctx) {
        return;
      }
      const ok = await PhotoWorkService.saveBorderToAlbum(record.key, ctx);
      if (!this.destroyed) {
        this.toast(ok ? $r('app.string.work_saved_border') : $r('app.string.work_render_failed'));
        if (ok) {
          this.refresh();
        }
      }
    } finally {
      if (!this.destroyed) {
        this.busy = false;
      }
    }
  }

  private toast(message: ResourceStr): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2200 });
    } catch (_e) {
      // 页面退出中
    }
  }

  @Builder
  Segment() {
    TabSegmentButtonV2({
      items: WORK_ITEMS,
      selectedIndex: this.selected,
      $selectedIndex: (index: number) => { this.select(index); },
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

  @Builder
  ActionRow() {
    Row({ space: 10 }) {
      Button(this.hasBorder() ? $r('app.string.work_edit') : $r('app.string.work_add_border'))
        .layoutWeight(1)
        .height(44)
        .fontSize(FontSize.Body)
        .fontColor($r('app.color.primary'))
        .backgroundColor($r('app.color.primary_soft'))
        .onClick(() => { this.openEditor(); })

      Button() {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.share'))
            .fontSize(IconSize.Body)
            .fontColor([$r('app.color.text_primary')])
          Text($r('app.string.work_share'))
            .fontSize(FontSize.Body)
            .fontColor($r('app.color.text_primary'))
        }
      }
      .layoutWeight(1)
      .height(44)
      .backgroundColor($r('app.color.bg_surface'))
      .onClick(() => { this.share(); })

      if (this.hasBorder()) {
        Button() {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.arrow_down_to_line'))
              .fontSize(IconSize.Body)
              .fontColor([$r('app.color.text_primary')])
            Text($r('app.string.work_save_border'))
              .fontSize(FontSize.Body)
              .fontColor($r('app.color.text_primary'))
              .maxLines(1)
          }
        }
        .layoutWeight(1)
        .height(44)
        .backgroundColor($r('app.color.bg_surface'))
        .onClick(() => { this.saveBorder(); })
      }
    }
    .width('100%')
    .padding({ bottom: this.bottomSafeVp() + 16 })
  }

  build() {
    NavDestination() {
      Column() {
        PageHeader({
          title: $r('app.string.work_title'),
          subtitle: this.record !== null ? this.record.filename : '',
          onBack: () => { this.pageInfos.pop(); }
        })

        if (this.record === null) {
          Column() {
            Text($r('app.string.work_no_photo'))
              .fontSize(FontSize.Body)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          if (this.hasBorder()) {
            Column() {
              this.Segment()
            }
            .width('100%')
            .padding({ left: 20, right: 20, bottom: 10 })
          }

          Stack() {
            if (this.selected === TAB_ORIGINAL) {
              Image(this.record.localPath)
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Contain)
            } else if (this.borderPms.length > 0) {
              Image(this.borderPms[0])
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Contain)
            } else {
              Column({ space: 10 }) {
                if (this.borderLoading) {
                  LoadingProgress()
                    .width(36)
                    .height(36)
                    .color($r('app.color.primary'))
                }
                Text($r('app.string.work_loading'))
                  .fontSize(FontSize.Caption)
                  .fontColor($r('app.color.text_secondary'))
              }
            }
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, top: 4, bottom: 12 })
          .borderRadius(Radius.Inner)

          if (this.busy) {
            LoadingProgress()
              .width(24)
              .height(24)
              .color($r('app.color.primary'))
              .margin({ bottom: 8 })
          }

          this.ActionRow()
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
        const key = param['downloadKey'] as string;
        this.downloadKey = key !== undefined ? key : '';
      }
      this.refresh();
    })
    .onShown((_reason: VisibilityChangeReason) => {
      this.refresh();
    })
  }
}
