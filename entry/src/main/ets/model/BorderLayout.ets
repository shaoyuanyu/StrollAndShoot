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
/** 品牌 Logo 的盒子高度 / 与说明文字的上间距（相对照片短边）。 */
const LOGO_RATIO = 0.042;
const LOGO_GAP_RATIO = 0.018;
/** Logo 盒子宽度上限：避免超宽字号把 Logo 拉到整行。 */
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
  /** 品牌 Logo：说明文字下方独立一行，盒子高度固定，宽度按素材比例收。 */
  logo: boolean = false;
  logoTop: number = 0;
  logoBoxH: number = 0;
  logoBoxW: number = 0;
  logoAnchorX: number = 0;
  logoAlign: BorderAlign = BorderAlign.Left;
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

function makeRows(opt: BorderOptions, meta: BorderPhotoMeta,
  titleSize: number, metaSize: number): BorderTextRow[] {
  const rows: BorderTextRow[] = [];
  if (opt.showModel && meta.model !== '') {
    rows.push(new BorderTextRow(meta.model, titleSize, '600', 1.35));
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
 */
export function computeBorderLayout(photoW: number, photoH: number,
  opt: BorderOptions, meta: BorderPhotoMeta): BorderLayout {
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

  if (layout.split) {
    // 机型单独一栏；参数与日期放右栏。没有机型时右栏独占。
    const modelRow: BorderTextRow[] = [];
    const infoRows: BorderTextRow[] = [];
    for (let i = 0; i < allRows.length; i++) {
      if (i === 0 && opt.showModel && meta.model !== '') {
        modelRow.push(allRows[i]);
      } else {
        infoRows.push(allRows[i]);
      }
    }
    layout.leftRows = opt.showModel ? modelRow : [];
    layout.rightRows = infoRows;
  } else {
    layout.leftRows = allRows;
    layout.rightRows = [];
  }

  const leftH = rowsHeight(layout.leftRows);
  const rightH = rowsHeight(layout.rightRows);
  const captionRowsH = Math.max(leftH, rightH);

  // 品牌 Logo 有素材才占位；没有说明文字时 Logo 也可以单独出现。
  const logoOn = opt.showBrandLogo && meta.logoAvailable;
  const logoBoxH = u * LOGO_RATIO * opt.textScale;
  const logoGap = u * LOGO_GAP_RATIO * opt.textScale;
  const logoBlockH = logoOn ? logoBoxH + (captionRowsH > 0 ? logoGap : 0) : 0;
  const contentH = captionRowsH + logoBlockH;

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
  layout.logo = logoOn;
  layout.logoBoxH = logoBoxH;
  layout.logoBoxW = Math.max(1, Math.min(safeW * LOGO_MAX_WIDTH_RATIO, safeW - pad * 2));
  layout.logoTop = layout.captionTop + captionRowsH + (captionRowsH > 0 ? logoGap : 0);
  layout.logoAnchorX = layout.split ? rightX : layout.stackAnchorX;
  layout.logoAlign = layout.split ? BorderAlign.Right : opt.align;
  return layout;
}
