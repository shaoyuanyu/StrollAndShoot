import { ThemeColor } from '../utils/ThemeColor';

/**
 * 金属质感的 Switch。
 *
 * Toggle 的 `selectedColor` / `switchStyle.pointColor` 只接受 ResourceColor，
 * 拿不到渐变；官方给的自定义入口是 `contentModifier`。这里保留 Toggle 的
 * 状态、enabled、onChange 与 triggerChange 语义，只把内容区画成金属轨道 +
 * 金属滑块。非尼康黄/索尼银或金属开关关闭时回落到系统 Toggle。
 *
 * 注意：contentModifier 区域内点击不会自动触发原 Toggle 的 onChange，必须由
 * 自定义内容调用 config.triggerChange(...)（官方自定义内容文档的约定）。
 */

const SWITCH_W: number = 44;
const SWITCH_H: number = 26;
const KNOB_SIZE: number = 22;
const KNOB_TRAVEL: number = 18;

class MetalSwitchModifier implements ContentModifier<ToggleConfiguration> {
  /**
   * 这两个字段不参与绘制，只用来在主题/深浅色变化时换一个 modifier 实例，
   * 让 Toggle 重新应用自定义内容（否则渐变可能停在旧主题上）。
   */
  private readonly themeKey: string;
  private readonly dark: boolean;

  constructor(themeKey: string, dark: boolean) {
    this.themeKey = themeKey;
    this.dark = dark;
  }

  applyContent(): WrappedBuilder<[ToggleConfiguration]> {
    return wrapBuilder(buildMetalSwitch);
  }
}

@Builder
function buildMetalSwitch(config: ToggleConfiguration) {
  Stack({ alignContent: Alignment.Start }) {
    // 轨道：开=品牌金属，关=中性轨道。
    Row()
      .width(SWITCH_W)
      .height(SWITCH_H)
      .borderRadius(SWITCH_H / 2)
      .backgroundColor(config.isOn ? ThemeColor.fill() : $r('app.color.control_track'))
      .linearGradient(config.isOn ? ThemeColor.metalGradient() : undefined)
      .border(config.isOn ? ThemeColor.metalBorder() : ThemeColor.noBorder())
      .clip(true)
      .hitTestBehavior(HitTestMode.None)

    // 滑块：无论开关态都保持金属，开关的质感主要落在它身上。
    Row()
      .width(KNOB_SIZE)
      .height(KNOB_SIZE)
      .borderRadius(KNOB_SIZE / 2)
      .margin({ left: 2 })
      .backgroundColor(ThemeColor.fill())
      .radialGradient(ThemeColor.metalKnobGradient(KNOB_SIZE))
      .border(ThemeColor.metalBorder())
      .clip(true)
      .hitTestBehavior(HitTestMode.None)
      .translate({ x: config.isOn ? KNOB_TRAVEL : 0 })
      .animation({ duration: 160, curve: Curve.EaseOut })
  }
  .width(SWITCH_W)
  .height(SWITCH_H)
  .opacity(config.enabled ? 1 : 0.4)
  .onClick(() => {
    if (config.enabled) {
      config.triggerChange(!config.isOn);
    }
  })
}

@ComponentV2
export struct MetalSwitch {
  @Param isOn: boolean = false;
  @Param switchEnabled: boolean = true;
  @Event onChange: (on: boolean) => void = (_on: boolean) => {};

  build() {
    if (ThemeColor.metalActive()) {
      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .width(SWITCH_W)
        .height(SWITCH_H)
        .margin(0)
        .enabled(this.switchEnabled)
        .contentModifier(new MetalSwitchModifier(ThemeColor.key(), ThemeColor.isDark()))
        .onChange((on: boolean) => { this.onChange(on); })
    } else {
      // 没有金属时保持系统 Switch，不改变原有观感。
      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .margin(0)
        .enabled(this.switchEnabled)
        .onChange((on: boolean) => { this.onChange(on); })
    }
  }
}
