import { describe, it, expect } from '@ohos/hypium';
import {
  BorderAlign,
  BorderPhotoMeta,
  BorderPreset,
  borderOptionsFor,
  borderUsesSplitCaption
} from '../main/ets/model/BorderSpec';
import {
  BorderLayout,
  borderTextColor,
  computeBorderLayout
} from '../main/ets/model/BorderLayout';

/** 构造带说明文字的元数据，模拟一台有 EXIF 的相机。 */
function meta(): BorderPhotoMeta {
  const m = new BorderPhotoMeta();
  m.brandName = 'Nikon';
  m.modelName = 'Z 72';
  m.model = 'Nikon Z 72';
  m.params = '50mm f/1.8 1/1600s ISO64';
  m.date = '2026-01-10 15:56';
  m.baseName = 'DSC_1006';
  return m;
}

/** 横向 3:2 照片（3000×2000），短边 2000。 */
function landscape(): BorderLayout {
  return computeBorderLayout(3000, 2000, borderOptionsFor(BorderPreset.Album), meta());
}

export default function borderLayoutTest() {
  describe('BorderLayout', () => {
    it('画册：照片满幅，底部信息带', 0, () => {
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

    it('画册：机型在左栏，参数与日期在右栏', 0, () => {
      const l = landscape();
      expect(l.split).assertTrue();
      expect(l.leftRows.length).assertEqual(1);
      // 品牌名默认关：标题只显示机型
      expect(l.leftRows[0].text).assertEqual('Z 72');
      expect(l.rightRows.length).assertEqual(2);
      expect(l.rightRows[0].text).assertEqual('50mm f/1.8 1/1600s ISO64');
      expect(l.rightRows[1].text).assertEqual('2026-01-10 15:56');
      expect(l.leftX < l.rightX).assertTrue();
    });

    it('品牌名与机型分开开关', 0, () => {
      const m = meta();
      const opt = borderOptionsFor(BorderPreset.Album);
      let l = computeBorderLayout(3000, 2000, opt, m);
      expect(l.leftRows.length).assertEqual(1);
      expect(l.leftRows[0].text).assertEqual('Z 72');

      opt.showBrandName = true;
      l = computeBorderLayout(3000, 2000, opt, m);
      expect(l.leftRows[0].text).assertEqual('Nikon Z 72');

      opt.showModel = false;
      l = computeBorderLayout(3000, 2000, opt, m);
      expect(l.leftRows[0].text).assertEqual('Nikon');

      opt.showBrandName = false;
      l = computeBorderLayout(3000, 2000, opt, m);
      expect(l.leftRows.length).assertEqual(0);
    });

    it('拍摄人：设置姓名且开关打开时多一行署名，没姓名不占行', 0, () => {
      const named = meta();
      named.photographer = '张三';
      const opt = borderOptionsFor(BorderPreset.Album);
      // 双栏：左栏机型，右栏参数 / 日期 / 拍摄人
      const l = computeBorderLayout(3000, 2000, opt, named);
      expect(l.rightRows.length).assertEqual(3);
      expect(l.rightRows[2].text).assertEqual('张三');

      // 关掉开关，署名那一行消失
      opt.showPhotographer = false;
      const off = computeBorderLayout(3000, 2000, opt, meta());
      expect(off.rightRows.length).assertEqual(2);

      // 没设置姓名时，开关是开的也不补空行
      const plain = borderOptionsFor(BorderPreset.Album);
      expect(plain.showPhotographer).assertTrue();
      const none = computeBorderLayout(3000, 2000, plain, meta());
      expect(none.rightRows.length).assertEqual(2);
    });

    it('关掉某几行说明文字时对应行消失', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Album);
      opt.showParams = false;
      const l = computeBorderLayout(3000, 2000, opt, meta());
      expect(l.rightRows.length).assertEqual(1);
      expect(l.rightRows[0].text).assertEqual('2026-01-10 15:56');
    });

    it('说明文字全关时不再留信息带', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Album);
      opt.showModel = false;
      opt.showParams = false;
      opt.showDate = false;
      const l = computeBorderLayout(3000, 2000, opt, meta());
      expect(l.leftRows.length).assertEqual(0);
      expect(l.rightRows.length).assertEqual(0);
      expect(l.canvasH).assertEqual(2000);
    });

    it('浅底用深色字，深底用浅色字（底色由底色行决定，不跟样式走）', 0, () => {
      const light = borderOptionsFor(BorderPreset.Album);
      expect(light.backgroundColor).assertEqual('#FFFFFF');
      expect(borderTextColor(light)).assertEqual('#1B1C1E');

      const dark = borderOptionsFor(BorderPreset.Album);
      dark.backgroundColor = '#111111';
      expect(borderTextColor(dark)).assertEqual('#F4F5F7');

      // 模糊样式不看底色，恒为白字
      expect(borderTextColor(borderOptionsFor(BorderPreset.Blur))).assertEqual('#FFFFFF');
    });

    it('预设不区分底色：画册 / 拍立得 / 模糊都从同一个默认底色出发', 0, () => {
      expect(borderOptionsFor(BorderPreset.Album).backgroundColor).assertEqual('#FFFFFF');
      expect(borderOptionsFor(BorderPreset.Polaroid).backgroundColor).assertEqual('#FFFFFF');
      expect(borderOptionsFor(BorderPreset.Blur).backgroundColor).assertEqual('#FFFFFF');
    });

    it('只有画册样式是左右双栏，拍立得 / 模糊单栏', 0, () => {
      expect(borderUsesSplitCaption(borderOptionsFor(BorderPreset.Album))).assertTrue();
      expect(borderUsesSplitCaption(borderOptionsFor(BorderPreset.Polaroid))).assertFalse();
      expect(borderUsesSplitCaption(borderOptionsFor(BorderPreset.Blur))).assertFalse();
      expect(borderUsesSplitCaption(borderOptionsFor(BorderPreset.Original))).assertFalse();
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

    it('字号随倍数缩放', 0, () => {
      const base = borderOptionsFor(BorderPreset.Album);
      const a = computeBorderLayout(3000, 2000, base, meta());
      const bigger = borderOptionsFor(BorderPreset.Album);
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

    it('双栏样式：Logo 在机型左侧，机型整体右移', 0, () => {
      const withLogo = meta();
      withLogo.logoAvailable = true;
      const l = computeBorderLayout(3000, 2000, borderOptionsFor(BorderPreset.Album),
        withLogo, 3.62);
      expect(l.logo).assertTrue();
      expect(l.logoW > 0).assertTrue();
      expect(l.logoX).assertEqual(l.leftX);
      // 文字起始点 = Logo 右缘 + 间距（LOGO_INLINE_GAP_RATIO = 0.02）
      const gap = 2000 * 0.02;
      expect(Math.abs(l.leftTextX - (l.logoX + l.logoW + gap)) < 1).assertTrue();
      expect(l.leftTextWidth < l.leftWidth).assertTrue();
      // 与机型那一行垂直居中对齐
      const rowH = l.titleSize * 1.35;
      expect(Math.abs((l.logoTop + l.logoH / 2) - (l.captionTop + rowH / 2)) < 1).assertTrue();
      // 文字仍从说明带顶部开始
      expect(l.rowsTop).assertEqual(l.captionTop);
    });

    it('拿不到 Logo 宽高比时不占位', 0, () => {
      const withLogo = meta();
      withLogo.logoAvailable = true;
      const l = computeBorderLayout(3000, 2000, borderOptionsFor(BorderPreset.Polaroid),
        withLogo, 0);
      expect(l.logo).assertFalse();
      const plain = computeBorderLayout(3000, 2000, borderOptionsFor(BorderPreset.Polaroid),
        meta(), 0);
      expect(l.canvasH).assertEqual(plain.canvasH);
    });

    it('没有 Logo 素材或关掉开关时不占位', 0, () => {
      const noAsset = meta();
      noAsset.logoAvailable = false;
      const a = computeBorderLayout(3000, 2000, borderOptionsFor(BorderPreset.Album),
        noAsset, 3.62);
      expect(a.logo).assertFalse();
      expect(a.canvasH).assertEqual(landscape().canvasH);

      const off = meta();
      off.logoAvailable = true;
      const opt = borderOptionsFor(BorderPreset.Album);
      opt.showBrandLogo = false;
      const b = computeBorderLayout(3000, 2000, opt, off, 3.62);
      expect(b.logo).assertFalse();
      expect(b.canvasH).assertEqual(landscape().canvasH);
    });

    it('单栏样式：Logo 在说明文字上方，水平跟随对齐', 0, () => {
      const withLogo = meta();
      withLogo.logoAvailable = true;
      const opt = borderOptionsFor(BorderPreset.Polaroid);
      const l = computeBorderLayout(3000, 2000, opt, withLogo, 1);
      expect(l.logo).assertTrue();
      expect(l.logoTop).assertEqual(l.captionTop);
      expect(l.rowsTop >= l.logoTop + l.logoH).assertTrue();
      // 居中：Logo 中心 = 照片中心
      expect(Math.abs((l.logoX + l.logoW / 2) - (l.photoX + l.photoW / 2)) < 1).assertTrue();

      opt.align = BorderAlign.Left;
      const left = computeBorderLayout(3000, 2000, opt, withLogo, 1);
      expect(left.logoX).assertEqual(left.stackAnchorX);
    });

    it('原图样式不画 Logo', 0, () => {
      const withLogo = meta();
      withLogo.logoAvailable = true;
      const opt = borderOptionsFor(BorderPreset.Original);
      opt.showBrandLogo = true;
      const l = computeBorderLayout(3000, 2000, opt, withLogo, 3.62);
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
