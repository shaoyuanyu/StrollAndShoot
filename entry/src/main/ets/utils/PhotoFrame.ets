/**
 * 预览器里「照片显示矩形」的纯几何计算。
 *
 * 照片在图片区域里按 `ImageFit.Contain` 等比居中显示，区域里必然留下信箱区
 * （横拍照片上下、竖拍照片左右）。预览器的占位面板、加载遮罩与双击热区都必须
 * 贴在这块矩形上，不能铺满整块区域——否则横拍照片会变成一张竖拍比例的整页
 * 灰块，双击也会在照片外的空白上放大，锚点落在画面外、照片被推到一侧。
 *
 * 本类不依赖 ArkUI，可在 Local Test 里直接用。
 */
export class PhotoFrameSize {
  width: number = 0;
  height: number = 0;

  constructor(width: number = 0, height: number = 0) {
    this.width = width;
    this.height = height;
  }
}

export class PhotoFrame {
  /**
   * 判定「照片尺寸未知」的下限。
   * `PhotoRenderState` 拿不到真实尺寸时默认是 1x1，真实照片不会这么小；
   * 这种情况返回无效尺寸，调用方退回整块区域，而不是拿 1:1 冒充照片比例。
   */
  private static readonly MIN_PHOTO_SIDE: number = 1;

  /**
   * 照片按 `Contain` 等比放进区域后的显示尺寸（vp）。
   * 照片尺寸未知或区域无效时返回 (0, 0)，调用方据此退回整块区域。
   */
  static contained(photoW: number, photoH: number, areaW: number, areaH: number): PhotoFrameSize {
    if (!(photoW > PhotoFrame.MIN_PHOTO_SIDE) || !(photoH > PhotoFrame.MIN_PHOTO_SIDE)) {
      return new PhotoFrameSize();
    }
    if (!(areaW > 0) || !(areaH > 0)) {
      return new PhotoFrameSize();
    }
    const scale = Math.min(areaW / photoW, areaH / photoH);
    return new PhotoFrameSize(photoW * scale, photoH * scale);
  }

  /**
   * 点是否落在当前**显示**的照片上（含缩放与平移）。
   *
   * 显示矩形的中心恒为区域中心再加平移量：`.scale()` 以组件中心为锚点，
   * `.translate()` 的位移处于屏幕空间（不随缩放倍数放大）。
   *
   * @param x / y         相对图片区域左上角的坐标（vp）。
   * @param dispW / dispH 当前显示尺寸（已乘缩放倍数）。
   * @param offX / offY   当前平移量（vp，屏幕空间）。
   */
  static hit(x: number, y: number, areaW: number, areaH: number,
    dispW: number, dispH: number, offX: number, offY: number): boolean {
    if (!(dispW > 0) || !(dispH > 0) || !(areaW > 0) || !(areaH > 0)) {
      return false;
    }
    const left = (areaW - dispW) / 2 + offX;
    const top = (areaH - dispH) / 2 + offY;
    return x >= left && x <= left + dispW && y >= top && y <= top + dispH;
  }
}
