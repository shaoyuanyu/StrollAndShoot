/**
 * 尼康云创（Nikon Imaging Cloud）入口页。
 *
 * 入口在设置的调试分组里，标注「仅调试」。页面根据登录状态在登录视图和
 * 主视图之间切换；主视图分三个页签：灵感库 / 已保存 / 相机。
 * 所有网络与数据映射在 NikonCloudService，页面只负责展示和交互。
 */
import { common } from '@kit.AbilityKit';
import { uiMaterial } from '@kit.ArkUI';
import { PageHeader } from '../components/PageHeader';
import { NikonCloudLoginView } from '../components/NikonCloudLoginView';
import {
  NikonCameraSlotCard,
  NikonCloudEmpty,
  NikonCloudErrorBar,
  NikonCountHeader,
  NikonRecipeCard,
  NikonRecipeImage
} from '../components/NikonCloudCard';
import { NikonCloudService } from '../services/NikonCloudService';
import {
  NikonCamera,
  NikonCameraSlot,
  NikonRecipe,
  NikonRecipeBook
} from '../model/NikonCloudModels';
import { ControlHeight, FontSize, IconSize, Radius, pillRadius } from '../utils/UiTokens';
import { GlassEffect } from '../utils/GlassEffect';

@Builder
export function NikonCloudPageBuilder() {
  NikonCloudPage();
}

@ComponentV2
export struct NikonCloudPage {
  private pageInfos: NavPathStack = new NavPathStack();
  @Local svc: NikonCloudService = NikonCloudService.getInstance();
  @Local activeTab: number = 0;
  @Local visualTab: number = 0;
  @Local detailOpen: boolean = false;
  @Local detailRecipe: NikonRecipe | null = null;
  /** 灵感库一次渲染 30 条，显示「加载更多」避免 144 张图一次性全部加载。 */
  @Local libraryLimit: number = 30;

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext();
    if (context) {
      this.svc.init(context as common.Context);
    }
  }

  private toast(message: ResourceStr): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2500 });
    } catch (_e) {
      // ignore
    }
  }

  private subtitle(): ResourceStr {
    if (this.svc.state !== 'ready' || this.svc.user === null) {
      return $r('app.string.nikon_cloud_page_subtitle_debug');
    }
    return $r('app.string.nikon_cloud_page_subtitle', this.svc.user.displayName);
  }

  private displayName(): string {
    const user = this.svc.user;
    if (user === null) return '';
    return user.displayName === '' ? user.guid : user.displayName;
  }

  private accountDetail(): ResourceStr {
    const user = this.svc.user;
    if (user === null) return '';
    if (user.email !== '') return user.email;
    if (user.demo) return $r('app.string.nikon_cloud_demo_account');
    if (user.phone !== '' && user.phone !== user.displayName) return user.phone;
    return $r('app.string.nikon_cloud_account_label');
  }

  private initial(): string {
    const name = this.displayName();
    if (name === '') return 'N';
    return name.substring(0, 1).toUpperCase();
  }

  private async onRefresh(): Promise<void> {
    if (this.svc.dataBusy) return;
    await this.svc.reloadAll();
    this.toast($r('app.string.nikon_cloud_refreshed'));
  }

  private onOpenDetail(recipe: NikonRecipe): void {
    this.detailRecipe = recipe;
    this.detailOpen = true;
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
          if (!ok && this.svc.camerasError !== '') {
            this.toast(this.svc.camerasError);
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
      opts.backgroundColor = $r('app.color.bg_surface');
    }
    return opts;
  }

  // ---------------------------------------------------------------------------
  // 顶部账号卡与页签
  // ---------------------------------------------------------------------------

  @Builder
  AccountCard() {
    Row({ space: 12 }) {
      Row() {
        Text(this.initial())
          .fontSize(FontSize.CardTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_on_primary'))
      }
      .width(44).height(44)
      .justifyContent(FlexAlign.Center)
      .backgroundColor($r('app.color.primary'))
      .borderRadius(pillRadius(44))

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(this.displayName())
            .fontSize(FontSize.CardTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.svc.user !== null && this.svc.user.demo) {
            Text($r('app.string.nikon_cloud_demo_badge'))
              .fontSize(FontSize.Micro)
              .fontColor($r('app.color.primary'))
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor($r('app.color.primary_soft'))
              .borderRadius(Radius.Chip)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.accountDetail())
          .fontSize(FontSize.Caption)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.svc.dataBusy
          ? $r('app.string.nikon_cloud_refreshing')
          : (this.svc.lastUpdated === ''
            ? $r('app.string.nikon_cloud_not_updated')
            : $r('app.string.nikon_cloud_updated_at', this.svc.lastUpdated)))
          .fontSize(FontSize.Micro)
          .fontColor($r('app.color.text_tertiary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button() {
        SymbolGlyph($r('sys.symbol.arrow_clockwise'))
          .fontSize(IconSize.Body)
          .fontColor([$r('app.color.primary')])
      }
      .width(40).height(40)
      .borderRadius(pillRadius(40))
      .backgroundColor($r('app.color.primary_soft'))
      .enabled(!this.svc.dataBusy)
      .onClick(() => { this.onRefresh(); })

      Button($r('app.string.nikon_cloud_logout'))
        .height(36)
        .fontSize(FontSize.Caption)
        .fontColor($r('app.color.text_secondary'))
        .backgroundColor($r('app.color.filter_chip_bg'))
        .borderRadius(pillRadius(36))
        .onClick(() => { this.svc.logout(); })
    }
    .width('100%')
    .padding(12)
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Card)
    .border({ width: 1, color: $r('app.color.card_border') })
  }

  @Builder
  TabButton(label: ResourceStr, index: number) {
    Column({ space: 4 }) {
      Text(label)
        .fontSize(FontSize.Body)
        .fontWeight(this.visualTab === index ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.visualTab === index
          ? $r('app.color.primary') : $r('app.color.text_secondary'))
        .maxLines(1)
      Row()
        .width(18).height(3)
        .borderRadius(Radius.Line)
        .backgroundColor(this.visualTab === index
          ? $r('app.color.primary') : Color.Transparent)
    }
    .layoutWeight(1)
    .height(44)
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.activeTab = index;
      this.visualTab = index;
    })
  }

  /**
   * 顶部三页签。
   *
   * 用独立的 Row 画页签、把 Tabs 的 barHeight 设为 0：Tabs 自带的指示条在
   * 自定义 tabBar + 真机图片加载后会画出斜线（模拟器可见），隐藏整条 bar
   * 后用 Row 自己画下划线，避免指示条与内容争夺绘制层。
   */
  @Builder
  MainTabs() {
    Column() {
      Row() {
        this.TabButton($r('app.string.nikon_cloud_tab_library'), 0)
        this.TabButton($r('app.string.nikon_cloud_tab_saved'), 1)
        this.TabButton($r('app.string.nikon_cloud_tab_camera'), 2)
      }
      .width('100%').height(44)
      Divider().color($r('app.color.divider'))

      Tabs({ barPosition: BarPosition.Start, index: this.activeTab }) {
        TabContent() {
          this.LibraryTab()
        }
        TabContent() {
          this.SavedTab()
        }
        TabContent() {
          this.CameraTab()
        }
      }
      .barHeight(0)
      .barBackgroundColor(Color.Transparent)
      // 顶部 Row 负责切换；关掉横向滑动与位移动画，避免模拟器上切换页签
      // 时内容层与标题栏材质合成出斜线伪影。
      .scrollable(false)
      .animationDuration(0)
      .onChange((index: number) => { this.activeTab = index; })
      .onSelected((index: number) => { this.visualTab = index; })
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .layoutWeight(1)
  }

  // ---------------------------------------------------------------------------
  // 灵感库
  // ---------------------------------------------------------------------------

  @Builder
  LibraryTab() {
    List({ space: 10 }) {
      ListItem() {
        NikonCountHeader({
          title: this.svc.libraryTitle,
          text: $r('app.string.nikon_cloud_recipe_count', this.svc.recipes.length),
          busy: this.svc.dataBusy
        })
      }

      if (this.svc.recipesError !== '') {
        ListItem() {
          NikonCloudErrorBar({
            text: this.svc.recipesError,
            onRetry: () => { this.svc.loadRecipes(); }
          })
        }
      }

      if (this.svc.dataBusy && this.svc.recipes.length === 0) {
        ListItem() { this.LoadingRow() }
      } else if (this.svc.recipes.length === 0 && this.svc.recipesError === '') {
        ListItem() {
          NikonCloudEmpty({
            icon: $r('sys.symbol.bookmark'),
            text: $r('app.string.nikon_cloud_empty_recipes'),
            hint: $r('app.string.nikon_cloud_empty_recipes_hint')
          })
        }
      }

      Repeat<NikonRecipe>(this.svc.recipes.slice(0, this.libraryLimit))
        .each((ri: RepeatItem<NikonRecipe>) => {
          ListItem() {
            NikonRecipeCard({
              recipe: ri.item,
              onTap: (recipe: NikonRecipe) => { this.onOpenDetail(recipe); }
            })
          }
        })
        .key((recipe: NikonRecipe) => recipe.id)

      if (this.libraryLimit < this.svc.recipes.length) {
        ListItem() {
          Button($r('app.string.nikon_cloud_load_more'))
            .width('100%')
            .height(44)
            .fontSize(FontSize.Body)
            .fontColor($r('app.color.primary'))
            .backgroundColor($r('app.color.primary_soft'))
            .borderRadius(pillRadius(44))
            .onClick(() => { this.libraryLimit += 30; })
        }
      }
    }
    .width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 96 })
    .scrollBar(BarState.Off)
  }

  // ---------------------------------------------------------------------------
  // 已保存
  // ---------------------------------------------------------------------------

  @Builder
  BookRow() {
    Scroll() {
      Row({ space: 8 }) {
        Text($r('app.string.nikon_cloud_book_all'))
          .fontSize(FontSize.Caption)
          .fontWeight(this.svc.selectedBookId === '' ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.svc.selectedBookId === ''
            ? $r('app.color.text_on_primary') : $r('app.color.text_primary'))
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .backgroundColor(this.svc.selectedBookId === ''
            ? $r('app.color.primary') : $r('app.color.bg_surface'))
          .borderRadius(pillRadius(36))
          .border({
            width: 1,
            color: this.svc.selectedBookId === ''
              ? $r('app.color.primary') : $r('app.color.card_border')
          })
          .onClick(() => { this.svc.selectBook(''); })

        Repeat<NikonRecipeBook>(this.svc.books)
          .each((ri: RepeatItem<NikonRecipeBook>) => {
            NikonBookChip({
              book: ri.item,
              selected: this.svc.selectedBookId === ri.item.id,
              onTap: (id: string) => { this.svc.selectBook(id); }
            })
          })
          .key((book: NikonRecipeBook) => book.id)
      }
      .padding({ left: 0, right: 0 })
    }
    .width('100%')
    .height(40)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
  }

  @Builder
  SavedTab() {
    List({ space: 10 }) {
      ListItem() {
        NikonCountHeader({
          text: $r('app.string.nikon_cloud_saved_count', this.svc.savedRecipes.length),
          busy: this.svc.dataBusy
        })
      }

      if (this.svc.books.length > 0) {
        ListItem() { this.BookRow() }
      }

      if (this.svc.savedError !== '') {
        ListItem() {
          NikonCloudErrorBar({
            text: this.svc.savedError,
            onRetry: () => { this.svc.loadSaved(); }
          })
        }
      }

      if (this.svc.dataBusy && this.svc.savedRecipes.length === 0) {
        ListItem() { this.LoadingRow() }
      } else if (this.svc.savedRecipes.length === 0 && this.svc.savedError === '') {
        ListItem() {
          NikonCloudEmpty({
            icon: $r('sys.symbol.bookmark'),
            text: $r('app.string.nikon_cloud_empty_saved'),
            hint: $r('app.string.nikon_cloud_empty_saved_hint')
          })
        }
      }

      Repeat<NikonRecipe>(this.svc.savedRecipes)
        .each((ri: RepeatItem<NikonRecipe>) => {
          ListItem() {
            NikonRecipeCard({
              recipe: ri.item,
              onTap: (recipe: NikonRecipe) => { this.onOpenDetail(recipe); }
            })
          }
        })
        .key((recipe: NikonRecipe) => recipe.id)
    }
    .width('100%').height('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 96 })
    .scrollBar(BarState.Off)
  }

  // ---------------------------------------------------------------------------
  // 相机
  // ---------------------------------------------------------------------------

  @Builder
  CameraSelector() {
    Scroll() {
      Row({ space: 8 }) {
        Repeat<NikonCamera>(this.svc.cameras)
          .each((ri: RepeatItem<NikonCamera>) => {
            NikonCameraChip({
              camera: ri.item,
              selected: this.svc.selectedCameraId === ri.item.deviceId,
              onTap: (id: string) => { this.svc.selectCamera(id); }
            })
          })
          .key((camera: NikonCamera) => camera.deviceId)
      }
    }
    .width('100%')
    .height(40)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
  }

  @Builder
  SlotRows() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Column() {
          NikonCameraSlotCard({
            slot: this.slotAt(0),
            onOpen: (recipe: NikonRecipe) => { this.onOpenDetail(recipe); },
            onRemove: (recipe: NikonRecipe) => { this.onAskRemove(recipe); }
          })
        }
        .layoutWeight(1)
        Column() {
          NikonCameraSlotCard({
            slot: this.slotAt(1),
            onOpen: (recipe: NikonRecipe) => { this.onOpenDetail(recipe); },
            onRemove: (recipe: NikonRecipe) => { this.onAskRemove(recipe); }
          })
        }
        .layoutWeight(1)
        Column() {
          NikonCameraSlotCard({
            slot: this.slotAt(2),
            onOpen: (recipe: NikonRecipe) => { this.onOpenDetail(recipe); },
            onRemove: (recipe: NikonRecipe) => { this.onAskRemove(recipe); }
          })
        }
        .layoutWeight(1)
      }
      .width('100%')

      Row({ space: 8 }) {
        Column() {
          NikonCameraSlotCard({
            slot: this.slotAt(3),
            onOpen: (recipe: NikonRecipe) => { this.onOpenDetail(recipe); },
            onRemove: (recipe: NikonRecipe) => { this.onAskRemove(recipe); }
          })
        }
        .layoutWeight(1)
        Column() {
          NikonCameraSlotCard({
            slot: this.slotAt(4),
            onOpen: (recipe: NikonRecipe) => { this.onOpenDetail(recipe); },
            onRemove: (recipe: NikonRecipe) => { this.onAskRemove(recipe); }
          })
        }
        .layoutWeight(1)
        Column() {
          NikonCameraSlotCard({
            slot: this.slotAt(5),
            onOpen: (recipe: NikonRecipe) => { this.onOpenDetail(recipe); },
            onRemove: (recipe: NikonRecipe) => { this.onAskRemove(recipe); }
          })
        }
        .layoutWeight(1)
      }
      .width('100%')

      Row({ space: 8 }) {
        Column() {
          NikonCameraSlotCard({
            slot: this.slotAt(6),
            onOpen: (recipe: NikonRecipe) => { this.onOpenDetail(recipe); },
            onRemove: (recipe: NikonRecipe) => { this.onAskRemove(recipe); }
          })
        }
        .layoutWeight(1)
        Column() {
          NikonCameraSlotCard({
            slot: this.slotAt(7),
            onOpen: (recipe: NikonRecipe) => { this.onOpenDetail(recipe); },
            onRemove: (recipe: NikonRecipe) => { this.onAskRemove(recipe); }
          })
        }
        .layoutWeight(1)
        Column() {
          NikonCameraSlotCard({
            slot: this.slotAt(8),
            onOpen: (recipe: NikonRecipe) => { this.onOpenDetail(recipe); },
            onRemove: (recipe: NikonRecipe) => { this.onAskRemove(recipe); }
          })
        }
        .layoutWeight(1)
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  CameraTab() {
    Scroll() {
      Column({ space: 10 }) {
        NikonCountHeader({
          text: $r('app.string.nikon_cloud_available_cameras_count',
            this.svc.homeCameras.length > 0
              ? this.svc.homeCameras.length : this.svc.cameras.length),
          busy: this.svc.dataBusy
        })

        if (this.svc.homeCameras.length > 0) {
          Repeat<NikonCamera>(this.svc.homeCameras)
            .each((ri: RepeatItem<NikonCamera>) => {
              NikonHomeCameraRow({ camera: ri.item })
            })
            .key((camera: NikonCamera) => camera.deviceId)
        } else if (this.svc.cameras.length > 0) {
          Repeat<NikonCamera>(this.svc.cameras)
            .each((ri: RepeatItem<NikonCamera>) => {
              NikonHomeCameraRow({ camera: ri.item })
            })
            .key((camera: NikonCamera) => camera.deviceId)
        } else {
          NikonCloudEmpty({
            icon: $r('sys.symbol.camera'),
            text: $r('app.string.nikon_cloud_empty_cameras'),
            hint: $r('app.string.nikon_cloud_empty_cameras_hint')
          })
        }

        Divider()
          .color($r('app.color.divider'))
          .margin({ top: 4, bottom: 4 })

        Row() {
          Text($r('app.string.nikon_cloud_camera_slots'))
            .fontSize(FontSize.CardTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
          Text($r('app.string.nikon_cloud_camera_slots_limit'))
            .fontSize(FontSize.Micro)
            .fontColor($r('app.color.text_tertiary'))
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text($r('app.string.nikon_cloud_camera_slots_desc'))
          .fontSize(FontSize.Caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')

        if (this.svc.camerasError !== '') {
          NikonCloudErrorBar({
            text: this.svc.camerasError,
            onRetry: () => { this.svc.loadCameras(); }
          })
        }

        if (this.svc.cameras.length > 0) {
          this.CameraSelector()
          this.SlotRows()
        } else if (this.svc.camerasError === '') {
          NikonCloudEmpty({
            icon: $r('sys.symbol.camera'),
            text: $r('app.string.nikon_cloud_empty_slots'),
            hint: $r('app.string.nikon_cloud_empty_slots_hint')
          })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 96 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%').height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  // ---------------------------------------------------------------------------
  // 通用小组件
  // ---------------------------------------------------------------------------

  @Builder
  LoadingRow() {
    Row({ space: 10 }) {
      LoadingProgress()
        .width(20).height(20)
        .color($r('app.color.primary'))
      Text($r('app.string.nikon_cloud_loading'))
        .fontSize(FontSize.Body)
        .fontColor($r('app.color.text_secondary'))
    }
    .width('100%')
    .height(120)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  DetailContent(recipe: NikonRecipe) {
    Scroll() {
      Column({ space: 12 }) {
        Stack() {
          NikonRecipeImage({
            url: recipe.imageUrl,
            colors: recipe.colors,
            name: recipe.name
          })
        }
        .width('100%').height(180)

        Text(recipe.name)
          .fontSize(FontSize.PageTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .width('100%')

        Row({ space: 8 }) {
          Text(recipe.creator)
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.primary'))
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor($r('app.color.primary_soft'))
            .borderRadius(Radius.Chip)
          if (recipe.dateText !== '') {
            Text(recipe.dateText)
              .fontSize(FontSize.Caption)
              .fontColor($r('app.color.text_tertiary'))
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (recipe.description !== '') {
          Text(recipe.description)
            .fontSize(FontSize.Body)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        }

        if (recipe.pictureControlName !== '') {
          Row({ space: 8 }) {
            Text($r('app.string.nikon_cloud_picture_control'))
              .fontSize(FontSize.Caption)
              .fontColor($r('app.color.text_tertiary'))
            Text(recipe.pictureControlName)
              .fontSize(FontSize.Body)
              .fontColor($r('app.color.text_primary'))
          }
          .width('100%')
        }

        if (recipe.params.length > 0) {
          Text($r('app.string.nikon_cloud_parameters'))
            .fontSize(FontSize.CardTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Column({ space: 6 }) {
            Repeat<string>(recipe.params)
              .each((ri: RepeatItem<string>) => {
                Row({ space: 8 }) {
                  Text(ri.item)
                    .fontSize(FontSize.Caption)
                    .fontColor($r('app.color.text_secondary'))
                }
                .width('100%')
                .padding({ top: 4, bottom: 4 })
              })
              .key((value: string, index: number) => `${index}-${value}`)
          }
          .width('100%')
          .padding(12)
          .backgroundColor($r('app.color.bg_page'))
          .borderRadius(Radius.Inner)
        }

        if (recipe.shootingInfo !== '') {
          Text($r('app.string.nikon_cloud_shooting_info'))
            .fontSize(FontSize.CardTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Text(recipe.shootingInfo)
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        }

        Text($r('app.string.nikon_cloud_detail_hint'))
          .fontSize(FontSize.Caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
          .margin({ top: 4, bottom: 24 })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 18, bottom: 24 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%').height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  @Builder
  DetailSheet() {
    if (this.detailRecipe !== null) {
      this.DetailContent(this.detailRecipe)
    }
  }

  build() {
    NavDestination() {
      Column() {
        PageHeader({
          title: $r('app.string.nikon_cloud_title'),
          subtitle: this.subtitle(),
          onBack: () => { this.pageInfos.pop(); }
        })

        if (this.svc.state === 'loggedOut') {
          Column() {
            NikonCloudLoginView({ svc: this.svc })
          }
          .width('100%').layoutWeight(1)
        } else if (this.svc.state === 'loading') {
          Column({ space: 12 }) {
            LoadingProgress()
              .width(32).height(32)
              .color($r('app.color.primary'))
            Text($r('app.string.nikon_cloud_loading'))
              .fontSize(FontSize.Body)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%').layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Column({ space: 10 }) {
            this.AccountCard()
            this.MainTabs()
          }
          .width('100%').layoutWeight(1)
          .padding({ left: 16, right: 16, top: 4 })
        }
      }
      .width('100%').height('100%')
      .backgroundColor($r('app.color.bg_page'))
      .bindSheet($$this.detailOpen, this.DetailSheet(), this.detailSheetOptions())
    }
    .hideTitleBar(true)
    .backgroundColor($r('app.color.bg_page'))
    .onReady((context: NavDestinationContext) => {
      this.pageInfos = context.pathStack;
    })
  }
}

/** 已保存方案册的横向胶囊。 */
@ComponentV2
struct NikonBookChip {
  @Param book: NikonRecipeBook = { id: '', name: '', publicSetting: 0, count: 0 };
  @Param selected: boolean = false;
  @Event onTap: (id: string) => void = (_id: string) => {};

  build() {
    Text(this.book.name)
      .fontSize(FontSize.Caption)
      .fontWeight(this.selected ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.selected
        ? $r('app.color.text_on_primary') : $r('app.color.text_primary'))
      .padding({ left: 14, right: 14, top: 8, bottom: 8 })
      .backgroundColor(this.selected
        ? $r('app.color.primary') : $r('app.color.bg_surface'))
      .borderRadius(pillRadius(36))
      .border({
        width: 1,
        color: this.selected ? $r('app.color.primary') : $r('app.color.card_border')
      })
      .onClick(() => { this.onTap(this.book.id); })
  }
}

/** 相机选择胶囊。 */
@ComponentV2
struct NikonCameraChip {
  @Param camera: NikonCamera = {
    deviceId: '', name: '', serialNo: '', imageUrl: '', connectionState: '',
    firmwareVersion: '', firmwareLatest: '', purchaseDate: '', registrationDate: '',
    lastConnection: '', recipeIds: [], syncStatus: 0, syncDate: ''
  };
  @Param selected: boolean = false;
  @Event onTap: (id: string) => void = (_id: string) => {};

  build() {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.camera'))
        .fontSize(IconSize.Small)
        .fontColor([this.selected
          ? $r('app.color.text_on_primary') : $r('app.color.text_secondary')])
      Text(this.camera.name)
        .fontSize(FontSize.Caption)
        .fontWeight(this.selected ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.selected
          ? $r('app.color.text_on_primary') : $r('app.color.text_primary'))
    }
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .backgroundColor(this.selected
      ? $r('app.color.primary') : $r('app.color.bg_surface'))
    .borderRadius(pillRadius(36))
    .border({
      width: 1,
      color: this.selected ? $r('app.color.primary') : $r('app.color.card_border')
    })
    .onClick(() => { this.onTap(this.camera.deviceId); })
  }
}

/** 可用照相机列表里的一行。 */
@ComponentV2
struct NikonHomeCameraRow {
  @Param camera: NikonCamera = {
    deviceId: '', name: '', serialNo: '', imageUrl: '', connectionState: '',
    firmwareVersion: '', firmwareLatest: '', purchaseDate: '', registrationDate: '',
    lastConnection: '', recipeIds: [], syncStatus: 0, syncDate: ''
  };

  private connected(): boolean {
    return this.camera.connectionState === '1';
  }

  private statusText(): ResourceStr {
    if (this.camera.connectionState === '1') return $r('app.string.nikon_cloud_connected');
    if (this.camera.connectionState === '0') return $r('app.string.nikon_cloud_not_connected');
    return $r('app.string.nikon_cloud_connection_unknown');
  }

  build() {
    Row({ space: 12 }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.camera'))
          .fontSize(IconSize.Large)
          .fontColor([$r('app.color.primary')])
      }
      .width(52).height(52)
      .borderRadius(Radius.Inner)
      .backgroundColor($r('app.color.primary_soft'))

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(this.camera.name)
            .fontSize(FontSize.CardTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.statusText())
            .fontSize(FontSize.Micro)
            .fontColor(this.connected()
              ? $r('app.color.status_connected') : $r('app.color.text_tertiary'))
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.camera.serialNo !== '') {
          Text($r('app.string.nikon_cloud_serial_no', this.camera.serialNo))
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
        }
        if (this.camera.firmwareVersion !== '') {
          Text($r('app.string.nikon_cloud_firmware_version', this.camera.firmwareVersion))
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.text_tertiary'))
            .maxLines(1)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(12)
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Card)
    .border({ width: 1, color: $r('app.color.card_border') })
  }
}
