import { pasteboard } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { SymbolGlyphModifier, uiMaterial } from '@kit.ArkUI';

import { CameraLinkMode } from '../model/CameraLinkMode';
import { cameraStandeeLabel } from '../utils/CameraStandee';
import { CameraModelStore } from '../model/CameraModelStore';
import { CameraService } from '../services/CameraService';
import { SavedCameraStore, type SavedCamera } from '../services/SavedCameraStore';
import { ExifGeotagger } from '../services/ExifGeotagger';
import { HandednessService } from '../services/HandednessService';
import { UsbAttachWatcher } from '../services/UsbAttachWatcher';
import { GalleryPage } from './GalleryPage';
import { CameraPage } from './CameraPage';
import { SettingsPage } from './SettingsPage';
import { DownloadProgressBar } from '../components/DownloadProgressBar';
import { SelectionActionBar } from '../components/SelectionActionBar';
import type { DownloadProgress, DisplayGroup } from '../model/PhotoEntry';
import { SettingsStore } from '../model/SettingsStore';
import { UiStateStore } from '../model/UiStateStore';
import { CustomTransition } from '../CustomTransition/CustomNavigationUtils';
import { ComponentAttrUtils } from '../utils/ComponentAttrUtils';
import { TITLE_BAR_HEIGHT, TITLE_FADE_EXTRA, titleBarInsetVp, titleBarTotalVp } from '../utils/TitleBarMetrics';
import { WindowUtils } from '../utils/WindowUtils';
import { getExt } from '../utils/PhotoGroupUtil';
import { CardShadow, ControlHeight, FontSize, IconSize, Radius, pillRadius } from '../utils/UiTokens';
import { L10n } from '../utils/L10n';
import { GlassEffect } from '../utils/GlassEffect';
import { BleStatus } from '../utils/BleStatus';
import { ThemeColor } from '../utils/ThemeColor';

@Builder
export function MainScreenBuilder() {
  MainScreen();
}

@ComponentV2
export struct MainScreen {
  private pageInfos: NavPathStack = new NavPathStack();
  private pageId: number = -1;
  private tabsController: TabsController = new TabsController();
  @Local svc: CameraService = CameraService.getInstance();
  @Local usbWatcher: UsbAttachWatcher = UsbAttachWatcher.getInstance();
  /**
   * Tabs 的受控索引，只用于 Tabs({ index }) 与内容逻辑。
   * 它由 onChange 更新，而 onChange 在切换动画结束后才触发；不要拿它驱动
   * 标题栏、底部页签、浮岛等视觉状态，否则旧页的控件会在新页上停留整个动画时长。
   */
  @Local currentTab: number = 1;
  /**
   * 视觉索引：标题栏、底部页签、浮岛等“属于当前页”的 UI 都用它。
   * 在 Tabs 的 onSelected（点击页签 / 滑动离手开始切换动画时）同步更新，
   * 和内容切换同时发生，不等 onChange。
   */
  @Local visualTab: number = 1;
  @Local logText: string = '';
  @Local downloadProgress: DownloadProgress | null = null;
  @Local downloadedKeys: string[] = [];
  @Local settings: SettingsStore = SettingsStore.getInstance();
  @Local uiState: UiStateStore = UiStateStore.getInstance();
  /** 标题栏相机下拉与多相机保存。 */
  @Local cameraStore: SavedCameraStore = SavedCameraStore.getInstance();
  /** 标题栏相机下拉是否展开。 */
  @Local cameraMenuOpen: boolean = false;
  /** 画廊来源菜单是否展开（受控 bindMenu；整组标题是锚点）。 */
  @Local galleryMenuOpen: boolean = false;
  /** 标题栏临时加高用的独立开关：先加高再入场，关闭时等动画结束再收回。 */
  @Local cameraMenuSpace: boolean = false;
  /** 正在切换的相机 key；用于行高亮和防连点。 */
  @Local cameraPickingKey: string = '';
  /** 打开菜单时冻结的列表：切换相机期间卡片内容不重排，避免标题/行硬跳。 */
  @Local menuCameras: SavedCamera[] = [];
  /** 打开菜单时冻结的卡片宽度：标题换型号时不跟着跳。 */
  @Local menuCardWidth: number = 0;
  /** 标题交换的交叉淡入淡出；只在相机页、菜单切换时用。 */
  @Local titleSwapOpacity: number = 1;
  /** 标题组实测宽度：下拉卡片按它收窄，不铺满半屏。 */
  @Local cameraTitleWidth: number = 0;
  private cameraMenuTimer: number = -1;
  @Local gallerySelectMode: boolean = false;
  @Local galleryFilter: string = '';
  /** 画廊来源：'camera'（相机里的照片）/ 'album'（走走拍拍里已保存的照片）。 */
  @Local gallerySource: string = 'camera';
  /** 已保存照片数量；标题与来源下拉都靠它，不能每帧克隆整份记录。 */
  @Local albumCount: number = 0;
  /** 相册网格刷新计数：保存、加/改边框、从详情页返回后 +1。 */
  @Local albumRefreshVersion: number = 0;
  /**
   * 上一次让网格刷新时的下载注册表版本。
   *
   * `onShown` 每次从预览器/编辑页返回都会触发；不能无条件让网格重建——
   * 那会让所有缩略图换 key、重新读文件，真机上就是返回必卡一下。
   * 只有注册表真的变了（下载、加/改边框、记录失效）才刷新。
   */
  private albumSyncedRegistryVersion: number = -1;
  /** 预览器返回时，若目标格子不在可视区，先让相册网格滚过去。 */
  @Local albumScrollVersion: number = 0;
  private albumScrollKey: string = '';
  @Local exitSelectModeVersion: number = 0;
  @Local toggleSelectVersion: number = 0;
  /** 多选态：已选数量与可选项总数，由 GalleryPage 上报。 */
  @Local gallerySelectedCount: number = 0;
  /**
   * 预览器返回时，若目标格子不在列表可视区（虚拟化没渲染、或渲染在屏幕外），
   * 先让画廊滚到那一行再收回，官方图库也是先把网格对齐到当前张。
   * 走计数版本 + handle 的既有约定（同 selectAllVersion），不跨组件调方法。
   */
  @Local galleryScrollVersion: number = 0;
  private galleryScrollHandle: number = -1;
  @Local gallerySelectableCount: number = 0;
  /** 点标题栏「全选 / 取消全选」时递增，GalleryPage 监听后执行。 */
  @Local selectAllVersion: number = 0;
  /** 点底部操作栏「下载」时递增，GalleryPage 监听后执行。 */
  @Local downloadVersion: number = 0;
  @Local handedness: HandednessService = HandednessService.getInstance();
  private usbDialogShowing: boolean = false;

  /**
   * 浮岛材质。真·沉浸光感只能用在 Navigation 标题栏里，所以浮岛虽然画在
   * 屏幕中部 / 底部，本体必须挂在 TitleBar 的 builder 下（见 TitleBar 的浮岛层）。
   */
  private readonly floatMaterial: uiMaterial.ImmersiveMaterial =
    new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.REGULAR,
      interactive: true
    });

  /** 三个标签页的滚动容器，绑给 NavDestination 驱动标题栏动态显隐。 */
  private galleryScroller: Scroller = new Scroller();
  private cameraScroller: Scroller = new Scroller();
  private settingsScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    const tab = this.uiState.lastTab;
    this.currentTab = tab >= 0 && tab <= 2 ? tab : 1;
    this.visualTab = this.currentTab;
    this.galleryFilter = this.uiState.galleryFilter;
    this.albumCount = this.svc.getDownloadRecordCount();
    // 没连相机时先停在「走走拍拍」；相机接上后由 @Monitor('svc.connected') 切回相机。
    this.gallerySource = (!this.svc.connected && this.albumCount > 0) ? 'album' : 'camera';
    // 智感握姿：订阅握持手，下载浮岛贴到拇指易触及的一侧。
    // 机型不支持时服务内部会静默降级为固定右侧。
    HandednessService.getInstance().start();
    // 冷启动就把已配对的相机接上：相机休眠时 BLE 仍连得上，握手里的
    // stage1 重发负责唤醒，用户不用手动点「搜索相机」。
    // USB 模式是明确的「走线」，此时不该再去占相机的蓝牙（BLE 与 Wi-Fi 互斥，
    // 蓝牙链路也会让相机以为有主机在连）。
    // 先把多相机仓库初始化（迁移旧身份、把 current 归位到上一次连接的相机），
    // 再让 CameraService 读机型/序列号。
    SavedCameraStore.getInstance();
    this.svc.initLinkMode();
    this.svc.initCameraModel();
    // STA 冷启动不要先碰 BLE：相机在 Wi-Fi 模式时蓝牙是关的，直连必然等满
    // 10 秒再扫 6 秒（2026-11-16 01:14 日志：19 秒里 16 秒花在这里）。直接试
    // 上次成功的 Wi-Fi 地址，通常 0.5 秒握手、2 秒出照片。
    // AP / 蓝牙仍走 BLE：前者要靠蓝牙唤醒并交接热点，后者本来就是 BLE 待机。
    if (this.svc.linkMode === CameraLinkMode.STA) {
      setTimeout(() => {
        this.svc.autoLinkWifi('cold-start-sta', false).catch((_e: Error) => {
          // 冷启动的无线接续失败只进日志，不打扰页面
        });
      }, 300);
    } else if (this.svc.linkMode === CameraLinkMode.BLE
      || this.svc.linkMode === CameraLinkMode.AP) {
      // 第二个参数是「安静模式」：这一次连接不是用户点的，成不了就回到未连接，
      // 不把「连接失败」摆到屏幕上。
      setTimeout(() => { this.svc.autoConnectBle(true, true); }, 800);
    }
    // 由通知冷启动时，UsbAttachWatcher 可能在 MainScreen 创建前就递增了版本；
    // @Monitor 不会为初始值触发，这里补一次。
    if (this.usbWatcher.attachVersion > 0) {
      setTimeout(() => { this.onUsbCameraAttached(); }, 350);
    }
  }

  aboutToDisappear(): void {
    if (this.cameraMenuTimer >= 0) {
      clearTimeout(this.cameraMenuTimer);
      this.cameraMenuTimer = -1;
    }
    HandednessService.getInstance().stop();
  }

  /** 切到别的标签页时收起相机下拉，避免透明遮罩留在新页上。 */
  @Monitor('visualTab')
  onVisualTabChanged(): void {
    if (this.cameraMenuTimer >= 0) {
      clearTimeout(this.cameraMenuTimer);
      this.cameraMenuTimer = -1;
    }
    this.cameraMenuOpen = false;
    this.cameraMenuSpace = false;
    this.cameraPickingKey = '';
    this.menuCameras = [];
    this.menuCardWidth = 0;
    this.titleSwapOpacity = 1;
  }

  /**
   * 相机连接状态变化：连接后画廊默认回到相机；断开后若「走走拍拍」有照片，
   * 停在相册，否则回到「画廊」空态。
   */
  @Monitor('svc.connected')
  onCameraConnectionChanged(): void {
    this.syncAlbumCount(false);
    if (this.svc.connected) {
      this.gallerySource = 'camera';
    } else {
      this.gallerySource = this.albumCount > 0 ? 'album' : 'camera';
      if (this.gallerySelectMode) {
        this.exitSelectMode();
      }
    }
  }

  /** 扫描完成 / Phase 0 部署后刷新“已下载”标记；筛选格式消失时回到“全部”。 */
  @Monitor('svc.photosVersion')
  onPhotosChanged(): void {
    this.syncDownloadedKeys();
    if (this.galleryFilter === '' || this.svc.photos.length === 0) return;
    let found = false;
    for (const p of this.svc.photos) {
      if (getExt(p.filename) === this.galleryFilter) {
        found = true;
        break;
      }
    }
    if (!found) {
      this.galleryFilter = '';
      this.uiState.galleryFilter = '';
    }
  }

  /** 扫描失败：用 toast 把原因说清楚（ISSUE-001）。 */
  @Monitor('svc.scanErrorVersion')
  onScanError(): void {
    const message = this.svc.lastScanError;
    if (message === '') return;
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 3000 });
    } catch (_e) {
      // toast 不可用（例如页面正在退出）时不影响扫描主流程
    }
  }

  /**
   * 服务层的轻量提示（1.66.0）：只弹 toast，不改页面状态。
   *
   * 目前用于「USB 相机被拔出」「无线断了且重连放弃」。和 `scanErrorVersion`
   * 分开：那个会同时把页面切成失败态，而这类事件要的是「页面回到未连接」。
   */
  @Monitor('svc.noticeVersion')
  onServiceNotice(): void {
    const message = this.svc.noticeText;
    if (message === '') return;
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 3000 });
    } catch (_e) {
      // toast 不可用（例如页面正在退出）时不影响状态流转
    }
  }

  /** USB 插入相机：切到相机页并询问是否开始扫描。 */
  @Monitor('usbWatcher.attachVersion')
  onUsbCameraAttached(): void {
    if (this.usbDialogShowing) return;
    if (this.svc.scanning) return;
    if (!this.isTopPage()) {
      this.svc.getLog().add('USB 相机接入：当前不在首屏，跳过提示');
      return;
    }
    if (this.gallerySelectMode) {
      this.exitSelectMode();
    }
    this.currentTab = 1;
    this.visualTab = 1;
    this.uiState.lastTab = 1;
    // 等 Tabs 的 220ms 切换动画走完再弹，避免对话框和页面切换叠在一起。
    setTimeout(() => { this.showUsbCameraDialog(); }, 260);
  }

  /** 当前 NavDestination 是否在栈顶；预览器/二级页打开时不要抢前台。 */
  private isTopPage(): boolean {
    if (this.pageId < 0) return true;
    const names = this.pageInfos.getAllPathName();
    return names.length === 0 || names.length - 1 === this.pageId;
  }

  private showUsbCameraDialog(): void {
    if (this.usbDialogShowing || this.svc.scanning) return;
    this.usbDialogShowing = true;
    this.getUIContext().showAlertDialog({
      title: $r('app.string.usb_camera_found_title'),
      message: $r('app.string.usb_camera_found_message', this.usbWatcher.cameraName),
      autoCancel: true,
      cancel: () => {
        this.usbDialogShowing = false;
      },
      // 与「发现新相机」的缓存对话框保持一致：primary 在左、secondary 在右，
      // 右侧放高亮的主动作。之前主动作在左且把「稍后」放在右，位置和主次都反了。
      primaryButton: {
        value: $r('app.string.usb_camera_found_later'),
        fontColor: ThemeColor.text(),
        action: () => {
          this.usbDialogShowing = false;
        }
      },
      secondaryButton: {
        value: $r('app.string.usb_camera_found_scan'),
        fontColor: ThemeColor.text(),
        action: () => {
          this.usbDialogShowing = false;
          // 弹窗里的「开始扫描」应与相机页的「快速扫描」同口径：
          // 有缓存走快速扫描，首次/无缓存由 scanForCamera 自动退化为全量。
          // 之前固定传 false，即使有缓存也会重新走一遍全量扫描。
          this.svc.scanForCamera(true, true);
        }
      }
    });
  }

  /** 下载注册表异步加载 / 增量写入后刷新“已下载”标记。 */
  @Monitor('svc.registryVersion')
  onRegistryChanged(): void {
    this.syncDownloadedKeys();
  }

  /** 新相机首次连接：扫描结束后询问是否启用缩略图缓存。 */
  @Monitor('svc.cachingDialogRequired')
  onCachingDialogRequired(): void {
    if (!this.svc.cachingDialogRequired) return;
    const camId = this.svc.pendingCamIdForDialog;
    const camName = this.svc.pendingCamNameForDialog;
    if (camId === '') return;
    this.getUIContext().showAlertDialog({
      title: $r('app.string.new_camera_title'),
      message: $r('app.string.new_camera_message', camName),
      autoCancel: false,
      primaryButton: {
        value: $r('app.string.new_camera_no_cache'),
        fontColor: ThemeColor.text(),
        action: () => {
          this.svc.setCachingPreference(camId, false).catch((err: Error) => {
            this.svc.getLog().add(`缓存设置失败: ${JSON.stringify(err)}`);
          });
        }
      },
      secondaryButton: {
        value: $r('app.string.new_camera_enable_cache'),
        fontColor: ThemeColor.text(),
        action: () => {
          this.svc.setCachingPreference(camId, true).catch((err: Error) => {
            this.svc.getLog().add(`缓存设置失败: ${JSON.stringify(err)}`);
          });
        }
      }
    });
  }

  /**
   * 大标题。相机页认出机型后直接显示型号（`Z 50II`）——页首那块立牌已经
   * 占了「产品图」，标题再写「相机」是重复信息；这也正是官方 SnapBridge
   * 的做法（把型号当页首主标题）。
   */
  private tabTitle(): ResourceStr {
    if (this.visualTab === 0) return this.galleryTitle();
    if (this.visualTab === 1) {
      const label = cameraStandeeLabel(this.svc.cameraModel);
      if (label !== '') return label;
      return $r('app.string.tab_camera');
    }
    return $r('app.string.tab_settings');
  }

  /**
   * 画廊标题：连上相机时是品牌+机型；否则有保存照片时是「走走拍拍」，
   * 一张都没有时退回「画廊」空态。
   */
  private galleryTitle(): ResourceStr {
    if (this.gallerySource === 'album') {
      return $r('app.string.album_title');
    }
    if (this.svc.connected) {
      const label = cameraStandeeLabel(this.svc.cameraModel);
      return label !== '' ? label : $r('app.string.tab_gallery');
    }
    return this.albumCount > 0 ? $r('app.string.album_title') : $r('app.string.tab_gallery');
  }

  /** 来源下拉里的相机项：型号；认不出时写「相机」。 */
  private galleryCameraLabel(): ResourceStr {
    const label = cameraStandeeLabel(this.svc.cameraModel);
    return label !== '' ? label : $r('app.string.tab_camera');
  }

  /** 同时有相机照片与已保存照片时，标题旁才出现来源下拉。 */
  private gallerySourceMenuVisible(): boolean {
    return this.visualTab === 0 && this.svc.connected && this.albumCount > 0;
  }

  /**
   * 切换画廊来源。切走时退出多选：多选只对相机照片有意义，切到相册后
   * 底部操作栏和选中集都不该留在页面上。
   */
  private switchGallerySource(source: string): void {
    if (this.gallerySource === source) {
      return;
    }
    this.gallerySource = source;
    if (this.gallerySelectMode) {
      this.exitSelectMode();
    }
  }

  /** 打开「走走拍拍」里的一张照片：走照片预览器的 saved 模式。 */
  private openAlbumWork(key: string, thumbUri: string): void {
    const param: Record<string, Object> = {};
    param['downloadKey'] = key;
    // 与相机画廊同一套 push 共享元素：点中的格子矩形 + 当前显示的小图。
    const rect = ComponentAttrUtils.getRectInfoById(
      this.getUIContext(), `album_thumb_${key}`);
    if (rect !== null) {
      param['cardItemInfo'] = JSON.stringify(rect);
    }
    param['cardThumbUri'] = thumbUri;
    const aspect = this.thumbAspect(thumbUri);
    if (aspect > 0) {
      param['cardAspect'] = aspect;
    }
    param['savedPositionLookup'] = (targetKey: string): string => {
      const r = ComponentAttrUtils.getRectInfoById(
        this.getUIContext(), `album_thumb_${targetKey}`);
      return r !== null ? JSON.stringify(r) : '';
    };
    param['savedRequestScroll'] = (targetKey: string): void => {
      this.albumScrollKey = targetKey;
      this.albumScrollVersion++;
    };
    this.pageInfos.pushPath({ name: 'PhotoViewerScreen', param: param });
  }

  /** 读 480px 小图的宽高比；读不到返回 0，预览器会退化成直接出现。 */
  private thumbAspect(uri: string): number {
    if (uri === '') {
      return 0;
    }
    let src: image.ImageSource | null = null;
    try {
      src = image.createImageSource(uri);
      const info = src.getImageInfoSync();
      if (info.size.width > 0 && info.size.height > 0) {
        return info.size.width / info.size.height;
      }
    } catch (_e) {
      // ignore
    } finally {
      if (src !== null) {
        try { src.release(); } catch (_e2) { /* ignore */ }
      }
    }
    return 0;
  }

  /** 重新数一遍相册照片；数量变了才让网格重建，避免扫描每帧都刷相册。 */
  private syncAlbumCount(forceRefresh: boolean): void {
    const count = this.svc.getDownloadRecordCount();
    const registryVersion = this.svc.registryVersion;
    const countChanged = count !== this.albumCount;
    const registryChanged = registryVersion !== this.albumSyncedRegistryVersion;
    if (countChanged) {
      this.albumCount = count;
    }
    // `forceRefresh` 只表示「检查注册表有没有变」，不是无条件重建网格。
    // 从预览器普通返回时 registryVersion 不变，网格保持原样，缩略图不会重读。
    if (countChanged || (forceRefresh && registryChanged)) {
      this.albumRefreshVersion++;
      this.albumSyncedRegistryVersion = registryVersion;
      this.svc.getLog().add(
        `[Album] 刷新网格 count=${count} registry=${registryVersion} force=${forceRefresh}`);
    }
    if (!this.svc.connected) {
      this.gallerySource = this.albumCount > 0 ? 'album' : 'camera';
    } else if (this.albumCount === 0 && this.gallerySource === 'album') {
      // 相册里已经没有可展示的照片时，来源下拉会一起消失；先回到相机侧，
      // 免得用户停在「走走拍拍」空态又切不回去。
      this.gallerySource = 'camera';
    }
  }

  /**
   * 型号右下角的序列号角标。
   *
   * 只在相机页、且认出了机型时显示：认不出机型时标题是「相机」，挂一串数字
   * 没有意义。序列号来自 `CameraModelStore`（BLE 广播名尾段），没连过 PTP 也有。
   */
  private cameraSerialBadge(): string {
    if (this.visualTab !== 1) return '';
    if (cameraStandeeLabel(this.svc.cameraModel) === '') return '';
    return CameraModelStore.getInstance().serial;
  }

  /** 多选态标题文字：官方图库是「已选择 N 项」，左对齐跟在关闭钮后面。 */
  private selectTitleText(): ResourceStr {
    return $r('app.string.gallery_select_title', this.gallerySelectedCount);
  }

  private allSelected(): boolean {
    return this.gallerySelectableCount > 0 &&
      this.gallerySelectedCount >= this.gallerySelectableCount;
  }

  /** 退出多选：通知画廊页清空选中集。 */
  private exitSelectMode(): void {
    this.exitSelectModeVersion++;
    this.gallerySelectMode = false;
  }

  private screenHeightVp(): number {
    const px = WindowUtils.windowHeightPx;
    return px > 0 ? px2vp(px) : 800;
  }

  private screenWidthVp(): number {
    const px = WindowUtils.windowWidthPx;
    return px > 0 ? px2vp(px) : 392;
  }

  private navIndicatorVp(): number {
    const px = WindowUtils.navigationIndicatorHeightPx;
    return px > 0 ? px2vp(px) : 0;
  }

  /** 照片里出现过的格式，'' 表示“全部”。 */
  private formatList(): string[] {
    const out: string[] = [''];
    const seen = new Set<string>();
    for (const p of this.svc.photos) {
      const ext = getExt(p.filename);
      if (ext !== '' && !seen.has(ext)) {
        seen.add(ext);
        out.push(ext);
      }
    }
    // 当前筛选值必须留在列表里：重新扫描后如果这种格式消失了，
    // 下拉的选中态和按钮文字才不会对不上（还能手动切回「全部」）。
    if (this.galleryFilter !== '' && !seen.has(this.galleryFilter)) {
      out.push(this.galleryFilter);
    }
    return out;
  }

  private filterLabel(): ResourceStr {
    return this.galleryFilter === '' ? $r('app.string.common_all') : this.galleryFilter;
  }

  /** 下拉筛选项：第 0 项永远是「全部」，后面按照片里出现过的格式排列。 */
  private filterOptions(): SelectOption[] {
    const out: SelectOption[] = [];
    const list = this.formatList();
    for (const ext of list) {
      out.push({ value: ext === '' ? $r('app.string.common_all') : ext });
    }
    return out;
  }

  private filterSelectedIndex(): number {
    const idx = this.formatList().indexOf(this.galleryFilter);
    return idx < 0 ? 0 : idx;
  }

  private applyFilterIndex(index: number): void {
    const list = this.formatList();
    if (index >= 0 && index < list.length) {
      this.galleryFilter = list[index];
      this.uiState.galleryFilter = this.galleryFilter;
    }
  }

  /**
   * 画廊标题 + 来源下拉。
   *
   * 整组标题（文字 + 箭头）就是菜单锚点：菜单从标题左缘展开，而不是挂在
   * 末尾 28vp 的小箭头上、看起来像浮在标题中间。点标题任意位置都能展开。
   */
  @Builder
  GallerySourceTitle() {
    Row({ space: 4 }) {
      Text(this.tabTitle())
        .fontSize(FontSize.Display)
        .fontWeight(FontWeight.Bold)
        .fontFamily(this.titleFontFamily())
        .fontColor($r('app.color.text_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1)
      SymbolGlyph($r('sys.symbol.chevron_down'))
        .fontSize(16)
        .fontColor([$r('app.color.text_secondary')])
        .rotate({ angle: this.galleryMenuOpen ? 180 : 0 })
        .animation({ duration: 160, curve: Curve.EaseOut })
        .flexShrink(0)
    }
    .alignItems(VerticalAlign.Center)
    .onClick(() => { this.galleryMenuOpen = !this.galleryMenuOpen; })
    // 受控 bindMenu：点击整组标题展开，位置以标题左缘为锚点（BottomLeft）。
    .bindMenu(this.galleryMenuOpen, this.GallerySourceMenu, {
      placement: Placement.BottomLeft,
      // 菜单压在照片网格上：用不透明页面底色，避免系统默认的模糊材质把
      // 背后的彩色照片透成粉/蓝渐变，文字对比度也更稳。
      backgroundColor: $r('app.color.bg_surface'),
      backgroundBlurStyle: BlurStyle.NONE,
      onDisappear: () => { this.galleryMenuOpen = false; }
    })
  }

  /**
   * 来源菜单：图标 + 名称 + 当前项「当前」。
   *
   * 之前只有两行文字，菜单卡片被内容撑得很窄，「当前」标签挤在右边；
   * 现在给菜单固定 200vp 宽度、起始图标，标签就放得下了。
   * 不加 MenuItemGroup 标题：系统分组头下面会留一大段空白，菜单会突然变高。
   * 不用 `selectIcon(true)`：系统对勾会跑到图标左边、让两行图标错位。
   */
  @Builder
  GallerySourceMenu() {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.camera')).fontSize(20),
        content: this.galleryCameraLabel(),
        labelInfo: this.gallerySource === 'camera' ? $r('app.string.common_current') : ''
      })
        .selected(this.gallerySource === 'camera')
        .onClick(() => { this.switchGallerySource('camera'); })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(
          $r('sys.symbol.text_below_photo_rectangle_portrait')).fontSize(20),
        content: $r('app.string.album_title'),
        labelInfo: this.gallerySource === 'album' ? $r('app.string.common_current') : ''
      })
        .selected(this.gallerySource === 'album')
        .onClick(() => { this.switchGallerySource('album'); })
    }
    .width(200)
    .radius(16)
    .backgroundColor($r('app.color.bg_surface'))
    .font({ size: FontSize.Body, weight: FontWeight.Medium })
  }

  /** 标题栏相机下拉按钮：只负责展开/收起，不带底色，压在照片上自动反色。 */
  @Builder
  CameraMenuButton() {
    Button({ type: ButtonType.Circle, stateEffect: true }) {
      SymbolGlyph($r('sys.symbol.chevron_down'))
        .fontSize(16)
        .fontColor([Color.White])
        .blendMode(BlendMode.DIFFERENCE)
        .rotate({ angle: this.cameraMenuOpen ? 180 : 0 })
    }
    .width(28)
    .height(28)
    .margin({ left: 4 })
    .backgroundColor(Color.Transparent)
    .responseRegion({ x: -8, y: -8, width: 44, height: 44 })
    .onClick(() => { this.setCameraMenuOpen(!this.cameraMenuOpen); })
  }

  /**
   * 相机下拉面板：一张从标题行顶部开始的卡片。
   *
   * 第一项不画任何文字——标题栏自己的大号相机名就在卡片上方，位置/字体不动；
   * 卡片的第一个 56vp 空白行只负责给标题提供背景和点击区。后续项 48vp，
   * 高度小于第一项。卡片画在标题行**之前**，所以标题始终在上面。
   */
  @Builder
  CameraMenuCard() {
    Column({ space: 0 }) {
      // 第一项：标题行占位。标题本体由 NormalTitleRow 画在它上面。
      Row()
        .width('100%')
        .height(TITLE_BAR_HEIGHT)
        .border({ width: { bottom: 0.5 }, color: $r('app.color.divider') })

      ForEach(this.menuCameras, (cam: SavedCamera) => {
        Row() {
          Text(this.cameraMenuText(cam))
            .fontSize(FontSize.Body)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .height(48)
        .padding({ left: 12, right: 12 })
        .backgroundColor(this.cameraPickingKey === cam.key
          ? ThemeColor.soft() : Color.Transparent)
        .border({ width: { bottom: 0.5 }, color: $r('app.color.divider') })
        .animation({ duration: 120, curve: Curve.EaseOut })
        .onClick(() => { this.onPickSavedCamera(cam.key); })
      }, (cam: SavedCamera) => cam.key)

      Row() {
        Text($r('app.string.camera_new'))
          .fontSize(FontSize.Body)
          .fontColor(ThemeColor.text())
      }
      .width('100%')
      .height(48)
      .padding({ left: 12, right: 12 })
      .backgroundColor(this.cameraPickingKey === '__new__'
        ? ThemeColor.soft() : Color.Transparent)
      .animation({ duration: 120, curve: Curve.EaseOut })
      .onClick(() => { this.onConnectNewCamera(); })
    }
    .width(this.menuCardWidth > 0 ? this.menuCardWidth : this.cameraMenuCardWidth())
    .borderRadius(Radius.Inner)
    .backgroundColor(GlassEffect.isEnabled() ? Color.Transparent : $r('app.color.bg_surface'))
    .border({
      width: GlassEffect.isEnabled() ? 0 : 0.5,
      color: $r('app.color.card_border')
    })
    .shadow(GlassEffect.isEnabled()
      ? { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
      : CardShadow)
    .systemMaterial(GlassEffect.material(new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.THICK,
      interactive: true
    })))
    .clip(true)
    .opacity(this.cameraMenuOpen ? 1 : 0)
    .translate({ y: this.cameraMenuOpen ? 0 : -6 })
    .position({ x: 4, y: titleBarInsetVp() - TITLE_BAR_HEIGHT })
  }

  /** 统一的展开/收起入口：所有路径都走这里，箭头、面板、点击罩同步。 */
  private setCameraMenuOpen(open: boolean): void {
    if (this.cameraMenuTimer >= 0) {
      clearTimeout(this.cameraMenuTimer);
      this.cameraMenuTimer = -1;
    }
    if (open) {
      if (this.cameraMenuOpen || this.cameraPickingKey !== '' || this.titleSwapOpacity < 1) return;
      // 先冻结列表，再撑高标题栏；切换相机时卡片里的行不会在淡出中重排。
      this.menuCameras = this.otherCameras();
      this.menuCardWidth = this.cameraMenuCardWidth();
      this.cameraMenuSpace = true;
      this.cameraMenuTimer = setTimeout(() => {
        this.cameraMenuTimer = -1;
        if (!this.cameraMenuSpace) return;
        animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
          this.cameraMenuOpen = true;
        });
      }, 16);
      return;
    }
    if (!this.cameraMenuOpen) {
      this.cameraMenuSpace = false;
      this.menuCameras = [];
      this.menuCardWidth = 0;
      this.cameraPickingKey = '';
      return;
    }
    animateTo({ duration: 260, curve: Curve.EaseInOut }, () => {
      this.cameraMenuOpen = false;
    });
    this.cameraMenuTimer = setTimeout(() => {
      this.cameraMenuTimer = -1;
      if (!this.cameraMenuOpen) {
        this.cameraMenuSpace = false;
        this.menuCameras = [];
        this.menuCardWidth = 0;
        this.cameraPickingKey = '';
      }
    }, 280);
  }

  /** 当前相机是标题本身；面板里只列其他已保存相机。 */
  private otherCameras(): SavedCamera[] {
    const out: SavedCamera[] = [];
    for (const cam of this.cameraStore.sorted()) {
      if (cam.key !== this.cameraStore.currentKey) out.push(cam);
    }
    return out;
  }

  /**
   * 下拉展开时临时把标题栏高度加长。
   *
   * 菜单卡片要从标题行顶部一直画到新相机项；Navigation 标题栏会按 `.title`
   * 给的高度裁剪，不临时加长的话卡片底部会被切掉。`BarStyle.STACK` 下内容
   * 本来就在标题栏下方，加长只会扩大标题栏的绘制区域，不移动标题行。
   */
  private cameraMenuHeightExtra(): number {
    const rows = this.menuCameras.length + 1;
    return Math.max(0, rows * 48 - TITLE_FADE_EXTRA + 4);
  }

  /** 卡片宽度跟着标题组收：左边 8、标题左 16、右侧刚好包住箭头。 */
  private cameraMenuCardWidth(): number {
    const base = this.cameraTitleWidth > 0 ? this.cameraTitleWidth : 170;
    const maxWidth = this.screenWidthVp() > 0 ? this.screenWidthVp() - 8 : 352;
    // 左侧 4vp + 标题组 + 箭头（4 + 28），右侧刚好收在箭头外沿。
    return Math.min(maxWidth, Math.max(170, base + 44));
  }

  /**
   * 同一型号可能有多台，菜单里必须把序列号一起写出来才分得清。
   *
   * 用括号把设备号挂在型号后面（`Z 50II（8079350）`），不再用「·」当分隔——
   * 中间点在中英文里都只是一个分隔符，用户读不出「后面这串是设备号」。括号是
   * 通用的「附注」写法，资源里可本地化（英文是半角括号）。
   */
  private cameraMenuText(cam: SavedCamera): string {
    const label = cameraStandeeLabel(cam.modelKey);
    const name = label !== '' ? label : cam.cameraName;
    if (cam.serial !== '') {
      return name !== '' && name !== cam.serial
        ? L10n.tr('camera_title_with_serial', name, cam.serial) : cam.serial;
    }
    return name !== '' ? name : cam.key;
  }

  /** 当前是否有活链路；切换相机/新相机必须先断开。 */
  private cameraLinked(): boolean {
    if (this.svc.linkMode === CameraLinkMode.USB) {
      return this.svc.connected && !this.svc.wireless;
    }
    if (this.svc.linkMode === CameraLinkMode.BLE) {
      // 半配对失败时 bleConnected 也可能为 true；只要 GATT 还挂着就不让切，
      // 先让用户在状态头点「取消连接」把旧链路收掉。
      return this.svc.bleConnected;
    }
    return this.svc.connected && this.svc.wireless;
  }

  private cameraBusy(): boolean {
    // `scanning`（USB 扫描）与 `wifiConnecting`（手填 IP 直连）也会在后台
    // 建立/改写相机身份：这期间切相机，旧连接会把新标题覆盖掉。
    return this.svc.bleConnecting || this.svc.wifiAutoConnecting
      || this.svc.apJoining || this.svc.wifiReconnecting || this.svc.wifiConnecting
      || this.svc.scanning
      || this.svc.disconnecting || this.svc.switchingTo >= 0;
  }

  private showCameraToast(message: ResourceStr): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message, duration: 2500 });
    } catch (_e) {
      // 页面正在退出时 toast 不可用，不影响状态
    }
  }

  private onPickSavedCamera(key: string): void {
    if (this.cameraPickingKey !== '') return;
    if (key === this.cameraStore.currentKey) {
      this.setCameraMenuOpen(false);
      return;
    }
    if (this.cameraLinked()) {
      this.showCameraToast($r('app.string.camera_switch_need_disconnect'));
      this.setCameraMenuOpen(false);
      return;
    }
    if (this.cameraBusy()) {
      this.showCameraToast($r('app.string.camera_switch_busy'));
      this.setCameraMenuOpen(false);
      return;
    }
    const rec = this.cameraStore.find(key);
    if (rec === null) {
      this.setCameraMenuOpen(false);
      return;
    }
    this.cameraPickingKey = key;
    this.setCameraMenuOpen(false);
    // 标题先淡出（100ms），在完全透明时换数据，再淡入；列表已冻结，不会重排。
    animateTo({ duration: 100, curve: Curve.EaseIn }, () => {
      this.titleSwapOpacity = 0;
    });
    setTimeout(() => {
      this.cameraStore.activate(key);
      this.svc.applySavedCamera(rec);
      animateTo({ duration: 160, curve: Curve.EaseOut }, () => {
        this.titleSwapOpacity = 1;
      });
    }, 100);
  }

  private onConnectNewCamera(): void {
    if (this.cameraPickingKey !== '') return;
    if (this.cameraLinked()) {
      this.showCameraToast($r('app.string.camera_switch_need_disconnect'));
      this.setCameraMenuOpen(false);
      return;
    }
    if (this.cameraBusy()) {
      this.showCameraToast($r('app.string.camera_switch_busy'));
      this.setCameraMenuOpen(false);
      return;
    }
    this.cameraPickingKey = '__new__';
    this.setCameraMenuOpen(false);
    animateTo({ duration: 100, curve: Curve.EaseIn }, () => {
      this.titleSwapOpacity = 0;
    });
    setTimeout(() => {
      this.cameraStore.beginNew();
      this.svc.applyNewCameraSelection();
      // 不自动开搜索（1.64.1 二轮）：清到新相机状态后由用户自己选模式、
      // 点状态头的「搜索相机」。以前这里默认按当前模式起一轮，用户想换
      // 模式时得先看着旧搜索跑完；现在的入口是显式的。
      animateTo({ duration: 160, curve: Curve.EaseOut }, () => {
        this.titleSwapOpacity = 1;
      });
    }, 100);
  }

  /**
   * 标题栏。
   *
   * 官方《沉浸光感》：「Navigation 标题栏支持通过 NavigationTitleOptions 中的
   * systemMaterial 字段设置沉浸光感效果」，且「组件开启沉浸光感的生效范围为
   * Navigation/NavDestination 标题栏」。因此背板材质必须由标题栏内的容器自己
   * 承载 —— 这里给整条 Row 设 systemMaterial，材质才会铺满整条标题栏（含状态栏）。
   */
  @Builder
  TitleBar() {
    Stack({ alignContent: Alignment.Top }) {
      // 压色：铺满整条标题栏（含标题下方 TITLE_FADE_EXTRA 的余量），平滑衰减到 0。
      // 磨砂不在这里做——backdropBlur 的边界是硬的，会留下一条泾渭分明的线；
      // 改用内容区的 linearGradientBlur（见下面的 Tabs）。
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 180,
          colors: [
            [$r('app.color.nav_bg'), 0.0],
            [$r('app.color.nav_bg'), 0.20],
            [$r('app.color.nav_bg_mid'), 0.50],
            [$r('app.color.nav_bg_weak'), 0.78],
            [$r('app.color.bg_page_fade'), 1.0]
          ]
        })
        // 相机页要「完全透明」：标题与右上角胶囊直接浮在内容上，不压色。
        // 画廊 / 设置页保持原来的渐隐，内容滚到标题后面仍然会被压淡。
        .opacity(this.visualTab === 1 ? 0 : 1)

      // 相机下拉的点击外罩：铺满整屏，点在标题行以外就收起。放在标题行
      // 之前，标题自己和箭头仍然在它上面，能正常点击。
      if (this.cameraMenuSpace && this.visualTab === 1) {
        Column()
          .width('100%')
          .height(this.screenHeightVp())
          .backgroundColor(Color.Transparent)
          .position({ x: 0, y: 0 })
          .onClick(() => { this.setCameraMenuOpen(false); })
      }

      if (this.cameraMenuSpace && this.visualTab === 1) {
        this.CameraMenuCard()
      }

      Column() {
        // 标题停在状态栏下方（渐隐区顶部），衰减在标题下方继续
        Blank().height(titleBarInsetVp() - TITLE_BAR_HEIGHT)

        if (this.visualTab === 0 && this.gallerySource === 'camera' && this.gallerySelectMode) {
          this.SelectTitleRow()
        } else {
          this.NormalTitleRow()
        }
      }
      .width('100%')

      // 浮岛层。
      //
      // 真·沉浸光感只在 Navigation/NavDestination 标题栏（或底部 TabBar）里生效，
      // 弹层虽然也能拿到材质，但会铺一层遮罩把整页点击吞掉（实测过，行不通）。
      // 折中的办法是把浮岛挂在这个标题栏 builder 里，再用 position 画到屏幕中部 /
      // 底部 —— 组件树的归属还在标题栏内，材质就还是真的。
      // position 的原点是标题栏顶部（也是屏幕顶部，因为 windowLayoutFullScreen），
      // 所以这里可以直接用屏幕绝对坐标。
      if (this.visualTab === 0 && this.gallerySource === 'camera') {
        if (this.downloadProgress !== null && this.downloadProgress.phase !== 'idle') {
          // 自定义组件不能直接链式挂通用属性，包一层 Column 承载 position / 材质
          Column() {
            DownloadProgressBar({
              progress: this.downloadProgress,
              onCancel: () => {
                this.svc.cancelDownload();
                this.downloadProgress = null;
                this.syncDownloadedKeys();
              }
            })
          }
          .borderRadius(pillRadius(60))
          .position({
            top: this.screenHeightVp() * 0.5 - 63,
            left: this.handedness.leftHanded ? 12 : undefined,
            right: this.handedness.leftHanded ? undefined : 12
          })
          .systemMaterial(GlassEffect.material(this.floatMaterial))
          .animation({ duration: 220, curve: Curve.EaseOut })
        } else if (this.gallerySelectMode) {
          Column() {
            SelectionActionBar({
              selectedCount: this.gallerySelectedCount,
              onDownload: () => { this.downloadVersion++; }
            })
          }
          .width(96)
          .height(ControlHeight.Bar)
          .borderRadius(pillRadius(ControlHeight.Bar))
          .position({
            // 与底部页签完全同一基线：高 56vp，底边贴着导航手势条避让区
            top: this.screenHeightVp() - this.navIndicatorVp() - ControlHeight.Bar,
            left: (this.screenWidthVp() - 96) / 2
          })
          .systemMaterial(GlassEffect.material(this.floatMaterial))
        }
      }

    }
    .width('100%')
    .height('100%')
  }

  /**
   * 多选态标题栏：左叉 + 左对齐的「已选择 N 项」+ 右侧全选胶囊。
   *
   * 对齐官方图库（也是官方 EditableTitleBar 的形态：左叉右操作，标题左对齐），
   * 不要做成居中标题 —— 大标题体系里居中会跟浏览态完全断开。
   */
  @Builder
  SelectTitleRow() {
    Row({ space: 8 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(IconSize.Nav)
          .fontColor([$r('app.color.text_primary')])
      }
      .width(ControlHeight.Pill)
      .height(ControlHeight.Pill)
      .backgroundColor(Color.Transparent)
      .systemMaterial(GlassEffect.material(new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
        interactive: true
      })))
      .onClick(() => { this.exitSelectMode(); })

      Text(this.selectTitleText())
        .fontSize(FontSize.Title)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      Button() {
        Text(this.allSelected() ? $r('app.string.common_deselect_all') : $r('app.string.common_select_all'))
          .fontSize(FontSize.Body)
          .fontColor($r('app.color.text_primary'))
      }
      .height(ControlHeight.Pill)
      .padding({ left: 16, right: 16 })
      .backgroundColor(Color.Transparent)
      .borderRadius(pillRadius(ControlHeight.Pill))
      .systemMaterial(GlassEffect.material(new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
        interactive: true
      })))
      .onClick(() => { this.selectAllVersion++; })
    }
    .width('100%')
    .height(TITLE_BAR_HEIGHT)
    .padding({ left: 16, right: 16 })
  }

  /**
   * 标题栏右侧要不要画相机状态胶囊（1.72.3，1.73.0 扩到四种模式）。
   *
   * - 蓝牙待机：GATT 读到的电量与唤醒状态（配对落定、没有进行中的动作）；
   * - USB / Wi-Fi AP / STA / 蓝牙浏览：一条能应答的 PTP 会话（`hasCameraStatus()`），
   *   电量取 DeviceInfo，唤醒按「会话有响应」算。
   *
   * 换到画廊 / 设置页时隐藏——电量不属于那两页；正在连接 / 断开 / 切模式时也收起，
   * 先让状态头把「正在做什么」说完。
   */
  private cameraStatusVisible(): boolean {
    return this.visualTab === 1 && this.svc.hasCameraStatus();
  }

  /**
   * 大标题的字体族。
   *
   * 认出机型时标题就是型号本身（`Z 50II`），用**衬线**排——像机身铭牌/品牌字标，
   * 和无衬线的界面文字拉开一档。其余标题（画廊 / 相机 / 设置）仍是系统默认
   * HarmonyOS Sans。
   *
   * 用通用名 `serif` 而不是具体字体名：设备 `/system/etc/fontconfig.json` 的
   * `generic` 段里 `Noto Serif` 的别名就是 `serif`（HarmonyOS Sans 也有
   * `HarmonyOS-Sans` 这类别名），写通用名换机型/换字体版本都不会失效；认不出
   * 字体时引擎回退到默认字体，不会报错。
   */
  private titleFontFamily(): string {
    const label = cameraStandeeLabel(this.svc.cameraModel);
    if (this.visualTab === 1 && label !== '') return 'serif';
    if (this.visualTab === 0 && this.gallerySource === 'camera' && this.svc.connected
      && label !== '') {
      return 'serif';
    }
    return 'HarmonyOS Sans';
  }

  /** 浏览态标题栏：大标题 + 右侧浮动玻璃胶囊。 */
  @Builder
  NormalTitleRow() {
    Row() {
      // 型号 + 序列号角标：序列号跟型号右下角齐底、10fp，像机身上的铭牌
      Row({ space: 6 }) {
        if (this.gallerySourceMenuVisible()) {
          // 画廊有相机照片 / 走走拍拍两个来源：整个标题组是菜单锚点，
          // 菜单从标题左缘展开，不再挂在末尾的小箭头上。
          this.GallerySourceTitle()
        } else {
          Text(this.tabTitle())
            .fontSize(FontSize.Display)
            .fontWeight(FontWeight.Bold)
            .fontFamily(this.titleFontFamily())
            // 展开时标题本身就是菜单第一项；点它表示选中当前相机并收起。
            .onClick(() => { if (this.cameraMenuOpen) this.setCameraMenuOpen(false); })
            // 相机页标题栏完全透明，标题会压在相机图上：用「白字 + DIFFERENCE 混合」
            // 让颜色**跟着背后的像素逐像素反色**——背景是页面底色(241)时算出 14
            // （近黑），压在深色机身上(~32)时算出 223（近白），字跨在交界处时
            // 笔画两边各自反色。不需要阈值、不需要滚动进度，下拉时自然跟着变。
            .fontColor(this.visualTab === 1 ? Color.White : $r('app.color.text_primary'))
            .blendMode(this.visualTab === 1 ? BlendMode.DIFFERENCE : BlendMode.NONE)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          if (this.cameraSerialBadge() !== '') {
            Text(this.cameraSerialBadge())
              .fontSize(FontSize.Nano)
              // 角标同样反色，但压 0.7 不透明度，反色后比标题暗一档（保持层级）
              .fontColor(this.visualTab === 1 ? Color.White : $r('app.color.text_tertiary'))
              .blendMode(this.visualTab === 1 ? BlendMode.DIFFERENCE : BlendMode.NONE)
              .opacity(this.visualTab === 1 ? 0.7 : 1)
              .padding({ bottom: 5 })
              .flexShrink(0)
          }
        }
      }
      // 相机页没有右侧操作，标题组不再吃掉整行宽度，下拉按钮才能紧跟在
      // 型号 + 序列号后面；其他页仍占满，供筛选/多选按钮靠右。
      // `flexShrink(1)`：右侧再放状态胶囊后，长机型名（如 COOLPIX P1100）先让位，
      // 由标题自己的省略号收尾，不能把胶囊挤掉。
      .layoutWeight(this.visualTab === 1 ? 0 : 1)
      .flexShrink(1)
      .alignItems(VerticalAlign.Bottom)
      .onAreaChange((_old: Area, now: Area) => {
        const w = Number(now.width);
        if (w > 0 && Math.abs(w - this.cameraTitleWidth) > 0.5) {
          this.cameraTitleWidth = w;
        }
      })
      // 切换相机时标题先淡出、数据在透明点换掉、再淡入；卡片同时在收起。
      .opacity(this.visualTab === 1 ? this.titleSwapOpacity : 1)
      .translate({ y: this.visualTab === 1 ? (1 - this.titleSwapOpacity) * 4 : 0 })

      if (this.visualTab === 1) {
        this.CameraMenuButton()
      }

      // 相机状态（电量 / 唤醒）靠右，只在蓝牙待机、配对落定时出现（1.72.3）。
      // 标题栏是沉浸光感真正生效的两处区域之一，两颗胶囊直接用系统材质，
      // 和旁边的大标题一样浮在相机图上；相机页内容区里不再重复这一块。
      if (this.cameraStatusVisible()) {
        Blank()
        Row() {
          TitleStatusCapsule({
            batterySymbol: BleStatus.batterySymbol(this.svc.cameraBatteryPercent()),
            batteryText: BleStatus.batteryText(this.svc.cameraBatteryPercent()),
            batteryWarn: BleStatus.batteryLow(this.svc.cameraBatteryPercent()),
            powerSymbol: BleStatus.powerSymbol(this.svc.cameraPowerState()),
            powerText: BleStatus.powerText(this.svc.cameraPowerState()),
            powerWarn: BleStatus.powerWarn(this.svc.cameraPowerState()),
            // 下拉刷新成功一次 +1：胶囊据此在原地闪一下，替代成功 toast。
            refreshVersion: this.svc.statusRefreshVersion
          })
        }
        .flexShrink(0)
      }

      if (this.visualTab === 0 && this.gallerySource === 'camera' && this.svc.photos.length > 0) {
        if (this.settings.displayMode === 'file_first') {
          // 格式筛选用 Select（官方选择类控件）：点开是带勾选态的下拉菜单。
          // 以前是「点一下换下一个格式」的循环按钮，用户根本猜不到下一下会到哪。
          Select(this.filterOptions())
            .selected(this.filterSelectedIndex())
            .value(this.filterLabel())
            .font({ size: FontSize.Body, weight: FontWeight.Medium })
            .fontColor($r('app.color.text_primary'))
            .selectedOptionFont({ size: FontSize.Body, weight: FontWeight.Medium })
            .selectedOptionFontColor(ThemeColor.text())
            .optionFont({ size: FontSize.Body })
            .optionFontColor($r('app.color.text_primary'))
            .height(ControlHeight.Pill)
            .borderRadius(pillRadius(ControlHeight.Pill))
            .backgroundColor(Color.Transparent)
            .margin({ right: 8 })
            .arrowModifier(new SymbolGlyphModifier($r('sys.symbol.chevron_down'))
              .fontColor([$r('app.color.text_primary')]))
            .systemMaterial(GlassEffect.material(new uiMaterial.ImmersiveMaterial({
              style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
              interactive: true
            })))
            .onSelect((index: number) => { this.applyFilterIndex(index); })
        }
        Button() {
          Text($r('app.string.common_select'))
            .fontSize(FontSize.Body)
            .fontColor($r('app.color.text_primary'))
        }
        .height(ControlHeight.Pill)
        .padding({ left: 16, right: 16 })
        .backgroundColor(Color.Transparent)
        .borderRadius(pillRadius(ControlHeight.Pill))
        .systemMaterial(GlassEffect.material(new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
          interactive: true
        })))
        .onClick(() => { this.toggleSelectVersion++; })
      }

      // 相机页的标题栏不再放主操作（1.64.0）：那颗蓝胶囊压在深色立牌照片上
      // 怎么调都不自然，已整体搬进抽屉第一行的状态头（见 `CameraPage.StatusHeader`）。
    }
    .width('100%')
    .height(TITLE_BAR_HEIGHT)
    .padding({ left: 16, right: 16 })
    .alignItems(VerticalAlign.Center)
  }

  syncDownloadedKeys(): void {
    this.downloadedKeys = this.svc.getDownloadedKeys();
    this.syncAlbumCount(false);
  }

  /**
   * 相机页确认切换连接模式：先断开当前会话，再写新模式。
   *
   * 必须串行：`setLinkMode` 只改偏好、清上一模式的错误与网络快照，不会断开
   * 会话；先切后断会让 disconnect 里的「无线退回蓝牙」按新模式跑。
   */
  private async switchCameraMode(mode: number): Promise<void> {
    // 切换要等断开（无线退出热点可能要几秒）：这期间页面必须写出「正在切换」，
    // 否则用户点完确认框之后，页面看起来像什么都没发生。
    this.svc.switchingTo = mode;
    try {
      if (this.svc.linkMode === CameraLinkMode.BLE) {
        await this.svc.disconnectBle();
      } else {
        await this.svc.disconnect();
      }
    } finally {
      this.syncDownloadedKeys();
      this.svc.setLinkMode(mode);
      this.svc.switchingTo = -1;
    }
  }

  @Builder
  TabItem(label: ResourceStr, icon: Resource, index: number) {
    Column({ space: 2 }) {
      SymbolGlyph(icon)
        .fontSize(IconSize.Large)
        .fontColor([this.visualTab === index
          ? ThemeColor.text() : $r('app.color.text_tertiary')])
      Text(label)
        .fontSize(FontSize.Micro)
        .fontWeight(this.visualTab === index ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.visualTab === index
          ? ThemeColor.text() : $r('app.color.text_tertiary'))
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
  }

  /** 请求画廊把列表滚到某张照片（预览器返回转场对齐用）。 */
  private requestGalleryScroll(handle: number): void {
    this.galleryScrollHandle = handle;
    this.galleryScrollVersion++;
  }

  build() {
    NavDestination() {
      Tabs({ index: this.currentTab, controller: this.tabsController, barPosition: BarPosition.End }) {
        TabContent() {
          GalleryPage({
            downloadProgress: this.downloadProgress,
            downloadedKeys: this.downloadedKeys,
            source: this.gallerySource,
            albumRefreshVersion: this.albumRefreshVersion,
            albumScrollVersion: this.albumScrollVersion,
            albumScrollKey: this.albumScrollKey,
            galleryColumnCount: this.settings.galleryColumnCount,
            displayMode: this.settings.displayMode,
            filterValue: this.galleryFilter,
            scroller: this.galleryScroller,
            onSelectModeChange: (v: boolean) => { this.gallerySelectMode = v; },
            onSelectionStats: (selected: number, selectable: number) => {
              this.gallerySelectedCount = selected;
              this.gallerySelectableCount = selectable;
            },
            exitSelectModeVersion: this.exitSelectModeVersion,
            toggleSelectVersion: this.toggleSelectVersion,
            galleryScrollVersion: this.galleryScrollVersion,
            galleryScrollHandle: this.galleryScrollHandle,
            selectAllVersion: this.selectAllVersion,
            downloadVersion: this.downloadVersion,
            onAlbumOpen: (key: string, thumbUri: string) => {
              this.openAlbumWork(key, thumbUri);
            },
            onThumbClick: (_displayGroups: DisplayGroup[], index: number) => {
              const handle = _displayGroups[index].displayPhoto.handle;
              // Build handles array from visual order
              const handles: number[] = [];
              for (const g of _displayGroups) {
                handles.push(g.displayPhoto.handle);
              }

              // 1. Capture thumbnail position for shared-element animation
              let cardItemInfoStr: string = '';
              const thumbRect = ComponentAttrUtils.getRectInfoById(
                this.getUIContext(), `thumb_${handle}`);
              if (thumbRect) {
                cardItemInfoStr = JSON.stringify(thumbRect);
                this.svc.getLog().add(`thumbPos handle=${handle} rect=${cardItemInfoStr}`);
              } else {
                this.svc.getLog().add(`thumbPos MISS handle=${handle}`);
              }

              // 2. Cache positions around the tapped item so the pop animation can
              //    restore the shared element from a known rect. Only a window is
              //    cached — any handle outside it falls back to a live query below,
              //    so correctness is kept without an O(n) scan on every tap.
              const posCache: Record<string, string> = {};
              const winStart = Math.max(0, index - 40);
              const winEnd = Math.min(_displayGroups.length, index + 41);
              for (let i = winStart; i < winEnd; i++) {
                const h = _displayGroups[i].displayPhoto.handle;
                const r = ComponentAttrUtils.getRectInfoById(
                  this.getUIContext(), `thumb_${h}`);
                if (r) {
                  posCache[String(h)] = JSON.stringify(r);
                }
              }

              // 3. Push PhotoViewer via Navigation (not router)
              const pushParam: Record<string, Object> = {};
              pushParam['handle'] = handle;
              pushParam['handles'] = handles;
              pushParam['startIndex'] = index;
              pushParam['cardItemInfo'] = cardItemInfoStr;
              pushParam['posCache'] = JSON.stringify(posCache);
              // 实时矩形优先（画廊可能已经被滚过，push 时缓存的位置会过期）
              pushParam['positionLookup'] = (targetHandle: number): string => {
                const r = ComponentAttrUtils.getRectInfoById(
                  this.getUIContext(), `thumb_${targetHandle}`);
                if (r) {
                  return JSON.stringify(r);
                }
                this.svc.getLog().add(`posLookup MISS handle=${targetHandle}`);
                return '';
              };
              pushParam['requestGalleryScroll'] = (targetHandle: number): void => {
                this.requestGalleryScroll(targetHandle);
              };
              // 预览器里「保存到相册」成功后刷新已下载集合，画廊绿点立即生效
              pushParam['onDownloadSaved'] = (): void => {
                this.syncDownloadedKeys();
              };
              this.pageInfos.pushPath({ name: 'PhotoViewerScreen', param: pushParam });
            },
            onDownloadSelected: async (handles: number[]) => {
              if (handles.length === 0) return;
              if (this.svc.scanning) {
                this.svc.getLog().add('扫描中，跳过下载');
                return;
              }
              this.svc.cancelPreload();
              this.svc.getLog().add(`选中 ${handles.length} 张照片，开始下载`);
              this.syncDownloadedKeys();

              try {
                const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
                if (!ctx) {
                  this.svc.getLog().add('下载失败: 无法获取应用上下文');
                  this.downloadProgress = null;
                  return;
                }
                await this.svc.downloadPhotos(
                  handles,
                  (progress: DownloadProgress) => {
                    this.downloadProgress = {
                      phase: progress.phase,
                      currentIndex: progress.currentIndex,
                      totalCount: progress.totalCount,
                      currentFilename: progress.currentFilename,
                      currentSizeBytes: progress.currentSizeBytes,
                      downloadedCount: progress.downloadedCount,
                      totalBytes: progress.totalBytes,
                      downloadedBytes: progress.downloadedBytes,
                      errors: progress.errors
                    };
                  },
                  ctx
                );

                this.downloadedKeys = this.svc.getDownloadedKeys();
                this.syncDownloadedKeys();

                setTimeout(() => {
                  this.downloadProgress = null;
                  this.syncDownloadedKeys();
                }, 2000);
              } catch (err) {
                this.svc.getLog().add(`下载异常: ${JSON.stringify(err)}`);
                this.downloadProgress = null;
                this.syncDownloadedKeys();
              }
            },
            onCancelDownload: () => {
              this.svc.cancelDownload();
              this.downloadProgress = null;
              this.syncDownloadedKeys();
            }
          })
        }
        .tabBar(this.TabItem($r('app.string.tab_gallery'), $r('sys.symbol.square_grid_2x2'), 0))

        TabContent() {
          CameraPage({
            scroller: this.cameraScroller,
            // 全量扫描是用户明确点下的动作，跳过节流；快捷扫描保留 800ms 节流
            onScan: (quick: boolean) => { this.svc.scanForCamera(quick, !quick); },
            onDisconnect: () => { this.svc.disconnect(); this.syncDownloadedKeys(); },
            onConnectWifi: (host: string) => {
              this.svc.connectWifi(host).then(async (ok: boolean) => {
                if (!ok) return;
                if (this.svc.pairingRequired) {
                  // 相机那边不显示验证码，核对没有意义；直接确认，用户不用再点。
                  await this.svc.completeWifiPairing();
                } else {
                  this.svc.scanForCamera(true, true);
                }
              }).catch((err: Error) => {
                // 没有 catch 的 Promise 在 ArkTS 里是 unhandled rejection：
                // 不一定立刻炸，但会成为下次崩溃里最难查的那种。
                this.svc.getLog().add(`无线连接异常: ${err.message}`);
              });
            },
            onCompletePairing: () => {
              this.svc.completeWifiPairing();
            },
            onConnectBle: (deviceId: string, deviceName: string) => {
              this.svc.connectBle(deviceId, deviceName);
            },
            onDisconnectBle: () => {
              this.svc.disconnectBle();
            },
            onOpenBleRemote: () => {
              this.pageInfos.pushPath({ name: 'BleRemotePage' });
            },
            onOpenCameraInfo: () => {
              this.pageInfos.pushPath({ name: 'CameraInfoPage' });
            },
            onOpenWifiRemote: () => {
              this.pageInfos.pushPath({ name: 'WifiRemotePage' });
            },
            onSelectMode: (mode: number) => {
              this.svc.setLinkMode(mode);
            },
            onSwitchMode: (mode: number) => {
              this.switchCameraMode(mode);
            }
          })
        }
        .tabBar(this.TabItem($r('app.string.tab_camera'), $r('sys.symbol.camera'), 1))

        TabContent() {
          SettingsPage({
            scroller: this.settingsScroller,
            logText: this.logText,
            onClear: () => { this.svc.getLog().clear(); this.syncDownloadedKeys(); },
            onCopy: () => {
              const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.logText);
              pasteboard.getSystemPasteboard().setData(data);
              this.svc.getLog().add('日志已复制到剪贴板');
              this.syncDownloadedKeys();
            },
            onOpenGpsManagement: () => { this.pageInfos.pushPath({ name: 'GpsManagementPage' }); },
            onOpenCacheManagement: () => { this.pageInfos.pushPath({ name: 'CacheManagementPage' }); },
            onOpenPairedCameras: () => { this.pageInfos.pushPath({ name: 'PairedCamerasPage' }); },
            onOpenNikonCloud: () => { this.pageInfos.pushPath({ name: 'NikonCloudPage' }); }
          })
        }
        .tabBar(this.TabItem($r('app.string.tab_settings'), $r('sys.symbol.gearshape'), 2))
      }
      .barOverlap(true)
      // REQ-001：多选要支持「按住拖拽框选」，而画廊里的横向拖动会被 Tabs 抢去
      // 切标签页，所以关掉标签页之间的左右滑动（用户已确认接受）。
      // 只设 scrollable，不设 barMode —— 悬浮页签的材质与圆角在模拟器/真机都要复核。
      .scrollable(false)
      .barFloatingStyle({
        // 底边距要自己把导航手势条的高度加进来：窗口是全屏布局，Tabs 不会
        // 自动避让。官方图库的悬浮栏就压在手势条避让区的上沿，多选操作栏用
        // 同一个公式定位，两者才能严丝合缝地叠在同一位置。
        barBottomMargin: this.navIndicatorVp(),
        maskColor: Color.Transparent,
        // 官方沉浸材质：接管胶囊的背景、模糊与折射（模拟器与真机均生效）。
        // 调试开关打开时换成空材质，避免模拟器 GPU 画不出磨砂着色器时整屏乱花。
        systemMaterial: GlassEffect.material(new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.REGULAR,
          interactive: true
        }))
      })

      .animationDuration(220)
      // 多选时页签栏让位给底部操作栏：高度置 0，操作栏占据同一位置。
      // 非多选态恢复系统默认高度，悬浮样式（barFloatingStyle 的材质与圆角）不受影响。
      .barHeight(this.gallerySelectMode ? 0 : ControlHeight.Bar)
      // 视觉索引必须在切换动画开始时就跟上：onChange 是动画结束后才触发，
      // 用它驱动标题栏会让旧页的按钮在目标页上停留整个动画时长（实测 220ms）。
      // onSelected 在点击页签 / 滑动离手开始切换动画时触发，和内容切换同时发生。
      .onSelected((idx: number) => {
        this.visualTab = idx;
      })
      .onChange((idx: number) => {
        // onChange 在切换动画结束后触发，只更新 Tabs 的受控索引与持久化；
        // 标题栏、底部页签、浮岛等视觉状态由上面的 onSelected 提前更新。
        this.currentTab = idx;
        this.uiState.lastTab = idx;
        if (idx === 2) { this.logText = this.svc.getLog().getText(); }
      })
      .width('100%').height('100%')
      // 不裁剪超界子组件，页面里的列表才能穿透到标题栏下方
      .clip(false)
      // 内容区的渐进磨砂：模糊强度从顶部到底部连续衰减到 0，
      // 没有硬边（backdropBlur 做不到这一点，会在标题栏下边缘留一条线）
      .linearGradientBlur(this.visualTab === 1 ? 0 : GlassEffect.blurRadius(96), {
        // fractionStops 的每一档是 [模糊程度, 模糊位置]，位置必须严格递增；
        // 之前最后一档停在 0.18，0.18→1 没有定义，模拟器上会画出三角碎片。
        // 调试开关打开时半径归零（模拟器 GPU 画不出磨砂效果时的纯色兜底）。
        fractionStops: [[1, 0], [0.9, 0.06], [0, 0.18], [0, 1]],
        direction: GradientDirection.Bottom
      })

    }
    .title({
      builder: this.TitleBar,
      height: titleBarTotalVp() + (this.cameraMenuSpace && this.visualTab === 1
        ? this.cameraMenuHeightExtra() : 0)
    }, {
      // STACK：内容区延伸到标题栏下方，标题栏材质才有可折射的底层
      barStyle: BarStyle.STACK
    })
    .hideBackButton(true)
    // 不要 bindToScrollable：ArkUI NavDestination 上它的作用是「上滑隐藏、下滑显示」标题栏，
    // 会把标题栏整个藏掉（HDS 时代用它驱动动态模糊，换回 ArkUI 后必须去掉）
    .backgroundColor($r('app.color.bg_page'))
    .onBackPressed(() => {
      if (this.currentTab === 0 && this.gallerySelectMode) {
        this.exitSelectMode();
        return true;
      }
      return false;
    })
    .onReady((context: NavDestinationContext) => {
      this.pageInfos = context.pathStack;
      this.pageId = this.pageInfos.getAllPathName().length - 1;
      // Register empty callback to enable custom transitions from this page
      CustomTransition.getInstance().registerNavParam(this.pageId,
        (_isPush: boolean, _isExit: boolean, _proxy: NavigationTransitionProxy) => {}, 500);
    })
    // 从照片详情 / 边框编辑返回：边框参数可能刚改过，相册缩略图要重渲染。
    .onShown((_reason: VisibilityChangeReason) => {
      this.syncAlbumCount(true);
    })
    .onDisAppear(() => {
      CustomTransition.getInstance().unRegisterNavParam(this.pageId);
    })
  }
}

/**
 * 标题栏右侧的相机状态：**一颗双拼玻璃胶囊**，左电量、右唤醒（1.72.5）。
 *
 * 以前是两颗独立胶囊（1.72.3），用户觉得并排两颗有点杂；合成一颗之后右侧只剩
 * 一个控件，两格之间用一根 12vp 竖线分开，仍然是「一眼两个读数」。
 *
 * 用沉浸光感（`systemMaterial`）：标题栏是它生效的两处区域之一，材质随深浅色
 * 与设备算力自适应。不是可点控件，`interactive` 关掉——按下去没有状态变化，
 * 开了只会让人以为能点。`batteryWarn` / `powerWarn` 只把图标换成警示色，
 * 文字保持主文本色：这两格说的是读数，不是错误。
 */
@ComponentV2
struct TitleStatusCapsule {
  @Param batterySymbol: Resource = $r('sys.symbol.battery');
  @Param batteryText: ResourceStr = '';
  @Param batteryWarn: boolean = false;
  @Param powerSymbol: Resource = $r('sys.symbol.bolt_fill');
  @Param powerText: ResourceStr = '';
  @Param powerWarn: boolean = false;
  /**
   * 下拉刷新成功的次数（`CameraService.statusRefreshVersion`）。
   *
   * 每次 +1 就在**原地**闪一下：数值短暂变主色、胶囊轻微放大，然后落回常态。
   * 这是「数据已更新」的确认——比成功 toast 安静，也不挡页面；失败才弹 toast。
   */
  @Param refreshVersion: number = 0;
  /** 数值是否正处在「刚更新」的高亮里。 */
  @Local hot: boolean = false;
  /** 胶囊的放大倍数：闪一下时 1 → 1.05 → 1。 */
  @Local pop: number = 1;

  @Monitor('refreshVersion')
  onRefreshVersion(): void {
    // 三段关键帧：亮起 + 轻微放大（140ms）→ 保持（220ms）→ 落回常态（420ms）。
    // 整段约 780ms，与刷新指示器（最短 700ms）基本同步，看起来是「转圈结束、数据已更新」。
    // 不用「先设起点、再 animateTo 到终点」：同一帧里设的起点可能来不及渲染，
    // 看起来像根本没动（1.73.1）。
    this.getUIContext().keyframeAnimateTo({ iterations: 1 }, [
      {
        duration: 140,
        curve: Curve.EaseOut,
        event: () => {
          this.hot = true;
          this.pop = 1.05;
        }
      },
      {
        duration: 220,
        curve: Curve.Linear,
        event: () => {}
      },
      {
        duration: 420,
        curve: Curve.EaseInOut,
        event: () => {
          this.hot = false;
          this.pop = 1;
        }
      }
    ]);
  }

  build() {
    Row() {
      Row({ space: 4 }) {
        SymbolGlyph(this.batterySymbol)
          .fontSize(13)
          .fontColor([this.batteryWarn ? $r('app.color.status_error') : $r('app.color.text_secondary')])
          .flexShrink(0)
        Text(this.batteryText)
          .fontSize(FontSize.Caption)
          // 刷新成功的一瞬间转主色再落回：颜色动画由 keyframeAnimateTo 负责。
          .fontColor(this.hot ? ThemeColor.text() : $r('app.color.text_primary'))
          .maxLines(1)
      }
      .height('100%')
      .padding({ left: 9, right: 8 })

      // 双拼的分隔：一根 12vp 的竖线，比留白更明确地把「电量 | 唤醒」分成两格。
      Divider()
        .vertical(true)
        .height(12)
        .color($r('app.color.divider'))

      Row({ space: 4 }) {
        SymbolGlyph(this.powerSymbol)
          .fontSize(13)
          .fontColor([this.powerWarn ? $r('app.color.status_error') : $r('app.color.text_secondary')])
          .flexShrink(0)
        Text(this.powerText)
          .fontSize(FontSize.Caption)
          .fontColor(this.hot ? ThemeColor.text() : $r('app.color.text_primary'))
          .maxLines(1)
      }
      .height('100%')
      .padding({ left: 8, right: 10 })
    }
    .height(26)
    .alignItems(VerticalAlign.Center)
    .borderRadius(pillRadius(26))
    // 原地提示：只缩放渲染层，不触发重新布局（标题栏里位置不会跟着跳）。
    .scale({ x: this.pop, y: this.pop })
    // 材质自己会跟着背后的内容变深变浅：相机页往上滚、深色立牌压到标题栏下方时，
    // 玻璃会变成深色，而浅色模式下文字是深色——「深字压深玻璃」直接看不清
    // （2026-11-15 模拟器实测）。官方的 `colorInvert` 自动反色只在「系统颜色资源
    // + 高/中算力」下生效，低算力设备与自定义色不参与，不能指望它兜底。
    // 这里用官方 `materialColor` 给材质混一层主题玻璃色（浅色 55% 白 / 深色 55%
    // 黑），材质随背景变化、可读性由主题色保证，两种背景都是同一套文字色。
    .systemMaterial(GlassEffect.material(new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
      materialColor: $r('app.color.glass_bg'),
      interactive: false
    })))
  }
}
