/**
 * 边框绘制：把 `BorderLayout` 画到画布上。
 *
 * 预览与导出共用同一份代码，区别只在 `scale` 与字体单位：
 * - 预览：Canvas 组件，vp 单位，`scale = 预览宽 / 画布宽`，字体用 vp；
 * - 导出：OffscreenCanvas + LengthMetricsUnit.PX，`scale = 1`，字体用 px。
 *
 * 三个必须记住的点：
 * 1. **几何预乘 scale，不要给 context 设变换**。Canvas 的字号按自己的量纲
 *    解析（vp 是布局单位、px 是物理像素），再叠一个几何缩放会让文字按错误
 *    量纲渲染 —— 现象是说明文字永远像 10px。
 * 2. `measureText` 返回的是**没有乘过 scale** 的量纲，所以可用宽度也要按同一
 *    量纲传入（见 drawRow 里的 maxWidth 参数）。
 * 3. 文字按**基线**画（`textBaseline = 'alphabetic'`）：布局给的是每行的基线，
 *    左右两栏字号不同也能对齐。行内分段逐段量宽、顺序落笔（一行只用一种颜色）；
 *    带图标的段（位置前的定位针）先画图标再落笔。
 */
import type { image } from '@kit.ImageKit';
import {
  BorderAlign,
  BorderOptions,
  borderUsesBlur
} from '../model/BorderSpec';
import {
  BorderLayout,
  BorderLine,
  BorderTextRow,
  BorderTone,
  borderTextColor
} from '../model/BorderLayout';

/** 画布类型：屏幕上的 Canvas 与导出用的离屏画布共享绘制接口。 */
export type BorderCanvas = CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D;

/** 画布字体单位：预览的 Canvas 用 vp，导出的 PX 画布用 px。 */
export type BorderFontUnit = 'vp' | 'px';

/** 文字超出可用宽度时最多缩到原字号的这个比例。 */
const MIN_TEXT_FIT = 0.6;

/**
 * 两级透明度：主色（机型、参数）1；次级（日期、位置、拍摄人）0.64 —— 再淡就不好读了。
 * 一行只用其中一种，不在行内做深浅。
 */
function toneAlpha(tone: BorderTone): number {
  return tone === BorderTone.Secondary ? 0.64 : 1;
}

/** 定位针图标的宽度 / 与后面文字的间距（相对字号）。 */
const ICON_WIDTH = 0.62;
const ICON_GAP = 0.26;

/**
 * 定位针：圆头 + 尖尾，中间挖一个小孔（奇偶填充）。
 *
 * 尺寸按字号走：宽 `0.62em`、高 `0.86em`，尖端落在基线上方一点，视觉上与文字等高。
 */
function drawPin(ctx: BorderCanvas, x: number, baseline: number, size: number): void {
  const r = 0.27 * size;
  const cx = x + ICON_WIDTH * size / 2;
  const cy = baseline - 0.86 * size + r;
  const tip = baseline - 0.02 * size;
  ctx.beginPath();
  ctx.moveTo(cx, tip);
  ctx.bezierCurveTo(cx - 0.04 * size, tip - 0.2 * size, cx - r, cy + 0.14 * size, cx - r, cy);
  ctx.arc(cx, cy, r, Math.PI, Math.PI * 2, false);
  ctx.bezierCurveTo(cx + r, cy + 0.14 * size, cx + 0.04 * size, tip - 0.2 * size, cx, tip);
  ctx.closePath();
  const hole = 0.1 * size;
  ctx.moveTo(cx + hole, cy);
  ctx.arc(cx, cy, hole, 0, Math.PI * 2, false);
  ctx.closePath();
  ctx.fill('evenodd');
}

/**
 * 连续圆角：过渡长度 = 1.528 × 视觉半径（Apple 连续圆角的比例），
 * 控制点落在两条边上，所以与直边相切、交界处曲率为 0；
 * `1 - 0.6926` 这个系数让 45° 处的曲率半径正好等于视觉半径。
 *
 * 正圆弧的曲率在直线与弧的交界处从 0 跳到 1/r，眼睛会看出「拿圆规切掉一块」；
 * 连续圆角把曲率从 0 平滑升到最大再降回去，整段过渡没有接缝 —— 就是超椭圆
 * （iOS / HarmonyOS 图标）那种「设计的圆角」，滑块的百分比仍是视觉半径。
 */
const CORNER_EXTENT = 1.528;
const CORNER_HANDLE = 0.3074;

/**
 * 连续圆角矩形路径（四角对称，一条三次贝塞尔一个角）。
 *
 * 控制点落在两条边上，所以与直边相切、交界处曲率为 0；`r` 是视觉半径
 * （45° 处的曲率半径），实际过渡沿边多延伸到 `1.528r`。
 */
function roundedRectPath(ctx: BorderCanvas, x: number, y: number,
  w: number, h: number, r: number): void {
  const limit = Math.min(w, h) / 2;
  const rr = Math.min(r, limit);
  if (rr <= 0) {
    ctx.rect(x, y, w, h);
    return;
  }
  // 过渡长度比半径长，短边一半是硬上限，避免两个角在中线打架
  const a = Math.min(rr * CORNER_EXTENT, limit);
  const q = a * CORNER_HANDLE;
  ctx.moveTo(x + a, y);
  ctx.lineTo(x + w - a, y);
  ctx.bezierCurveTo(x + w - q, y, x + w, y + q, x + w, y + a);
  ctx.lineTo(x + w, y + h - a);
  ctx.bezierCurveTo(x + w, y + h - q, x + w - q, y + h, x + w - a, y + h);
  ctx.lineTo(x + a, y + h);
  ctx.bezierCurveTo(x + q, y + h, x, y + h - q, x, y + h - a);
  ctx.lineTo(x, y + a);
  ctx.bezierCurveTo(x, y + q, x + q, y, x + a, y);
  ctx.closePath();
}

function toCanvasAlign(align: BorderAlign): CanvasTextAlign {
  if (align === BorderAlign.Center) {
    return 'center';
  }
  if (align === BorderAlign.Right) {
    return 'right';
  }
  return 'left';
}

const FONT_WEIGHTS: string[] = ['normal', 'bold', 'bolder', 'lighter', '100', '200', '300', '400', '500',
  '600', '700', '800', '900'];

function makeFont(weight: string, size: number, unit: BorderFontUnit): string {
  const px = Math.max(1, Math.round(size));
  const w = FONT_WEIGHTS.indexOf(weight) >= 0 ? weight : 'normal';
  return `${px}${unit} ${w} sans-serif`;
}

/** 字距：不同设备对「量宽是否含字距」的处理不一致，统一在这里设 / 清。 */
function setTracking(ctx: BorderCanvas, value: number, unit: BorderFontUnit): void {
  ctx.letterSpacing = `${value}${unit}`;
}

/** 一行拆成的各段（没有分段时就是整行一段）。 */
function pieceTexts(row: BorderTextRow): string[] {
  if (row.segments.length === 0) {
    return [row.text];
  }
  const out: string[] = [];
  for (let i = 0; i < row.segments.length; i++) {
    out.push(row.segments[i].text);
  }
  return out;
}

function pieceWeight(row: BorderTextRow, index: number): string {
  return row.segments.length === 0 ? row.weight : row.segments[index].weight;
}

function pieceTone(row: BorderTextRow, index: number): BorderTone {
  return row.segments.length === 0 ? row.tone : row.segments[index].tone;
}

function pieceIcon(row: BorderTextRow, index: number): string {
  return row.segments.length === 0 ? '' : row.segments[index].icon;
}

/** 一段文字前面图标占掉的宽度（当前字体单位）。 */
function iconAdvance(icon: string, size: number): number {
  return icon !== '' ? (ICON_WIDTH + ICON_GAP) * size : 0;
}

/**
 * 量一行文字的可见宽度（当前字体单位），结果写进 `widths`。
 *
 * 字距是个坑：`measureText` 可能含字距（含的话最后一个字后面还拖着一份不可见的字距），
 * 也可能不含。两种情况都量一次（字距 0 / 字距 t），差值不为 0 就说明含字距，减掉尾部那一份。
 */
function measureRow(ctx: BorderCanvas, row: BorderTextRow, size: number,
  unit: BorderFontUnit, widths: number[]): number {
  const texts = pieceTexts(row);
  const tracking = row.tracking * size;
  let total = 0;
  for (let i = 0; i < texts.length; i++) {
    ctx.font = makeFont(pieceWeight(row, i), size, unit);
    let width = 0;
    if (tracking > 0) {
      setTracking(ctx, 0, unit);
      const plain = ctx.measureText(texts[i]).width;
      setTracking(ctx, tracking, unit);
      const spaced = ctx.measureText(texts[i]).width;
      width = spaced > plain + 0.01 ? spaced - tracking : plain + tracking * Math.max(0, texts[i].length - 1);
    } else {
      setTracking(ctx, 0, unit);
      width = ctx.measureText(texts[i]).width;
    }
    widths[i] = width;
    total += width + iconAdvance(pieceIcon(row, i), size);
  }
  return total;
}

/**
 * 画一行文字：超出可用宽度时整体缩小（不低于 MIN_TEXT_FIT 倍），再按对齐方式落笔。
 *
 * @param x 锚点：左对齐是左缘，右对齐是右缘，居中是中线
 * @param baseline 基线纵坐标（当前画布单位）
 */
function drawRow(ctx: BorderCanvas, row: BorderTextRow, x: number, maxWidth: number,
  align: CanvasTextAlign, baseline: number, scale: number, unit: BorderFontUnit): void {
  if (row.text === '') {
    return;
  }
  const widths: number[] = [];
  const want = row.size * scale;
  // 行首留给 Logo 的位置（单栏样式里 Logo 与机型同一行），文字只能用剩下的宽度
  const indent = row.indent * scale;
  const avail = Math.max(1, maxWidth - indent);
  let size = want;
  let total = measureRow(ctx, row, size, unit, widths);
  if (total > avail && total > 0) {
    size = Math.max(1, want * Math.max(MIN_TEXT_FIT, avail / total));
    total = measureRow(ctx, row, size, unit, widths);
  }
  let cursor = x;
  if (align === 'right') {
    cursor = x - indent - total;
  } else if (align === 'center') {
    cursor = x - (indent + total) / 2;
  }
  cursor += indent;
  ctx.textAlign = 'left';
  ctx.textBaseline = 'alphabetic';
  const texts = pieceTexts(row);
  for (let i = 0; i < texts.length; i++) {
    ctx.font = makeFont(pieceWeight(row, i), size, unit);
    ctx.globalAlpha = toneAlpha(pieceTone(row, i));
    const icon = pieceIcon(row, i);
    if (icon === 'pin') {
      drawPin(ctx, cursor, baseline, size);
      cursor += iconAdvance(icon, size);
    }
    ctx.fillText(texts[i], cursor, baseline);
    cursor += widths[i];
  }
  ctx.globalAlpha = 1;
  setTracking(ctx, 0, unit);
}

function drawLine(ctx: BorderCanvas, layout: BorderLayout, line: BorderLine,
  scale: number, unit: BorderFontUnit): void {
  const baseline = line.baseline * scale;
  if (line.left !== null) {
    if (layout.split) {
      drawRow(ctx, line.left, layout.leftTextX * scale, layout.leftTextWidth * scale,
        'left', baseline, scale, unit);
    } else {
      drawRow(ctx, line.left, layout.stackAnchorX * scale, layout.stackWidth * scale,
        toCanvasAlign(layout.align), baseline, scale, unit);
    }
  }
  if (line.right !== null) {
    drawRow(ctx, line.right, layout.rightX * scale, layout.rightWidth * scale,
      'right', baseline, scale, unit);
  }
}

/**
 * 把边框画到画布上。
 *
 * @param scale 「照片像素」→ 当前画布单位的比例（预览 = 屏上 vp 比例，导出 = 1）
 * @param unit  字体单位：预览 'vp'，导出 'px'
 */
export function drawBorderFrame(ctx: BorderCanvas, layout: BorderLayout,
  opt: BorderOptions, photo: image.PixelMap, blur: image.PixelMap | null,
  logo: image.PixelMap | null, scale: number, unit: BorderFontUnit): void {
  const canvasW = layout.canvasW * scale;
  const canvasH = layout.canvasH * scale;

  ctx.save();
  ctx.clearRect(0, 0, canvasW, canvasH);

  // 1. 画布底色
  if (borderUsesBlur(opt) && blur !== null) {
    ctx.drawImage(blur, 0, 0, canvasW, canvasH);
  } else {
    ctx.fillStyle = opt.backgroundColor;
    ctx.fillRect(0, 0, canvasW, canvasH);
  }

  // 2. 照片：先画一层带投影的圆角底（连续圆角），再贴图并裁剪成同一形状
  const px = layout.photoX * scale;
  const py = layout.photoY * scale;
  const pw = layout.photoW * scale;
  const ph = layout.photoH * scale;
  const r = Math.max(0, layout.radius * scale);
  if (opt.shadow) {
    ctx.save();
    ctx.shadowColor = 'rgba(0, 0, 0, 0.28)';
    ctx.shadowBlur = layout.margin * 0.55 * scale;
    ctx.shadowOffsetY = layout.margin * 0.22 * scale;
    ctx.fillStyle = 'rgba(0, 0, 0, 0.9)';
    ctx.beginPath();
    roundedRectPath(ctx, px, py, pw, ph, r);
    ctx.fill();
    ctx.restore();
  }

  ctx.save();
  if (r > 0) {
    ctx.beginPath();
    roundedRectPath(ctx, px, py, pw, ph, r);
    ctx.clip();
  }
  ctx.drawImage(photo, px, py, pw, ph);
  ctx.restore();

  // 3. 说明文字：按基线逐行画；模糊底上给白字垫一层柔和投影，保证可读
  ctx.fillStyle = borderTextColor(opt);
  if (layout.textShadow) {
    ctx.shadowColor = 'rgba(0, 0, 0, 0.45)';
    ctx.shadowBlur = layout.textShadowBlur * scale;
    ctx.shadowOffsetY = layout.textShadowBlur * 0.15 * scale;
  }
  for (let i = 0; i < layout.lines.length; i++) {
    drawLine(ctx, layout, layout.lines[i], scale, unit);
  }
  if (layout.textShadow) {
    ctx.shadowColor = 'rgba(0, 0, 0, 0)';
    ctx.shadowBlur = 0;
    ctx.shadowOffsetY = 0;
  }

  // 4. 品牌 Logo：双栏在机型左侧、单栏在说明文字上方，矩形由布局算好
  if (layout.logo && logo !== null) {
    ctx.drawImage(logo, layout.logoX * scale, layout.logoTop * scale,
      layout.logoW * scale, layout.logoH * scale);
  }
  ctx.restore();
}
