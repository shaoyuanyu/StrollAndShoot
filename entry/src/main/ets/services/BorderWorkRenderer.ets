/**
 * 按下载记录里的参数，把「带边框版本」实时渲染出来。
 *
 * 新方案不在磁盘上保存边框 JPEG：原图 + `DownloadRecord.border`（选项 / 元数据）
 * 就是全部状态。列表、详情页预览、分享、存系统相册都在需要时走这条渲染管线，
 * 省掉每张成片几 MB 的重复存储。
 *
 * 渲染尺寸由 `maxEdge` 控制：详情页预览用 1600~2048，分享 / 存相册用 3072。
 * 布局比例与全尺寸导出同构，缩小只影响像素密度，不影响版式。
 */
import { image } from '@kit.ImageKit';
import { common } from '@kit.AbilityKit';
import { BorderComposer } from './BorderComposer';
import { BrandLogoStore } from './BrandLogoStore';
import { CameraService } from './CameraService';
import { borderTextColor, computeBorderLayout, BorderLayout } from '../model/BorderLayout';
import { BorderOptions, borderUsesBlur } from '../model/BorderSpec';
import { borderMetaFromData, borderOptionsFromData, parseBorderRecord } from '../model/BorderRecord';
import { PhotographerStore } from '../model/PhotographerStore';
import { DownloadRecord } from '../model/PhotoEntry';

class RenderParts {
  photo: image.PixelMap;
  blurred: image.PixelMap | null;
  logo: image.PixelMap | null;
  options: BorderOptions;
  layout: BorderLayout;

  constructor(photo: image.PixelMap, blurred: image.PixelMap | null,
    logo: image.PixelMap | null, options: BorderOptions, layout: BorderLayout) {
    this.photo = photo;
    this.blurred = blurred;
    this.logo = logo;
    this.options = options;
    this.layout = layout;
  }

  release(): void {
    try { this.photo.release(); } catch (_e) { /* ignore */ }
    if (this.blurred !== null) {
      try { this.blurred.release(); } catch (_e) { /* ignore */ }
    }
    // logo 由 BrandLogoStore 缓存，不能在这里 release
  }
}

export class BorderWorkRenderer {
  /** 详情页预览：返回合成后的 PixelMap，调用方负责 release。 */
  static async renderPreview(record: DownloadRecord,
    context: common.UIAbilityContext, maxEdge: number = 1600): Promise<image.PixelMap | null> {
    const parts = await BorderWorkRenderer.prepare(record, context, maxEdge);
    if (parts === null) {
      return null;
    }
    try {
      return await BorderComposer.compose(parts.photo, parts.layout, parts.options,
        parts.blurred, parts.logo);
    } catch (_e) {
      return null;
    } finally {
      parts.release();
    }
  }

  /** 分享 / 存系统相册：返回 JPEG 字节。 */
  static async renderJpeg(record: DownloadRecord,
    context: common.UIAbilityContext, maxEdge: number = 3072): Promise<ArrayBuffer | null> {
    const parts = await BorderWorkRenderer.prepare(record, context, maxEdge);
    if (parts === null) {
      return null;
    }
    let composed: image.PixelMap | null = null;
    try {
      composed = await BorderComposer.compose(parts.photo, parts.layout, parts.options,
        parts.blurred, parts.logo);
      return await BorderComposer.encodeJpeg(composed);
    } catch (_e) {
      return null;
    } finally {
      if (composed !== null) {
        try { composed.release(); } catch (_e) { /* ignore */ }
      }
      parts.release();
    }
  }

  private static async prepare(record: DownloadRecord,
    context: common.UIAbilityContext, maxEdge: number): Promise<RenderParts | null> {
    const text = record.border !== undefined ? record.border : '';
    const saved = parseBorderRecord(text);
    if (saved === null) {
      return null;
    }
    const options = borderOptionsFromData(saved.options);
    const meta = borderMetaFromData(saved.meta);
    meta.photographer = PhotographerStore.getInstance().name;
    meta.logoAvailable = BrandLogoStore.hasLogo(meta.brand);
    if (meta.baseName === '') {
      const dot = record.filename.lastIndexOf('.');
      meta.baseName = dot > 0 ? record.filename.substring(0, dot) : record.filename;
    }
    const svc = CameraService.getInstance();
    const bytes = await svc.readImageBytes(record.localPath);
    if (bytes === null) {
      return null;
    }
    const decoded = await svc.decodeImageBytes(bytes, maxEdge);
    if (decoded === null) {
      return null;
    }
    let blurred: image.PixelMap | null = null;
    if (borderUsesBlur(options)) {
      blurred = await BorderComposer.makeBlurredBackdrop(decoded.pixelMap,
        Math.min(decoded.displayW, decoded.displayH), options.blurRadius);
    }
    let logo: image.PixelMap | null = null;
    let logoAspect = 0;
    if (options.showBrandLogo && meta.logoAvailable) {
      const variants = BrandLogoStore.variantsOf(meta.brand);
      if (variants.length > 0) {
        const index = BrandLogoStore.clampVariant(meta.brand, options.logoVariant);
        try {
          logo = await BrandLogoStore.get(context, meta.brand, index, borderTextColor(options));
          if (logo !== null) {
            const info = logo.getImageInfoSync();
            if (info.size.height > 0) {
              logoAspect = info.size.width / info.size.height;
            }
          }
        } catch (_e) {
          logo = null;
        }
      }
    }
    const layout = computeBorderLayout(decoded.displayW, decoded.displayH, options, meta, logoAspect);
    return new RenderParts(decoded.pixelMap, blurred, logo, options, layout);
  }
}
