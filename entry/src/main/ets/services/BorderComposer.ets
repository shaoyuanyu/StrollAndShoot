/**
 * 边框合成：离屏画布 → PixelMap → JPEG。
 *
 * 为什么用 OffscreenCanvas 而不是 `drawing.Canvas`：文字排版（measureText、中文
 * 行宽、字重）在 2D 画布上已经由 ArkUI 实现，与预览用的是同一套 API，预览和
 * 导出不会出现「屏幕上换行、导出没换行」的偏差。
 *
 * 导出画布用 `LengthMetricsUnit.PX`：照片本身是像素尺寸，只有按物理像素画，
 * 边距 / 字号才与预览严格同构。
 */
import { image } from '@kit.ImageKit';
import { LengthMetricsUnit } from '@kit.ArkUI';
import { effectKit } from '@kit.ArkGraphics2D';
import { BorderOptions, borderUsesBlur } from '../model/BorderSpec';
import { BorderLayout } from '../model/BorderLayout';
import { drawBorderFrame } from './BorderRenderer';

/** 模糊铺底的工作分辨率（短边像素）：背景本来就要糊掉，不需要原图分辨率。 */
const BLUR_WORK_EDGE = 640;
/** 导出 JPEG 质量。 */
const EXPORT_QUALITY = 96;

export class BorderComposer {
  /**
   * 为「背景模糊」预设生成一张铺底图。
   *
   * 先缩到 640 短边再模糊：effectKit 的模糊开销与像素数成正比，直接对 2048
   * 短边的照片做半径几十像素的模糊在真机上会明显卡一下，而铺底又要被拉伸到
   * 整个画布，模糊后根本看不出分辨率差异。
   *
   * @param blurFactor 相对 1000px 短边的模糊半径（BorderOptions.blurRadius）
   */
  static async makeBlurredBackdrop(photo: image.PixelMap, shortEdge: number,
    blurFactor: number): Promise<image.PixelMap | null> {
    let small: image.PixelMap | null = null;
    try {
      const scale = Math.min(1, BLUR_WORK_EDGE / Math.max(1, shortEdge));
      small = scale < 0.999 ? await photo.createScaledPixelMap(scale, scale) : await photo.clone();
      const radius = Math.max(1, Math.round(shortEdge * blurFactor / 1000 * scale));
      const filter = effectKit.createEffect(small);
      if (filter === null) {
        return null;
      }
      filter.blur(radius);
      const blurred = await filter.getEffectPixelMap();
      return blurred;
    } catch (_e) {
      return null;
    } finally {
      if (small !== null) {
        try {
          await small.release();
        } catch (_e) {
          // ignore
        }
      }
    }
  }

  /**
   * 按布局把边框画成 PixelMap（尺寸 = 布局画布尺寸，像素单位）。
   */
  static async compose(photo: image.PixelMap, layout: BorderLayout,
    opt: BorderOptions, blur: image.PixelMap | null,
    logo: image.PixelMap | null): Promise<image.PixelMap> {
    const width = Math.max(1, Math.round(layout.canvasW));
    const height = Math.max(1, Math.round(layout.canvasH));
    const canvas = new OffscreenCanvas(width, height, LengthMetricsUnit.PX);
    const ctx = canvas.getContext('2d', new RenderingContextSettings(true));
    // PX 画布：几何 scale = 1，字体单位用 px，与画布像素一一对应。
    drawBorderFrame(ctx, layout, opt, photo, borderUsesBlur(opt) ? blur : null, logo, 1, 'px');
    return ctx.getPixelMap(0, 0, width, height);
  }

  /** 编码成 JPEG 字节。 */
  static async encodeJpeg(pixelMap: image.PixelMap): Promise<ArrayBuffer> {
    const packer = image.createImagePacker();
    try {
      const opts: image.PackingOption = {
        format: 'image/jpeg',
        quality: EXPORT_QUALITY
      };
      return await packer.packToData(pixelMap, opts);
    } finally {
      try {
        packer.release();
      } catch (_e) {
        // ignore
      }
    }
  }
}
