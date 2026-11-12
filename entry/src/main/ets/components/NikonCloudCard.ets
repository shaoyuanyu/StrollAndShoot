/**
 * 尼康云创复用的卡片与空态组件。
 *
 * 图片优先用服务端返回的 URL；没有 URL 或加载失败时，用方案自带的双色渐变
 * 当占位图，模拟器和无网络环境下也能看出卡片结构。
 */
import { FontSize, IconSize, Radius, pillRadius } from '../utils/UiTokens';
import { NikonCameraSlot, NikonRecipe } from '../model/NikonCloudModels';

@ComponentV2
export struct NikonRecipeImage {
  @Param url: string = '';
  @Param colors: string[] = ['#3A6B7E', '#D9E4E8'];
  @Param name: string = '';
  @Param compact: boolean = false;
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
          if (!this.compact) {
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
    .borderRadius(this.compact ? Radius.Chip : Radius.Inner)
    .clip(true)
  }
}

/** 灵感库/已保存里的一条方案。 */
@ComponentV2
export struct NikonRecipeCard {
  @Param recipe: NikonRecipe = {
    id: '', name: '', creator: '', creatorKind: 'nikon', imageUrl: '', description: '',
    dateText: '', dataStatus: 0, pictureControlName: '', colors: [], params: [], shootingInfo: ''
  };
  @Event onTap: (recipe: NikonRecipe) => void = (_recipe: NikonRecipe) => {};

  private badgeText(): ResourceStr {
    if (this.recipe.dataStatus === 2) return $r('app.string.nikon_cloud_badge_nikon');
    if (this.recipe.dataStatus === 3) return $r('app.string.nikon_cloud_badge_camera');
    if (this.recipe.dataStatus === 4) return $r('app.string.nikon_cloud_badge_saved');
    if (this.recipe.dataStatus === 0) return $r('app.string.nikon_cloud_badge_public');
    return $r('app.string.nikon_cloud_badge_recipe');
  }

  build() {
    Row({ space: 12 }) {
      Stack() {
        NikonRecipeImage({
          url: this.recipe.imageUrl,
          colors: this.recipe.colors,
          name: this.recipe.name
        })
      }
      .width(116).height(88)
      .flexShrink(0)

      Column({ space: 5 }) {
        Text(this.recipe.name)
          .fontSize(FontSize.CardTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: 6 }) {
          Text(this.recipe.creator)
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.badgeText())
            .fontSize(FontSize.Micro)
            .fontColor($r('app.color.primary'))
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor($r('app.color.primary_soft'))
            .borderRadius(Radius.Chip)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.recipe.description !== '') {
          Text(this.recipe.description)
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.text_tertiary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else if (this.recipe.dateText !== '') {
          Text(this.recipe.dateText)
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
    .onClick(() => { this.onTap(this.recipe); })
  }
}

/** 相机上的一个 9 宫格槽位。 */
@ComponentV2
export struct NikonCameraSlotCard {
  @Param slot: NikonCameraSlot = { index: 0, recipe: null };
  @Event onOpen: (recipe: NikonRecipe) => void = (_recipe: NikonRecipe) => {};
  @Event onRemove: (recipe: NikonRecipe) => void = (_recipe: NikonRecipe) => {};

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (this.slot.recipe !== null) {
        Column({ space: 6 }) {
          Stack() {
            NikonRecipeImage({
              url: this.slot.recipe.imageUrl,
              colors: this.slot.recipe.colors,
              name: this.slot.recipe.name,
              compact: true
            })
          }
          .width('100%').aspectRatio(1.2)

          Text(this.slot.recipe.name)
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.text_primary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .height(30)
        }
        .width('100%')
        .padding(6)
        .backgroundColor($r('app.color.bg_surface'))
        .borderRadius(Radius.Inner)
        .border({ width: 1, color: $r('app.color.card_border') })
        .onClick(() => {
          if (this.slot.recipe !== null) this.onOpen(this.slot.recipe);
        })

        Button() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(IconSize.Small)
            .fontColor([$r('app.color.text_on_primary')])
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
        Column({ space: 4 }) {
          Text(`${this.slot.index + 1}`)
            .fontSize(FontSize.PageTitle)
            .fontColor($r('app.color.text_tertiary'))
          Text($r('app.string.nikon_cloud_slot_empty'))
            .fontSize(FontSize.Micro)
            .fontColor($r('app.color.text_tertiary'))
        }
        .width('100%').aspectRatio(1.05)
        .justifyContent(FlexAlign.Center)
        .backgroundColor($r('app.color.bg_surface'))
        .borderRadius(Radius.Inner)
        .border({ width: 1, color: $r('app.color.divider'), style: BorderStyle.Dashed })
      }
    }
    .width('100%')
  }
}

/** 空态：图标 + 主文案 + 可选说明。 */
@ComponentV2
export struct NikonCloudEmpty {
  @Param icon: Resource = $r('sys.symbol.info_circle');
  @Param text: ResourceStr = '';
  @Param hint: ResourceStr = '';

  build() {
    Column({ space: 8 }) {
      SymbolGlyph(this.icon)
        .fontSize(IconSize.Empty)
        .fontColor([$r('app.color.text_tertiary')])
      Text(this.text)
        .fontSize(FontSize.Body)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)
      if (this.hint !== '') {
        Text(this.hint)
          .fontSize(FontSize.Caption)
          .fontColor($r('app.color.text_tertiary'))
          .textAlign(TextAlign.Center)
      }
    }
    .width('100%')
    .padding({ top: 56, bottom: 56, left: 24, right: 24 })
    .justifyContent(FlexAlign.Center)
  }
}

/** 列表顶部的小计行。独立组件，避免 @Builder 形参不刷新。 */
@ComponentV2
export struct NikonCountHeader {
  @Param title: string = '';
  @Param text: ResourceStr = '';
  @Param busy: boolean = false;

  build() {
    Column({ space: 2 }) {
      if (this.title !== '') {
        Text(this.title)
          .fontSize(FontSize.CardTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      Row({ space: 8 }) {
        Text(this.text)
          .fontSize(FontSize.Caption)
          .fontColor($r('app.color.text_secondary'))
        Blank()
        if (this.busy) {
          LoadingProgress()
            .width(14).height(14)
            .color($r('app.color.primary'))
        }
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 4, right: 4, top: 2, bottom: 2 })
  }
}

/** 错误条 + 重试。 */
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
        .fontSize(FontSize.Caption)
        .fontColor($r('app.color.status_error'))
        .layoutWeight(1)
      Button($r('app.string.nikon_cloud_retry'))
        .height(30)
        .fontSize(FontSize.Caption)
        .fontColor($r('app.color.primary'))
        .backgroundColor($r('app.color.primary_soft'))
        .onClick(() => { this.onRetry(); })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Chip)
    .border({ width: 1, color: $r('app.color.card_border') })
  }
}
