/**
 * 可缩放的照片层（从 PhotoViewer 抽出）。
 *
 * 同一套双击 / 捏合 / 单指拖动，预览器与「走走拍拍」照片详情共用。
 * 手势树不随逐帧缩放重建：scale/translate 写在 @ObservedV2 的 ZoomState 上，
 * 只有叶子 ZoomLayer 订阅。
 */
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PinchPerf } from '../utils/PinchPerf';
import { PhotoFrame } from '../utils/PhotoFrame';

const ZOOM_LOG_DOMAIN = 0x0001;

// ---- Zoom transform state ----
/**
 * 缩放 / 位移状态。
 *
 * 为什么要单独抽一个 `@ObservedV2` 对象：如果把 scale/offset 写成
 * ZoomableImage 自己的 `@Local`，每个捏合事件都会重跑它的 build()，于是
 * `GestureGroup(...)` 连同 3 个手势每帧重建、每帧重新绑定到节点上（ArkUI 会把
 * 识别器整套换掉）。这里把逐帧变化的值交给叶子组件 ZoomLayer 订阅，手势树就
 * 只在「缩放是否越过 1x」时重建一次。
 */
@ObservedV2
class ZoomState {
  @Trace scale: number = 1.0;
  @Trace x: number = 0;
  @Trace y: number = 0;
}

/** 只负责把 transform 画出来的叶子组件：每帧重建的只有这一个 Image。 */
@ComponentV2
struct ZoomLayer {
  @Param pixelMap: image.PixelMap | null = null;
  @Param zoom: ZoomState = new ZoomState();

  build() {
    if (this.pixelMap !== null) {
      Image(this.pixelMap)
        .draggable(false)
        .objectFit(ImageFit.Contain)
        .width('100%').height('100%')
        .scale({ x: this.zoom.scale, y: this.zoom.scale })
        .translate({ x: this.zoom.x, y: this.zoom.y })
    }
  }
}

// ---- ZoomableImage ----
@ComponentV2
export struct ZoomableImage {
  @Param pixelMap: image.PixelMap | null = null;
  @Param photoW: number = 1;
  @Param photoH: number = 1;
  @Param pageKey: number = 0;
  @Event onZoomChange: (zoomed: boolean) => void = () => {};
  @Event onGestureStart: () => void = () => {};
  @Event onGestureEnd: () => void = () => {};
  /** 捏合真正的开始/结束（含取消）：页面据此关闭背景模糊。 */
  @Event onPinchState: (active: boolean) => void = () => {};
  /** 缩放/位移。逐帧变化，但刻意不在本组件的 build 里读（见 ZoomState 注释）。 */
  private zoom: ZoomState = new ZoomState();
  /**
   * 手势结束时汇报当前变换（scale + 平移，单位 vp，相对照片居中位置）。
   * 返回转场要靠它把「放大后的画面」当成收回动画的起点，否则放大状态一按返回
   * 画面会先跳回等比显示，再缩回缩略图。
   */
  @Event onTransform: (scale: number, offX: number, offY: number) => void = () => {};
  /** 是否已放大到 1x 以上：只用于切换 PanGesture 的触发距离。 */
  @Local zoomed: boolean = false;
  private lastScale: number = 1.0;
  private lastOffX: number = 0;
  private lastOffY: number = 0;
  private compW: number = 0;
  private compH: number = 0;
  private imgW: number = 1;
  private imgH: number = 1;
  private pinching: boolean = false;
  /** Normalized zoom center (0-1) within the image, saved at pinch start */
  private zoomCenterX: number = 0.5;
  private zoomCenterY: number = 0.5;
  private panEndAt: number = 0;
  private readonly PAN_DBLTAP_DEBOUNCE_MS: number = 200;
  /** Accumulated pan offset saved when pinch is active, to prevent double-counting */
  private accumPanOffX: number = 0;
  private accumPanOffY: number = 0;
  private panActive: boolean = false;
  private perf: PinchPerf = new PinchPerf();

  @Monitor('pageKey')
  onPageChange(): void {
    this.getUIContext().animateTo({ duration: 120, curve: Curve.EaseOut }, () => { this.reset(); });
    this.updateImgCache();
  }

  @Monitor('photoW')
  onPhotoWChange(): void {
    this.updateImgCache();
  }

  aboutToAppear(): void {
    this.updateImgCache();
  }

  private updateImgCache(): void {
    const s = Math.min(this.compW > 0 ? this.compW / this.photoW : 1,
      this.compH > 0 ? this.compH / this.photoH : 1);
    this.imgW = this.photoW * s;
    this.imgH = this.photoH * s;
  }

  /** 让 PanGesture 的触发距离跟随缩放状态；只在 1x 边界翻转时重建一次手势树。 */
  private syncZoomed(): void {
    const z = this.zoom.scale > 1.0;
    if (this.zoomed !== z) { this.zoomed = z; }
  }

  /** 汇报一次当前变换（只在手势/动画结束时调用，不在逐帧热路径上）。 */
  private reportTransform(): void {
    this.onTransform(this.zoom.scale, this.zoom.x, this.zoom.y);
  }

  private reset(): void {
    this.zoom.scale = 1.0;
    this.zoom.x = 0;
    this.zoom.y = 0;
    this.lastScale = 1.0;
    this.lastOffX = 0;
    this.lastOffY = 0;
    this.pinching = false;
    this.zoomCenterX = 0.5;
    this.zoomCenterY = 0.5;
    this.panActive = false;
    this.accumPanOffX = 0;
    this.accumPanOffY = 0;
    this.syncZoomed();
  }

  private applyTransform(scale: number, panOffX: number, panOffY: number): void {
    const ns = Math.max(1.0, Math.min(5.0, this.lastScale * scale));
    this.zoom.scale = ns;
    // Zoom compensation: keep the zoomCenter point fixed on screen
    // Formula: offX = (lastOffX + panOffX) + (zoomCenterX - 0.5) * imgW * lastScale * (1 - scale)
    this.zoom.x = (this.lastOffX + panOffX) +
      (this.zoomCenterX - 0.5) * this.imgW * (1 - scale) * this.lastScale;
    this.zoom.y = (this.lastOffY + panOffY) +
      (this.zoomCenterY - 0.5) * this.imgH * (1 - scale) * this.lastScale;
    this.clampAndCheckEdge();
    this.syncZoomed();
  }

  private clampAndCheckEdge(): void {
    const iw = this.imgW * this.zoom.scale;
    const ih = this.imgH * this.zoom.scale;
    const mx = iw > this.compW ? (iw - this.compW) / 2 : 0;
    const my = ih > this.compH ? (ih - this.compH) / 2 : 0;
    if (iw > this.compW) {
      this.zoom.x = Math.max(-mx, Math.min(mx, this.zoom.x));
    } else {
      this.zoom.x = 0;
    }
    if (ih > this.compH) {
      this.zoom.y = Math.max(-my, Math.min(my, this.zoom.y));
    } else {
      this.zoom.y = 0;
    }
  }

  private onPinchStart(e: GestureEvent): void {
    if (!e) return;
    this.onGestureStart();
    this.onPinchState(true);
    this.perf.begin();
    this.pinching = true;
    this.lastScale = this.zoom.scale;
    this.lastOffX = this.zoom.x;
    this.lastOffY = this.zoom.y;
    const iw = this.imgW * this.lastScale;
    const ih = this.imgH * this.lastScale;
    const il = (this.compW - iw) / 2 + this.lastOffX;
    const it = (this.compH - ih) / 2 + this.lastOffY;
    this.zoomCenterX = iw > 0 ? Math.max(0, Math.min(1, (e.pinchCenterX - il) / iw)) : 0.5;
    this.zoomCenterY = ih > 0 ? Math.max(0, Math.min(1, (e.pinchCenterY - it) / ih)) : 0.5;
  }

  private onPinchUpdate(e: GestureEvent): void {
    if (!e) return;
    const t0 = Date.now();
    // Compute new scale
    const ns = Math.max(1.0, Math.min(5.0, this.lastScale * e.scale));
    this.zoom.scale = ns;
    // Compute offset directly from pinchCenter (screen-space absolute position)
    // This follows the official HarmonyOS example pattern:
    //   pointX = (compW - newDisplayW) / 2 + newDisplayW * centerX
    //   offX = pinchCenterX - pointX
    // where centerX is the normalized pinch position within the image.
    const newW = this.imgW * ns;
    const newH = this.imgH * ns;
    const pointX = (this.compW - newW) / 2 + newW * this.zoomCenterX;
    const pointY = (this.compH - newH) / 2 + newH * this.zoomCenterY;
    this.zoom.x = e.pinchCenterX - pointX;
    this.zoom.y = e.pinchCenterY - pointY;
    this.clampAndCheckEdge();
    this.syncZoomed();
    this.perf.update(Date.now() - t0);
  }

  private onPinchEnd(_e: GestureEvent): void {
    if (!this.pinching) return;
    this.pinching = false;
    this.onPinchState(false);
    this.logPinchPerf();
    if (this.zoom.scale < 1.05) {
      this.onZoomChange(false);
      this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => { this.reset(); });
      this.reportTransform();
      this.onGestureEnd();
      return;
    }
    this.lastScale = this.zoom.scale;
    this.lastOffX = this.zoom.x;
    this.lastOffY = this.zoom.y;
    this.onZoomChange(true);
    this.reportTransform();
    this.onGestureEnd();
  }

  /**
   * 捏合被系统取消（来电、三指、手势冲突）时也要收尾。
   * 少了这一步，页面会永远停在「捏合中」：标题栏没有模糊。
   */
  private onPinchCancel(): void {
    if (!this.pinching) return;
    this.pinching = false;
    this.onPinchState(false);
    this.logPinchPerf();
    this.lastScale = this.zoom.scale;
    this.lastOffX = this.zoom.x;
    this.lastOffY = this.zoom.y;
    this.onZoomChange(this.zoom.scale > 1.0);
    this.reportTransform();
    this.onGestureEnd();
  }

  private logPinchPerf(): void {
    const summary = this.perf.end();
    if (summary) {
      hilog.info(ZOOM_LOG_DOMAIN, 'Zoomable', 'pinch %{public}s', summary);
    }
  }

  private onPanStart(_e: GestureEvent): void {
    this.panActive = true;
    this.accumPanOffX = 0;
    this.accumPanOffY = 0;
    if (this.pinching) return;
    this.onGestureStart();
    this.lastOffX = this.zoom.x;
    this.lastOffY = this.zoom.y;
  }

  private onPanUpdate(e: GestureEvent): void {
    if (!e || this.zoom.scale <= 1.0) return;
    if (this.pinching) {
      // While pinch is active, PanGesture keeps accumulating offset for the tracked finger.
      // Save this offset so we can subtract it when the pinch ends,
      // preventing a jump from accumulated finger movement during pinch.
      if (this.panActive) {
        this.accumPanOffX = e.offsetX;
        this.accumPanOffY = e.offsetY;
      }
      return;
    }
    // Subtract offset that accumulated during pinch; only apply NEW finger movement.
    const effectiveOffX = e.offsetX - this.accumPanOffX;
    const effectiveOffY = e.offsetY - this.accumPanOffY;
    // GestureEvent.offsetX/offsetY 是「相对手指按下位置」的屏幕空间位移（vp），
    // 不会被 .scale() 缩小。`applyTransform` / `clampAndCheckEdge` 里的
    // zoom.x/zoom.y 同样是屏幕空间（捏合路径用 pinchCenterX 直接算），
    // 所以这里**不能再乘 scale**：以前乘上去导致 5 倍缩放时手指划 100vp、
    // 照片走 500vp（ISSUE-015-B）。
    this.applyTransform(1, effectiveOffX, effectiveOffY);
  }

  private onPanEnd(_e: GestureEvent): void {
    this.panActive = false;
    if (this.pinching) return;
    this.lastOffX = this.zoom.x;
    this.lastOffY = this.zoom.y;
    this.panEndAt = Date.now();
    this.reportTransform();
    this.onGestureEnd();
  }

  private onPanCancel(): void {
    this.panActive = false;
    if (this.pinching) return;
    this.lastOffX = this.zoom.x;
    this.lastOffY = this.zoom.y;
    this.reportTransform();
    this.onGestureEnd();
  }

  private onDblTap(e: GestureEvent): void {
    // Debounce: ignore double-tap shortly after panning to avoid conflicting with rapid successive drags
    if (Date.now() - this.panEndAt < this.PAN_DBLTAP_DEBOUNCE_MS) {
      return;
    }
    const fl = e?.fingerList;
    const tx = (fl && fl.length > 0) ? fl[0].localX : this.compW / 2;
    const ty = (fl && fl.length > 0) ? fl[0].localY : this.compH / 2;
    // 双击只在照片上生效：图片区域比照片大（Contain 的信箱区），
    // 以前点空白也会放大，锚点落在画面外，照片被推到一侧（横拍照片尤其明显）。
    if (!this.tapOnPhoto(tx, ty)) {
      return;
    }
    if (this.zoom.scale > 1.0) {
      this.onZoomChange(false);
      this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => { this.reset(); });
      // 复位后必须把「当前变换」同步给页面：返回转场拿 curZoomScale 当收回起点，
      // 漏报的话会拿着上一次放大到 2.5x 的矩形开始收，画面先跳到放大态再缩
      // （真机/模拟器日志里是 `pop: rect=-274.3,75.8 914.3x609.5` 这种 2.5x 起点）。
      this.reportTransform();
      this.onGestureEnd();
      return;
    }
    const iw = this.imgW;
    const ih = this.imgH;
    const il = (this.compW - iw) / 2;
    const it = (this.compH - ih) / 2;
    this.zoomCenterX = iw > 0 ? Math.max(0, Math.min(1, (tx - il) / iw)) : 0.5;
    this.zoomCenterY = ih > 0 ? Math.max(0, Math.min(1, (ty - it) / ih)) : 0.5;
    this.lastScale = 1.0;
    this.lastOffX = 0;
    this.lastOffY = 0;
    this.onZoomChange(true);
    this.getUIContext().animateTo({ duration: 250, curve: Curve.EaseOut }, () => {
      this.applyTransform(2.5, 0, 0);
      this.lastScale = this.zoom.scale;
      this.lastOffX = this.zoom.x;
      this.lastOffY = this.zoom.y;
      this.reportTransform();
    });
    this.onGestureEnd();
  }

  /** 点（本组件局部坐标）是否落在当前显示的照片上（含缩放与平移）。 */
  private tapOnPhoto(x: number, y: number): boolean {
    return PhotoFrame.hit(x, y, this.compW, this.compH,
      this.imgW * this.zoom.scale, this.imgH * this.zoom.scale, this.zoom.x, this.zoom.y);
  }

  build() {
    Stack() {
      ZoomLayer({ pixelMap: this.pixelMap, zoom: this.zoom })
    }
    .width('100%').height('100%')
    .gesture(
      GestureGroup(GestureMode.Parallel,
        PinchGesture({ fingers: 2, distance: 1 })
          .onActionStart((e: GestureEvent) => { this.onPinchStart(e); })
          .onActionUpdate((e: GestureEvent) => { this.onPinchUpdate(e); })
          .onActionEnd((e: GestureEvent) => { this.onPinchEnd(e); })
          .onActionCancel(() => { this.onPinchCancel(); }),
        PanGesture({ fingers: 1, direction: PanDirection.All, distance: this.zoomed ? 3 : 80 })
          .onActionStart((e: GestureEvent) => { this.onPanStart(e); })
          .onActionUpdate((e: GestureEvent) => { this.onPanUpdate(e); })
          .onActionEnd((e: GestureEvent) => { this.onPanEnd(e); })
          .onActionCancel(() => { this.onPanCancel(); }),
        TapGesture({ count: 2 })
          .onAction((e: GestureEvent) => { this.onDblTap(e); })
      )
    )
    .onAreaChange((_o: Area, n: Area) => {
      this.compW = n.width as number;
      this.compH = n.height as number;
      this.updateImgCache();
    })
  }
}

