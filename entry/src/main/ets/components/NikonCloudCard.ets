/**
 * 尼康云创复用的卡片与空态组件。
 *
 * 视觉约定与相机/设置页一致：白卡 24vp 圆角、无描边、页面底色 #F1F3F5；
 * 图片优先用服务端 URL，没有 URL 或加载失败时用方案自带双色渐变占位。
 */
import { FontSize, IconSize, LineHeight, Radius, pillRadius } from '../utils/UiTokens';
import { ThemeColor } from '../utils/ThemeColor';
import { NikonCamera, NikonCameraSlot, NikonRecipe, NikonRecipeSetting } from '../model/NikonCloudModels';

/** 组件默认值：ArkTS 的 @Param 不支持 undefined，用完整对象兜底。 */
const EMPTY_RECIPE: NikonRecipe = {
  id: '', name: '', creator: '', creatorKind: 'nikon', imageUrl: '', description: '',
  outline: '', detail: '', memo: '', dateText: '', dataStatus: 0, pictureControlName: '',
  colors: [], settings: [], colorSettings: [], cameraSettings: [], shootingFields: [],
  shortUrl: ''
};

const EMPTY_CAMERA: NikonCamera = {
  deviceId: '', name: '', serialNo: '', imageUrl: '', connectionState: '',
  firmwareVersion: '', firmwareLatest: '', purchaseDate: '', registrationDate: '',
  lastConnection: '', recipeIds: [], syncStatus: 0, syncDate: ''
};

/** 9 宫格单格：图片 72vp + 名称最多 3 行 + 间隙与内边距，固定高度保证三行对齐。 */
const SLOT_IMAGE_HEIGHT: number = 72;
// 真实账号里有 "Emotional Black-and-White by Wazika" 这类四行标题；
// 3 行会把作者名截掉，四行才能完整显示。空槽位也用同一高度保持网格对齐。
const SLOT_TITLE_LINES: number = 4;
const SLOT_TITLE_HEIGHT: number = LineHeight.Caption * SLOT_TITLE_LINES;
const SLOT_HEIGHT: number = SLOT_IMAGE_HEIGHT + 4 + SLOT_TITLE_HEIGHT + 12;
/** 两列卡片标题最多 3 行；固定高度让同一行的卡片底边对齐。 */
const CARD_TITLE_LINES: number = 3;
const CARD_TITLE_HEIGHT: number = LineHeight.CardTitle * CARD_TITLE_LINES;

@ComponentV2
export struct NikonRecipeImage {
  @Param url: string = '';
  @Param colors: string[] = ['#3A6B7E', '#D9E4E8'];
  @Param name: string = '';
  @Param radius: number = Radius.Inner;
  /** 占位渐变上是否显示方案名；网格卡片名称在图片下方，传 false。 */
  @Param showName: boolean = true;
  @Local failed: boolean = false;

  @Monitor('url')
  onUrlChanged(): void {
    this.failed = false;
  }

  private color(index: number): string {
    if (index < this.colors.length) return this.colors[index];
    return index === 0 ? '#3A6B7E' : '#D9E4E8';
  }

  build() {
    Stack({ alignContent: Alignment.BottomStart }) {
      if (this.url !== '' && !this.failed) {
        Image(this.url)
          .width('100%').height('100%')
          .objectFit(ImageFit.Cover)
          .onError(() => { this.failed = true; })
      } else {
        Column() {
          if (this.showName && this.name !== '') {
            Text(this.name)
              .fontSize(FontSize.CardTitle)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({ left: 10, right: 10, bottom: 8 })
          }
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.End)
        .alignItems(HorizontalAlign.Start)
        .linearGradient({
          angle: 135,
          colors: [[this.color(0), 0.0], [this.color(1), 1.0]]
        })
      }
    }
    .width('100%').height('100%')
    .borderRadius(this.radius)
    .clip(true)
  }
}

/**
 * 两列网格里的一张方案卡。
 *
 * 只保留方案名这一组文字：接口里的 creator 大多是「Nikon」「其他创作者」，
 * 逐卡重复只是噪音；作者与日期放在详情面板里。
 */
@ComponentV2
export struct NikonRecipeCard {
  @Param recipe: NikonRecipe = EMPTY_RECIPE;
  @Event onTap: (recipe: NikonRecipe) => void = (_recipe: NikonRecipe) => {};

  build() {
    Column() {
      Stack() {
        NikonRecipeImage({
          url: this.recipe.imageUrl,
          colors: this.recipe.colors,
          name: this.recipe.name,
          radius: 0,
          showName: false
        })
      }
      .width('100%')
      .aspectRatio(1.5)

      Column() {
        Text(this.recipe.name)
          .fontSize(FontSize.CardTitle)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .lineHeight(LineHeight.CardTitle)
          .height(CARD_TITLE_HEIGHT)
          .maxLines(CARD_TITLE_LINES)
          .lineBreakStrategy(LineBreakStrategy.HIGH_QUALITY)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 8, bottom: 12 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Card)
    .clip(true)
    .onClick(() => { this.onTap(this.recipe); })
  }
}

/** 灵感库顶部的编辑精选大图。 */
@ComponentV2
export struct NikonRecipeHero {
  @Param recipe: NikonRecipe = EMPTY_RECIPE;
  @Event onTap: (recipe: NikonRecipe) => void = (_recipe: NikonRecipe) => {};

  build() {
    Stack({ alignContent: Alignment.BottomStart }) {
      NikonRecipeImage({
        url: this.recipe.imageUrl,
        colors: this.recipe.colors,
        name: this.recipe.name,
        radius: Radius.Card,
        showName: false
      })

      Column()
        .width('100%').height('100%')
        .linearGradient({
          angle: 180,
          colors: [['#00000000', 0.35], ['#B3000000', 1.0]]
        })
        .hitTestBehavior(HitTestMode.None)

      Text(this.recipe.name)
        .fontSize(FontSize.Title)
        .fontWeight(FontWeight.Bold)
        .fontColor(Color.White)
        .lineHeight(LineHeight.Title)
        .maxLines(3)
        .lineBreakStrategy(LineBreakStrategy.HIGH_QUALITY)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 18 })
    }
    .width('100%')
    .aspectRatio(1.55)
    .borderRadius(Radius.Card)
    .clip(true)
    .onClick(() => { this.onTap(this.recipe); })
  }
}

/** 相机列表中的一行：图标、名称/状态、序列号/固件、选中标记。 */
@ComponentV2
export struct NikonCameraRow {
  @Param camera: NikonCamera = EMPTY_CAMERA;
  /** 槽位接口不带固件/连接状态时，用首页相机数据补齐。 */
  @Param firmwareOverride: string = '';
  @Param firmwareLatest: string = '';
  @Param connectionOverride: string = '';
  @Param selected: boolean = false;
  @Param last: boolean = false;
  @Event onTap: (camera: NikonCamera) => void = (_camera: NikonCamera) => {};

  private stateValue(): string {
    return this.connectionOverride !== ''
      ? this.connectionOverride
      : this.camera.connectionState;
  }

  private firmwareValue(): string {
    return this.firmwareOverride !== ''
      ? this.firmwareOverride
      : this.camera.firmwareVersion;
  }

  private latestFirmwareValue(): string {
    return this.firmwareLatest !== ''
      ? this.firmwareLatest
      : this.camera.firmwareLatest;
  }

  private hasFirmwareUpdate(): boolean {
    const latest = this.latestFirmwareValue();
    const current = this.firmwareValue();
    return latest !== '' && current !== '' && latest !== current;
  }

  private connected(): boolean {
    return this.stateValue() === '1';
  }

  private statusText(): ResourceStr {
    const state = this.stateValue();
    if (state === '1') return $r('app.string.nikon_cloud_connected');
    if (state === '0') return $r('app.string.nikon_cloud_not_connected');
    return $r('app.string.nikon_cloud_connection_unknown');
  }

  private statusColor(): Resource {
    return this.connected()
      ? $r('app.color.status_connected')
      : $r('app.color.text_tertiary');
  }

  build() {
    Row({ space: 12 }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.camera'))
          .fontSize(IconSize.Large)
          .fontColor([ThemeColor.text()])
      }
      .width(44).height(44)
      .borderRadius(Radius.Inner)
      .backgroundColor(ThemeColor.soft())

      Column({ space: 4 }) {
        // 相机名独占第一行，不再和连接状态抢宽度；长名称最多两行。
        Row({ space: 8 }) {
          Text(this.camera.name)
            .fontSize(FontSize.CardTitle)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .lineHeight(LineHeight.CardTitle)
            .maxLines(2)
            .lineBreakStrategy(LineBreakStrategy.HIGH_QUALITY)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          SymbolGlyph(this.selected ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
            .fontSize(IconSize.Large)
            .fontColor([this.selected ? ThemeColor.text() : $r('app.color.text_tertiary')])
            .flexShrink(0)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        // 连接状态、序列号、固件放在同一行；状态固定在最左，元数据放不下时省略，
        // 不再挤占第一行的相机名。
        Row({ space: 5 }) {
          Row()
            .width(6).height(6)
            .borderRadius(pillRadius(6))
            .backgroundColor(this.statusColor())
          Text(this.statusText())
            .fontSize(FontSize.Caption)
            .lineHeight(LineHeight.Caption)
            .fontColor(this.statusColor())
            .maxLines(1)
            .flexShrink(0)
          if (this.camera.serialNo !== '' || this.firmwareValue() !== '') {
            Text('·')
              .fontSize(FontSize.Caption)
              .lineHeight(LineHeight.Caption)
              .fontColor($r('app.color.text_tertiary'))
              .flexShrink(0)
          }
          if (this.camera.serialNo !== '') {
            Text($r('app.string.nikon_cloud_serial_no', this.camera.serialNo))
              .fontSize(FontSize.Caption)
              .lineHeight(LineHeight.Caption)
              .fontColor($r('app.color.text_tertiary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
          }
          if (this.camera.serialNo !== '' && this.firmwareValue() !== '') {
            Text('·')
              .fontSize(FontSize.Caption)
              .lineHeight(LineHeight.Caption)
              .fontColor($r('app.color.text_tertiary'))
              .flexShrink(0)
          }
          if (this.firmwareValue() !== '') {
            Text($r('app.string.nikon_cloud_firmware_version', this.firmwareValue()))
              .fontSize(FontSize.Caption)
              .lineHeight(LineHeight.Caption)
              .fontColor($r('app.color.text_tertiary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.hasFirmwareUpdate()) {
          Text($r('app.string.nikon_cloud_firmware_update_available',
            this.latestFirmwareValue()))
            .fontSize(FontSize.Caption)
            .lineHeight(LineHeight.Caption)
            .fontColor(ThemeColor.text())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }

        // 方案写进服务器后要等相机联网自己拉；把同步状态摊出来，
        // 用户才知道「导入了但相机上还没有」是正常的中间态。
        if (this.camera.syncStatus === 1) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.clock'))
              .fontSize(IconSize.Small)
              .fontColor([$r('app.color.status_disconnected')])
            Text($r('app.string.nikon_cloud_sync_pending'))
              .fontSize(FontSize.Caption)
              .lineHeight(LineHeight.Caption)
              .fontColor($r('app.color.status_disconnected'))
              .maxLines(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        } else if (this.camera.syncStatus === 2) {
          Text(this.camera.syncDate === ''
            ? $r('app.string.nikon_cloud_sync_done')
            : $r('app.string.nikon_cloud_sync_done_at', this.camera.syncDate))
            .fontSize(FontSize.Caption)
            .lineHeight(LineHeight.Caption)
            .fontColor($r('app.color.text_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ top: 14, bottom: 14 })
    .border({ width: { bottom: this.last ? 0 : 0.5 }, color: $r('app.color.divider') })
    .onClick(() => { this.onTap(this.camera); })
  }
}

/** 相机 9 宫格里的一个槽位。 */
@ComponentV2
export struct NikonCameraSlotCard {
  @Param slot: NikonCameraSlot = { index: 0, recipe: null };
  @Event onOpen: (recipe: NikonRecipe) => void = (_recipe: NikonRecipe) => {};
  @Event onRemove: (recipe: NikonRecipe) => void = (_recipe: NikonRecipe) => {};

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (this.slot.recipe !== null) {
        Column({ space: 4 }) {
          Stack({ alignContent: Alignment.TopStart }) {
            Stack() {
              NikonRecipeImage({
                url: this.slot.recipe.imageUrl,
                colors: this.slot.recipe.colors,
                name: this.slot.recipe.name,
                radius: Radius.Chip,
                showName: false
              })
            }
            .width('100%').height(SLOT_IMAGE_HEIGHT)

            Text(`${this.slot.index + 1}`)
              .fontSize(FontSize.Micro)
              .fontColor($r('app.color.text_on_dark'))
              .width(16).height(16)
              .textAlign(TextAlign.Center)
              .backgroundColor($r('app.color.scrim'))
              .borderRadius(pillRadius(16))
              .margin(4)
          }
          .width('100%').height(SLOT_IMAGE_HEIGHT)

          Text(this.slot.recipe.name)
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.text_primary'))
            .lineHeight(LineHeight.Caption)
            .height(SLOT_TITLE_HEIGHT)
            .maxLines(SLOT_TITLE_LINES)
            .lineBreakStrategy(LineBreakStrategy.BALANCED)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .width('100%')
        .height(SLOT_HEIGHT)
        .padding(6)
        .backgroundColor($r('app.color.bg_page'))
        .borderRadius(Radius.Inner)
        .onClick(() => {
          if (this.slot.recipe !== null) this.onOpen(this.slot.recipe);
        })

        Button() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(IconSize.Small)
            .fontColor([$r('app.color.text_on_dark')])
        }
        .width(24).height(24)
        .borderRadius(pillRadius(24))
        .backgroundColor($r('app.color.scrim'))
        .margin({ top: 4, right: 4 })
        // 热区扩到 44vp，并阻止点击穿透到下面的卡片。
        .responseRegion({ x: -10, y: -10, width: 44, height: 44 })
        .hitTestBehavior(HitTestMode.Block)
        .onClick(() => {
          if (this.slot.recipe !== null) this.onRemove(this.slot.recipe);
        })
      } else {
        Column({ space: 2 }) {
          Text(`${this.slot.index + 1}`)
            .fontSize(FontSize.PageTitle)
            .fontColor($r('app.color.text_tertiary'))
          Text($r('app.string.nikon_cloud_slot_empty'))
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.text_tertiary'))
        }
        .width('100%')
        .height(SLOT_HEIGHT)
        .justifyContent(FlexAlign.Center)
        .backgroundColor($r('app.color.bg_page'))
        .borderRadius(Radius.Inner)
        .border({ width: 1, color: $r('app.color.divider'), style: BorderStyle.Dashed })
      }
    }
    .width('100%')
  }
}

/** 空态：图标 + 主文案 + 可选说明，自带白卡。 */
@ComponentV2
export struct NikonCloudEmpty {
  @Param icon: Resource = $r('sys.symbol.info_circle');
  @Param text: ResourceStr = '';
  @Param hint: ResourceStr = '';

  build() {
    Column({ space: 10 }) {
      SymbolGlyph(this.icon)
        .fontSize(IconSize.Empty)
        .fontColor([$r('app.color.text_tertiary')])
      Text(this.text)
        .fontSize(FontSize.Body)
        .lineHeight(LineHeight.Body)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)
      if (this.hint !== '') {
        Text(this.hint)
          .fontSize(FontSize.Section)
          .lineHeight(LineHeight.Section)
          .fontColor($r('app.color.text_tertiary'))
          .textAlign(TextAlign.Center)
      }
    }
    .width('100%')
    .padding({ top: 48, bottom: 48, left: 24, right: 24 })
    .justifyContent(FlexAlign.Center)
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Card)
  }
}

/**
 * 区块标题：15vp Medium 主文字 + 12vp 计数。
 *
 * 13vp 次级色更像说明文字，会让「我的相机 / 相机上的方案」失去标题感；
 * 这里用正文级字号和 Medium 字重，计数仍保持 12vp 三级色，层级是
 * 「页标题 20 > 区块标题 15 > 卡片标题 16 > 说明 12」。
 */
@ComponentV2
export struct NikonSectionHeader {
  @Param title: ResourceStr = '';
  @Param caption: ResourceStr = '';

  build() {
    Row({ space: 8 }) {
      Text(this.title)
        .fontSize(FontSize.Body)
        .fontWeight(FontWeight.Medium)
        .lineHeight(LineHeight.Body)
        .fontColor($r('app.color.text_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (this.caption !== '') {
        Text(this.caption)
          .fontSize(FontSize.Caption)
          .lineHeight(LineHeight.Caption)
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
    .padding({ top: 2, bottom: 2 })
    .alignItems(VerticalAlign.Center)
  }
}

/** 载入中的占位白卡。无内部状态，用 @Builder 避免多一层自定义组件。 */
@Builder
export function NikonLoadingCard() {
  Row({ space: 10 }) {
    LoadingProgress()
      .width(20).height(20)
      .color(ThemeColor.text())
    Text($r('app.string.nikon_cloud_loading'))
      .fontSize(FontSize.Body)
      .fontColor($r('app.color.text_secondary'))
  }
  .width('100%')
  .height(112)
  .justifyContent(FlexAlign.Center)
  .backgroundColor($r('app.color.bg_surface'))
  .borderRadius(Radius.Card)
}

/** 顶部/底部的错误条 + 重试。 */
@ComponentV2
export struct NikonCloudErrorBar {
  @Param text: string = '';
  @Event onRetry: () => void = () => {};

  build() {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.info_circle'))
        .fontSize(IconSize.Body)
        .fontColor([$r('app.color.status_error')])
      Text(this.text)
        .fontSize(FontSize.Section)
        .lineHeight(LineHeight.Section)
        .fontColor($r('app.color.status_error'))
        .layoutWeight(1)
      Button($r('app.string.nikon_cloud_retry'))
        .height(30)
        .fontSize(FontSize.Caption)
        .fontColor(ThemeColor.text())
        .backgroundColor(ThemeColor.soft())
        .onClick(() => { this.onRetry(); })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Inner)
  }
}

/** 方案册/筛选用的横向胶囊。 */
@ComponentV2
export struct NikonChip {
  @Param label: ResourceStr = '';
  @Param selected: boolean = false;
  @Event onTap: () => void = () => {};

  build() {
    Text(this.label)
      .fontSize(FontSize.Section)
      .lineHeight(LineHeight.Section)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.selected
        ? ThemeColor.onFill()
        : $r('app.color.text_primary'))
      .height(34)
      .maxLines(1)
      .padding({ left: 14, right: 14 })
      .textAlign(TextAlign.Center)
      .backgroundColor(this.selected
        ? ThemeColor.fill()
        : $r('app.color.bg_surface'))
      .linearGradient(this.selected ? ThemeColor.metalGradient() : undefined)
      .border(this.selected ? ThemeColor.metalBorder() : ThemeColor.noBorder())
      .clip(true)
      .borderRadius(pillRadius(34))
      .onClick(() => { this.onTap(); })
  }
}

/** 详情里的「名称 / 值」列表：优化校准、色彩调整、拍摄设置共用。 */
@ComponentV2
export struct NikonRecipeSettingList {
  @Param items: NikonRecipeSetting[] = [];

  build() {
    Column() {
      Repeat<NikonRecipeSetting>(this.items)
        .each((ri: RepeatItem<NikonRecipeSetting>) => {
          Row({ space: 12 }) {
            Text(ri.item.label)
              .fontSize(FontSize.Caption)
              .lineHeight(LineHeight.Caption)
              .fontColor($r('app.color.text_tertiary'))
              .constraintSize({ maxWidth: '48%' })
            Text(ri.item.value)
              .fontSize(FontSize.Caption)
              .lineHeight(LineHeight.Caption)
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)
              .textAlign(TextAlign.End)
              .lineBreakStrategy(LineBreakStrategy.HIGH_QUALITY)
          }
          .width('100%')
          .padding({ top: 8, bottom: 8 })
          .alignItems(VerticalAlign.Top)

          if (ri.index < this.items.length - 1) {
            Divider()
              .color($r('app.color.divider'))
              .strokeWidth(0.5)
          }
        })
        .key((item: NikonRecipeSetting, index: number) => `${index}-${item.label}-${item.value}`)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 2, bottom: 2 })
    .backgroundColor($r('app.color.bg_page'))
    .borderRadius(Radius.Inner)
  }
}
