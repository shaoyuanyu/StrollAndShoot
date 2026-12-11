/**
 * 边框布局：把 BorderOptions 换算成画布 / 照片 / 文字区的几何。
 *
 * 纯逻辑、不碰 ArkUI 全局类型，因此可以在主机侧 Local Test 里直接跑
 * （绘制在 `services/BorderRenderer`，单位与字体处理见那里）。
 *
 * 所有几何量都以「照片像素」为单位，由照片短边派生；预览按可用区域等比
 * 缩小，导出按 1:1 使用同一份布局。
 *
 * **文字按基线排版**：每一行记的是基线纵坐标而不是行顶，所以左右两栏字号不同
 * （左栏机型大、右栏参数小）时仍然落在同一条基线上；渲染层用
 * `textBaseline = 'alphabetic'`。
 *
 * **一行只用一种颜色**（2026-12-11 第三轮，用户反馈「混色很乱、可读性差」）：全图只有
 * 主色与次级色两级，层级靠字号和字重区分，不再靠一行里的深浅：
 *
 * - 机型：700 主色
 * - 参数（含等效焦距与分隔点）：500 主色
 * - 日期 · 位置、拍摄人：400 次级色；位置前带一枚定位针图标
 *
 * 中途试过「数字主色、单位变淡、等效焦距次级、分隔点更淡」的四级配色，实测读起来费劲，已回退。
 *
 * 画册样式的两栏是「左：品牌机型 + 拍摄人」「右：拍摄参数 + 日期 · 位置」，
 * 第一行左栏的机型与右栏的参数共用一条基线。拍立得 / 背景模糊是单栏：Logo 与机型排在
 * 同一行（整组按对齐方式居中 / 靠左 / 靠右），下面依次是参数、日期 · 位置、拍摄人。
 */
import {
  BorderAlign,
  BorderOptions,
  BorderPhotoMeta,
  BorderPreset,
  borderUsesBlur,
  borderUsesSplitCaption
} from './BorderSpec';
import { FocalInput, resolveFocalEquivalent } from '../utils/SensorFormat';

/** 字号（相对照片短边）：机型 / 参数 / 日期三级。 */
export const TITLE_RATIO = 0.036;
export const PARAM_RATIO = 0.0245;
export const META_RATIO = 0.021;
/** 说明文字与照片边缘的最小内缩（照片满幅时靠它撑出留白）。 */
const TEXT_PAD_RATIO = 0.05;
const TEXT_PAD_STACK_RATIO = 0.035;
/** 基线到行顶的距离（相对字号）。 */
const ASCENT_RATIO = 0.8;
/** 下一行基线到上一行基线的距离（相对下一行字号）。 */
const LINE_GAP_RATIO = 1.6;
/** 最后一行基线到文字块底边的距离（相对该行字号）。 */
const DESCENT_RATIO = 0.26;
/** 品牌 Logo 高度 / 与说明文字的上间距 / 与机型的横向间距（相对照片短边）。 */
const LOGO_RATIO = 0.042;
/** 方形图标（尼康黄标、徕卡红标）按字标的 1.33 倍高：同高时会小得认不出来。 */
const LOGO_ICON_RATIO = 0.056;
const LOGO_GAP_RATIO = 0.03;
const LOGO_INLINE_GAP_RATIO = 0.022;
/** 单栏样式里 Logo 的最大宽度占比：再宽就缩等比例高度。 */
const LOGO_MAX_WIDTH_RATIO = 0.5;
/** 双栏样式里 Logo 的最大宽度占比。 */
const LOGO_MAX_WIDTH_SPLIT_RATIO = 0.22;
/** 双栏：左栏最多占可用宽度的比例，右栏至少留一半给参数行。 */
const SPLIT_LEFT_MAX_RATIO = 0.5;
/** 双栏：两栏之间的最小间距（相对照片短边）。 */
const SPLIT_COLUMN_GAP_RATIO = 0.04;
/** 额外字距（相对字号）：机型略松、参数与日期一点点。 */
const TITLE_TRACKING = 0.04;
const PARAM_TRACKING = 0.012;
const META_TRACKING = 0.02;
/** 双栏里字标 Logo 的高度（相对机型字号）与下沉量：字标太大就会盖过机型。 */
const LOGO_WORDMARK_TITLE_RATIO = 0.66;
const LOGO_ICON_TITLE_RATIO = 1.0;
const LOGO_WORDMARK_SINK_RATIO = 0.06;

const WEIGHT_TITLE = '700';
const WEIGHT_PARAM = '500';
const WEIGHT_META = '400';

/** 文字的颜色层级：只有两级，一行只用其中一种。 */
export enum BorderTone {
  /** 主色：机型、拍摄参数。 */
  Primary = 'primary',
  /** 次级：日期、位置、拍摄人。 */
  Secondary = 'secondary'
}

/** 一行里的一段文字。 */
export class BorderTextSegment {
  text: string;
  tone: BorderTone;
  weight: string;
  /** 段首的图标：`pin` 是定位针（位置那一段用），空串表示没有。 */
  icon: string = '';

  constructor(text: string, tone: BorderTone, weight: string, icon: string = '') {
    this.text = text;
    this.tone = tone;
    this.weight = weight;
    this.icon = icon;
  }
}

/** 一行说明文字。 */
export class BorderTextRow {
  /** 整行文字（各段拼起来）。 */
  text: string = '';
  size: number = 0;
  weight: string = WEIGHT_META;
  tone: BorderTone = BorderTone.Primary;
  /** 行内分段；空数组表示整行只用 `text` / `tone` / `weight`。 */
  segments: BorderTextSegment[] = [];
  /** 额外字距（相对字号）。 */
  tracking: number = 0;
  /** 行首留给 Logo 的宽度（照片像素）；单栏样式里 Logo 与机型排在同一行。 */
  indent: number = 0;

  constructor(text: string, size: number, weight: string, tone: BorderTone, tracking: number = 0) {
    this.text = text;
    this.size = size;
    this.weight = weight;
    this.tone = tone;
    this.tracking = tracking;
  }

  /** 追加一段，`text` 同步拼上。 */
  add(text: string, tone: BorderTone, weight: string, icon: string = ''): BorderTextRow {
    this.segments.push(new BorderTextSegment(text, tone, weight, icon));
    this.text += text;
    return this;
  }
}

/** 一行基线：双栏样式左右各一段，单栏样式只有 `left`。 */
export class BorderLine {
  /** 基线纵坐标（照片像素）。 */
  baseline: number = 0;
  /** 这一行的字号（左右栏取较大者）。 */
  size: number = 0;
  left: BorderTextRow | null = null;
  right: BorderTextRow | null = null;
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
  /** 说明文字的各行（按基线）。 */
  lines: BorderLine[] = [];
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
  /** 双栏左栏文字的锚点与可用宽度（Logo 在左时整体右移、变窄）。 */
  leftTextX: number = 0;
  leftTextWidth: number = 0;
  titleSize: number = 0;
  paramSize: number = 0;
  metaSize: number = 0;
  /** 说明文字是否带一层柔和投影（模糊底上的白字靠它保证可读）。 */
  textShadow: boolean = false;
  /** 文字投影的模糊半径（照片像素）。 */
  textShadowBlur: number = 0;
  /** 35mm 等效焦距（mm）；0 = 不显示。布局阶段就换算好，渲染与测试都能直接看。 */
  focalEq: number = 0;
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

/** 参数行开头的焦距（mm）；没有焦距返回 0。 */
export function borderFocalMm(params: string): number {
  const m = params.match(/^\s*(\d+(?:\.\d+)?)mm(?:\s|$)/);
  return m !== null ? parseFloat(m[1]) : 0;
}

/**
 * 35mm 等效焦距（mm）；不该显示时返回 0。
 *
 * 全画幅（等效值与实际值相差不到 1mm）不写等效值：括号里再写一遍同样的数字没有意义。
 */
export function borderFocalEquivalent(opt: BorderOptions, meta: BorderPhotoMeta,
  focalMm: number, aspect: number): number {
  if (!opt.showFocalEq || !(focalMm > 0)) {
    return 0;
  }
  const input = new FocalInput();
  input.make = meta.brandName;
  input.model = meta.modelName !== '' ? meta.modelName : meta.model;
  input.focalMm = focalMm;
  input.focal35Mm = meta.focal35;
  input.sensorWidthMm = meta.sensorWidthMm;
  input.imageAspect = aspect;
  input.overrideKey = opt.formatKey;
  const eq = resolveFocalEquivalent(input);
  return Math.abs(eq.mm - focalMm) >= 1 ? eq.mm : 0;
}

/**
 * 参数行：`50mm (75mm) · f/1.8 · 1/1600s · ISO 64`。
 *
 * 整行一种颜色、一种字重（等效焦距与分隔点也是）：一行里的深浅越多越难读。
 * `ISO64` / `ISO  64` 这类写法统一成 `ISO 64`。
 */
export function buildParamRow(params: string, focalEq: number, size: number): BorderTextRow {
  const row = new BorderTextRow('', size, WEIGHT_PARAM, BorderTone.Primary, PARAM_TRACKING);
  // `ISO 64` 中间有空格，不能按空白拆：和数字一起取出来
  const tokens = params.match(/ISO\s*\d+|[^\s]+/gi);
  if (tokens === null) {
    return row;
  }
  for (let i = 0; i < tokens.length; i++) {
    if (i > 0) {
      row.add(' · ', BorderTone.Primary, WEIGHT_PARAM);
    }
    const focal = i === 0 ? tokens[i].match(/^(\d+(?:\.\d+)?)mm$/) : null;
    row.add(tokens[i].replace(/^ISO\s*(\d+)$/i, 'ISO $1'), BorderTone.Primary, WEIGHT_PARAM);
    if (focal !== null && focalEq > 0) {
      row.add(` (${focalEq}mm)`, BorderTone.Primary, WEIGHT_PARAM);
    }
  }
  return row;
}

/**
 * 日期 · 位置：两个开关各自生效，日期写成 `2026.01.10 15:56`。
 *
 * 位置前面带一枚定位针图标（`icon = 'pin'`），所以它和日期之间用空隙而不是分隔点。
 * 都没有时返回 null。
 */
function buildInfoRow(opt: BorderOptions, meta: BorderPhotoMeta, size: number): BorderTextRow | null {
  const date = opt.showDate && meta.date !== '' ? meta.date.replace(/-/g, '.') : '';
  const location = opt.showLocation && meta.location !== '' ? meta.location : '';
  if (date === '' && location === '') {
    return null;
  }
  const row = new BorderTextRow('', size, WEIGHT_META, BorderTone.Secondary, META_TRACKING);
  if (date !== '') {
    row.add(date, BorderTone.Secondary, WEIGHT_META);
  }
  if (location !== '') {
    if (date !== '') {
      row.add('  ', BorderTone.Secondary, WEIGHT_META);
    }
    row.add(location, BorderTone.Secondary, WEIGHT_META, 'pin');
  }
  return row;
}

/**
 * 估算一行文字的宽度（照片像素）。
 *
 * 只用来给双栏分宽度；真正的收缩在渲染层按画布实测宽度做，所以这里不需要准到像素。
 */
export function estimateTextWidth(row: BorderTextRow): number {
  let em = 0;
  const pieces = row.segments.length > 0
    ? row.segments.length
    : 1;
  for (let p = 0; p < pieces; p++) {
    const text = row.segments.length > 0 ? row.segments[p].text : row.text;
    const bold = (row.segments.length > 0 ? row.segments[p].weight : row.weight) === WEIGHT_TITLE;
    let width = 0;
    for (let i = 0; i < text.length; i++) {
      const c = text.charCodeAt(i);
      if (c === 32) {
        width += 0.27;
      } else if (c === 46 || c === 44 || c === 58 || c === 59 || c === 39 || c === 33 || c === 124 ||
        c === 105 || c === 108 || c === 40 || c === 41 || c === 91 || c === 93) {
        width += 0.3;
      } else if (c === 47 || c === 45) {
        width += 0.38;
      } else if (c >= 0x30 && c <= 0x39) {
        width += 0.57;
      } else if (c === 109 || c === 119 || c === 77 || c === 87) {
        width += 0.86;
      } else if (c >= 0x41 && c <= 0x5A) {
        width += 0.66;
      } else if (c >= 0x61 && c <= 0x7A) {
        width += 0.53;
      } else if (c >= 0x2E80) {
        width += 1.0;
      } else {
        width += 0.56;
      }
    }
    em += width * (bold ? 1.04 : 1);
  }
  return em * row.size + row.tracking * row.size * Math.max(0, row.text.length - 1);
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
  layout.paramSize = u * PARAM_RATIO * opt.textScale;
  layout.metaSize = u * META_RATIO * opt.textScale;
  layout.radius = Math.min(u * opt.radiusRatio, u / 2);
  layout.margin = u * opt.marginRatio;
  layout.split = borderUsesSplitCaption(opt);
  layout.align = opt.align;
  layout.textShadow = borderUsesBlur(opt);
  layout.textShadowBlur = u * 0.012;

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
  const pad = Math.max(margin, u * (layout.split ? TEXT_PAD_RATIO : TEXT_PAD_STACK_RATIO));

  // ---- 说明文字的各行 ----
  const titleText = borderCaptionTitle(opt, meta);
  const titleRow = titleText !== ''
    ? new BorderTextRow(titleText, layout.titleSize, WEIGHT_TITLE, BorderTone.Primary, TITLE_TRACKING)
    : null;
  layout.focalEq = borderFocalEquivalent(opt, meta, borderFocalMm(meta.params), safeH / safeW);
  const paramRow = opt.showParams && meta.params !== ''
    ? buildParamRow(meta.params, layout.focalEq, layout.paramSize) : null;
  const infoRow = buildInfoRow(opt, meta, layout.metaSize);
  const nameRow = opt.showPhotographer && meta.photographer !== ''
    ? new BorderTextRow(meta.photographer, layout.metaSize, WEIGHT_META, BorderTone.Secondary, META_TRACKING)
    : null;

  const pushLine = (left: BorderTextRow | null, right: BorderTextRow | null): void => {
    const line = new BorderLine();
    line.left = left;
    line.right = right;
    line.size = Math.max(left !== null ? left.size : 0, right !== null ? right.size : 0);
    if (line.size > 0) {
      layout.lines.push(line);
    }
  };
  const logoOn = opt.showBrandLogo && meta.logoAvailable && logoAspect > 0;
  if (layout.split) {
    // 第 1 行：左 = 机型，右 = 参数；第 2 行：左 = 拍摄人，右 = 日期 · 位置。
    // 只有 Logo（机型与参数都关）时也要留第 1 行，Logo 才有地方落脚。
    if (titleRow !== null || paramRow !== null) {
      pushLine(titleRow, paramRow);
    } else if (logoOn) {
      pushLine(new BorderTextRow('', layout.titleSize, WEIGHT_TITLE, BorderTone.Primary), null);
    }
    if (nameRow !== null || infoRow !== null) {
      pushLine(nameRow, infoRow);
    }
  } else {
    if (titleRow !== null) {
      pushLine(titleRow, null);
    }
    if (paramRow !== null) {
      pushLine(paramRow, null);
    }
    if (infoRow !== null) {
      pushLine(infoRow, null);
    }
    if (nameRow !== null) {
      pushLine(nameRow, null);
    }
  }

  // ---- 品牌 Logo：有素材（拿得到宽高比）才占位 ----
  const logoGap = u * LOGO_GAP_RATIO * opt.textScale;
  const logoInlineGap = u * LOGO_INLINE_GAP_RATIO * opt.textScale;
  let logoH = 0;
  let logoW = 0;
  if (logoOn) {
    const baseH = (logoAspect <= 1.3 ? u * LOGO_ICON_RATIO : u * LOGO_RATIO) * opt.textScale;
    if (layout.split) {
      // 双栏：与机型同一行。字标收到机型字号的 0.66 倍（再大就盖过机型了），
      // 方形图标与机型字号等高。
      logoH = logoAspect <= 1.3
        ? Math.min(baseH, layout.titleSize * LOGO_ICON_TITLE_RATIO)
        : Math.min(baseH, layout.titleSize * LOGO_WORDMARK_TITLE_RATIO);
      const maxW = safeW * LOGO_MAX_WIDTH_SPLIT_RATIO;
      logoW = logoH * logoAspect;
      if (logoW > maxW) {
        logoW = maxW;
        logoH = logoW / logoAspect;
      }
    } else {
      // 单栏：与机型同一行，高度与双栏同一口径（字标 0.66 倍机型字号、图标等高），
      // 整组（Logo + 机型）才不会头重脚轻
      const maxW = Math.min(safeW * LOGO_MAX_WIDTH_RATIO, safeW - pad * 2);
      logoH = logoAspect <= 1.3
        ? Math.min(baseH, layout.titleSize * LOGO_ICON_TITLE_RATIO)
        : Math.min(baseH, layout.titleSize * LOGO_WORDMARK_TITLE_RATIO);
      logoW = Math.min(logoH * logoAspect, maxW);
      logoH = logoW / logoAspect;
      if (titleRow !== null) {
        titleRow.indent = logoW + logoInlineGap;
      }
    }
  }

  // ---- 纵向：先相对 captionTop 排基线，再整体落到画布上 ----
  let contentH = 0;
  if (layout.lines.length > 0) {
    let baseline = layout.lines[0].size * ASCENT_RATIO;
    layout.lines[0].baseline = baseline;
    for (let i = 1; i < layout.lines.length; i++) {
      baseline += layout.lines[i].size * LINE_GAP_RATIO;
      layout.lines[i].baseline = baseline;
    }
    const last = layout.lines[layout.lines.length - 1];
    contentH = last.baseline + last.size * DESCENT_RATIO;
  }
  let logoTop = 0;
  if (logoOn) {
    if (!layout.split && titleRow === null) {
      // 单栏且没有机型：Logo 单独占一行，文字整体往下让
      logoTop = 0;
      if (layout.lines.length > 0) {
        const shift = logoH + logoGap;
        for (let i = 0; i < layout.lines.length; i++) {
          layout.lines[i].baseline += shift;
        }
        contentH += shift;
      } else {
        contentH = logoH;
      }
    } else if (layout.lines.length > 0) {
      // 与第 1 行文字的视觉中线对齐（大写字母高度的一半处）；字标再略微下沉，
      // 看起来才像是和机型站在同一条线上，而不是浮在上面
      const ref = titleRow !== null ? layout.titleSize
        : (paramRow !== null ? layout.paramSize : layout.titleSize);
      const sink = logoAspect > 1.3 ? layout.titleSize * LOGO_WORDMARK_SINK_RATIO : 0;
      logoTop = layout.lines[0].baseline - ref * 0.36 - logoH / 2 + sink;
      contentH = Math.max(contentH, logoH);
    } else {
      logoTop = 0;
      contentH = logoH;
    }
  }

  let captionGap = 0;
  let bottomPad = margin;
  if (contentH > 0) {
    if (opt.preset === BorderPreset.Polaroid) {
      // 拍立得：文字落在宽底边里偏下的位置，而不是紧贴照片。
      captionGap = margin > 0 ? margin * 1.2 : u * 0.05;
      bottomPad = margin > 0 ? margin * 0.7 : u * 0.035;
    } else {
      captionGap = margin > 0 ? margin * 0.6 : u * 0.045;
      bottomPad = margin > 0 ? margin : u * 0.045;
    }
  }
  const captionH = contentH > 0 ? captionGap + contentH + bottomPad : margin;

  layout.photoX = margin;
  layout.photoY = margin;
  layout.photoW = safeW;
  layout.photoH = safeH;
  layout.captionTop = margin + safeH + captionGap;

  const canvasW = safeW + margin * 2;
  const canvasH = safeH + margin + captionH;

  layout.canvasW = Math.round(canvasW);
  layout.canvasH = Math.round(canvasH);
  // 画布宽 = 照片宽 + 左右边距，照片天然居中；这里仍按取整后的画布算一次，
  // 保证 photoX 与 canvasW 同源（边距是小数时不会差 1px）。
  layout.photoX = Math.round((layout.canvasW - safeW) / 2);

  for (let i = 0; i < layout.lines.length; i++) {
    layout.lines[i].baseline += layout.captionTop;
  }

  // ---- 横向 ----
  const leftX = layout.photoX + pad;
  const rightX = layout.photoX + safeW - pad;
  layout.leftX = leftX;
  layout.rightX = rightX;
  layout.stackWidth = Math.max(1, safeW - pad * 2);
  if (layout.align === BorderAlign.Center) {
    layout.stackAnchorX = layout.photoX + safeW / 2;
  } else if (layout.align === BorderAlign.Right) {
    layout.stackAnchorX = rightX;
  } else {
    layout.stackAnchorX = leftX;
  }
  layout.leftTextX = leftX;
  if (layout.split) {
    // 左栏按内容（Logo + 机型 / 拍摄人）取宽，但最多吃掉一半；右栏拿剩下的。
    const inlineGap = logoOn && titleRow !== null ? logoInlineGap : 0;
    let leftW = 0;
    if (logoOn) {
      leftW += logoW + inlineGap;
    }
    if (titleRow !== null) {
      leftW += estimateTextWidth(titleRow);
    }
    if (nameRow !== null) {
      leftW = Math.max(leftW, estimateTextWidth(nameRow));
    }
    const columnGap = u * SPLIT_COLUMN_GAP_RATIO;
    const avail = Math.max(1, safeW - pad * 2 - columnGap);
    const leftWidth = Math.min(leftW, avail * SPLIT_LEFT_MAX_RATIO);
    layout.leftWidth = Math.max(1, leftWidth);
    layout.leftTextX = leftX + (logoOn ? logoW + inlineGap : 0);
    layout.leftTextWidth = Math.max(1, leftWidth - (layout.leftTextX - leftX));
    layout.rightWidth = Math.max(1, safeW - pad * 2 - leftWidth - columnGap);
  } else {
    layout.leftWidth = layout.stackWidth;
    layout.leftTextWidth = layout.stackWidth;
    layout.rightWidth = layout.stackWidth;
  }

  if (logoOn) {
    layout.logo = true;
    layout.logoW = logoW;
    layout.logoH = logoH;
    layout.logoTop = layout.captionTop + logoTop;
    if (layout.split) {
      // 双栏：Logo 贴在左栏最左侧
      layout.logoX = leftX;
    } else if (titleRow !== null) {
      // 单栏：Logo 与机型同一行，整组按对齐方式摆放
      const total = titleRow.indent + estimateTextWidth(titleRow);
      if (layout.align === BorderAlign.Center) {
        layout.logoX = layout.stackAnchorX - total / 2;
      } else if (layout.align === BorderAlign.Right) {
        layout.logoX = layout.stackAnchorX - total;
      } else {
        layout.logoX = layout.stackAnchorX;
      }
    } else if (layout.align === BorderAlign.Center) {
      layout.logoX = layout.photoX + safeW / 2 - logoW / 2;
    } else if (layout.align === BorderAlign.Right) {
      layout.logoX = rightX - logoW;
    } else {
      layout.logoX = leftX;
    }
  }
  return layout;
}
