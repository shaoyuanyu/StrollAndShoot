/**
 * 相机品牌 Logo：素材查找 + 按文字颜色着色。
 *
 * 素材是 12 个品牌的单色遮罩（白色 RGB + Alpha，见 `resources/base/media/brand_*.png`），
 * 画到边框上之前按说明文字的颜色重写 RGB、保留 Alpha，这样同一个 Logo 在白底
 * 与黑底上都能看清，不用为每种底色各存一套图。
 *
 * 着色走 `readPixelsToBuffer` + `image.createPixelMap`：Logo 只有几十万像素，
 * 每个「品牌 + 颜色」组合只算一次并缓存；预览与导出共用缓存里的同一张 PixelMap。
 *
 * 着色后的 PixelMap 用 UNPREMUL 写入：遮罩的 RGB 被整体替换成目标色，不能再按
 * 预乘解释，否则半透明边缘会偏亮。
 */
import { image } from '@kit.ImageKit';
import { common } from '@kit.AbilityKit';
import { CameraBrand } from '../utils/CameraBrand';
import { parseHexColor } from '../model/BorderLayout';

/** 缓存上限：一次只显示一个品牌，颜色也只有深/浅几种，够用。 */
const MAX_CACHE = 6;

const CACHE: Map<string, image.PixelMap> = new Map();

export class BrandLogoStore {
  /** 品牌 → 内置 Logo 素材；没有素材返回 null。 */
  static resourceOf(brand: CameraBrand): Resource | null {
    switch (brand) {
      case CameraBrand.Nikon:
        return $r('app.media.brand_nikon');
      case CameraBrand.Canon:
        return $r('app.media.brand_canon');
      case CameraBrand.Sony:
        return $r('app.media.brand_sony');
      case CameraBrand.Fujifilm:
        return $r('app.media.brand_fujifilm');
      case CameraBrand.Panasonic:
        return $r('app.media.brand_panasonic');
      case CameraBrand.Olympus:
        return $r('app.media.brand_olympus');
      case CameraBrand.Pentax:
        return $r('app.media.brand_pentax');
      case CameraBrand.Ricoh:
        return $r('app.media.brand_ricoh');
      case CameraBrand.Hasselblad:
        return $r('app.media.brand_hasselblad');
      case CameraBrand.Leica:
        return $r('app.media.brand_leica');
      case CameraBrand.Dji:
        return $r('app.media.brand_dji');
      case CameraBrand.Apple:
        return $r('app.media.brand_apple');
      default:
        return null;
    }
  }

  static hasLogo(brand: CameraBrand): boolean {
    return BrandLogoStore.resourceOf(brand) !== null;
  }

  /**
   * 释放缓存里的着色 Logo。
   *
   * 编辑页退出时调用：同一时间只会用到一个品牌的 1~2 种颜色，没必要一直占着
   * 几百 KB 到 1 MB 一块的 PixelMap。下次进页面重新着色一次即可（几十毫秒）。
   * **调用后旧引用不能再画**，所以只在页面 `aboutToDisappear` 里调用。
   */
  static clear(): void {
    CACHE.forEach((pm: image.PixelMap) => {
      try {
        pm.release();
      } catch (_e) {
        // ignore
      }
    });
    CACHE.clear();
  }

  /**
   * 取「品牌 + 颜色」对应的着色 Logo。
   *
   * @param color 说明文字颜色（`#RRGGBB`），Logo 会填成同一个颜色
   * @returns 着色后的 PixelMap；没有素材或解码失败返回 null（调用方只是不画 Logo）
   */
  static async get(ctx: common.UIAbilityContext, brand: CameraBrand,
    color: string): Promise<image.PixelMap | null> {
    const res = BrandLogoStore.resourceOf(brand);
    if (res === null) {
      return null;
    }
    const key = `${brand}|${color}`;
    const cached = CACHE.get(key);
    if (cached !== undefined) {
      return cached;
    }
    let src: image.ImageSource | null = null;
    let decoded: image.PixelMap | null = null;
    try {
      const bytes = ctx.resourceManager.getMediaContentSync(res.id);
      const buf = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
      src = image.createImageSource(buf);
      const opts: image.DecodingOptions = {
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      };
      decoded = await src.createPixelMap(opts);
      const info = await decoded.getImageInfo();
      const width = info.size.width;
      const height = info.size.height;
      if (width <= 0 || height <= 0) {
        return null;
      }
      const buffer = new ArrayBuffer(width * height * 4);
      await decoded.readPixelsToBuffer(buffer);
      const px = new Uint8Array(buffer);
      const rgb = parseHexColor(color);
      for (let i = 0; i < px.length; i += 4) {
        px[i] = rgb[0];
        px[i + 1] = rgb[1];
        px[i + 2] = rgb[2];
      }
      const init: image.InitializationOptions = {
        size: { width: width, height: height },
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.UNPREMUL,
        editable: false
      };
      const tinted = await image.createPixelMap(buffer, init);
      if (CACHE.size < MAX_CACHE) {
        CACHE.set(key, tinted);
      }
      return tinted;
    } catch (_e) {
      return null;
    } finally {
      if (decoded !== null) {
        try {
          await decoded.release();
        } catch (_e) {
          // ignore
        }
      }
      if (src !== null) {
        try {
          src.release();
        } catch (_e) {
          // ignore
        }
      }
    }
  }
}
