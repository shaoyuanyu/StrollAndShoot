/**
 * 边框布局：把 BorderOptions 换算成画布 / 照片 / 文字区的几何。
 *
 * 纯逻辑、不碰 ArkUI 全局类型，因此可以在主机侧 Local Test 里直接跑
 * （绘制在 `services/BorderRenderer`，单位与字体处理见那里）。
 *
 * 所有几何量都以「照片像素」为单位，由照片短边派生；预览按可用区域等比
 * 缩小，导出按 1:1 使用同一份布局。
 */
import {
  BorderAlign,
  BorderOptions,
  BorderPhotoMeta,
  BorderPreset,
  BorderRatio,
  borderHasCaption,
  borderUsesBlur,
  borderUsesSplitCaption
} from './BorderSpec';

/** 机型行 / 参数行的基准字号（相对照片短边）。 */
export const TITLE_RATIO = 0.032;
export const META_RATIO = 0.024;
/** 说明文字与照片边缘的最小内缩（照片满幅时靠它撑出留白）。 */
const TEXT_PAD_RATIO = 0.03;
/** 画册样式：左右双栏的宽度分配。 */
const SPLIT_LEFT_RATIO = 0.56;
/** 品牌 Logo 高度 / 与说明文字的上间距 / 与机型的横向间距（相对照片短边）。 */
const LOGO_RATIO = 0.042;
/** 方形图标（尼康黄标、徕卡红标）按字标的 1.4 倍高：同高时会小得认不出来。 */
const LOGO_ICON_RATIO = 0.06;
const LOGO_GAP_RATIO = 0.026;
const LOGO_INLINE_GAP_RATIO = 0.02;
/** 单栏样式里 Logo 的最大宽度占比：再宽就缩等比例高度。 */
const LOGO_MAX_WIDTH_RATIO = 0.5;

/** 一行说明文字。 */
export class BorderTextRow {
  text: string = '';
  size: number = 0;
  weight: string = '400';
  /** 行高倍数：标题比正文略紧。 */
  lineRatio: number = 1.5;
  constructor(text: string, size: number, weight: string, lineRatio: number) {
    this.text = text;
    this.size = size;
    this.weight = weight;
    this.lineRatio = lineRatio;
  }
}

/** 一次绘制所需的全部几何量（单位：照片像素）。 */
export class BorderLayout {
  canvasW: number = 0;
  canvasH: number = 0;
  photoX: number = 0;
  photoY: number = 0;
  photoW: number = 0;
  photoH: number = 0;
  radius: number = 0;
  margin: number = 0;
  captionTop: number = 0;
  /** 画册双栏：左栏（机型）与右栏（参数 / 日期）的锚点与可用宽度。 */
  split: boolean = false;
  leftX: number = 0;
  leftWidth: number = 0;
  rightX: number = 0;
  rightWidth: number = 0;
  leftRows: BorderTextRow[] = [];
  rightRows: BorderTextRow[] = [];
  /** 单栏样式（拍立得 / 背景模糊）：锚点、可用宽度与对齐。 */
  stackAnchorX: number = 0;
  stackWidth: number = 0;
  align: BorderAlign = BorderAlign.Left;
  /**
   * 品牌 Logo：双栏样式画在机型左侧（与机型同一行），单栏样式画在说明文字上方。
   * 宽高已按素材宽高比算好，绘制层直接按这个矩形贴图。
   */
  logo: boolean = false;
  logoX: number = 0;
  logoTop: number = 0;
  logoW: number = 0;
  logoH: number = 0;
  /** 说明文字的起始纵坐标：单栏时 Logo 占掉文字上方一行，文字要往下让。 */
  rowsTop: number = 0;
  /** 双栏左栏的锚点与可用宽度（Logo 在左时整体右移、变窄）。 */
  leftTextX: number = 0;
  leftTextWidth: number = 0;
  titleSize: number = 0;
  metaSize: number = 0;
}

function ratioValue(ratio: BorderRatio): number {
  if (ratio === BorderRatio.Square) {
    return 1;
  }
  if (ratio === BorderRatio.Portrait45) {
    return 4 / 5;
  }
  if (ratio === BorderRatio.Wide169) {
    return 16 / 9;
  }
  return 0;
}

/** 解析 `#RRGGBB`；异常值按白色处理。 */
export function parseHexColor(hex: string): number[] {
  if (hex.length !== 7 || hex.charAt(0) !== '#') {
    return [255, 255, 255];
  }
  const r = parseInt(hex.substring(1, 3), 16);
  const g = parseInt(hex.substring(3, 5), 16);
  const b = parseInt(hex.substring(5, 7), 16);
  if (isNaN(r) || isNaN(g) || isNaN(b)) {
    return [255, 255, 255];
  }
  return [r, g, b];
}

/** 说明文字颜色：模糊底与深色底用浅色字，浅色底用深色字。 */
export function borderTextColor(opt: BorderOptions): string {
  if (borderUsesBlur(opt)) {
    return '#FFFFFF';
  }
  const rgb = parseHexColor(opt.backgroundColor);
  const luma = (0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2]) / 255;
  return luma > 0.55 ? '#1B1C1E' : '#F4F5F7';
}

/**
 * 说明文字里的标题：品牌名与机型分别开关，拼成一行（`Nikon Z8`）。
 * 两段都关或都为空时不产生标题行。
 */
export function borderCaptionTitle(opt: BorderOptions, meta: BorderPhotoMeta): string {
  const parts: string[] = [];
  if (opt.showBrandName && meta.brandName !== '') {
    parts.push(meta.brandName);
  }
  if (opt.showModel && meta.modelName !== '') {
    parts.push(meta.modelName);
  }
  return parts.join(' ');
}

function makeRows(opt: BorderOptions, meta: BorderPhotoMeta,
  titleSize: number, metaSize: number): BorderTextRow[] {
  const rows: BorderTextRow[] = [];
  const title = borderCaptionTitle(opt, meta);
  if (title !== '') {
    rows.push(new BorderTextRow(title, titleSize, '600', 1.35));
  }
  if (opt.showParams && meta.params !== '') {
    rows.push(new BorderTextRow(meta.params, metaSize, '400', 1.5));
  }
  if (opt.showDate && meta.date !== '') {
    rows.push(new BorderTextRow(meta.date, metaSize, '400', 1.5));
  }
  return rows;
}

function rowsHeight(rows: BorderTextRow[]): number {
  let h = 0;
  for (let i = 0; i < rows.length; i++) {
    h += rows[i].size * rows[i].lineRatio;
  }
  return h;
}

/**
 * 计算画布与照片的几何。
 *
 * @param photoW 已按 EXIF 方向摆正后的照片宽（像素）
 * @param photoH 已按 EXIF 方向摆正后的照片高（像素）
 * @param logoAspect 品牌 Logo 的宽高比（宽 / 高）；0 表示还没取到素材，
 *                   此时不占位，页面取到 Logo 后会带着比例重算一次
 */
export function computeBorderLayout(photoW: number, photoH: number,
  opt: BorderOptions, meta: BorderPhotoMeta, logoAspect: number = 0): BorderLayout {
  const layout = new BorderLayout();
  const safeW = Math.max(1, Math.round(photoW));
  const safeH = Math.max(1, Math.round(photoH));
  const u = Math.min(safeW, safeH);

  layout.titleSize = u * TITLE_RATIO * opt.textScale;
  layout.metaSize = u * META_RATIO * opt.textScale;
  layout.radius = Math.min(u * opt.radiusRatio, u / 2);
  layout.margin = u * opt.marginRatio;
  layout.split = borderUsesSplitCaption(opt);
  layout.align = opt.align;

  if (opt.preset === BorderPreset.Original) {
    layout.canvasW = safeW;
    layout.canvasH = safeH;
    layout.photoW = safeW;
    layout.photoH = safeH;
    layout.leftWidth = safeW;
    layout.rightWidth = safeW;
    layout.stackWidth = safeW;
    return layout;
  }

  const margin = layout.margin;
  const pad = Math.max(margin, u * TEXT_PAD_RATIO);
  const allRows = borderHasCaption(opt) ? makeRows(opt, meta, layout.titleSize, layout.metaSize) : [];

  const titleText = borderCaptionTitle(opt, meta);
  if (layout.split) {
    // 标题（品牌名 + 机型）单独一栏；参数与日期放右栏。没有标题时右栏独占。
    const titleRows: BorderTextRow[] = [];
    const infoRows: BorderTextRow[] = [];
    for (let i = 0; i < allRows.length; i++) {
      if (i === 0 && titleText !== '') {
        titleRows.push(allRows[i]);
      } else {
        infoRows.push(allRows[i]);
      }
    }
    layout.leftRows = titleRows;
    layout.rightRows = infoRows;
  } else {
    layout.leftRows = allRows;
    layout.rightRows = [];
  }

  const leftH = rowsHeight(layout.leftRows);
  const rightH = rowsHeight(layout.rightRows);

  // 品牌 Logo：有素材（拿得到宽高比）才占位；没有说明文字时 Logo 也可以单独出现。
  const logoOn = opt.showBrandLogo && meta.logoAvailable && logoAspect > 0;
  const logoGap = u * LOGO_GAP_RATIO * opt.textScale;
  const logoInlineGap = u * LOGO_INLINE_GAP_RATIO * opt.textScale;
  // 双栏时 Logo 与标题同一行：行高就是标题那一行的高度
  const titleRowH = layout.leftRows.length > 0
    ? layout.leftRows[0].size * layout.leftRows[0].lineRatio : 0;
  let logoH = (logoAspect > 0 && logoAspect <= 1.3 ? u * LOGO_ICON_RATIO : u * LOGO_RATIO)
    * opt.textScale;
  let logoW = 0;
  if (logoOn) {
    if (layout.split) {
      if (titleRowH > 0) {
        // 双栏：与机型同一行。字标与行高齐平；方形图标允许比字行高 1.6 倍，
        // 否则同高时会小得认不出来（右侧通常还有参数/日期行，画布不会变高）。
        logoH = logoAspect <= 1.3
          ? Math.min(logoH, titleRowH * 1.6)
          : Math.min(logoH, titleRowH);
      }
      const maxW = safeW * SPLIT_LEFT_RATIO * 0.45;
      logoW = logoH * logoAspect;
      if (logoW > maxW) {
        logoW = maxW;
        logoH = logoW / logoAspect;
      }
    } else {
      const maxW = Math.min(safeW * LOGO_MAX_WIDTH_RATIO, safeW - pad * 2);
      logoW = Math.min(logoH * logoAspect, maxW);
      logoH = logoW / logoAspect;
    }
  }

  let contentH = 0;
  if (layout.split) {
    // 双栏：Logo 在左栏里与机型并排，左栏高度取两者较高者
    const leftColumnH = Math.max(leftH, logoOn ? logoH : 0);
    contentH = Math.max(leftColumnH, rightH);
  } else {
    contentH = leftH + (logoOn ? logoH + (leftH > 0 ? logoGap : 0) : 0);
  }

  let captionGap = 0;
  let bottomPad = margin;
  if (contentH > 0) {
    if (opt.preset === BorderPreset.Polaroid) {
      // 拍立得：文字落在宽底边里偏下的位置，而不是紧贴照片。
      captionGap = margin > 0 ? margin * 1.2 : u * 0.05;
      bottomPad = margin > 0 ? margin * 0.7 : u * 0.03;
    } else {
      captionGap = margin > 0 ? margin * 0.6 : u * 0.03;
      bottomPad = margin > 0 ? margin : u * 0.032;
    }
  }
  const captionH = contentH > 0 ? captionGap + contentH + bottomPad : margin;

  layout.photoX = margin;
  layout.photoY = margin;
  layout.photoW = safeW;
  layout.photoH = safeH;
  layout.captionTop = margin + safeH + captionGap;

  let canvasW = safeW + margin * 2;
  let canvasH = safeH + margin + captionH;

  // 固定比例：保持内容完整，把差额补到较「短」的那一边。
  const r = ratioValue(opt.ratio);
  if (r > 0) {
    if (canvasW / canvasH > r) {
      canvasH = canvasW / r;
    } else {
      canvasW = canvasH * r;
    }
  }

  layout.canvasW = Math.round(canvasW);
  layout.canvasH = Math.round(canvasH);
  // 补边后照片保持居中；纵向仍贴住上边距，多出来的空间落在说明文字下方。
  layout.photoX = Math.round((layout.canvasW - safeW) / 2);

  const leftX = layout.photoX + pad;
  const rightX = layout.photoX + safeW - pad;
  layout.leftX = leftX;
  layout.rightX = rightX;
  layout.leftWidth = Math.max(1, safeW * SPLIT_LEFT_RATIO - pad);
  layout.rightWidth = Math.max(1, safeW * (1 - SPLIT_LEFT_RATIO) - pad);
  layout.stackWidth = Math.max(1, safeW - pad * 2);
  if (layout.align === BorderAlign.Center) {
    layout.stackAnchorX = layout.photoX + safeW / 2;
  } else if (layout.align === BorderAlign.Right) {
    layout.stackAnchorX = rightX;
  } else {
    layout.stackAnchorX = leftX;
  }
  layout.rowsTop = layout.captionTop;
  layout.leftTextX = leftX;
  layout.leftTextWidth = layout.leftWidth;
  if (logoOn) {
    layout.logo = true;
    layout.logoW = logoW;
    layout.logoH = logoH;
    if (layout.split) {
      // 双栏：Logo 贴在左栏最左侧，机型整体右移，与 Logo 垂直居中对齐
      layout.logoX = leftX;
      layout.logoTop = layout.captionTop + (titleRowH > 0 ? (titleRowH - logoH) / 2 : 0);
      layout.leftTextX = leftX + logoW + logoInlineGap;
      layout.leftTextWidth = Math.max(1, layout.leftWidth - logoW - logoInlineGap);
    } else {
      // 单栏：Logo 在说明文字上方，水平对齐跟随对齐方式
      layout.logoTop = layout.captionTop;
      if (layout.align === BorderAlign.Center) {
        layout.logoX = layout.photoX + safeW / 2 - logoW / 2;
      } else if (layout.align === BorderAlign.Right) {
        layout.logoX = rightX - logoW;
      } else {
        layout.logoX = leftX;
      }
      layout.rowsTop = layout.captionTop + logoH + (leftH > 0 ? logoGap : 0);
    }
  }
  return layout;
}
