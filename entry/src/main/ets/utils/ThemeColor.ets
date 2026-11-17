import { CustomColors, CustomTheme } from '@kit.ArkUI';
import { ThemeColorStore } from '../model/ThemeColorStore';

/**
 * 品牌主题色。
 *
 * 背景：项目的颜色分两层，背景/文本/分割线等仍走 `app.color.*` 资源，由资源
 * 限定符自动切浅色/深色；品牌主色则要随用户选择在运行时切换，资源限定符做不到，
 * 所以集中在这里用代码常量表达。页面里仍然只引用 token，不写裸色。
 *
 * 取色口径（2026-11-17）：
 * - 鸿蒙蓝：#0A59F7 是 HarmonyOS 设计规范里的 brand 浅色值；深色沿用项目既有的
 *   #4C91FF（规范里的深色 brand 是 #317AF7，这里不改默认观感）。
 * - 尼康黄：#FFE100，取自 nikon.com 官方 logo SVG。
 * - 佳能红：#CC0000，Canon Corporate Identity 规范的 sRGB / Hex 参考值。
 * - 索尼银：Sony 规范只定义 Sony black（#000000），没有官方银色 hex；这里按
 *   「黑 + 银」的产品语言调了一档中性银，仅作界面主题色。
 * - 富士红：#E6002E，从 fujifilm.com 官方 logo PNG 采样得到。
 * - 松下蓝：#0041C0，Panasonic 品牌规范（PMS 293C / R0 G65 B192 / Hex 0041c0）。
 *
 * 金属层（2026-11-17）：尼康黄 / 索尼银额外带一套 MetalPalette，用于主按钮、
 * 选中胶囊、主题色块等「关键面」。主题 token 本身仍是实色（CustomColors 的
 * 字段类型是 ResourceColor，系统组件也只吃实色），金属只作为自定义表面的
 * linearGradient + 上下受光边，不能交给 WithTheme。
 *
 * 每套品牌色分五个用途，避免把「填充色」直接当文字色：
 * - fill：实心按钮、进度、状态点等品牌面；
 * - onFill：压在 fill 上的文字/图标；
 * - text：白/黑中性底上的品牌色文字与图标（尼康黄、索尼银在浅色下必须压深，
 *   否则黄字/银字在白底上看不清）；
 * - soft：品牌色的半透明底，用于次级按钮、选中块；
 * - pale：品牌色的实色淡底，用于「进行中」按钮和示意图渐变。
 */
export class BrandColors {
  readonly fill: string;
  readonly onFill: string;
  readonly text: string;
  readonly soft: string;
  /** 20% 品牌色，给系统组件的选中背景（compEmphasizeSecondary）用。 */
  readonly strong: string;
  readonly pale: string;

  constructor(fill: string, onFill: string, text: string, soft: string, pale: string) {
    this.fill = fill;
    this.onFill = onFill;
    this.text = text;
    this.soft = soft;
    this.strong = `#33${fill.substring(1)}`;
    this.pale = pale;
  }
}

/**
 * 金属表面的一档。
 *
 * 主题 token 只能是实色（CustomColors 的字段类型是 ResourceColor），所以金属
 * 质感单独做成表面参数：linearGradient 负责主渐变，rimTop / rimBottom 是上下
 * 各 1vp 的受光边与背光边。这里只用静态渐变，不叠加 systemMaterial，避免把
 * 主按钮变成高功耗的玻璃材质。
 */
export class MetalSurface implements LinearGradientOptions {
  angle: number;
  colors: Array<[ResourceColor, number]>;
  /** 顶部 1vp 受光边。 */
  rimTop: string;
  /** 左右两侧的水平过渡边，避免只有上下两条硬边。 */
  rimSide: string;
  /** 底部 1vp 背光边。 */
  rimBottom: string;

  constructor(angle: number, colors: Array<[ResourceColor, number]>,
    rimTop: string, rimSide: string, rimBottom: string) {
    this.angle = angle;
    this.colors = colors;
    this.rimTop = rimTop;
    this.rimSide = rimSide;
    this.rimBottom = rimBottom;
  }
}

export class MetalPalette {
  readonly light: MetalSurface;
  readonly dark: MetalSurface;

  constructor(light: MetalSurface, dark: MetalSurface) {
    this.light = light;
    this.dark = dark;
  }
}

export class ThemeOption {
  readonly key: string;
  readonly label: ResourceStr;
  readonly swatch: string;
  readonly light: BrandColors;
  readonly dark: BrandColors;
  /** 只有尼康黄 / 索尼银有金属表面；其他主题为 null。 */
  readonly metal: MetalPalette | null;

  constructor(key: string, label: ResourceStr, light: BrandColors, dark: BrandColors,
    metal: MetalPalette | null = null) {
    this.key = key;
    this.label = label;
    this.swatch = light.fill;
    this.light = light;
    this.dark = dark;
    this.metal = metal;
  }
}

/** 系统组件（Select / Toggle / Slider 等）用的自定义配色。 */
class AppColors implements CustomColors {
  brand: ResourceColor;
  fontEmphasize: ResourceColor;
  iconEmphasize: ResourceColor;
  backgroundEmphasize: ResourceColor;
  compBackgroundEmphasize: ResourceColor;
  compEmphasizeSecondary: ResourceColor;
  compEmphasizeTertiary: ResourceColor;
  fontOnPrimary: ResourceColor;
  iconOnPrimary: ResourceColor;
  interactiveFocus: ResourceColor;
  interactiveSelect: ResourceColor;
  interactiveActive: ResourceColor;

  constructor(colors: BrandColors) {
    // brand 是系统组件里「高亮文字/图标/开关」的颜色，用可读的 text 而不是 fill：
    // 尼康黄、索尼银如果把 fill 直接交给 brand，浅色下会看不清。
    this.brand = colors.text;
    this.fontEmphasize = colors.text;
    this.iconEmphasize = colors.text;
    this.backgroundEmphasize = colors.fill;
    this.compBackgroundEmphasize = colors.fill;
    this.compEmphasizeSecondary = colors.strong;
    this.compEmphasizeTertiary = colors.soft;
    this.fontOnPrimary = colors.onFill;
    this.iconOnPrimary = colors.onFill;
    this.interactiveFocus = colors.fill;
    this.interactiveSelect = colors.strong;
    this.interactiveActive = colors.fill;
  }
}

class AppCustomTheme implements CustomTheme {
  colors: CustomColors;
  darkColors: CustomColors;

  constructor(light: CustomColors, dark: CustomColors) {
    this.colors = light;
    this.darkColors = dark;
  }
}

export class ThemeColor {
  static readonly DEFAULT_KEY: string = ThemeColorStore.DEFAULT_KEY;

  private static readonly OPTIONS: ThemeOption[] = [
    new ThemeOption(
      'harmony',
      $r('app.string.theme_harmony_blue'),
      new BrandColors('#0A59F7', '#FFFFFF', '#0A59F7', '#140A59F7', '#EAF1FF'),
      new BrandColors('#4C91FF', '#000000', '#4C91FF', '#264C91FF', '#1F3A66')
    ),
    new ThemeOption(
      'nikon',
      $r('app.string.theme_nikon_yellow'),
      new BrandColors('#FFE100', '#000000', '#7A5C00', '#14FFE100', '#FFF8CC'),
      new BrandColors('#FFE100', '#000000', '#FFE100', '#26FFE100', '#3A3512'),
      new MetalPalette(
        new MetalSurface(150, [
          ['#FFFDF2', 0.0], ['#FFF3A8', 0.12], ['#FFE100', 0.32],
          ['#E8B900', 0.56], ['#F5D21C', 0.78], ['#FFF2A6', 1.0]
        ], '#B3FFFFFF', '#4DFFFFFF', '#33000000'),
        new MetalSurface(150, [
          ['#FFF9D6', 0.0], ['#FFE968', 0.14], ['#FFE100', 0.34],
          ['#E0B800', 0.58], ['#F2CE1A', 0.78], ['#FFE98A', 1.0]
        ], '#80FFFFFF', '#33FFFFFF', '#4D000000')
      )
    ),
    new ThemeOption(
      'canon',
      $r('app.string.theme_canon_red'),
      new BrandColors('#CC0000', '#FFFFFF', '#CC0000', '#14CC0000', '#FCE8E8'),
      new BrandColors('#CC0000', '#FFFFFF', '#FF6B6B', '#26CC0000', '#4A1A1A')
    ),
    new ThemeOption(
      'sony',
      $r('app.string.theme_sony_silver'),
      new BrandColors('#A9A9AE', '#000000', '#5C5C63', '#1FA9A9AE', '#F0F0F2'),
      new BrandColors('#C7C7CC', '#000000', '#D6D6DB', '#33C7C7CC', '#3A3A3D'),
      new MetalPalette(
        new MetalSurface(165, [
          ['#FFFFFF', 0.0], ['#E8E8EC', 0.10], ['#C9C9CF', 0.30],
          ['#9A9AA1', 0.55], ['#C2C2C8', 0.76], ['#F2F2F5', 1.0]
        ], '#CCFFFFFF', '#59FFFFFF', '#33000000'),
        new MetalSurface(165, [
          ['#F5F5F8', 0.0], ['#DADAE0', 0.12], ['#B7B7BE', 0.34],
          ['#8F8F95', 0.58], ['#ADADB5', 0.78], ['#E6E6EB', 1.0]
        ], '#99FFFFFF', '#3DFFFFFF', '#4D000000')
      )
    ),
    new ThemeOption(
      'fujifilm',
      $r('app.string.theme_fujifilm_red'),
      new BrandColors('#E6002E', '#FFFFFF', '#C40027', '#14E6002E', '#FCE6EA'),
      new BrandColors('#E6002E', '#FFFFFF', '#FF6B84', '#26E6002E', '#4A1520')
    ),
    new ThemeOption(
      'panasonic',
      $r('app.string.theme_panasonic_blue'),
      new BrandColors('#0041C0', '#FFFFFF', '#0041C0', '#140041C0', '#E6EDF9'),
      new BrandColors('#0041C0', '#FFFFFF', '#6FA8FF', '#260041C0', '#142E5A')
    )
  ];

  static options(): ThemeOption[] {
    return ThemeColor.OPTIONS;
  }

  static find(key: string): ThemeOption {
    for (let i = 0; i < ThemeColor.OPTIONS.length; i++) {
      if (ThemeColor.OPTIONS[i].key === key) {
        return ThemeColor.OPTIONS[i];
      }
    }
    return ThemeColor.OPTIONS[0];
  }

  /** 当前品牌。读 themeKey，调用方在 build 里取色即可自动订阅。 */
  static current(): ThemeOption {
    return ThemeColor.find(ThemeColorStore.getInstance().themeKey);
  }

  static key(): string {
    return ThemeColorStore.getInstance().themeKey;
  }

  /** 当前有效深浅色。由 Index 在启动/切换/系统主题变化时维护。 */
  static isDark(): boolean {
    return ThemeColorStore.getInstance().dark;
  }

  /** 品牌面：实心按钮、进度、状态点、选中块。 */
  static fill(): string {
    const option = ThemeColor.current();
    return ThemeColor.isDark() ? option.dark.fill : option.light.fill;
  }

  /** 压在品牌面上的文字/图标。 */
  static onFill(): string {
    const option = ThemeColor.current();
    return ThemeColor.isDark() ? option.dark.onFill : option.light.onFill;
  }

  /** 中性底上的品牌色文字/图标；浅色下尼康黄、索尼银会换成压深的可读值。 */
  static text(): string {
    const option = ThemeColor.current();
    return ThemeColor.isDark() ? option.dark.text : option.light.text;
  }

  /** 品牌色的半透明底。 */
  static soft(): string {
    const option = ThemeColor.current();
    return ThemeColor.isDark() ? option.dark.soft : option.light.soft;
  }

  /** 品牌色的实色淡底。 */
  static pale(): string {
    const option = ThemeColor.current();
    return ThemeColor.isDark() ? option.dark.pale : option.light.pale;
  }

  /** Canvas / 地图线：在浅色底与深色底上都要看得清，所以取可读的 text。 */
  static canvasHex(): string {
    return ThemeColor.text();
  }

  /** 地图折线要 number（0xAARRGGBB），与 canvasHex 同源。 */
  static canvasInt(): number {
    return ThemeColor.hexToInt(ThemeColor.canvasHex());
  }

  /** 当前主题是否真的有金属表面（尼康黄 / 索尼银）且用户没有关掉。 */
  static metalActive(): boolean {
    return ThemeColorStore.getInstance().metalEnabled !== false
      && ThemeColor.current().metal !== null;
  }

  /** 主题色块预览用：只看这个选项有没有金属层，不要求当前主题是它。 */
  static metalPreviewEnabled(option: ThemeOption): boolean {
    return ThemeColorStore.getInstance().metalEnabled !== false && option.metal !== null;
  }

  /** 小圆旋钮用：中心偏左上的径向高光，比线性条纹更像抛光金属球。 */
  static metalKnobGradient(size: number): RadialGradientOptions | undefined {
    const surface = ThemeColor.metalGradient();
    if (surface === undefined) {
      return undefined;
    }
    const c = surface.colors;
    if (c.length < 4) {
      return undefined;
    }
    const options: RadialGradientOptions = {
      center: [size * 0.32, size * 0.28],
      radius: size * 0.74,
      colors: [[c[1][0], 0.0], [c[2][0], 0.52], [c[3][0], 1.0]]
    };
    return options;
  }

  /** 当前主题的金属渐变；不是尼康/索尼或开关关闭时返回 undefined。 */
  static metalGradient(): MetalSurface | undefined {
    if (!ThemeColor.metalActive()) {
      return undefined;
    }
    const metal = ThemeColor.current().metal;
    if (metal === null) {
      return undefined;
    }
    return ThemeColor.isDark() ? metal.dark : metal.light;
  }

  /** 金属表面的上下受光边；关闭时返回 0 宽边框。 */
  static metalBorder(): BorderOptions {
    const surface = ThemeColor.metalGradient();
    if (surface === undefined) {
      return ThemeColor.noBorder();
    }
    const border: BorderOptions = {
      width: 1,
      color: {
        top: surface.rimTop, left: surface.rimSide,
        right: surface.rimSide, bottom: surface.rimBottom
      }
    };
    return border;
  }

  /** 主题色块用：固定取浅色金属面，深色模式下色块仍能看出品牌金属。 */
  static metalGradientFor(option: ThemeOption): MetalSurface | undefined {
    if (!ThemeColor.metalPreviewEnabled(option)) {
      return undefined;
    }
    const metal = option.metal;
    if (metal === null) {
      return undefined;
    }
    return metal.light;
  }

  static metalBorderFor(option: ThemeOption): BorderOptions {
    const surface = ThemeColor.metalGradientFor(option);
    if (surface === undefined) {
      return ThemeColor.noBorder();
    }
    const border: BorderOptions = {
      width: 1,
      color: {
        top: surface.rimTop, left: surface.rimSide,
        right: surface.rimSide, bottom: surface.rimBottom
      }
    };
    return border;
  }

  /** 非金属态的普通描边；给选中圈等复用。 */
  static borderOf(width: number, color: ResourceColor): BorderOptions {
    const border: BorderOptions = { width: width, color: color };
    return border;
  }

  static noBorder(): BorderOptions {
    const none: BorderOptions = { width: 0 };
    return none;
  }

  /**
   * 给根节点 WithTheme 用；浅色/深色两套一次给全。
   *
   * 这里只给系统组件实色 token；金属表面不能塞进 CustomColors，必须由页面在
   * 自己的自定义组件上叠 linearGradient。
   */
  static customTheme(): CustomTheme {
    const option = ThemeColor.find(ThemeColorStore.getInstance().themeKey);
    return new AppCustomTheme(new AppColors(option.light), new AppColors(option.dark));
  }

  private static hexToInt(hex: string): number {
    return (0xFF000000 | parseInt(hex.substring(1), 16)) >>> 0;
  }
}
