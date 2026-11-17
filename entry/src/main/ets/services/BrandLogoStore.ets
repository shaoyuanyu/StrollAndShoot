/**
 * 相机品牌 Logo：素材查找 + 按说明文字颜色着色。
 *
 * 一个品牌可能有多种 Logo（例如尼康既有单色字标，也有黄底图标），所以对外按
 * 「品牌 → 变体列表」暴露，页面用 `variantsOf()` 渲染选择项、用变体下标取图。
 *
 * 变体分两类：
 * - `tinted = true`：单色遮罩（白色 RGB + Alpha），画之前按说明文字颜色重写 RGB，
 *   白底与黑底都能看清；
 * - `tinted = false`：原色素材（尼康黄标、徕卡红标），直接按原样贴图。
 *
 * 着色走 `readPixelsToBuffer` + `image.createPixelMap`：每个「品牌 + 变体 + 颜色」
 * 只算一次并缓存；预览与导出共用缓存里的同一张 PixelMap。着色后的 PixelMap 用
 * UNPREMUL 写入：遮罩的 RGB 被整体替换成目标色，不能再按预乘解释，否则半透明
 * 边缘会偏亮。
 */
import { image } from '@kit.ImageKit';
import { common } from '@kit.AbilityKit';
import { CameraBrand } from '../utils/CameraBrand';
import { parseHexColor } from '../model/BorderLayout';

/** 缓存上限：一次只显示一个品牌的一种变体，颜色也只有深/浅几种，够用。 */
const MAX_CACHE = 8;

const CACHE: Map<string, image.PixelMap> = new Map();

/** 一个可选中的 Logo 素材。 */
export class BrandLogoVariant {
  /** 稳定标识：参与缓存键。 */
  key: string;
  /** 选择器上的短标签，如「字标」「图标」。 */
  label: ResourceStr;
  resource: Resource;
  /** true：单色遮罩，按说明文字颜色着色；false：原色素材。 */
  tinted: boolean;

  constructor(key: string, label: ResourceStr, resource: Resource, tinted: boolean) {
    this.key = key;
    this.label = label;
    this.resource = resource;
    this.tinted = tinted;
  }
}

export class BrandLogoStore {
  /** 品牌默认的单色字标素材；没有素材返回 null。 */
  private static wordmarkResource(brand: CameraBrand): Resource | null {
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

  /**
   * 该品牌可选的 Logo；第一个是默认项。
   *
   * 尼康：单色字标 / 黄底图标；徕卡：单色圆标 / 红标。其余品牌暂时只有字标。
   */
  static variantsOf(brand: CameraBrand): BrandLogoVariant[] {
    const wordmark = BrandLogoStore.wordmarkResource(brand);
    if (wordmark === null) {
      return [];
    }
    const base = new BrandLogoVariant('wordmark', $r('app.string.border_logo_wordmark'),
      wordmark, true);
    if (brand === CameraBrand.Nikon) {
      return [base, new BrandLogoVariant('badge', $r('app.string.border_logo_badge_yellow'),
        $r('app.media.brand_nikon_badge'), false)];
    }
    if (brand === CameraBrand.Leica) {
      return [base, new BrandLogoVariant('red', $r('app.string.border_logo_badge_red'),
        $r('app.media.brand_leica_red'), false)];
    }
    return [base];
  }

  static hasLogo(brand: CameraBrand): boolean {
    return BrandLogoStore.variantsOf(brand).length > 0;
  }

  /** 把任意下标夹到该品牌的合法变体范围内。 */
  static clampVariant(brand: CameraBrand, index: number): number {
    const count = BrandLogoStore.variantsOf(brand).length;
    if (count <= 0) {
      return 0;
    }
    const i = Math.round(index);
    return i < 0 ? 0 : (i >= count ? count - 1 : i);
  }

  /**
   * 释放缓存里的 Logo。
   *
   * 编辑页退出时调用：同一时间只会用到一种变体、1~2 种颜色，没必要一直占着
   * 几百 KB 到 1 MB 一块的 PixelMap。下次进页面重新取一次即可。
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
   * 取「品牌 + 变体 + 颜色」对应的 Logo。
   *
   * @param color 说明文字颜色（`#RRGGBB`）；原色素材忽略该参数
   * @returns 可直接贴图的 PixelMap；没有素材或解码失败返回 null（调用方只是不画）
   */
  static async get(ctx: common.UIAbilityContext, brand: CameraBrand,
    variantIndex: number, color: string): Promise<image.PixelMap | null> {
    const variants = BrandLogoStore.variantsOf(brand);
    if (variants.length === 0) {
      return null;
    }
    const index = BrandLogoStore.clampVariant(brand, variantIndex);
    const variant = variants[index];
    const key = `${brand}|${variant.key}|${variant.tinted ? color : 'color'}`;
    const cached = CACHE.get(key);
    if (cached !== undefined) {
      return cached;
    }
    let src: image.ImageSource | null = null;
    let decoded: image.PixelMap | null = null;
    try {
      const bytes = ctx.resourceManager.getMediaContentSync(variant.resource.id);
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
      if (!variant.tinted) {
        // 原色素材：直接缓存解码结果，不再释放
        const kept = decoded;
        decoded = null;
        if (CACHE.size < MAX_CACHE) {
          CACHE.set(key, kept);
        }
        return kept;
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
