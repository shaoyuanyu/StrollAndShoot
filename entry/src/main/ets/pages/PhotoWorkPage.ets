/**
 * 应用相册里的一张照片：原图 / 边框两版。
 *
 * 边框版本不落盘，选中「边框」时用原图 + 参数实时渲染；分享与存系统相册也走
 * 同一条渲染管线。这样系统相册默认只放原图，应用里仍然能看、能分享、能按需保存。
 */
import { image } from '@kit.ImageKit';
import { common } from '@kit.AbilityKit';
import { ColorMetrics, LengthMetrics, SegmentButtonV2Items, TabSegmentButtonV2, uiMaterial } from '@kit.ArkUI';
import { CameraService } from '../services/CameraService';
import { BorderWorkRenderer } from '../services/BorderWorkRenderer';
import { PhotoWorkService } from '../services/PhotoWorkService';
import { DownloadRecord } from '../model/PhotoEntry';
import { PageHeader } from '../components/PageHeader';
import { WindowUtils } from '../utils/WindowUtils';
import { GlassEffect } from '../utils/GlassEffect';
import { ControlHeight, FontSize, IconSize, Radius, pillRadius } from '../utils/UiTokens';

const TAB_ORIGINAL = 0;
const TAB_BORDER = 1;
const PREVIEW_MAX_EDGE = 1600;
/** 底部操作栏高度：与主界面底部页签一致（56vp）。 */
const ACTION_BAR_HEIGHT = ControlHeight.Bar;
/** 操作栏浮层高度：多留 8vp 给悬浮胶囊的阴影，避免被 Tabs 边界裁掉。 */
const ACTION_BAR_OVERLAY_HEIGHT = ACTION_BAR_HEIGHT + 8;
/** 单个操作项宽度：比预览器的 56vp 稍宽——「保存到相册」五个字，64vp 才不挤。 */
const ACTION_BAR_ITEM_WIDTH = 64;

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
  /** 是否已经按记录内容定过初始页签；onShown 刷新时不能再把用户切走。 */
  private tabInitialized: boolean = false;

  @Local record: DownloadRecord | null = null;
  @Local selected: number = TAB_ORIGINAL;
  /** 用数组持有 PixelMap：单个 @Local PixelMap 会被编译器收成 never，数组与 BorderEditor 的 logoThumbs 同路。 */
  @Local borderPms: image.PixelMap[] = [];
  @Local borderLoading: boolean = false;
  @Local busy: boolean = false;
  /** 正在执行的操作（share / save），对应操作项原地显示进度圈。 */
  @Local busyAction: string = '';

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
    // 第一次进入：有边框就直接看边框版（网格缩略图也是边框版）；
    // 之后的 onShown 刷新保留用户当前选的页签，只在边框被移除时退回原图。
    const bordered = PhotoWorkService.hasBorder(found);
    if (!this.tabInitialized) {
      this.tabInitialized = true;
      this.selected = bordered ? TAB_BORDER : TAB_ORIGINAL;
    } else if (!bordered && this.selected === TAB_BORDER) {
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
    if (this.borderLoading) {
      return;
    }
    this.borderLoading = true;
    try {
      // onReady 与 onShown 可能先后各刷新一次：第一次渲染还在跑时第二次刷新
      // 会推进 borderSeq，旧结果必须丢弃并**重新渲染**，否则边框页永远停在
      // 「正在加载」。这里用一个串行循环消化掉这种打断。
      while (!this.destroyed && this.selected === TAB_BORDER) {
        const record = this.record;
        if (record === null || !PhotoWorkService.hasBorder(record) ||
            this.borderPms.length > 0) {
          return;
        }
        const seq = ++this.borderSeq;
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
        if (!ctx) {
          return;
        }
        const pm = await BorderWorkRenderer.renderPreview(record, ctx, PREVIEW_MAX_EDGE);
        if (this.destroyed) {
          if (pm !== null) {
            pm.release();
          }
          return;
        }
        if (seq !== this.borderSeq || this.selected !== TAB_BORDER) {
          if (pm !== null) {
            pm.release();
          }
          continue;
        }
        if (pm === null) {
          this.toast($r('app.string.work_render_failed'));
          return;
        }
        this.releaseBorder();
        this.borderPms = [pm];
        return;
      }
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
    this.busyAction = 'share';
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
        this.busyAction = '';
      }
    }
  }

  private async saveBorder(): Promise<void> {
    const record = this.record;
    if (record === null || this.busy || !PhotoWorkService.hasBorder(record)) {
      return;
    }
    this.busy = true;
    this.busyAction = 'save';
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
        this.busyAction = '';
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

  /** 操作项数量：没有边框时「保存到相册」不存在，胶囊跟着收窄。 */
  private actionCount(): number {
    return this.hasBorder() ? 3 : 2;
  }

  /**
   * 悬浮胶囊宽度。
   *
   * `barFloatingStyle` 的胶囊按页签内容撑开，默认宽度约 168vp，三项放不下会把
   * 最后一项裁掉；这里按「每项 64vp + 左右各 12vp 内边距」显式给宽度，再夹到
   * 屏幕宽度以内。
   */
  private actionBarWidth(): number {
    const screenW = WindowUtils.windowWidthPx > 0 ? px2vp(WindowUtils.windowWidthPx) : 360;
    return Math.min(ACTION_BAR_ITEM_WIDTH * this.actionCount() + 24, screenW - 24);
  }

  private actionItemWidth(): number {
    return (this.actionBarWidth() - 24) / this.actionCount();
  }

  /**
   * 底部操作栏。
   *
   * 用 Tabs 的底部悬浮页签承载：这是通用按钮在内容区拿到系统沉浸光感材质的
   * 唯一官方方式（`barOverlap` + `barPosition End` + `barFloatingStyle.systemMaterial`
   * 三个条件同时满足）。Tabs 只负责提供材质背板，真实内容仍由上面的照片区域
   * 承担，所以这里放一个空 TabContent。
   */
  @Builder
  ActionBarHost() {
    Column() {
      Tabs({ barPosition: BarPosition.End }) {
        TabContent() {
        }
        .tabBar(this.ActionBar())
      }
      .width('100%')
      .height(ACTION_BAR_OVERLAY_HEIGHT)
      .scrollable(false)
      .barOverlap(true)
      .barFloatingStyle({
        barBottomMargin: 0,
        barWidth: {
          smallBarWidth: this.actionBarWidth(),
          mediumBarWidth: this.actionBarWidth(),
          largeBarWidth: this.actionBarWidth()
        },
        maskColor: Color.Transparent,
        // 官方沉浸材质：接管胶囊的背景、模糊与折射。调试开关关闭时换成空材质，
        // 避免模拟器 GPU 画不出磨砂着色器时整屏乱花。
        systemMaterial: GlassEffect.material(new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.REGULAR,
          interactive: true,
          // 这颗胶囊只有 56vp 高，材质自带的投影在 Tabs 边界处会截成一条
          // 硬边灰带（真机与模拟器都能看到）；操作栏本身不靠投影分层，关掉。
          applyShadow: false
        }))
      })
    }
    .width('100%')
    // 胶囊底边贴着导航手势条避让区，和主界面底部页签同一基线
    .padding({ top: 4, bottom: this.bottomSafeVp() + 8 })
  }

  /** 悬浮页签里的一项：图标在上、文字在下，和主界面「画廊 / 相机 / 设置」同一套规格。 */
  @Builder
  ActionBar() {
    Row() {
      // 编辑 / 添加边框
      Column({ space: 2 }) {
        SymbolGlyph($r('sys.symbol.text_below_photo_rectangle_portrait'))
          .fontSize(IconSize.Large)
          .fontColor([$r('app.color.text_primary')])
          .width(IconSize.Large).height(IconSize.Large)
        Text(this.hasBorder() ? $r('app.string.work_edit') : $r('app.string.work_add_border'))
          .fontSize(FontSize.Micro)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
      }
      .width(this.actionItemWidth())
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .onClick(() => { this.openEditor(); })

      // 分享
      Column({ space: 2 }) {
        Stack() {
          if (this.busyAction === 'share') {
            LoadingProgress()
              .width(IconSize.Large)
              .height(IconSize.Large)
              .color($r('app.color.text_primary'))
          } else {
            SymbolGlyph($r('sys.symbol.share'))
              .fontSize(IconSize.Large)
              .fontColor([$r('app.color.text_primary')])
          }
        }
        .width(IconSize.Large).height(IconSize.Large)

        Text($r('app.string.work_share'))
          .fontSize(FontSize.Micro)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
      }
      .width(this.actionItemWidth())
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .onClick(() => { this.share(); })

      // 保存边框到系统相册
      if (this.hasBorder()) {
        Column({ space: 2 }) {
          Stack() {
            if (this.busyAction === 'save') {
              LoadingProgress()
                .width(IconSize.Large)
                .height(IconSize.Large)
                .color($r('app.color.text_primary'))
            } else {
              SymbolGlyph($r('sys.symbol.arrow_down_to_line'))
                .fontSize(IconSize.Large)
                .fontColor([$r('app.color.text_primary')])
            }
          }
          .width(IconSize.Large).height(IconSize.Large)

          Text($r('app.string.work_save_border'))
            .fontSize(FontSize.Micro)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
        }
        .width(this.actionItemWidth())
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .onClick(() => { this.saveBorder(); })
      }
    }
    .width('100%')
    .height('100%')
    // 调试开关关掉材质时给胶囊留一层纯色底，否则图标直接飘在页面底色上；
    // 材质开启时必须是透明，不能盖住系统材质。
    .backgroundColor(GlassEffect.isEnabled() ? Color.Transparent : $r('app.color.bg_surface'))
    .borderRadius(pillRadius(ACTION_BAR_HEIGHT))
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
          .padding({ left: 16, right: 16, top: 4, bottom: 8 })
          .borderRadius(Radius.Inner)

          this.ActionBarHost()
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
