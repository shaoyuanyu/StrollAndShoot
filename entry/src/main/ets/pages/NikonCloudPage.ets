/**
 * 尼康云创（Nikon Imaging Cloud）入口页。
 *
 * 入口在设置的调试分组里，标注「仅调试」。页面根据登录状态在登录视图和
 * 主视图之间切换；主视图分三个页签：灵感库 / 已保存 / 相机。
 *
 * 视觉上对齐相机/设置页：大标题栏 + 玻璃按钮、白卡 24vp 圆角、无描边；
 * 页签用官方 CapsuleSegmentButtonV2，并挂在 NavDestination 标题栏里，
 * 从而拿到真正的沉浸光感材质。所有网络与数据映射在 NikonCloudService。
 */
import { common } from '@kit.AbilityKit';
import {
  CapsuleSegmentButtonV2,
  ColorMetrics,
  LengthMetrics,
  SegmentButtonV2Items,
  uiMaterial
} from '@kit.ArkUI';
import { NikonCloudLoginView } from '../components/NikonCloudLoginView';
import {
  NikonCameraRow,
  NikonCameraSlotCard,
  NikonChip,
  NikonCloudEmpty,
  NikonCloudErrorBar,
  NikonLoadingCard,
  NikonRecipeCard,
  NikonRecipeHero,
  NikonRecipeImage,
  NikonRecipeSettingList,
  NikonSectionHeader
} from '../components/NikonCloudCard';
import { NikonCloudService } from '../services/NikonCloudService';
import {
  NikonCamera,
  NikonCameraSlot,
  NikonRecipe,
  NikonRecipeBook
} from '../model/NikonCloudModels';
import { TITLE_BAR_HEIGHT, titleBarInsetVp } from '../utils/TitleBarMetrics';
import { WindowUtils } from '../utils/WindowUtils';
import { formatDayKey } from '../utils/DateTimeText';
import { L10n } from '../utils/L10n';
import { FontSize, IconSize, LineHeight, Radius, pillRadius } from '../utils/UiTokens';
import { GlassEffect } from '../utils/GlassEffect';

/** 标题栏里页签行的高度；标题栏总高 = 状态栏 + 56 + 52。 */
const HEADER_TABS_HEIGHT: number = 52;
/** 相机固定 9 个槽位。 */
const CAMERA_SLOT_COUNT: number = 9;
/** 灵感库一次渲染 30 条，避免一次加载 144 张图。 */
const LIBRARY_PAGE_SIZE: number = 30;

/** 详情未打开时的占位；详情 sheet 只在 detailOpen 时显示。 */
const EMPTY_DETAIL_RECIPE: NikonRecipe = {
  id: '', name: '', creator: '', creatorKind: 'nikon', imageUrl: '', description: '',
  outline: '', detail: '', memo: '', dateText: '', dataStatus: 0, pictureControlName: '',
  colors: [], settings: [], colorSettings: [], cameraSettings: [], shootingFields: []
};

@Builder
export function NikonCloudPageBuilder() {
  NikonCloudPage();
}

@ComponentV2
export struct NikonCloudPage {
  private pageInfos: NavPathStack = new NavPathStack();
  @Local svc: NikonCloudService = NikonCloudService.getInstance();
  @Local activeTab: number = 0;
  /** 0 账号密码、1 短信验证码、2 离线演示；登录态时无意义。 */
  @Local loginMode: number = 0;
  @Local detailOpen: boolean = false;
  @Local detailRecipe: NikonRecipe = EMPTY_DETAIL_RECIPE;
  /** 详情接口（概要/详情/拍摄设置）的加载态与错误。 */
  @Local detailLoading: boolean = false;
  @Local detailError: string = '';
  @Local detailSeq: number = 0;
  /** 'library' | 'saved' | 'camera'，决定详情底部能做什么。 */
  @Local detailSource: string = 'library';
  @Local libraryLimit: number = LIBRARY_PAGE_SIZE;

  private readonly titleMaterial: uiMaterial.ImmersiveMaterial =
    new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
      interactive: true
    });

  private readonly segmentMaterial: uiMaterial.ImmersiveMaterial =
    new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
      interactive: true
    });

  private readonly mainTabItems: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.nikon_cloud_tab_library') },
    { text: $r('app.string.nikon_cloud_tab_saved') },
    { text: $r('app.string.nikon_cloud_tab_camera') }
  ]);

  private readonly loginModeItems: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.nikon_cloud_login_password') },
    { text: $r('app.string.nikon_cloud_login_sms') },
    { text: $r('app.string.nikon_cloud_mock_badge') }
  ]);

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext();
    if (context) {
      this.svc.init(context as common.Context);
    }
    this.loginMode = this.svc.mockMode ? 2 : 0;
  }

  @Monitor('svc.state')
  onStateChanged(): void {
    if (this.svc.state === 'ready') {
      this.activeTab = 0;
      this.libraryLimit = LIBRARY_PAGE_SIZE;
    } else if (this.svc.state === 'loggedOut') {
      this.loginMode = this.svc.mockMode ? 2 : 0;
    }
  }

  @Monitor('svc.recipes')
  onRecipesChanged(): void {
    this.libraryLimit = LIBRARY_PAGE_SIZE;
  }

  // ---------------------------------------------------------------------------
  // 尺寸与标题栏
  // ---------------------------------------------------------------------------

  private headerHeight(): number {
    return titleBarInsetVp() + HEADER_TABS_HEIGHT;
  }

  /** 内容区顶部避让：标题栏 + 页签行 + 一点呼吸空间。 */
  private contentTopInset(): number {
    return this.headerHeight() + 6;
  }

  private bottomInset(): number {
    const px = WindowUtils.navigationIndicatorHeightPx;
    return 24 + (px > 0 ? px2vp(px) : 0);
  }

  private displayName(): string {
    const user = this.svc.user;
    if (user === null) return '';
    if (user.displayName !== '') return user.displayName;
    return user.guid;
  }

  private subtitle(): ResourceStr {
    if (this.svc.state === 'loggedOut') {
      return this.svc.mockMode
        ? $r('app.string.nikon_cloud_page_subtitle_demo')
        : $r('app.string.nikon_cloud_page_subtitle_login');
    }
    if (this.svc.state === 'loading') {
      return this.svc.authBusy
        ? $r('app.string.nikon_cloud_logging_in')
        : $r('app.string.nikon_cloud_loading');
    }
    const name = this.displayName();
    return name === '' ? $r('app.string.nikon_cloud_account_label') : this.maskAccount(name);
  }

  /** 标题栏只露账号的辅助信息，不把完整手机号直接铺在页面上。 */
  private maskAccount(name: string): string {
    if (/^\d{11}$/.test(name)) {
      return `${name.substring(0, 3)}****${name.substring(7)}`;
    }
    return name;
  }

  private toast(message: ResourceStr): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2500 });
    } catch (_e) {
      // ignore
    }
  }

  private async onRefresh(): Promise<void> {
    if (this.svc.dataBusy) return;
    this.libraryLimit = LIBRARY_PAGE_SIZE;
    await this.svc.reloadAll();
    let error = '';
    if (this.svc.recipesError !== '') {
      error = this.svc.recipesError;
    } else if (this.svc.savedError !== '') {
      error = this.svc.savedError;
    } else if (this.svc.camerasError !== '') {
      error = this.svc.camerasError;
    }
    this.toast(error === '' ? $r('app.string.nikon_cloud_refreshed') : error);
  }

  private confirmLogout(): void {
    this.getUIContext().showAlertDialog({
      title: $r('app.string.nikon_cloud_logout_title'),
      message: $r('app.string.nikon_cloud_logout_message'),
      autoCancel: true,
      primaryButton: {
        value: $r('app.string.common_cancel'),
        action: () => {}
      },
      secondaryButton: {
        value: $r('app.string.nikon_cloud_logout'),
        fontColor: $r('app.color.button_danger'),
        action: () => {
          this.activeTab = 0;
          this.svc.logout();
        }
      }
    });
  }

  private onSelectLoginMode(index: number): void {
    this.loginMode = index;
    this.svc.loginError = '';
    this.svc.setMockMode(index === 2);
  }

  private onOpenDetail(recipe: NikonRecipe, source: string): void {
    this.detailRecipe = recipe;
    this.detailSource = source;
    this.detailOpen = true;
    this.detailLoading = true;
    this.detailError = '';
    this.detailSeq++;
    this.loadDetail(recipe, this.detailSeq);
  }

  /** 列表数据先显示，详情接口回来后再补全；失败时保留列表内容。 */
  private async loadDetail(recipe: NikonRecipe, seq: number): Promise<void> {
    const detail = await this.svc.loadRecipeDetail(recipe, this.detailSource === 'library');
    if (seq !== this.detailSeq) return;
    this.detailLoading = false;
    if (detail !== null) {
      this.detailRecipe = detail;
      this.detailError = '';
    } else {
      this.detailError = this.svc.detailError;
    }
  }

  private retryDetail(): void {
    this.detailLoading = true;
    this.detailError = '';
    this.detailSeq++;
    this.loadDetail(this.detailRecipe, this.detailSeq);
  }

  /** 公开方案保存成本地方案；保存后「已保存」页会刷新。 */
  private async onSaveRecipe(recipe: NikonRecipe): Promise<void> {
    const ok = await this.svc.saveReleaseRecipe(recipe);
    if (ok) {
      this.toast($r('app.string.nikon_cloud_saved_recipe'));
    } else if (this.svc.actionError !== '') {
      this.toast(this.svc.actionError);
    }
  }

  private confirmDeleteSaved(recipe: NikonRecipe): void {
    const saved = this.svc.findSavedCopy(recipe);
    if (saved === null) return;
    this.getUIContext().showAlertDialog({
      title: $r('app.string.nikon_cloud_delete_saved_title'),
      message: $r('app.string.nikon_cloud_delete_saved_message', saved.name),
      autoCancel: true,
      primaryButton: {
        value: $r('app.string.common_cancel'),
        action: () => {}
      },
      secondaryButton: {
        value: $r('app.string.common_delete'),
        fontColor: $r('app.color.button_danger'),
        action: async () => {
          const ok = await this.svc.deleteSavedRecipe(saved.id);
          if (ok) {
            this.detailOpen = false;
            this.activeTab = 1;
            this.toast($r('app.string.nikon_cloud_saved_deleted'));
          } else if (this.svc.actionError !== '') {
            this.toast(this.svc.actionError);
          }
        }
      }
    });
  }

  private useReleaseEndpoint(recipe: NikonRecipe): boolean {
    if (this.detailSource === 'saved') return false;
    if (recipe.dataStatus === 4) return false;
    return recipe.resourceId === undefined || recipe.resourceId === '';
  }

  private isSaved(recipe: NikonRecipe): boolean {
    return this.svc.findSavedCopy(recipe) !== null;
  }

  private async onImportToCamera(recipe: NikonRecipe, camera: NikonCamera): Promise<void> {
    const ok = await this.svc.addRecipeToCamera(recipe, camera, this.useReleaseEndpoint(recipe));
    if (ok) {
      this.toast($r('app.string.nikon_cloud_import_pending'));
    } else if (this.svc.actionError !== '') {
      this.toast(this.svc.actionError);
    }
  }

  private async onMoveSlot(recipe: NikonRecipe, delta: number): Promise<void> {
    const ok = await this.svc.moveCameraRecipe(recipe.id, delta);
    if (!ok && this.svc.actionError !== '') {
      this.toast(this.svc.actionError);
    }
  }

  private cameraMenu(recipe: NikonRecipe): MenuElement[] {
    const items: MenuElement[] = [];
    const cameras = this.svc.cameras;
    if (cameras.length === 0) {
      items.push({
        value: $r('app.string.nikon_cloud_import_no_camera'),
        enabled: false,
        action: () => {}
      });
      return items;
    }
    for (const camera of cameras) {
      if (this.svc.hasRecipeInCamera(camera, recipe)) {
        items.push({
          value: $r('app.string.nikon_cloud_camera_menu_present', camera.name),
          enabled: false,
          action: () => {}
        });
      } else if (this.svc.cameraFreeSlots(camera) === 0) {
        items.push({
          value: $r('app.string.nikon_cloud_camera_menu_full', camera.name),
          enabled: false,
          action: () => {}
        });
      } else {
        items.push({
          value: $r('app.string.nikon_cloud_camera_menu_item',
            camera.name, this.svc.cameraFreeSlots(camera)),
          enabled: true,
          action: () => { this.onImportToCamera(recipe, camera); }
        });
      }
    }
    return items;
  }

  private hasImportableCamera(recipe: NikonRecipe): boolean {
    for (const camera of this.svc.cameras) {
      if (!this.svc.hasRecipeInCamera(camera, recipe) && this.svc.cameraFreeSlots(camera) > 0) {
        return true;
      }
    }
    return false;
  }

  private slotIndexOf(recipe: NikonRecipe): number {
    const camera = this.svc.cameras.find((item: NikonCamera) =>
      item.deviceId === this.svc.selectedCameraId);
    if (camera === undefined) return -1;
    return camera.recipeIds.indexOf(recipe.id);
  }

  private selectedCameraFilledCount(): number {
    const camera = this.svc.cameras.find((item: NikonCamera) =>
      item.deviceId === this.svc.selectedCameraId);
    return camera === undefined ? 0 : camera.recipeIds.length;
  }

  private onAskRemove(recipe: NikonRecipe): void {
    this.getUIContext().showAlertDialog({
      title: $r('app.string.nikon_cloud_remove_title'),
      message: $r('app.string.nikon_cloud_remove_message', recipe.name),
      autoCancel: true,
      primaryButton: {
        value: $r('app.string.common_cancel'),
        action: () => {}
      },
      secondaryButton: {
        value: $r('app.string.common_delete'),
        fontColor: $r('app.color.button_danger'),
        action: async () => {
          const ok = await this.svc.removeCameraRecipe(recipe.id);
          if (!ok && this.svc.actionError !== '') {
            this.toast(this.svc.actionError);
          }
        }
      }
    });
  }

  private slotAt(index: number): NikonCameraSlot {
    const slots = this.svc.slots;
    if (index < slots.length) return slots[index];
    return { index: index, recipe: null };
  }

  private cameraList(): NikonCamera[] {
    // 槽位/选中态必须使用 /bff/recipe/camera 的设备 ID；首页相机只补固件与连接状态。
    return this.svc.cameras.length > 0 ? this.svc.cameras : this.svc.homeCameras;
  }

  private homeCameraFor(camera: NikonCamera): NikonCamera | null {
    for (const home of this.svc.homeCameras) {
      if (camera.serialNo !== '' && home.serialNo === camera.serialNo) return home;
      if (camera.name !== '' && home.name === camera.name) return home;
    }
    return null;
  }

  private cameraFirmware(camera: NikonCamera): string {
    if (camera.firmwareVersion !== '') return camera.firmwareVersion;
    const home = this.homeCameraFor(camera);
    return home === null ? '' : home.firmwareVersion;
  }

  private cameraLatestFirmware(camera: NikonCamera): string {
    if (camera.firmwareLatest !== '') return camera.firmwareLatest;
    const home = this.homeCameraFor(camera);
    return home === null ? '' : home.firmwareLatest;
  }

  private cameraConnection(camera: NikonCamera): string {
    if (camera.connectionState !== '') return camera.connectionState;
    const home = this.homeCameraFor(camera);
    return home === null ? '' : home.connectionState;
  }

  private filledSlotCount(): number {
    let count = 0;
    for (const slot of this.svc.slots) {
      if (slot.recipe !== null) count += 1;
    }
    return count;
  }

  private detailSheetOptions(): SheetOptions {
    const opts: SheetOptions = {
      height: SheetSize.LARGE,
      detents: [SheetSize.MEDIUM, SheetSize.LARGE],
      preferType: SheetType.BOTTOM,
      dragBar: true,
      showClose: true,
      onDisappear: () => { this.detailOpen = false; }
    };
    if (GlassEffect.isEnabled()) {
      opts.systemMaterial = new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.THICK
      });
    } else {
      // 模拟器关掉磨砂玻璃时，sheet 仍会保留默认模糊，背景会透出下层页面。
      // 显式关掉 blur 并给不透明底色，截图和低算力设备上才可读。
      opts.backgroundColor = $r('app.color.bg_surface');
      opts.blurStyle = BlurStyle.NONE;
    }
    return opts;
  }

  @Builder
  LoginSegment() {
    CapsuleSegmentButtonV2({
      items: this.loginModeItems,
      selectedIndex: this.loginMode,
      onItemClicked: (index: number) => { this.onSelectLoginMode(index); },
      itemFontSize: LengthMetrics.fp(FontSize.Body),
      itemSelectedFontSize: LengthMetrics.fp(FontSize.Body),
      itemFontColor: ColorMetrics.resourceColor($r('app.color.text_secondary')),
      itemSelectedFontColor: ColorMetrics.resourceColor($r('app.color.text_on_primary')),
      itemSelectedBackgroundColor: ColorMetrics.resourceColor($r('app.color.primary')),
      itemFontWeight: FontWeight.Regular,
      itemSelectedFontWeight: FontWeight.Medium,
      itemMinHeight: LengthMetrics.vp(34),
      itemBorderRadius: LengthMetrics.vp(17),
      buttonMinHeight: LengthMetrics.vp(40),
      buttonBorderRadius: LengthMetrics.vp(20),
      buttonPadding: LengthMetrics.vp(3),
      itemSpace: LengthMetrics.vp(2),
      buttonBackgroundColor: ColorMetrics.resourceColor($r('app.color.glass_bg')),
      backgroundSystemMaterial: GlassEffect.isEnabled() ? this.segmentMaterial : undefined,
      enableStateAnimation: true
    })
  }

  @Builder
  MainSegment() {
    CapsuleSegmentButtonV2({
      items: this.mainTabItems,
      selectedIndex: this.activeTab,
      onItemClicked: (index: number) => { this.activeTab = index; },
      itemFontSize: LengthMetrics.fp(FontSize.Body),
      itemSelectedFontSize: LengthMetrics.fp(FontSize.Body),
      itemFontColor: ColorMetrics.resourceColor($r('app.color.text_secondary')),
      itemSelectedFontColor: ColorMetrics.resourceColor($r('app.color.text_on_primary')),
      itemSelectedBackgroundColor: ColorMetrics.resourceColor($r('app.color.primary')),
      itemFontWeight: FontWeight.Regular,
      itemSelectedFontWeight: FontWeight.Medium,
      itemMinHeight: LengthMetrics.vp(34),
      itemBorderRadius: LengthMetrics.vp(17),
      buttonMinHeight: LengthMetrics.vp(40),
      buttonBorderRadius: LengthMetrics.vp(20),
      buttonPadding: LengthMetrics.vp(3),
      itemSpace: LengthMetrics.vp(2),
      buttonBackgroundColor: ColorMetrics.resourceColor($r('app.color.glass_bg')),
      backgroundSystemMaterial: GlassEffect.isEnabled() ? this.segmentMaterial : undefined,
      enableStateAnimation: true
    })
  }

  @Builder
  TitleBar() {
    Stack({ alignContent: Alignment.Top }) {
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 180,
          colors: [
            [$r('app.color.nav_bg'), 0.0],
            [$r('app.color.nav_bg'), 0.48],
            [$r('app.color.nav_bg_mid'), 0.72],
            [$r('app.color.bg_page_fade'), 1.0]
          ]
        })
        .hitTestBehavior(HitTestMode.None)

      Column() {
        Blank().height(Math.max(0, titleBarInsetVp() - TITLE_BAR_HEIGHT))

        Row({ space: 8 }) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(IconSize.Nav)
              .fontColor([$r('app.color.text_primary')])
          }
          .width(40).height(40)
          .backgroundColor(Color.Transparent)
          .borderRadius(pillRadius(40))
          .systemMaterial(GlassEffect.material(this.titleMaterial))
          .onClick(() => { this.pageInfos.pop(); })

          Column({ space: 2 }) {
            Text($r('app.string.nikon_cloud_title'))
              .fontSize(FontSize.PageTitle)
              .fontWeight(FontWeight.Bold)
              .lineHeight(LineHeight.PageTitle)
              .fontColor($r('app.color.text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.subtitle())
              .fontSize(FontSize.Caption)
              .lineHeight(LineHeight.Caption)
              .fontColor($r('app.color.text_secondary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          // 刷新与退出收进同一个更多菜单：标题栏只留返回、标题、更多三组，
          // 英文标题 “Nikon Imaging Cloud” 才有完整宽度，不再被右侧两颗按钮挤掉。
          if (this.svc.state === 'ready') {
            Button({ type: ButtonType.Circle }) {
              if (this.svc.dataBusy) {
                LoadingProgress()
                  .width(18).height(18)
                  .color($r('app.color.primary'))
              } else {
                SymbolGlyph($r('sys.symbol.ellipsis_circle'))
                  .fontSize(IconSize.Nav)
                  .fontColor([$r('app.color.text_primary')])
              }
            }
            .width(40).height(40)
            .backgroundColor(Color.Transparent)
            .borderRadius(pillRadius(40))
            .enabled(!this.svc.dataBusy)
            .systemMaterial(GlassEffect.material(this.titleMaterial))
            .bindMenu([
              {
                value: $r('app.string.nikon_cloud_refresh'),
                action: () => { this.onRefresh(); }
              },
              {
                value: $r('app.string.nikon_cloud_logout'),
                action: () => { this.confirmLogout(); }
              }
            ])
          }
        }
        .width('100%')
        .height(TITLE_BAR_HEIGHT)
        .padding({ left: 12, right: 12 })
        .alignItems(VerticalAlign.Center)

        if (this.svc.state === 'loggedOut') {
          Row() {
            this.LoginSegment()
          }
          .width('100%')
          .height(HEADER_TABS_HEIGHT)
          .padding({ left: 16, right: 16, top: 4, bottom: 8 })
          .justifyContent(FlexAlign.Center)
        } else if (this.svc.state === 'ready') {
          Row() {
            this.MainSegment()
          }
          .width('100%')
          .height(HEADER_TABS_HEIGHT)
          .padding({ left: 16, right: 16, top: 4, bottom: 8 })
          .justifyContent(FlexAlign.Center)
        } else {
          Row() {
            LoadingProgress()
              .width(16).height(16)
              .color($r('app.color.primary'))
          }
          .width('100%')
          .height(HEADER_TABS_HEIGHT)
          .justifyContent(FlexAlign.Center)
        }
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }

  // ---------------------------------------------------------------------------
  // 灵感库
  // ---------------------------------------------------------------------------

  private libraryCaption(): string {
    return L10n.plural('nikon_recipe_count', this.svc.recipes.length, this.svc.recipes.length);
  }

  @Builder
  LibraryFeed() {
    Grid() {
      // 页签已经写明「灵感库」，这里只留一行数量，不再重复一个区块标题。
      if (this.svc.recipes.length > 0) {
        GridItem() {
          Text(this.libraryCaption())
            .fontSize(FontSize.Section)
            .lineHeight(LineHeight.Section)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ top: 2 })
        }
        .columnStart(0).columnEnd(1)
      }

      if (this.svc.recipesError !== '') {
        GridItem() {
          NikonCloudErrorBar({
            text: this.svc.recipesError,
            onRetry: () => { this.svc.loadRecipes(); }
          })
        }
        .columnStart(0).columnEnd(1)
      }

      if (this.svc.dataBusy && this.svc.recipes.length === 0) {
        GridItem() {
          NikonLoadingCard()
        }
        .columnStart(0).columnEnd(1)
      } else if (this.svc.recipes.length === 0 && this.svc.recipesError === '') {
        GridItem() {
          NikonCloudEmpty({
            icon: $r('sys.symbol.bookmark'),
            text: $r('app.string.nikon_cloud_empty_recipes'),
            hint: $r('app.string.nikon_cloud_empty_recipes_hint')
          })
        }
        .columnStart(0).columnEnd(1)
      } else if (this.svc.recipes.length > 0) {
        GridItem() {
          NikonRecipeHero({
            recipe: this.svc.recipes[0],
            onTap: (recipe: NikonRecipe) => { this.onOpenDetail(recipe, 'library'); }
          })
        }
        .columnStart(0).columnEnd(1)

        Repeat<NikonRecipe>(this.svc.recipes.slice(1, this.libraryLimit))
          .each((ri: RepeatItem<NikonRecipe>) => {
            GridItem() {
              NikonRecipeCard({
                recipe: ri.item,
                onTap: (recipe: NikonRecipe) => { this.onOpenDetail(recipe, 'library'); }
              })
            }
          })
          .key((recipe: NikonRecipe) => recipe.id)

        if (this.libraryLimit < this.svc.recipes.length) {
          GridItem() {
            Button($r('app.string.nikon_cloud_load_more'))
              .width('100%')
              .height(44)
              .fontSize(FontSize.Body)
              .fontColor($r('app.color.primary'))
              .backgroundColor($r('app.color.primary_soft'))
              .borderRadius(pillRadius(44))
              .onClick(() => {
                this.libraryLimit = Math.min(
                  this.libraryLimit + LIBRARY_PAGE_SIZE,
                  this.svc.recipes.length
                );
              })
          }
          .columnStart(0).columnEnd(1)
        }
      }
    }
    .columnsTemplate('1fr 1fr')
    .columnsGap(10)
    .rowsGap(10)
    .cachedCount(6)
    .padding({ left: 16, right: 16, top: 8, bottom: this.bottomInset() })
    .contentStartOffset(this.contentTopInset())
    .scrollBar(BarState.Off)
    .width('100%')
    .height('100%')
  }

  // ---------------------------------------------------------------------------
  // 已保存
  // ---------------------------------------------------------------------------

  private savedCaption(): string {
    return L10n.plural('nikon_recipe_count', this.svc.savedRecipes.length,
      this.svc.savedRecipes.length);
  }

  @Builder
  BookRow() {
    // 方案册名称长短不一，换成可换行的 Flex：不再让最后一个胶囊被屏幕边缘硬切，
    // 也不必靠横向滑动才能看全名字。
    Flex({ wrap: FlexWrap.Wrap }) {
      Row() {
        NikonChip({
          label: $r('app.string.nikon_cloud_book_all'),
          selected: this.svc.selectedBookId === '',
          onTap: () => { this.svc.selectBook(''); }
        })
      }
      .margin({ right: 8, bottom: 8 })

      Repeat<NikonRecipeBook>(this.svc.books)
        .each((ri: RepeatItem<NikonRecipeBook>) => {
          Row() {
            NikonChip({
              label: ri.item.name,
              selected: this.svc.selectedBookId === ri.item.id,
              onTap: () => { this.svc.selectBook(ri.item.id); }
            })
          }
          .margin({ right: 8, bottom: 8 })
        })
        .key((book: NikonRecipeBook) => book.id)
    }
    .width('100%')
  }

  @Builder
  SavedFeed() {
    Grid() {
      // 页签已经写明「已保存」，这里只保留数量，避免同一句话出现两遍。
      if (this.svc.savedRecipes.length > 0) {
        GridItem() {
          Text(this.savedCaption())
            .fontSize(FontSize.Section)
            .lineHeight(LineHeight.Section)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ top: 2 })
        }
        .columnStart(0).columnEnd(1)
      }

      if (this.svc.books.length > 0) {
        GridItem() {
          this.BookRow()
        }
        .columnStart(0).columnEnd(1)
      }

      if (this.svc.savedError !== '') {
        GridItem() {
          NikonCloudErrorBar({
            text: this.svc.savedError,
            onRetry: () => { this.svc.loadSaved(); }
          })
        }
        .columnStart(0).columnEnd(1)
      }

      if (this.svc.dataBusy && this.svc.savedRecipes.length === 0) {
        GridItem() {
          NikonLoadingCard()
        }
        .columnStart(0).columnEnd(1)
      } else if (this.svc.savedRecipes.length === 0 && this.svc.savedError === '') {
        GridItem() {
          NikonCloudEmpty({
            icon: $r('sys.symbol.bookmark'),
            text: $r('app.string.nikon_cloud_empty_saved'),
            hint: $r('app.string.nikon_cloud_empty_saved_hint')
          })
        }
        .columnStart(0).columnEnd(1)
      } else if (this.svc.savedRecipes.length > 0) {
        Repeat<NikonRecipe>(this.svc.savedRecipes)
          .each((ri: RepeatItem<NikonRecipe>) => {
            GridItem() {
              NikonRecipeCard({
                recipe: ri.item,
                onTap: (recipe: NikonRecipe) => { this.onOpenDetail(recipe, 'saved'); }
              })
            }
          })
          .key((recipe: NikonRecipe) => recipe.id)
      }
    }
    .columnsTemplate('1fr 1fr')
    .columnsGap(10)
    .rowsGap(10)
    .cachedCount(4)
    .padding({ left: 16, right: 16, top: 8, bottom: this.bottomInset() })
    .contentStartOffset(this.contentTopInset())
    .scrollBar(BarState.Off)
    .width('100%')
    .height('100%')
  }

  // ---------------------------------------------------------------------------
  // 相机
  // ---------------------------------------------------------------------------

  @Builder
  CameraList() {
    Column() {
      Repeat<NikonCamera>(this.cameraList())
        .each((ri: RepeatItem<NikonCamera>) => {
          NikonCameraRow({
            camera: ri.item,
            firmwareOverride: this.cameraFirmware(ri.item),
            firmwareLatest: this.cameraLatestFirmware(ri.item),
            connectionOverride: this.cameraConnection(ri.item),
            selected: ri.item.deviceId === this.svc.selectedCameraId,
            last: ri.index === this.cameraList().length - 1,
            onTap: (camera: NikonCamera) => { this.svc.selectCamera(camera.deviceId); }
          })
        })
        .key((camera: NikonCamera) => camera.deviceId)
    }
    .width('100%')
    .padding({ left: 16, right: 16 })
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Card)
  }

  @Builder
  SlotCell(index: number) {
    Column() {
      NikonCameraSlotCard({
        slot: this.slotAt(index),
        onOpen: (recipe: NikonRecipe) => { this.onOpenDetail(recipe, 'camera'); },
        onRemove: (recipe: NikonRecipe) => { this.onAskRemove(recipe); }
      })
    }
    .layoutWeight(1)
  }

  @Builder
  SlotRows() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        this.SlotCell(0)
        this.SlotCell(1)
        this.SlotCell(2)
      }
      .width('100%')

      Row({ space: 8 }) {
        this.SlotCell(3)
        this.SlotCell(4)
        this.SlotCell(5)
      }
      .width('100%')

      Row({ space: 8 }) {
        this.SlotCell(6)
        this.SlotCell(7)
        this.SlotCell(8)
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  CameraFeed() {
    Scroll() {
      Column({ space: 16 }) {
        Column({ space: 8 }) {
          NikonSectionHeader({
            title: $r('app.string.nikon_cloud_section_cameras')
          })

          if (this.svc.camerasError !== '') {
            NikonCloudErrorBar({
              text: this.svc.camerasError,
              onRetry: () => { this.svc.loadCameras(); }
            })
          }

          if (this.svc.dataBusy && this.cameraList().length === 0) {
            NikonLoadingCard()
          } else if (this.cameraList().length === 0 && this.svc.camerasError === '') {
            NikonCloudEmpty({
              icon: $r('sys.symbol.camera'),
              text: $r('app.string.nikon_cloud_empty_cameras'),
              hint: $r('app.string.nikon_cloud_empty_cameras_hint')
            })
          } else if (this.cameraList().length > 0) {
            this.CameraList()
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        if (this.cameraList().length > 0) {
          Column({ space: 8 }) {
            NikonSectionHeader({
              title: $r('app.string.nikon_cloud_camera_slots'),
              caption: $r('app.string.nikon_cloud_slots_count',
                this.filledSlotCount(), CAMERA_SLOT_COUNT)
            })

            Column() {
              this.SlotRows()
            }
            .width('100%')
            .padding(12)
            .backgroundColor($r('app.color.bg_surface'))
            .borderRadius(Radius.Card)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: this.bottomInset() })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
    .contentStartOffset(this.contentTopInset())
  }

  // ---------------------------------------------------------------------------
  // 详情
  // ---------------------------------------------------------------------------

  /** 官方 / 我 / 具体作者才值得露出；「其他创作者」在每张卡上都一样，是噪音。 */
  private hasCreator(recipe: NikonRecipe): boolean {
    if (recipe.creatorKind === 'nikon' || recipe.creatorKind === 'mine') return true;
    return recipe.creator !== '' && recipe.creator !== '其他创作者';
  }

  /** 详情只显示到日，不把接口里的分钟级时间原样摊出来。 */
  private recipeDate(recipe: NikonRecipe): string {
    const raw = recipe.dateText;
    if (raw.length >= 10) return formatDayKey(raw.substring(0, 10));
    return raw;
  }

  @Builder
  DetailSectionTitle(title: ResourceStr) {
    Text(title)
      .fontSize(FontSize.Section)
      .fontWeight(FontWeight.Medium)
      .lineHeight(LineHeight.Section)
      .fontColor($r('app.color.text_secondary'))
      .width('100%')
  }

  @Builder
  DetailParagraph(text: string) {
    Text(text)
      .fontSize(FontSize.Body)
      .fontColor($r('app.color.text_secondary'))
      .lineHeight(LineHeight.Reading)
      .width('100%')
      .lineBreakStrategy(LineBreakStrategy.HIGH_QUALITY)
  }

  @Builder
  DetailContent() {
    Scroll() {
      Column({ space: 14 }) {
        Stack() {
          NikonRecipeImage({
            url: this.detailRecipe.imageUrl,
            colors: this.detailRecipe.colors,
            name: this.detailRecipe.name,
            showName: false
          })
        }
        .width('100%')
        .height(220)

        Text(this.detailRecipe.name)
          .fontSize(FontSize.Title)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .lineHeight(LineHeight.Title)
          .lineBreakStrategy(LineBreakStrategy.HIGH_QUALITY)
          .width('100%')

        if (this.hasCreator(this.detailRecipe) || this.recipeDate(this.detailRecipe) !== '') {
          Row({ space: 8 }) {
            if (this.detailRecipe.creatorKind === 'nikon') {
              Text($r('app.string.nikon_cloud_badge_nikon'))
                .fontSize(FontSize.Caption)
                .lineHeight(LineHeight.Caption)
                .fontColor($r('app.color.primary'))
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .backgroundColor($r('app.color.primary_soft'))
                .borderRadius(Radius.Chip)
            } else if (this.hasCreator(this.detailRecipe)) {
              Text(this.detailRecipe.creator)
                .fontSize(FontSize.Caption)
                .fontColor($r('app.color.primary'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: 160 })
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .backgroundColor($r('app.color.primary_soft'))
                .borderRadius(Radius.Chip)
            }
            if (this.recipeDate(this.detailRecipe) !== '') {
              Text(this.recipeDate(this.detailRecipe))
                .fontSize(FontSize.Caption)
                .fontColor($r('app.color.text_tertiary'))
                .maxLines(1)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }

        if (this.detailLoading) {
          Row({ space: 8 }) {
            LoadingProgress()
              .width(16)
              .height(16)
              .color($r('app.color.primary'))
            Text($r('app.string.nikon_cloud_detail_loading'))
              .fontSize(FontSize.Caption)
              .fontColor($r('app.color.text_tertiary'))
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        } else if (this.detailError !== '') {
          Row({ space: 10 }) {
            Text(this.detailError)
              .fontSize(FontSize.Caption)
              .fontColor($r('app.color.text_tertiary'))
              .layoutWeight(1)
            Text($r('app.string.nikon_cloud_retry'))
              .fontSize(FontSize.Caption)
              .fontColor($r('app.color.primary'))
              .onClick(() => { this.retryDetail(); })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }

        if (this.detailRecipe.outline !== '') {
          this.DetailSectionTitle($r('app.string.nikon_cloud_section_outline'))
          this.DetailParagraph(this.detailRecipe.outline)
        }

        if (this.detailRecipe.detail !== '') {
          this.DetailSectionTitle($r('app.string.nikon_cloud_section_detail'))
          this.DetailParagraph(this.detailRecipe.detail)
        }

        if (this.detailRecipe.pictureControlName !== '') {
          Row({ space: 8 }) {
            Text($r('app.string.nikon_cloud_picture_control'))
              .fontSize(FontSize.Section)
              .lineHeight(LineHeight.Section)
              .fontColor($r('app.color.text_tertiary'))
              .flexShrink(0)
            Text(this.detailRecipe.pictureControlName)
              .fontSize(FontSize.Body)
              .lineHeight(LineHeight.Body)
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }

        if (this.detailRecipe.settings.length > 0) {
          this.DetailSectionTitle($r('app.string.nikon_cloud_section_picture_control_settings'))
          NikonRecipeSettingList({ items: this.detailRecipe.settings })
        }

        if (this.detailRecipe.colorSettings.length > 0) {
          this.DetailSectionTitle($r('app.string.nikon_cloud_section_color_settings'))
          NikonRecipeSettingList({ items: this.detailRecipe.colorSettings })
        }

        if (this.detailRecipe.cameraSettings.length > 0) {
          this.DetailSectionTitle($r('app.string.nikon_cloud_section_camera_settings'))
          NikonRecipeSettingList({ items: this.detailRecipe.cameraSettings })
        }

        if (this.detailRecipe.shootingFields.length > 0) {
          this.DetailSectionTitle($r('app.string.nikon_cloud_section_shooting'))
          NikonRecipeSettingList({ items: this.detailRecipe.shootingFields })
        }

        if (this.detailRecipe.memo !== '') {
          this.DetailSectionTitle($r('app.string.nikon_cloud_section_memo'))
          this.DetailParagraph(this.detailRecipe.memo)
        }
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 18, bottom: 24 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .layoutWeight(1)
    .backgroundColor(GlassEffect.isEnabled()
      ? Color.Transparent
      : $r('app.color.bg_surface'))
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  /**
   * 详情底部操作：
   * - 灵感库：保存到我的方案 / 导入到相机
   * - 已保存：删除已保存 / 导入到相机
   * - 相机：上移 / 下移 / 导入到另一台相机
   */
  @Builder
  DetailActions() {
    Row({ space: 8 }) {
      if (this.detailSource === 'camera') {
        Button($r('app.string.nikon_cloud_move_up'))
          .height(40)
          .fontSize(FontSize.Caption)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.bg_page'))
          .borderRadius(pillRadius(40))
          .enabled(!this.svc.actionBusy && this.slotIndexOf(this.detailRecipe) > 0)
          .onClick(() => { this.onMoveSlot(this.detailRecipe, -1); })

        Button($r('app.string.nikon_cloud_move_down'))
          .height(40)
          .fontSize(FontSize.Caption)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.bg_page'))
          .borderRadius(pillRadius(40))
          .enabled(!this.svc.actionBusy &&
            this.slotIndexOf(this.detailRecipe) >= 0 &&
            this.slotIndexOf(this.detailRecipe) < this.selectedCameraFilledCount() - 1)
          .onClick(() => { this.onMoveSlot(this.detailRecipe, 1); })
      } else if (this.detailSource === 'saved') {
        Button($r('app.string.nikon_cloud_delete_saved'))
          .height(40)
          .fontSize(FontSize.Caption)
          .fontColor($r('app.color.button_danger'))
          .backgroundColor($r('app.color.primary_soft'))
          .borderRadius(pillRadius(40))
          .layoutWeight(1)
          .enabled(!this.svc.actionBusy)
          .onClick(() => { this.confirmDeleteSaved(this.detailRecipe); })
      } else {
        Button(this.isSaved(this.detailRecipe)
          ? $r('app.string.nikon_cloud_saved_recipe')
          : $r('app.string.nikon_cloud_save_recipe'))
          .height(40)
          .fontSize(FontSize.Caption)
          .fontColor(this.isSaved(this.detailRecipe)
            ? $r('app.color.text_tertiary') : $r('app.color.primary'))
          .backgroundColor(this.isSaved(this.detailRecipe)
            ? $r('app.color.bg_page') : $r('app.color.primary_soft'))
          .borderRadius(pillRadius(40))
          .layoutWeight(1)
          .enabled(!this.svc.actionBusy && !this.isSaved(this.detailRecipe))
          .onClick(() => { this.onSaveRecipe(this.detailRecipe); })
      }

      Button($r('app.string.nikon_cloud_import_to_camera'))
        .height(40)
        .fontSize(FontSize.Caption)
        .fontColor($r('app.color.text_on_primary'))
        .backgroundColor($r('app.color.primary'))
        .borderRadius(pillRadius(40))
        .layoutWeight(1)
        .enabled(!this.svc.actionBusy && this.hasImportableCamera(this.detailRecipe))
        .bindMenu(this.cameraMenu(this.detailRecipe))
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 12, bottom: 16 })
    .backgroundColor(GlassEffect.isEnabled()
      ? Color.Transparent
      : $r('app.color.bg_surface'))
    .border({ width: { top: 0.5 }, color: $r('app.color.divider') })
  }

  @Builder
  DetailSheet() {
    Column() {
      this.DetailContent()
      this.DetailActions()
    }
    .width('100%')
    .height('100%')
  }

  build() {
    NavDestination() {
      Column() {
        if (this.svc.state === 'loggedOut') {
          NikonCloudLoginView({
            svc: this.svc,
            modeIndex: this.loginMode,
            topInset: this.contentTopInset()
          })
        } else if (this.svc.state === 'loading') {
          Column({ space: 12 }) {
            LoadingProgress()
              .width(32).height(32)
              .color($r('app.color.primary'))
            Text($r('app.string.nikon_cloud_loading'))
              .fontSize(FontSize.Body)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Tabs({ index: this.activeTab, barPosition: BarPosition.Start }) {
            TabContent() {
              this.LibraryFeed()
            }
            TabContent() {
              this.SavedFeed()
            }
            TabContent() {
              this.CameraFeed()
            }
          }
          .barHeight(0)
          .barBackgroundColor(Color.Transparent)
          .scrollable(false)
          .animationDuration(0)
          .onChange((index: number) => { this.activeTab = index; })
          .width('100%')
          .layoutWeight(1)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.bg_page'))
      .bindSheet($$this.detailOpen, this.DetailSheet(), this.detailSheetOptions())
    }
    .hideBackButton(true)
    .title({ builder: this.TitleBar, height: this.headerHeight() }, {
      barStyle: BarStyle.STACK
    })
    .backgroundColor($r('app.color.bg_page'))
    .onReady((context: NavDestinationContext) => {
      this.pageInfos = context.pathStack;
    })
  }
}
