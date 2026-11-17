/**
 * 边框绘制：把 `BorderLayout` 画到画布上。
 *
 * 预览与导出共用同一份代码，区别只在 `scale` 与字体单位：
 * - 预览：Canvas 组件，vp 单位，`scale = 预览宽 / 画布宽`，字体用 vp；
 * - 导出：OffscreenCanvas + LengthMetricsUnit.PX，`scale = 1`，字体用 px。
 *
 * 两个必须记住的点：
 * 1. **几何预乘 scale，不要给 context 设变换**。Canvas 的字号按自己的量纲
 *    解析（vp 是布局单位、px 是物理像素），再叠一个几何缩放会让文字按错误
 *    量纲渲染 —— 现象是说明文字永远像 10px。
 * 2. `measureText` 返回的是**没有乘过 scale** 的量纲，所以 `fitTextSize`
 *    的可用宽度也要按同一量纲传入（见 drawRows 里的 width 参数）。
 */
import type { image } from '@kit.ImageKit';
import {
  BorderAlign,
  BorderOptions,
  borderUsesBlur
} from '../model/BorderSpec';
import { BorderLayout, BorderTextRow, borderTextColor } from '../model/BorderLayout';

/** 画布类型：屏幕上的 Canvas 与导出用的离屏画布共享绘制接口。 */
export type BorderCanvas = CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D;

/** 画布字体单位：预览的 Canvas 用 vp，导出的 PX 画布用 px。 */
export type BorderFontUnit = 'vp' | 'px';

/** 文字超出可用宽度时最多缩到原字号的这个比例。 */
const MIN_TEXT_FIT = 0.55;

function toCanvasAlign(align: BorderAlign): CanvasTextAlign {
  if (align === BorderAlign.Center) {
    return 'center';
  }
  if (align === BorderAlign.Right) {
    return 'right';
  }
  return 'left';
}

function makeFont(weight: string, size: number, unit: BorderFontUnit): string {
  const px = Math.max(1, Math.round(size));
  const w = weight === '600' || weight === '700' || weight === 'bold' ? 'bold' : 'normal';
  return `${px}${unit} ${w} sans-serif`;
}

/** 让文字在可用宽度内放下：返回实际字号（不低于 MIN_TEXT_FIT 倍）。 */
function fitTextSize(ctx: BorderCanvas, text: string, size: number,
  weight: string, maxWidth: number, unit: BorderFontUnit): number {
  let candidate = size;
  for (let i = 0; i < 6; i++) {
    ctx.font = makeFont(weight, candidate, unit);
    if (ctx.measureText(text).width <= maxWidth || candidate <= size * MIN_TEXT_FIT) {
      return candidate;
    }
    candidate = candidate * 0.92;
  }
  return candidate;
}

function drawRows(ctx: BorderCanvas, rows: BorderTextRow[], x: number, width: number,
  align: CanvasTextAlign, top: number, scale: number, unit: BorderFontUnit): void {
  ctx.textAlign = align;
  ctx.textBaseline = 'top';
  let y = top;
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    const want = row.size * scale;
    const size = fitTextSize(ctx, row.text, want, row.weight, width, unit);
    ctx.font = makeFont(row.weight, size, unit);
    ctx.fillText(row.text, x, y);
    y += row.size * row.lineRatio * scale;
  }
}

/**
 * 画品牌 Logo：按素材比例塞进布局给出的盒子，按 `logoAlign` 对齐。
 *
 * Logo 的 PixelMap 已经按文字颜色着过色（见 `BrandLogoStore`），这里只负责缩放。
 */
function drawLogo(ctx: BorderCanvas, layout: BorderLayout, logo: image.PixelMap,
  scale: number): void {
  let aspect = 1;
  try {
    const info = logo.getImageInfoSync();
    if (info.size.height > 0) {
      aspect = info.size.width / info.size.height;
    }
  } catch (_e) {
    return;
  }
  const boxH = layout.logoBoxH * scale;
  const boxW = layout.logoBoxW * scale;
  if (boxH <= 0 || boxW <= 0) {
    return;
  }
  let h = boxH;
  let w = h * aspect;
  if (w > boxW) {
    w = boxW;
    h = w / aspect;
  }
  let x = layout.logoAnchorX * scale;
  if (layout.logoAlign === BorderAlign.Center) {
    x -= w / 2;
  } else if (layout.logoAlign === BorderAlign.Right) {
    x -= w;
  }
  ctx.drawImage(logo, x, layout.logoTop * scale, w, h);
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

  // 2. 照片：先画一层带投影的圆角底，再贴图并裁剪成圆角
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
    ctx.roundRect(px, py, pw, ph, r);
    ctx.fill();
    ctx.restore();
  }

  ctx.save();
  if (r > 0) {
    ctx.beginPath();
    ctx.roundRect(px, py, pw, ph, r);
    ctx.clip();
  }
  ctx.drawImage(photo, px, py, pw, ph);
  ctx.restore();

  // 3. 说明文字
  ctx.fillStyle = borderTextColor(opt);
  if (layout.split) {
    drawRows(ctx, layout.leftRows, layout.leftX * scale, layout.leftWidth * scale,
      'left', layout.captionTop * scale, scale, unit);
    drawRows(ctx, layout.rightRows, layout.rightX * scale, layout.rightWidth * scale,
      'right', layout.captionTop * scale, scale, unit);
  } else {
    drawRows(ctx, layout.leftRows, layout.stackAnchorX * scale, layout.stackWidth * scale,
      toCanvasAlign(layout.align), layout.captionTop * scale, scale, unit);
  }

  // 4. 品牌 Logo：文字下方独立一行
  if (layout.logo && logo !== null) {
    drawLogo(ctx, layout, logo, scale);
  }
  ctx.restore();
}
