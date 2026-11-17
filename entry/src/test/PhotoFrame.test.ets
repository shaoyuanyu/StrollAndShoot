import { describe, it, expect } from '@ohos/hypium';
import { PhotoFrame, PhotoFrameSize } from '../main/ets/utils/PhotoFrame';

/** 横拍（3:2）与竖拍（2:3）的照片像素尺寸。 */
const LANDSCAPE_W = 6000;
const LANDSCAPE_H = 4000;
const PORTRAIT_W = 4000;
const PORTRAIT_H = 6000;

/** 预览器图片区域：365vp 宽屏、549vp 高（标题栏 / 底部控件之外的可见区）。 */
const AREA_W = 365;
const AREA_H = 549;

export default function photoFrameTest() {
  describe('PhotoFrame', () => {
    it('横拍照片按宽度铺满，高度由比例决定', 0, () => {
      const f = PhotoFrame.contained(LANDSCAPE_W, LANDSCAPE_H, AREA_W, AREA_H);
      expect(f.width).assertEqual(AREA_W);
      expect(Math.abs(f.height - AREA_W * LANDSCAPE_H / LANDSCAPE_W) < 0.001).assertTrue();
      // 高度必须比区域矮，否则说明还在按整页铺
      expect(f.height < AREA_H).assertTrue();
    });

    it('竖拍照片不会超出区域，宽高比保持不变', 0, () => {
      const f = PhotoFrame.contained(PORTRAIT_W, PORTRAIT_H, AREA_W, AREA_H);
      expect(f.height <= AREA_H + 0.001).assertTrue();
      expect(f.width <= AREA_W + 0.001).assertTrue();
      expect(Math.abs(f.width / f.height - PORTRAIT_W / PORTRAIT_H) < 0.001).assertTrue();
      // 2:3 的竖图比 365x549 的区域略宽，因此按宽度铺满
      expect(Math.abs(f.width - AREA_W) < 0.001).assertTrue();
    });

    it('方图取区域的短边', 0, () => {
      const f = PhotoFrame.contained(3000, 3000, AREA_W, AREA_H);
      expect(Math.abs(f.width - AREA_W) < 0.001).assertTrue();
      expect(Math.abs(f.height - AREA_W) < 0.001).assertTrue();
    });

    it('照片尺寸未知时返回无效尺寸，由调用方退回整块区域', 0, () => {
      const unknown = PhotoFrame.contained(1, 1, AREA_W, AREA_H);
      expect(unknown.width).assertEqual(0);
      expect(unknown.height).assertEqual(0);
      expect(PhotoFrame.contained(0, 100, AREA_W, AREA_H).width).assertEqual(0);
      expect(PhotoFrame.contained(100, -1, AREA_W, AREA_H).width).assertEqual(0);
    });

    it('区域无效时返回无效尺寸', 0, () => {
      expect(PhotoFrame.contained(LANDSCAPE_W, LANDSCAPE_H, 0, AREA_H).width).assertEqual(0);
      expect(PhotoFrame.contained(LANDSCAPE_W, LANDSCAPE_H, AREA_W, 0).height).assertEqual(0);
    });

    it('缩放到 1x 时，横拍照片上下信箱区不算命中', 0, () => {
      const f = PhotoFrame.contained(LANDSCAPE_W, LANDSCAPE_H, AREA_W, AREA_H);
      const inside = (x: number, y: number): boolean =>
        PhotoFrame.hit(x, y, AREA_W, AREA_H, f.width, f.height, 0, 0);
      // 正中命中
      expect(inside(AREA_W / 2, AREA_H / 2)).assertTrue();
      // 照片上边缘再往上 1vp：落在信箱区
      const top = (AREA_H - f.height) / 2;
      expect(inside(AREA_W / 2, top - 1)).assertFalse();
      expect(inside(AREA_W / 2, top + 1)).assertTrue();
      // 下边缘同理
      const bottom = top + f.height;
      expect(inside(AREA_W / 2, bottom + 1)).assertFalse();
      expect(inside(AREA_W / 2, bottom - 1)).assertTrue();
      // 横拍照片左右铺满，越界才不命中
      expect(inside(-1, AREA_H / 2)).assertFalse();
      expect(inside(AREA_W + 1, AREA_H / 2)).assertFalse();
    });

    it('放大后按「缩放 + 平移」后的显示矩形判定', 0, () => {
      const f = PhotoFrame.contained(LANDSCAPE_W, LANDSCAPE_H, AREA_W, AREA_H);
      const inBand = 10; // 1x 时这里还是信箱区
      expect(PhotoFrame.hit(AREA_W / 2, inBand, AREA_W, AREA_H, f.width, f.height, 0, 0))
        .assertFalse();
      // 2.5x：照片高度超过区域，上下信箱被盖住
      expect(PhotoFrame.hit(AREA_W / 2, inBand, AREA_W, AREA_H,
        f.width * 2.5, f.height * 2.5, 0, 0)).assertTrue();
      // 向下平移 100vp 后，顶部重新露出空白；画面中段仍然命中
      expect(PhotoFrame.hit(AREA_W / 2, inBand, AREA_W, AREA_H,
        f.width * 2.5, f.height * 2.5, 0, 100)).assertFalse();
      expect(PhotoFrame.hit(AREA_W / 2, AREA_H / 2, AREA_W, AREA_H,
        f.width * 2.5, f.height * 2.5, 0, 100)).assertTrue();
    });

    it('显示尺寸无效时一律不命中', 0, () => {
      expect(PhotoFrame.hit(10, 10, AREA_W, AREA_H, 0, 100, 0, 0)).assertFalse();
      expect(PhotoFrame.hit(10, 10, 0, AREA_H, 100, 100, 0, 0)).assertFalse();
    });

    it('PhotoFrameSize 默认无效', 0, () => {
      const empty = new PhotoFrameSize();
      expect(empty.width).assertEqual(0);
      expect(empty.height).assertEqual(0);
    });
  });
}
