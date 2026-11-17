import { AbilityConstant, common, Configuration, ConfigurationConstant, EnvironmentCallback } from '@kit.AbilityKit';
import { CustomTheme } from '@kit.ArkUI';
import { CameraService } from '../services/CameraService';
import { GpsRecorder } from '../services/GpsRecorder';
import { GpsGeocoder } from '../services/GpsGeocoder';
import { ExifGeotagger } from '../services/ExifGeotagger';
import { SettingsStore } from '../model/SettingsStore';
import { CustomTransition } from '../CustomTransition/CustomNavigationUtils';
import { WindowUtils } from '../utils/WindowUtils';
import { L10n } from '../utils/L10n';
import { ThemeColor } from '../utils/ThemeColor';
import { ThemeColorStore } from '../model/ThemeColorStore';

@Entry
@ComponentV2
struct Index {
  private pageInfos: NavPathStack = new NavPathStack();
  private gpsRecorder: GpsRecorder = GpsRecorder.getInstance();
  private svc: CameraService = CameraService.getInstance();
  @Local settings: SettingsStore = SettingsStore.getInstance();
  @Local themeStore: ThemeColorStore = ThemeColorStore.getInstance();
  @Local customTheme: CustomTheme = ThemeColor.customTheme();
  private appCtx: common.ApplicationContext | null = null;
  private envCallbackId: number = -1;

  aboutToAppear(): void {
    const hostCtx = this.getUIContext().getHostContext();

    // Initialize dark mode
    if (this.settings.darkMode !== ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET) {
      this.applyDarkMode(this.settings.darkMode);
    } else {
      // Following the system theme: still make the bars match on cold start,
      // because leaving them untouched keeps whatever was last painted.
      const dark = WindowUtils.isDarkMode(hostCtx);
      this.themeStore.dark = dark;
      WindowUtils.applyThemeSystemBars(dark);
    }

    // Initialize services
    if (hostCtx) {
      const ctx = hostCtx as common.UIAbilityContext;
      // 预览器等入口没有走 EntryAbility.onCreate，这里补一次注入。
      L10n.init(ctx.resourceManager);
      this.svc.initLogPath(ctx.filesDir);
      this.svc.initDownloadDir(ctx.filesDir, ctx);
      this.gpsRecorder.init(ctx.filesDir, this.svc.getLog(), ctx);
      GpsGeocoder.getInstance().init(ctx.filesDir);
      ExifGeotagger.setLog(this.svc.getLog());
      this.gpsRecorder.autoStart();
    }

    // 应用内没有 onConfigurationUpdate；系统深浅色变化要靠这个回调同步品牌色的
    // 深浅取值和系统栏图标色。设置页显式设置深浅色时，这里读到的仍是应用的有效值。
    this.registerEnvironment();

    // 旧版本或已删除的品牌 key 回落到默认，避免设置页没有任何选中态。
    this.themeStore.themeKey = ThemeColor.current().key;
    // 旧对象恢复时可能没有 metalEnabled，缺省按开。
    this.themeStore.ensureDefaults();

    // Push the main tab screen as the initial Navigation destination
    this.pageInfos.pushPath({ name: 'MainScreen' });
  }

  @Monitor('themeStore.themeKey')
  onThemeColorChange(): void {
    this.customTheme = ThemeColor.customTheme();
  }

  @Monitor('settings.darkMode')
  onDarkModeChange(mon: IMonitor) {
    const mode = mon.value()?.now as number;
    if (mode !== undefined) {
      this.applyDarkMode(mode);
    }
  }

  applyDarkMode(mode: number): void {
    const ctx = this.getUIContext().getHostContext();
    try {
      if (ctx) {
        (ctx as common.UIAbilityContext).getApplicationContext().setColorMode(mode);
      }
    } catch (_e) { /* ignore */ }
    // Keep the system bars in step with the theme. Read from the requested
    // mode where it is explicit, because the configuration change triggered
    // by setColorMode() may not have been applied yet at this point.
    let dark: boolean;
    if (mode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
      dark = true;
    } else if (mode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
      dark = false;
    } else {
      dark = WindowUtils.isDarkMode(ctx);
    }
    // 代码里取品牌色时要知道当前深浅色；资源系统只负责 app.color.* 那部分。
    this.themeStore.dark = dark;
    WindowUtils.applyThemeSystemBars(dark);
  }

  aboutToDisappear(): void {
    if (this.appCtx !== null && this.envCallbackId >= 0) {
      this.appCtx.off('environment', this.envCallbackId).catch((_e: Error) => {
        // best effort
      });
      this.appCtx = null;
      this.envCallbackId = -1;
    }
  }

  private registerEnvironment(): void {
    if (this.envCallbackId >= 0) {
      return;
    }
    const hostCtx = this.getUIContext().getHostContext();
    if (!hostCtx) {
      return;
    }
    const envCb: EnvironmentCallback = {
      onMemoryLevel: (_level: AbilityConstant.MemoryLevel): void => {
      },
      onConfigurationUpdated: (_config: Configuration): void => {
        const dark = WindowUtils.isDarkMode(hostCtx);
        if (dark === this.themeStore.dark) {
          return;
        }
        this.themeStore.dark = dark;
        WindowUtils.applyThemeSystemBars(dark);
      }
    };
    try {
      this.appCtx = (hostCtx as common.UIAbilityContext).getApplicationContext();
      this.envCallbackId = this.appCtx.on('environment', envCb);
    } catch (_e) {
      this.appCtx = null;
      this.envCallbackId = -1;
    }
  }

  build() {
    WithTheme({ theme: this.customTheme }) {
      Navigation(this.pageInfos)
        .hideNavBar(true)
        .customNavContentTransition((from: NavContentInfo, to: NavContentInfo, operation: NavigationOperation) => {
          // Require both pages to exist and have names
          if ((!from || !to) || (!from.name || !to.name)) {
            return undefined;
          }

          // Validate that both pages have registered animation callbacks
          const fromParam = CustomTransition.getInstance().getAnimateParam(from.index);
          const toParam = CustomTransition.getInstance().getAnimateParam(to.index);
          if (!fromParam.animation || !toParam.animation) {
            return undefined;
          }

          // Build the custom animation descriptor
          const customAnimation: NavigationAnimatedTransition = {
            onTransitionEnd: (_isSuccess: boolean) => {
              this.svc.getLog().add('transition ended, isSuccess=' + _isSuccess);
            },
            timeout: 2000,
            transition: (transitionProxy: NavigationTransitionProxy) => {
              if (fromParam.animation) {
                fromParam.animation(operation === NavigationOperation.PUSH, true, transitionProxy);
              }
              if (toParam.animation) {
                toParam.animation(operation === NavigationOperation.PUSH, false, transitionProxy);
              }
            }
          };
          return customAnimation;
        })
        // 注意：ArkUI Navigation 不要再加 ignoreLayoutSafeArea(TOP)
        // 会把 NavDestination 的标题栏整个推出可视区（实测标题栏直接消失）
    }
  }
}
