/**
 * 已下载照片。
 *
 * 相册里的照片是「结果」，这里管理「可继续编辑的源」：每条下载记录对应一张
 * 从相机下载到系统图库的照片，点开可以加边框，或者恢复上次的边框继续改。
 *
 * 数据源是 `CameraService` 的下载注册表（`DownloadRecord`），不是遍历系统图库：
 * - 应用没有 `READ_IMAGEVIDEO`（受控权限），不能随意读整个图库；
 * - 注册表里的 `localPath` 是应用自己保存时拿到的 URI，默认带读权限；
 * - 边框快照存在记录里，和照片同生共死，不会留下孤儿。
 *
 * 入口在「设置 → 照片 → 已下载照片」。不放在画廊标题栏：那一行已经有格式筛选
 * 与「选择」两颗胶囊，再塞一颗会挤；而且这是照片后处理的管理页，不是画廊主流程。
 */
import { DownloadRecord } from '../model/PhotoEntry';
import { parseBorderRecord } from '../model/BorderRecord';
import { CameraService } from '../services/CameraService';
import { PageHeader } from '../components/PageHeader';
import { L10n } from '../utils/L10n';
import { formatIsoDate } from '../utils/DateTimeText';
import { CardShadow, FontSize, IconSize, Radius } from '../utils/UiTokens';

const THUMB_SIZE = 56;
/** 一次挂多少行。下载记录上限是 5 万，ForEach 不做懒加载，先只挂最近 200 张。 */
const ROW_PAGE_SIZE = 200;

@Builder
export function DownloadsPageBuilder() {
  DownloadsPage();
}

/** 一条记录有没有成片：`borderUri` 是保存成功后才写入的，比解析 border 快。 */
function hasBorder(record: DownloadRecord): boolean {
  return record.borderUri !== undefined && record.borderUri !== '';
}

/** 成片 URI 优先（看到的就是改完的样子），否则看原图。 */
function thumbUri(record: DownloadRecord): string {
  return hasBorder(record) && record.borderUri !== undefined ? record.borderUri : record.localPath;
}

@ComponentV2
export struct DownloadsPage {
  private pageInfos: NavPathStack = new NavPathStack();
  private svc: CameraService = CameraService.getInstance();

  @Local records: DownloadRecord[] = [];
  @Local totalCount: number = 0;
  @Local rowLimit: number = ROW_PAGE_SIZE;
  /** 每次刷新 +1，编进 ForEach 的 key：记录对象是原地改字段的，不加这一位行不会重建。 */
  @Local refreshVersion: number = 0;

  private refresh(): void {
    const all = this.svc.getDownloadRecords();
    this.totalCount = all.length;
    this.records = all.slice(0, this.rowLimit);
    this.refreshVersion++;
    this.svc.getLog().add(`[Downloads] 刷新: ${this.records.length}/${this.totalCount} 张`);
  }

  private loadMore(): void {
    this.rowLimit += ROW_PAGE_SIZE;
    this.refresh();
  }

  private statusText(record: DownloadRecord): string {
    const state = L10n.tr(hasBorder(record) ? 'downloads_bordered' : 'downloads_plain');
    return L10n.tr('downloads_status', state, this.statusDate(record));
  }

  /** 有边框时显示最近一次保存时间，否则显示下载时间。 */
  private statusDate(record: DownloadRecord): string {
    if (hasBorder(record) && record.border !== undefined) {
      const data = parseBorderRecord(record.border);
      if (data !== null && data.savedAt !== '') {
        return formatIsoDate(data.savedAt);
      }
    }
    return formatIsoDate(record.downloadDate);
  }

  private openEditor(record: DownloadRecord): void {
    const param: Record<string, Object> = {};
    param['downloadKey'] = record.key;
    param['filename'] = record.filename;
    param['size'] = record.size;
    param['captureDate'] = record.captureDate !== undefined ? record.captureDate : '';
    this.pageInfos.pushPath({ name: 'BorderEditorPage', param: param });
  }

  @Builder
  DownloadRow(record: DownloadRecord) {
    Row({ space: 12 }) {
      Stack() {
        // 图还没解码出来 / 资产已被删除时，底下露出的是一块安静的空槽，不是白板。
        Row()
          .width('100%')
          .height('100%')
          .backgroundColor($r('app.color.control_track'))
        Image(thumbUri(record))
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
      }
      .width(THUMB_SIZE)
      .height(THUMB_SIZE)
      .borderRadius(Radius.Chip)
      .clip(true)

      Column({ space: 3 }) {
        Text(record.filename)
          .fontSize(FontSize.Body)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .textAlign(TextAlign.Start)
        Text(this.statusText(record))
          .fontSize(FontSize.Caption)
          .fontColor(hasBorder(record)
            ? $r('app.color.primary')
            : $r('app.color.text_tertiary'))
          .maxLines(1)
          .width('100%')
          .textAlign(TextAlign.Start)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(IconSize.Body)
        .fontColor([$r('app.color.text_tertiary')])
    }
    .width('100%')
    .height(76)
    .padding({ left: 12, right: 16 })
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Inner)
    .shadow(CardShadow)
    .onClick(() => { this.openEditor(record); })
  }

  @Builder
  EmptyState() {
    Column({ space: 10 }) {
      SymbolGlyph($r('sys.symbol.text_below_photo_rectangle_portrait'))
        .fontSize(IconSize.Empty)
        .fontColor([$r('app.color.text_tertiary')])
      Text($r('app.string.downloads_empty'))
        .fontSize(FontSize.Body)
        .fontColor($r('app.color.text_secondary'))
        .margin({ top: 4 })
      Text($r('app.string.downloads_empty_hint'))
        .fontSize(FontSize.Caption)
        .fontColor($r('app.color.text_tertiary'))
        .textAlign(TextAlign.Center)
        .padding({ left: 32, right: 32 })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  build() {
    NavDestination() {
      Column() {
        PageHeader({
          title: $r('app.string.downloads_title'),
          subtitle: $r('app.string.downloads_subtitle', this.totalCount),
          onBack: () => { this.pageInfos.pop(); }
        })

        if (this.records.length === 0) {
          this.EmptyState()
        } else {
          Text($r('app.string.downloads_hint'))
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .padding({ left: 20, right: 20, bottom: 10 })

          List({ space: 8 }) {
            // 下载记录是原地改字段的普通对象，`Repeat` 在数据源替换时不会重建已挂载的行；
            // `ForEach` 的 key 变化会重新创建对应行，边框状态/缩略图才会即时更新。
            // 条数由注册表上限约束（常见几十张），这里不做懒加载。
            ForEach(this.records, (record: DownloadRecord) => {
              ListItem() {
                this.DownloadRow(record)
              }
            }, (record: DownloadRecord) =>
              `${record.key}:${record.borderUri !== undefined ? record.borderUri : ''}:${this.refreshVersion}`)
            if (this.records.length < this.totalCount) {
              ListItem() {
                Row() {
                  Button($r('app.string.downloads_load_more',
                    this.totalCount - this.records.length))
                    .fontSize(FontSize.Body)
                    .fontColor($r('app.color.primary'))
                    .height(44)
                    .backgroundColor(Color.Transparent)
                    .onClick(() => { this.loadMore(); })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
              }
            }
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 16 })
          .scrollBar(BarState.Auto)
          .scrollBarWidth(2)
          .scrollBarColor($r('app.color.divider'))
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.bg_page'))
    }
    .hideTitleBar(true)
    .backgroundColor($r('app.color.bg_page'))
    .onReady((context: NavDestinationContext) => {
      this.pageInfos = context.pathStack;
      this.refresh();
    })
    // 从边框编辑页返回时刷新：边框状态、成片缩略图与成片 URI 都可能变了。
    .onShown((_reason: VisibilityChangeReason) => {
      this.refresh();
    })
  }
}
