/**
 * 照片边框（后处理第一项）的数据模型。
 *
 * 边框的产物 = 一张新图：画布底色（纯色或照片自身模糊铺底）+ 按比例缩放的照片
 * + 可选的说明文字（品牌机型 / 拍摄参数 / 日期）与品牌 Logo。
 * 所有尺寸都用「照片短边」的比例
 * 表达，才能在同一套绘制代码里同时服务屏幕预览（vp）与全尺寸导出（px）。
 *
 * 预设只负责给出**版式**默认值（边距 / 圆角 / 阴影 / 对齐 / 分栏）；用户改过的任何一项
 * 都会覆盖预设，所以选项是「扁平对象」而不是「预设 + 覆盖表」，页面直接整体替换对象
 * 即可触发重绘。
 *
 * **底色不属于预设**：预设不再自带颜色（2026-11-17 取消了「白边 / 黑边」两个样式），
 * 画布颜色只由编辑页的「底色」一行决定。否则「黑边」样式 + 白色底色会自相矛盾：
 * 样式名说的颜色和色块选的颜色不是一个来源。换样式时页面会把当前底色带过去，
 * 只有「恢复该样式默认值」才回到白色。
 *
 * 默认值参考了常见相机水印工具的构图：画册样式照片满幅、底边留信息带；
 * 背景模糊样式照片占宽约 3/4、圆角 + 投影。
 */
import { CameraBrand } from '../utils/CameraBrand';

/**
 * 边框预设：只描述版式，**不描述颜色**。
 *
 * 以前有 `White` / `Black` 两个默认值只差底色的样式，和面板里的「底色」一行重复，
 * 选了「黑边」再把底色改成白，两边就打架。现在画册只剩一个 `Album`，
 * 颜色一律由「底色」控制。
 */
export enum BorderPreset {
  /** 不加边框：用于对照原图。 */
  Original = 'original',
  /** 画册：照片满幅，底部信息带，左右双栏。 */
  Album = 'album',
  /** 卡片：画册的双栏说明文字，照片四周留边、带圆角与投影。 */
  Card = 'card',
  /** 拍立得：四周留白、底部更宽、居中署名、轻投影。 */
  Polaroid = 'polaroid',
  /** 背景模糊：照片自身模糊铺满画布，原图居中带圆角。 */
  Blur = 'blur'
}

/** 说明文字的水平对齐方式。 */
export enum BorderAlign {
  Left = 'left',
  Center = 'center',
  Right = 'right'
}

/** 导入照片时可用的说明文字（只做展示，不参与下载记录）。 */
@ObservedV2
export class BorderPhotoMeta {
  /** 品牌 + 型号的展示串，例如 Nikon Z8（页面副标题用，见 utils/CameraBrand）。 */
  @Trace model: string = '';
  /** 品牌展示名，例如 Nikon；说明文字里的「品牌名」开关控制它是否出现。 */
  @Trace brandName: string = '';
  /** 去掉品牌前缀后的型号，例如 Z8；说明文字里的「机型」开关控制它是否出现。 */
  @Trace modelName: string = '';
  /** 识别出的品牌，用于取品牌 Logo。 */
  @Trace brand: CameraBrand = CameraBrand.Unknown;
  /** 该品牌是否有内置 Logo 素材：没有时不显示「品牌 Logo」开关。 */
  @Trace logoAvailable: boolean = false;
  /** 一行拍摄参数，例如 50mm f/1.8 1/1600s ISO64。 */
  @Trace params: string = '';
  /** 日期，例如 2026-01-10 15:56。 */
  @Trace date: string = '';
  /**
   * 拍摄人姓名（署名），来自设置页的「拍摄人」。
   * 空串表示没设置，此时边框面板里不出现「拍摄人」开关、说明文字里也不占一行。
   */
  @Trace photographer: string = '';
  /** 文件名（无扩展名），保存时作为标题的一部分。 */
  @Trace baseName: string = '';
  /**
   * 位置，精确到市（如 `上海`、`Tokyo`）。来自原图 EXIF 的 GPS，没有就按拍摄时间
   * 匹配应用自己的轨迹，再逆地理编码成城市名；空串表示拿不到。
   */
  @Trace location: string = '';
  /** EXIF 自带的 35mm 等效焦距（`FocalLengthIn35mmFilm`，mm）；0 = 没写。 */
  @Trace focal35: number = 0;
  /** 焦平面分辨率推出来的传感器宽度（mm）；0 = 推不出来。等效焦距换算的最后一个兜底。 */
  @Trace sensorWidthMm: number = 0;
}

/** 边框选项。默认值 = 画册样式 + 纯白底。 */
@ObservedV2
export class BorderOptions {
  @Trace preset: BorderPreset = BorderPreset.Album;
  /** 边距占照片短边的比例（0 ~ 0.30）。 */
  @Trace marginRatio: number = 0;
  /** 照片圆角的视觉半径占照片短边的比例（0 ~ 0.08），实际过渡延伸到 1.528 倍。 */
  @Trace radiusRatio: number = 0;
  /** 纯色底。模糊底不使用该字段。 */
  @Trace backgroundColor: string = '#FFFFFF';
  /** 背景模糊的强度（相对照片短边的千分比，1 ~ 60）。 */
  @Trace blurRadius: number = 26;
  /** 字号倍数（0.7 ~ 1.5）。 */
  @Trace textScale: number = 1;
  /** 机型（型号本身，如 Z8）。默认显示。 */
  @Trace showModel: boolean = true;
  /** 品牌名（如 Nikon）。默认不显示，品牌靠 Logo 表达。 */
  @Trace showBrandName: boolean = false;
  @Trace showParams: boolean = true;
  @Trace showDate: boolean = true;
  /** 拍摄人署名；名字来自设置，没有名字时这一行不会出现。 */
  @Trace showPhotographer: boolean = true;
  /** 位置（城市）；拿不到位置时这一项不出现。 */
  @Trace showLocation: boolean = true;
  /**
   * 等效焦距：实际焦距后面跟一个括号里的 35mm 等效值（`50mm (75mm)`）。
   * 全画幅（等效值与实际值相同）不会重复写一遍。
   */
  @Trace showFocalEq: boolean = true;
  /**
   * 手动指定的画幅（`utils/SensorFormat` 的 key）：空 = 自动识别，`none` = 不换算。
   * 胶片扫描件通常只有扫描仪型号，自动识别无从下手，靠这一项手动选。
   */
  @Trace formatKey: string = '';
  /** 品牌 Logo：识别出品牌且有素材时才会画。 */
  @Trace showBrandLogo: boolean = true;
  /** 品牌 Logo 的变体下标（品牌的 `variantsOf()` 顺序），越界时由页面夹回范围。 */
  @Trace logoVariant: number = 0;
  @Trace align: BorderAlign = BorderAlign.Left;
  /** 投影；拍立得与背景模糊默认打开。 */
  @Trace shadow: boolean = false;
}

/** 预设的默认选项。底色一律回到 `BorderOptions` 的默认白（预设不管颜色）。 */
export function borderOptionsFor(preset: BorderPreset): BorderOptions {
  const opt = new BorderOptions();
  opt.preset = preset;
  if (preset === BorderPreset.Original) {
    opt.marginRatio = 0;
    opt.showModel = false;
    opt.showBrandName = false;
    opt.showParams = false;
    opt.showDate = false;
    opt.showLocation = false;
    opt.showPhotographer = false;
    opt.showBrandLogo = false;
    return opt;
  }
  if (preset === BorderPreset.Polaroid) {
    opt.marginRatio = 0.06;
    opt.radiusRatio = 0.008;
    opt.align = BorderAlign.Center;
    opt.shadow = true;
    return opt;
  }
  if (preset === BorderPreset.Blur) {
    opt.marginRatio = 0.16;
    opt.radiusRatio = 0.02;
    opt.align = BorderAlign.Center;
    opt.blurRadius = 42;
    opt.shadow = true;
    return opt;
  }
  if (preset === BorderPreset.Card) {
    // 卡片：画册的版式 + 四周留边、圆角与投影
    opt.marginRatio = 0.05;
    opt.radiusRatio = 0.02;
    opt.shadow = true;
    opt.align = BorderAlign.Left;
    return opt;
  }
  // Album：照片满幅 + 底部信息带，说明文字左右双栏
  opt.align = BorderAlign.Left;
  return opt;
}

/** 是否有说明文字。 */
export function borderHasCaption(opt: BorderOptions): boolean {
  return opt.showModel || opt.showBrandName || opt.showParams || opt.showDate ||
    opt.showLocation || opt.showPhotographer;
}

/** 边框底色是否走「照片自身模糊铺底」。只有 Blur 预设会用到。 */
export function borderUsesBlur(opt: BorderOptions): boolean {
  return opt.preset === BorderPreset.Blur;
}

/** 画册样式用左右双栏（机型在左，参数 / 日期在右）。 */
export function borderUsesSplitCaption(opt: BorderOptions): boolean {
  return opt.preset === BorderPreset.Album || opt.preset === BorderPreset.Card;
}
