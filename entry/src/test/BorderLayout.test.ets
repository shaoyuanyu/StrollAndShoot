import { describe, it, expect } from '@ohos/hypium';
import {
  BorderAlign,
  BorderPhotoMeta,
  BorderPreset,
  BorderRatio,
  borderOptionsFor
} from '../main/ets/model/BorderSpec';
import {
  BorderLayout,
  borderTextColor,
  computeBorderLayout
} from '../main/ets/model/BorderLayout';

/** 构造带说明文字的元数据，模拟一台有 EXIF 的相机。 */
function meta(): BorderPhotoMeta {
  const m = new BorderPhotoMeta();
  m.model = 'NIKON Z 72';
  m.params = '50mm f/1.8 1/1600s ISO64';
  m.date = '2026-01-10 15:56';
  m.baseName = 'DSC_1006';
  return m;
}

/** 横向 3:2 照片（3000×2000），短边 2000。 */
function landscape(): BorderLayout {
  return computeBorderLayout(3000, 2000, borderOptionsFor(BorderPreset.White), meta());
}

export default function borderLayoutTest() {
  describe('BorderLayout', () => {
    it('白边画册：照片满幅，底部信息带', 0, () => {
      const l = landscape();
      // 边距默认 0：画布与照片同宽，只在底部多加信息带
      expect(l.canvasW).assertEqual(3000);
      expect(l.canvasH > 2000).assertTrue();
      expect(l.photoX).assertEqual(0);
      expect(l.photoY).assertEqual(0);
      expect(l.photoW).assertEqual(3000);
      expect(l.photoH).assertEqual(2000);
      // 信息带在照片下方
      expect(l.captionTop >= 2000).assertTrue();
    });

    it('白边画册：机型在左栏，参数与日期在右栏', 0, () => {
      const l = landscape();
      expect(l.split).assertTrue();
      expect(l.leftRows.length).assertEqual(1);
      expect(l.leftRows[0].text).assertEqual('NIKON Z 72');
      expect(l.rightRows.length).assertEqual(2);
      expect(l.rightRows[0].text).assertEqual('50mm f/1.8 1/1600s ISO64');
      expect(l.rightRows[1].text).assertEqual('2026-01-10 15:56');
      expect(l.leftX < l.rightX).assertTrue();
    });

    it('关掉某几行说明文字时对应行消失', 0, () => {
      const opt = borderOptionsFor(BorderPreset.White);
      opt.showParams = false;
      const l = computeBorderLayout(3000, 2000, opt, meta());
      expect(l.rightRows.length).assertEqual(1);
      expect(l.rightRows[0].text).assertEqual('2026-01-10 15:56');
    });

    it('说明文字全关时不再留信息带', 0, () => {
      const opt = borderOptionsFor(BorderPreset.White);
      opt.showModel = false;
      opt.showParams = false;
      opt.showDate = false;
      const l = computeBorderLayout(3000, 2000, opt, meta());
      expect(l.leftRows.length).assertEqual(0);
      expect(l.rightRows.length).assertEqual(0);
      expect(l.canvasH).assertEqual(2000);
    });

    it('黑边画册用浅色字，白边用深色字', 0, () => {
      const white = borderOptionsFor(BorderPreset.White);
      const black = borderOptionsFor(BorderPreset.Black);
      expect(borderTextColor(white)).assertEqual('#1B1C1E');
      expect(borderTextColor(black)).assertEqual('#F4F5F7');
      // 模糊样式不看底色，恒为白字
      expect(borderTextColor(borderOptionsFor(BorderPreset.Blur))).assertEqual('#FFFFFF');
    });

    it('背景模糊：照片四周留边、带圆角与投影', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Blur);
      const l = computeBorderLayout(3000, 2000, opt, meta());
      const margin = 2000 * opt.marginRatio;
      expect(Math.abs(l.margin - margin) < 0.001).assertTrue();
      expect(l.photoX > 0).assertTrue();
      expect(l.photoY > 0).assertTrue();
      // 照片居中，左右留边相等
      expect(Math.abs(l.photoX - (l.canvasW - 3000 - l.photoX)) <= 1).assertTrue();
      expect(l.radius > 0).assertTrue();
      expect(opt.shadow).assertTrue();
      expect(l.split).assertFalse();
    });

    it('拍立得：底边比照片更宽，文字居中', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Polaroid);
      const l = computeBorderLayout(3000, 2000, opt, meta());
      expect(l.canvasW > 3000).assertTrue();
      // 底部留白 = 画布高 - 照片高 - 上边距，应明显大于上边距
      const bottom = l.canvasH - l.photoY - l.photoH;
      expect(bottom > l.margin).assertTrue();
      expect(l.align).assertEqual(BorderAlign.Center);
    });

    it('固定比例：1:1 补高，16:9 补宽', 0, () => {
      const square = borderOptionsFor(BorderPreset.White);
      square.ratio = BorderRatio.Square;
      const l1 = computeBorderLayout(3000, 2000, square, meta());
      expect(Math.abs(l1.canvasW - l1.canvasH) <= 1).assertTrue();
      // 照片在更宽的画布里水平居中
      expect(Math.abs(l1.photoX - (l1.canvasW - 3000) / 2) <= 1).assertTrue();

      const wide = borderOptionsFor(BorderPreset.White);
      wide.ratio = BorderRatio.Wide169;
      const l2 = computeBorderLayout(3000, 2000, wide, meta());
      expect(Math.abs(l2.canvasW / l2.canvasH - 16 / 9) < 0.01).assertTrue();
    });

    it('字号随倍数缩放', 0, () => {
      const base = borderOptionsFor(BorderPreset.White);
      const a = computeBorderLayout(3000, 2000, base, meta());
      const bigger = borderOptionsFor(BorderPreset.White);
      bigger.textScale = 2;
      const b = computeBorderLayout(3000, 2000, bigger, meta());
      expect(Math.abs(b.titleSize - a.titleSize * 2) < 0.001).assertTrue();
      expect(Math.abs(b.metaSize - a.metaSize * 2) < 0.001).assertTrue();
    });

    it('原图样式不产生任何留白', 0, () => {
      const l = computeBorderLayout(3000, 2000, borderOptionsFor(BorderPreset.Original), meta());
      expect(l.canvasW).assertEqual(3000);
      expect(l.canvasH).assertEqual(2000);
      expect(l.radius).assertEqual(0);
      expect(l.leftRows.length).assertEqual(0);
    });

    it('品牌 Logo 占一行：高度进信息带，右栏对齐', 0, () => {
      const withLogo = meta();
      withLogo.logoAvailable = true;
      const l = computeBorderLayout(3000, 2000, borderOptionsFor(BorderPreset.White), withLogo);
      expect(l.logo).assertTrue();
      expect(l.logoBoxH > 0).assertTrue();
      expect(l.logoTop >= l.captionTop).assertTrue();
      // 白边是双栏：Logo 落在右栏，右对齐
      expect(l.logoAnchorX).assertEqual(l.rightX);
      expect(l.logoAlign).assertEqual(BorderAlign.Right);
      // 比不放 Logo 时更高
      const plain = landscape();
      expect(l.canvasH > plain.canvasH).assertTrue();
    });

    it('没有 Logo 素材或关掉开关时不占位', 0, () => {
      const noAsset = meta();
      noAsset.logoAvailable = false;
      const a = computeBorderLayout(3000, 2000, borderOptionsFor(BorderPreset.White), noAsset);
      expect(a.logo).assertFalse();
      expect(a.canvasH).assertEqual(landscape().canvasH);

      const off = meta();
      off.logoAvailable = true;
      const opt = borderOptionsFor(BorderPreset.White);
      opt.showBrandLogo = false;
      const b = computeBorderLayout(3000, 2000, opt, off);
      expect(b.logo).assertFalse();
      expect(b.canvasH).assertEqual(landscape().canvasH);
    });

    it('单栏样式：Logo 跟随对齐方式', 0, () => {
      const withLogo = meta();
      withLogo.logoAvailable = true;
      const opt = borderOptionsFor(BorderPreset.Polaroid);
      const l = computeBorderLayout(3000, 2000, opt, withLogo);
      expect(l.logo).assertTrue();
      expect(l.logoAlign).assertEqual(BorderAlign.Center);
      expect(l.logoAnchorX).assertEqual(l.stackAnchorX);
    });

    it('原图样式不画 Logo', 0, () => {
      const withLogo = meta();
      withLogo.logoAvailable = true;
      const opt = borderOptionsFor(BorderPreset.Original);
      opt.showBrandLogo = true;
      const l = computeBorderLayout(3000, 2000, opt, withLogo);
      expect(l.logo).assertFalse();
      expect(l.canvasH).assertEqual(2000);
    });

    it('竖拍照片的边距按短边（宽）计算', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Blur);
      const l = computeBorderLayout(2000, 3000, opt, meta());
      expect(Math.abs(l.margin - 2000 * opt.marginRatio) < 0.001).assertTrue();
      expect(l.canvasH > l.canvasW).assertTrue();
    });
  });
}
