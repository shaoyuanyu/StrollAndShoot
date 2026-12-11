import { PersistenceV2 } from '@kit.ArkUI';

/**
 * 主题色选择。
 *
 * 与 `SettingsStore` 分开存：这里只放「用户选的品牌」和「当前是否深色」两个运行时
 * 事实，避免把整份设置对象暴露给每一个取色的组件。
 *
 * `themeKey` 持久化；`dark` 只是运行时缓存，由 `Index` 在启动、设置改动与系统主题
 * 变化时写入，供 `ThemeColor` 在代码里选浅色/深色那一套品牌值（资源系统只能按
 * `colorMode` 选 base/dark，选不了品牌）。
 */
@ObservedV2
export class ThemeColorStore {
  static readonly KEY = 'theme_color';
  static readonly DEFAULT_KEY = 'harmony';

  @Trace themeKey: string = ThemeColorStore.DEFAULT_KEY;
  /** 当前有效深浅色。切换时由 Index 同步，不要直接改成持久化事实。 */
  @Trace dark: boolean = false;
  /** 尼康黄 / 索尼银的金属表面开关；其他主题没有金属层，这个值只保留偏好。 */
  @Trace metalEnabled: boolean = true;

  private static instance_: ThemeColorStore;

  /**
   * 旧版本持久化的 ThemeColorStore 可能没有 metalEnabled 字段（PersistenceV2
   * 恢复旧对象时不会补新字段），缺省按开处理。Index 启动时调用一次。
   */
  ensureDefaults(): void {
    if (typeof this.metalEnabled !== 'boolean') {
      this.metalEnabled = true;
    }
  }

  static getInstance(): ThemeColorStore {
    if (!ThemeColorStore.instance_) {
      ThemeColorStore.instance_ = PersistenceV2.globalConnect({
        type: ThemeColorStore,
        key: ThemeColorStore.KEY,
        defaultCreator: () => new ThemeColorStore()
      })!;
    }
    return ThemeColorStore.instance_;
  }
}
