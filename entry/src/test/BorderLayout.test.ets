import { describe, it, expect } from '@ohos/hypium';
import {
  BorderAlign,
  BorderOptions,
  BorderPhotoMeta,
  BorderPreset,
  borderOptionsFor,
  borderUsesSplitCaption
} from '../main/ets/model/BorderSpec';
import {
  BorderLayout,
  BorderTextRow,
  BorderTone,
  borderFocalMm,
  borderTextColor,
  buildParamRow,
  computeBorderLayout,
  estimateTextWidth
} from '../main/ets/model/BorderLayout';

/** 构造带说明文字的元数据：一台佳能 APS-C 机身拍的 40mm 照片。 */
function meta(): BorderPhotoMeta {
  const m = new BorderPhotoMeta();
  m.brandName = 'Canon';
  m.modelName = 'EOS 700D';
  m.model = 'Canon EOS 700D';
  m.params = '40mm f/8 1/20s ISO 800';
  m.date = '2017-05-25 15:33';
  m.location = '广州';
  m.photographer = '张三';
  m.baseName = 'IMG_1006';
  return m;
}

/** 横向 3:2 照片（3000×2000），短边 2000。 */
function layoutOf(opt: BorderOptions, m: BorderPhotoMeta, logoAspect: number = 0): BorderLayout {
  return computeBorderLayout(3000, 2000, opt, m, logoAspect);
}

function landscape(): BorderLayout {
  return layoutOf(borderOptionsFor(BorderPreset.Album), meta());
}

function allOff(): BorderOptions {
  const opt = borderOptionsFor(BorderPreset.Album);
  opt.showModel = false;
  opt.showBrandName = false;
  opt.showParams = false;
  opt.showDate = false;
  opt.showLocation = false;
  opt.showPhotographer = false;
  opt.showBrandLogo = false;
  return opt;
}

export default function borderLayoutTest() {
  describe('BorderLayout', () => {
    it('画册：照片满幅，底部信息带', 0, () => {
      const l = landscape();
      // 边距默认 0：画布与照片同宽，只在底部多加信息带
      expect(l.canvasW).assertEqual(3000);
      expect(l.photoX).assertEqual(0);
      expect(l.photoY).assertEqual(0);
      expect(l.photoW).assertEqual(3000);
      expect(l.photoH).assertEqual(2000);
      // 文字块顶边 = 照片底边 + 0.045 × 短边
      expect(l.captionTop).assertClose(2090, 0.001);
      // 上下留白对称：0.045 短边的间距 + 两行文字 + 0.045 短边的底边
      expect(l.canvasH).assertEqual(2316);
      expect(l.canvasH - 2000 - (l.captionTop - 2000) - 2000 * 0.045).assertClose(135.72, 0.01);
    });

    it('画册：机型在左栏，参数在右栏，两栏共用一条基线', 0, () => {
      const l = landscape();
      expect(l.split).assertTrue();
      expect(l.lines.length).assertEqual(2);
      const first = l.lines[0];
      const second = l.lines[1];
      expect(first.left !== null).assertTrue();
      expect(first.right !== null).assertTrue();
      if (first.left === null || first.right === null || second.left === null || second.right === null) {
        return;
      }
      // 品牌名默认关：标题只显示机型
      expect(first.left.text).assertEqual('EOS 700D');
      expect(first.left.weight).assertEqual('700');
      expect(first.right.text).assertEqual('40mm (64mm) · f/8 · 1/20s · ISO 800');
      // 左栏字号大、右栏字号小，但落在同一条基线上
      expect(first.left.size).assertClose(72, 0.001);
      expect(first.right.size).assertClose(49, 0.001);
      expect(first.size).assertClose(72, 0.001);
      expect(first.baseline).assertClose(2090 + 72 * 0.8, 0.001);
      expect(second.left.text).assertEqual('张三');
      // 位置前面带定位针，所以和日期之间是空隙而不是分隔点
      expect(second.right.text).assertEqual('2017.05.25 15:33  广州');
      expect(second.right.segments.length).assertEqual(3);
      expect(second.right.segments[0].tone).assertEqual(BorderTone.Secondary);
      expect(second.right.segments[2].text).assertEqual('广州');
      expect(second.right.segments[2].icon).assertEqual('pin');
      expect(second.right.tracking).assertClose(0.02, 0.0001);
      expect(second.baseline).assertClose(first.baseline + 42 * 1.6, 0.001);
      expect(l.leftX).assertEqual(100);
      expect(l.rightX).assertEqual(2900);
    });

    it('参数行：一整行只用主色、一种字重（含等效焦距与分隔点）', 0, () => {
      const l = landscape();
      const row = l.lines[0].right;
      expect(row !== null).assertTrue();
      if (row === null) {
        return;
      }
      // 40mm | (64mm) | · | f/8 | · | 1/20s | · | ISO 800
      expect(row.segments.length).assertEqual(8);
      expect(row.segments[0].text).assertEqual('40mm');
      expect(row.segments[1].text).assertEqual(' (64mm)');
      expect(row.segments[2].text).assertEqual(' · ');
      expect(row.segments[7].text).assertEqual('ISO 800');
      // 行内不做深浅：每一段都是主色、500
      for (let i = 0; i < row.segments.length; i++) {
        expect(row.segments[i].tone).assertEqual(BorderTone.Primary);
        expect(row.segments[i].weight).assertEqual('500');
      }
      expect(row.tracking).assertClose(0.012, 0.0001);
    });

    it('等效焦距：佳能 APS-C 1.6×，全画幅与没认出来的机型不写', 0, () => {
      const apsc = landscape();
      expect(apsc.focalEq).assertEqual(64);

      const ff = meta();
      ff.modelName = 'EOS R5';
      ff.model = 'Canon EOS R5';
      const full = layoutOf(borderOptionsFor(BorderPreset.Album), ff);
      expect(full.focalEq).assertEqual(0);
      expect(full.lines[0].right !== null).assertTrue();
      if (full.lines[0].right !== null) {
        expect(full.lines[0].right.text).assertEqual('40mm · f/8 · 1/20s · ISO 800');
      }

      // 品牌与型号都认不出来（也没有 EXIF 等效值、没有传感器宽度）：不写等效焦距
      const unknown = meta();
      unknown.brandName = '';
      unknown.modelName = 'ZX-9';
      unknown.model = 'ZX-9';
      expect(layoutOf(borderOptionsFor(BorderPreset.Album), unknown).focalEq).assertEqual(0);

      const off = borderOptionsFor(BorderPreset.Album);
      off.showFocalEq = false;
      expect(layoutOf(off, meta()).focalEq).assertEqual(0);

      const none = borderOptionsFor(BorderPreset.Album);
      none.formatKey = 'none';
      expect(layoutOf(none, meta()).focalEq).assertEqual(0);

      const manual = borderOptionsFor(BorderPreset.Album);
      manual.formatKey = 'm43';
      expect(layoutOf(manual, meta()).focalEq).assertEqual(80);

      // 相机自己写了 35mm 等效值（索尼 NEX-5N：55mm → 82mm）
      const sony = meta();
      sony.brandName = 'Sony';
      sony.modelName = 'NEX-5N';
      sony.params = '55mm f/10 1/100s ISO 2000';
      sony.focal35 = 82;
      expect(layoutOf(borderOptionsFor(BorderPreset.Album), sony).focalEq).assertEqual(82);
    });

    it('位置与日期各自开关', 0, () => {
      const noLocation = borderOptionsFor(BorderPreset.Album);
      noLocation.showLocation = false;
      let l = layoutOf(noLocation, meta());
      expect(l.lines.length).assertEqual(2);
      expect(l.lines[1].right !== null).assertTrue();
      if (l.lines[1].right !== null) {
        expect(l.lines[1].right.text).assertEqual('2017.05.25 15:33');
        expect(l.lines[1].right.tone).assertEqual(BorderTone.Secondary);
      }

      const noDate = borderOptionsFor(BorderPreset.Album);
      noDate.showDate = false;
      l = layoutOf(noDate, meta());
      if (l.lines[1].right !== null) {
        expect(l.lines[1].right.text).assertEqual('广州');
        expect(l.lines[1].right.segments.length).assertEqual(1);
        expect(l.lines[1].right.segments[0].icon).assertEqual('pin');
      }

      // 日期与位置都关、拍摄人也关：第 2 行整个消失
      const none = borderOptionsFor(BorderPreset.Album);
      none.showDate = false;
      none.showLocation = false;
      none.showPhotographer = false;
      l = layoutOf(none, meta());
      expect(l.lines.length).assertEqual(1);
    });

    it('品牌名与机型分开开关', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Album);
      let l = layoutOf(opt, meta());
      expect(l.lines[0].left !== null).assertTrue();
      if (l.lines[0].left !== null) {
        expect(l.lines[0].left.text).assertEqual('EOS 700D');
      }

      opt.showBrandName = true;
      l = layoutOf(opt, meta());
      if (l.lines[0].left !== null) {
        expect(l.lines[0].left.text).assertEqual('Canon EOS 700D');
        // 整行一种字重：品牌名与机型都是 700
        expect(l.lines[0].left.weight).assertEqual('700');
        expect(l.lines[0].left.tone).assertEqual(BorderTone.Primary);
        expect(l.lines[0].left.tracking).assertClose(0.04, 0.0001);
      }

      opt.showModel = false;
      l = layoutOf(opt, meta());
      if (l.lines[0].left !== null) {
        expect(l.lines[0].left.text).assertEqual('Canon');
      }

      opt.showBrandName = false;
      l = layoutOf(opt, meta());
      expect(l.lines[0].left === null).assertTrue();
    });

    it('拍摄人：设置姓名且开关打开时在左栏第 2 行，没姓名不占行', 0, () => {
      const l = landscape();
      expect(l.lines[1].left !== null).assertTrue();
      if (l.lines[1].left !== null) {
        expect(l.lines[1].left.text).assertEqual('张三');
        expect(l.lines[1].left.tone).assertEqual(BorderTone.Secondary);
      }

      const off = borderOptionsFor(BorderPreset.Album);
      off.showPhotographer = false;
      const without = layoutOf(off, meta());
      expect(without.lines[1].left === null).assertTrue();

      // 没设置姓名时，开关是开的也不补空行
      const plain = borderOptionsFor(BorderPreset.Album);
      expect(plain.showPhotographer).assertTrue();
      const nameless = meta();
      nameless.photographer = '';
      const none = layoutOf(plain, nameless);
      expect(none.lines[1].left === null).assertTrue();
      // 右栏还有日期 · 位置，第 2 行仍然存在
      expect(none.lines.length).assertEqual(2);
    });

    it('说明文字全关时不再留信息带', 0, () => {
      const l = layoutOf(allOff(), meta());
      expect(l.lines.length).assertEqual(0);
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

    it('预设不区分底色：画册 / 卡片 / 拍立得 / 模糊都从同一个默认底色出发', 0, () => {
      expect(borderOptionsFor(BorderPreset.Album).backgroundColor).assertEqual('#FFFFFF');
      expect(borderOptionsFor(BorderPreset.Card).backgroundColor).assertEqual('#FFFFFF');
      expect(borderOptionsFor(BorderPreset.Polaroid).backgroundColor).assertEqual('#FFFFFF');
      expect(borderOptionsFor(BorderPreset.Blur).backgroundColor).assertEqual('#FFFFFF');
    });

    it('画册与卡片是左右双栏，拍立得 / 模糊单栏', 0, () => {
      expect(borderUsesSplitCaption(borderOptionsFor(BorderPreset.Album))).assertTrue();
      expect(borderUsesSplitCaption(borderOptionsFor(BorderPreset.Card))).assertTrue();
      expect(borderUsesSplitCaption(borderOptionsFor(BorderPreset.Polaroid))).assertFalse();
      expect(borderUsesSplitCaption(borderOptionsFor(BorderPreset.Blur))).assertFalse();
      expect(borderUsesSplitCaption(borderOptionsFor(BorderPreset.Original))).assertFalse();
    });

    it('背景模糊：照片四周留边、带圆角与投影，白字带一层柔和投影', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Blur);
      const l = layoutOf(opt, meta());
      const margin = 2000 * opt.marginRatio;
      expect(Math.abs(l.margin - margin) < 0.001).assertTrue();
      expect(l.photoX > 0).assertTrue();
      expect(l.photoY > 0).assertTrue();
      // 照片居中，左右留边相等
      expect(Math.abs(l.photoX - (l.canvasW - 3000 - l.photoX)) <= 1).assertTrue();
      expect(l.radius > 0).assertTrue();
      expect(opt.shadow).assertTrue();
      expect(l.split).assertFalse();
      expect(l.textShadow).assertTrue();
      expect(l.textShadowBlur > 0).assertTrue();
      // 单栏四行：机型 / 参数 / 日期 · 位置 / 拍摄人
      expect(l.lines.length).assertEqual(4);
      for (let i = 0; i < l.lines.length; i++) {
        expect(l.lines[i].right === null).assertTrue();
        expect(l.lines[i].left !== null).assertTrue();
      }
    });

    it('卡片：画册的双栏版式 + 四周留边、圆角与投影', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Card);
      expect(opt.marginRatio).assertEqual(0.05);
      expect(opt.radiusRatio).assertEqual(0.02);
      expect(opt.shadow).assertTrue();
      const l = layoutOf(opt, meta());
      expect(l.split).assertTrue();
      expect(Math.abs(l.margin - 2000 * 0.05) < 0.001).assertTrue();
      expect(l.photoX).assertEqual(100);
      expect(l.photoY).assertEqual(100);
      expect(l.radius).assertClose(40, 0.001);
      expect(l.canvasW).assertEqual(3200);
      // 与画册同一套两栏文字：左机型、右参数，第 2 行左拍摄人、右日期 · 位置
      expect(l.lines.length).assertEqual(2);
      if (l.lines[0].left !== null && l.lines[0].right !== null) {
        expect(l.lines[0].left.text).assertEqual('EOS 700D');
        expect(l.lines[0].right.text).assertEqual('40mm (64mm) · f/8 · 1/20s · ISO 800');
      }
      // 文字内缩跟着边距走（pad = max(margin, 0.05u)）
      expect(l.leftX).assertEqual(200);
      expect(l.rightX).assertEqual(3000);
      // 留边 + 文字块 + 底边：比满幅的画册高
      expect(l.canvasH > landscape().canvasH).assertTrue();
    });

    it('拍立得：底边比照片更宽，文字居中', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Polaroid);
      const l = layoutOf(opt, meta());
      expect(l.canvasW > 3000).assertTrue();
      // 底部留白 = 画布高 - 照片高 - 上边距，应明显大于上边距
      const bottom = l.canvasH - l.photoY - l.photoH;
      expect(bottom > l.margin).assertTrue();
      expect(l.align).assertEqual(BorderAlign.Center);
      expect(Math.abs(l.stackAnchorX - (l.photoX + 1500)) < 0.001).assertTrue();
    });

    it('单栏：Logo 与机型排在同一行，整组按对齐方式居中', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Polaroid);
      const m = meta();
      m.logoAvailable = true;
      const l = layoutOf(opt, m, 3.6);
      expect(l.logo).assertTrue();
      const title = l.lines[0].left;
      expect(title !== null).assertTrue();
      if (title === null) {
        return;
      }
      expect(title.indent).assertClose(l.logoW + 2000 * 0.022, 0.001);
      // 整组（Logo + 机型）的中线 = 照片中线
      const total = title.indent + estimateTextWidth(title);
      expect(Math.abs((l.logoX + total / 2) - l.stackAnchorX) < 1).assertTrue();
      // Logo 与机型的视觉中线对齐（大写字母高度的一半处），字标再略微下沉
      expect(Math.abs((l.logoTop + l.logoH / 2) - (l.lines[0].baseline - 72 * 0.36 + 72 * 0.06)) < 1)
        .assertTrue();
      // 字标高度收到机型字号的 0.66 倍
      expect(Math.abs(l.logoH - 72 * 0.66) < 0.01).assertTrue();

      opt.align = BorderAlign.Left;
      const left = layoutOf(opt, m, 3.6);
      expect(left.logoX).assertEqual(left.stackAnchorX);
      opt.align = BorderAlign.Right;
      const right = layoutOf(opt, m, 3.6);
      const rightTitle = right.lines[0].left;
      expect(rightTitle !== null).assertTrue();
      if (rightTitle !== null) {
        expect(Math.abs(right.logoX + rightTitle.indent + estimateTextWidth(rightTitle) - right.stackAnchorX) < 1)
          .assertTrue();
      }
    });

    it('单栏：没有机型时 Logo 单独占一行，文字往下让', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Polaroid);
      opt.showModel = false;
      const m = meta();
      m.logoAvailable = true;
      const l = layoutOf(opt, m, 3.6);
      expect(l.logo).assertTrue();
      expect(l.logoTop).assertEqual(l.captionTop);
      expect(l.lines[0].left !== null).assertTrue();
      if (l.lines[0].left !== null) {
        expect(l.lines[0].left.text).assertEqual('40mm (64mm) · f/8 · 1/20s · ISO 800');
        expect(l.lines[0].baseline > l.logoTop + l.logoH).assertTrue();
      }
      expect(Math.abs((l.logoX + l.logoW / 2) - (l.photoX + 1500)) < 1).assertTrue();
    });

    it('字号随倍数缩放', 0, () => {
      const a = landscape();
      const bigger = borderOptionsFor(BorderPreset.Album);
      bigger.textScale = 2;
      const b = layoutOf(bigger, meta());
      expect(Math.abs(b.titleSize - a.titleSize * 2) < 0.001).assertTrue();
      expect(Math.abs(b.paramSize - a.paramSize * 2) < 0.001).assertTrue();
      expect(Math.abs(b.metaSize - a.metaSize * 2) < 0.001).assertTrue();
      expect(b.canvasH > a.canvasH).assertTrue();
    });

    it('原图样式不产生任何留白，也不画 Logo', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Original);
      opt.showBrandLogo = true;
      const m = meta();
      m.logoAvailable = true;
      const l = layoutOf(opt, m, 3.6);
      expect(l.canvasW).assertEqual(3000);
      expect(l.canvasH).assertEqual(2000);
      expect(l.radius).assertEqual(0);
      expect(l.lines.length).assertEqual(0);
      expect(l.logo).assertFalse();
    });

    it('双栏样式：Logo 在机型左侧，机型整体右移并与 Logo 视觉中线对齐', 0, () => {
      const m = meta();
      m.logoAvailable = true;
      const l = layoutOf(borderOptionsFor(BorderPreset.Album), m, 3.6);
      expect(l.logo).assertTrue();
      expect(l.logoW > 0).assertTrue();
      expect(l.logoX).assertEqual(l.leftX);
      // 文字起始点 = Logo 右缘 + 间距（LOGO_INLINE_GAP_RATIO = 0.022）
      const gap = 2000 * 0.022;
      expect(Math.abs(l.leftTextX - (l.logoX + l.logoW + gap)) < 1).assertTrue();
      expect(l.leftTextWidth < l.leftWidth).assertTrue();
      // 与机型那一行垂直居中对齐，字标再略微下沉
      expect(Math.abs((l.logoTop + l.logoH / 2) - (l.lines[0].baseline - 72 * 0.36 + 72 * 0.06)) < 1)
        .assertTrue();
      // 文字仍从说明带顶部开始
      expect(l.lines[0].baseline).assertClose(l.captionTop + 72 * 0.8, 0.001);
      // 画布高度不因为加了 Logo 而变
      expect(l.canvasH).assertEqual(landscape().canvasH);
    });

    it('双栏：只有 Logo（机型与参数都关）时也留一行给它', 0, () => {
      const opt = allOff();
      opt.showBrandLogo = true;
      const m = meta();
      m.logoAvailable = true;
      const l = layoutOf(opt, m, 3.6);
      expect(l.lines.length).assertEqual(1);
      expect(l.lines[0].left !== null).assertTrue();
      if (l.lines[0].left !== null) {
        expect(l.lines[0].left.text).assertEqual('');
      }
      expect(l.logo).assertTrue();
      expect(l.canvasH > 2000).assertTrue();
    });

    it('拿不到 Logo 宽高比 / 没有素材 / 关掉开关时不占位', 0, () => {
      const withLogo = meta();
      withLogo.logoAvailable = true;
      const noAspect = layoutOf(borderOptionsFor(BorderPreset.Album), withLogo, 0);
      expect(noAspect.logo).assertFalse();

      const noAsset = meta();
      noAsset.logoAvailable = false;
      const a = layoutOf(borderOptionsFor(BorderPreset.Album), noAsset, 3.6);
      expect(a.logo).assertFalse();
      expect(a.canvasH).assertEqual(landscape().canvasH);

      const off = borderOptionsFor(BorderPreset.Album);
      off.showBrandLogo = false;
      const b = layoutOf(off, withLogo, 3.6);
      expect(b.logo).assertFalse();
      expect(b.canvasH).assertEqual(landscape().canvasH);
    });

    it('右栏宽度随左栏内容收缩：机型名越长，参数行可用的宽度越小', 0, () => {
      const short = meta();
      short.modelName = 'R5';
      const long = meta();
      long.modelName = 'EOS-1D X Mark III';
      const a = layoutOf(borderOptionsFor(BorderPreset.Album), short);
      const b = layoutOf(borderOptionsFor(BorderPreset.Album), long);
      expect(b.rightWidth < a.rightWidth).assertTrue();
      // 左栏最多吃掉一半，右栏至少留一半
      expect(b.leftWidth <= 1500).assertTrue();
      expect(a.rightWidth > 1400).assertTrue();
    });

    it('竖拍照片的边距按短边（宽）计算', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Blur);
      const l = computeBorderLayout(2000, 3000, opt, meta());
      expect(Math.abs(l.margin - 2000 * opt.marginRatio) < 0.001).assertTrue();
      expect(l.canvasH > l.canvasW).assertTrue();
    });

    it('buildParamRow：ISO64 / ISO 64 两种写法统一成 ISO 64', 0, () => {
      const old = buildParamRow('50mm f/1.8 1/1600s ISO64', 0, 49);
      expect(old.text).assertEqual('50mm · f/1.8 · 1/1600s · ISO 64');
      // 旧快照的 `ISO64`：照样归一成一段 `ISO 64`
      expect(old.segments[old.segments.length - 1].text).assertEqual('ISO 64');
      // 小数焦距与长曝光
      const slow = buildParamRow('24.5mm f/11 0.6s ISO 100', 0, 49);
      expect(slow.text).assertEqual('24.5mm · f/11 · 0.6s · ISO 100');
      expect(slow.segments[0].text).assertEqual('24.5mm');
      expect(slow.segments[slow.segments.length - 1].text).assertEqual('ISO 100');
      expect(buildParamRow('50mm f/1.8 1/1600s ISO 64', 75, 49).text)
        .assertEqual('50mm (75mm) · f/1.8 · 1/1600s · ISO 64');
      // 没有焦距：不会把第一项误当成焦距
      expect(buildParamRow('f/8 1/20s ISO 800', 64, 49).text).assertEqual('f/8 · 1/20s · ISO 800');
      expect(buildParamRow('', 0, 49).text).assertEqual('');
    });

    it('borderFocalMm：只认参数行开头的焦距', 0, () => {
      expect(borderFocalMm('50mm f/1.8')).assertEqual(50);
      expect(borderFocalMm('24.5mm f/1.8')).assertEqual(24.5);
      expect(borderFocalMm('f/8 1/20s ISO 800')).assertEqual(0);
      expect(borderFocalMm('')).assertEqual(0);
    });

    it('estimateTextWidth：按字符类别估宽，粗体略宽', 0, () => {
      const regular = new BorderTextRow('mm', 100, '400', BorderTone.Primary);
      const bold = new BorderTextRow('mm', 100, '700', BorderTone.Primary);
      expect(estimateTextWidth(regular)).assertClose(172, 0.01);
      expect(estimateTextWidth(bold)).assertClose(172 * 1.04, 0.01);
      // 数字比 m 窄
      expect(estimateTextWidth(new BorderTextRow('11', 100, '400', BorderTone.Primary)))
        .assertClose(114, 0.01);
    });
  });
}
