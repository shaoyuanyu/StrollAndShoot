/**
 * 「走走拍拍」相册网格。
 *
 * 与相机侧画廊同一套视觉：日期分组、方形格子、捏合换列、悬浮页签下方留白。
 * 区别是数据来自 `DownloadRecord`（应用保存过的照片），并且**一张照片只出现一次**：
 * 有边框时缩略图直接渲染边框版，不再把原图 / 边框拆成两条。
 *
 * 边框缩略图走 `BorderThumbCache`：按参数渲染一张 480px 小图写进 cacheDir，
 * 网格里用 `Image(file://…)` 显示，滚动返回不重新渲染。
 */
import display from '@ohos.display';
import { common } from '@kit.AbilityKit';
import { CameraService } from '../services/CameraService';
import { BorderThumbCache } from '../services/BorderThumbCache';
import { SavedThumbCache } from '../services/SavedThumbCache';
import { DownloadRecord } from '../model/PhotoEntry';
import { AlbumGroup, AlbumGroupUtil } from '../utils/AlbumGroupUtil';
import { GalleryZoom } from '../utils/GalleryZoom';
import { titleBarTotalVp } from '../utils/TitleBarMetrics';
import { FontSize, IconSize } from '../utils/UiTokens';
import { formatDateParts } from '../utils/DateTimeText';

class AlbumFlatItem {
  kind: 'header' | 'row' | 'tail' = 'tail';
  dateKey: string = '';
  rowRecords: DownloadRecord[] = [];
  cols: number = 0;
  padIndexes: number[] = [];

  static tail(): AlbumFlatItem {
    return new AlbumFlatItem();
  }

  static header(key: string): AlbumFlatItem {
    const item = new AlbumFlatItem();
    item.kind = 'header';
    item.dateKey = key;
    return item;
  }

  static row(records: DownloadRecord[], cols: number): AlbumFlatItem {
    const item = new AlbumFlatItem();
    item.kind = 'row';
    item.rowRecords = records;
    item.cols = cols > 0 ? cols : records.length;
    const pads: number[] = [];
    for (let i = records.length; i < item.cols; i++) {
      pads.push(i);
    }
    item.padIndexes = pads;
    return item;
  }
}

function hasBorder(record: DownloadRecord): boolean {
  return record.border !== undefined && record.border !== '';
}

@ComponentV2
export struct SavedPhotosGrid {
  @Param refreshVersion: number = 0;
  @Param columnCount: number = -1;
  /** 预览器返回时要求把网格滚到某条记录（计数 + key 的既有约定）。 */
  @Param scrollVersion: number = 0;
  @Param scrollKey: string = '';
  @Event onOpen: (key: string, thumbUri: string) => void =
    (_key: string, _thumbUri: string) => {};
  @Local svc: CameraService = CameraService.getInstance();
  /** 每个格子当前显示的小图 URI，供进入预览器的一镜到底做共享层。 */
  private thumbUris: Map<string, string> = new Map();

  @Local flatItems: AlbumFlatItem[] = [];
  @Local appliedColumns: number = 0;
  /** 每次重建 +1，编进 key，边框改过后缩略图单元格会重新走一遍缓存检查。 */
  @Local gridVersion: number = 0;
  @Local empty: boolean = false;

  private groups: AlbumGroup[] = [];
  private listScroller: Scroller = new Scroller();
  /** 上一次构建 flatItems 时的下载注册表版本，用于跳过无意义的整页重建。 */
  private syncedRegistryVersion: number = -1;
  private pinchScale: number = 1.0;
  private pinchBaseScale: number = 1.0;
  private viewWidthVp: number = 0;
  private displayWidthVp: number = -1;

  aboutToAppear(): void {
    this.refresh();
  }

  @Monitor('refreshVersion')
  onRefreshRequest(): void {
    this.refresh();
  }

  @Monitor('scrollVersion')
  onScrollRequest(): void {
    this.scrollToKey(this.scrollKey);
  }

  private scrollToKey(key: string): void {
    if (key === '' || this.flatItems.length === 0) {
      return;
    }
    for (let i = 0; i < this.flatItems.length; i++) {
      const item = this.flatItems[i];
      if (item.kind !== 'row') {
        continue;
      }
      for (const record of item.rowRecords) {
        if (record.key === key) {
          try {
            this.listScroller.scrollToIndex(i, false, ScrollAlign.CENTER);
          } catch (_e) {
            // 列表还没布局好：下一次 onShown 还会再请求
          }
          return;
        }
      }
    }
  }

  @Monitor('columnCount')
  onColumnSettingChanged(): void {
    this.pinchScale = 1.0;
    this.appliedColumns = 0;
    this.syncedRegistryVersion = -1;
    this.refresh();
  }

  private getDisplayWidthVp(): number {
    if (this.viewWidthVp > 0) return this.viewWidthVp;
    if (this.displayWidthVp > 0) return this.displayWidthVp;
    try {
      const d = display.getDefaultDisplaySync();
      this.displayWidthVp = d ? this.getUIContext().px2vp(d.width) : 360;
    } catch (_e) {
      this.displayWidthVp = 360;
    }
    return this.displayWidthVp;
  }

  private activeColumns(): number {
    if (this.appliedColumns > 0) return this.appliedColumns;
    return GalleryZoom.columnsForScale(this.getDisplayWidthVp(), this.columnCount, 1.0);
  }

  private activeGap(): number {
    return GalleryZoom.gapForColumns(this.activeColumns());
  }

  private refresh(): void {
    const version = this.svc.registryVersion;
    // 首次挂载后 MainScreen 的 onShown 常会紧跟着 +1 refreshVersion；
    // 注册表没变就不要重建：gridVersion 换 key 会让所有缩略图重新加载、闪一下。
    if (this.flatItems.length > 0 && version === this.syncedRegistryVersion) {
      return;
    }
    this.syncedRegistryVersion = version;
    const records = this.svc.getDownloadRecords();
    this.groups = AlbumGroupUtil.group(records);
    this.empty = records.length === 0;
    this.rebuild();
  }

  private rebuild(): void {
    const cols = this.activeColumns();
    const items: AlbumFlatItem[] = [];
    for (const group of this.groups) {
      items.push(AlbumFlatItem.header(group.key));
      for (let i = 0; i < group.records.length; i += cols) {
        items.push(AlbumFlatItem.row(group.records.slice(i, i + cols), cols));
      }
    }
    items.push(AlbumFlatItem.tail());
    this.flatItems = items;
    this.gridVersion++;
  }

  private dateHeaderLabel(key: string): ResourceStr {
    if (!key) return $r('app.string.gallery_unknown_date');
    const y = Number(key.substring(0, 4));
    const m = Number(key.substring(4, 6));
    const d = Number(key.substring(6, 8));
    const now = new Date();
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const target = new Date(y, m - 1, d);
    const diffDays = Math.round((todayStart.getTime() - target.getTime()) / 86400000);
    if (diffDays === 0) return $r('app.string.date_today');
    if (diffDays === 1) return $r('app.string.date_yesterday');
    const text = formatDateParts(y, m, d, y !== now.getFullYear());
    return text !== '' ? text : $r('app.string.gallery_unknown_date');
  }

  @Builder
  AlbumCell(record: DownloadRecord) {
    // 尺寸、直角、贴边与相机侧画廊完全一致；自定义组件不能直接挂通用属性，
    // 外面包一层 Stack 只为承载 layoutWeight / aspectRatio / onClick。
    Stack() {
      AlbumThumb({
        record: record,
        onThumbReady: (uri: string) => {
          if (uri !== '') {
            this.thumbUris.set(record.key, uri);
          }
        }
      })
    }
    .layoutWeight(1)
    .aspectRatio(1)
    .id('album_thumb_' + record.key)
    .onClick(() => {
      this.onOpen(record.key, this.thumbUris.get(record.key) ?? '');
    })
  }

  @Builder
  PadCell() {
    Row()
      .layoutWeight(1)
      .aspectRatio(1)
  }

  build() {
    Stack() {
      if (this.empty) {
        Column({ space: 12 }) {
          SymbolGlyph($r('sys.symbol.text_below_photo_rectangle_portrait'))
            .fontSize(IconSize.Empty)
            .fontColor([$r('app.color.text_tertiary')])
          Text($r('app.string.album_empty_title'))
            .fontSize(FontSize.Body)
            .fontColor($r('app.color.text_secondary'))
          Text($r('app.string.album_empty_hint'))
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.text_tertiary'))
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.activeGap(), scroller: this.listScroller }) {
          Repeat<AlbumFlatItem>(this.flatItems)
            .each((ri: RepeatItem<AlbumFlatItem>) => {
              if (ri.item.kind === 'tail') {
                ListItem() {
                  // 末尾留白给底部页签：List 不能加 padding，否则可视区会被裁。
                  Row().width('100%').height(104)
                }
              } else if (ri.item.kind === 'header') {
                ListItem() {
                  Row() {
                    Text(this.dateHeaderLabel(ri.item.dateKey))
                      .fontSize(FontSize.CardTitle)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.text_primary'))
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  .padding({ left: 16, right: 16, top: 24, bottom: 24 })
                }
              } else {
                ListItem() {
                  Row({ space: this.activeGap() }) {
                    Repeat<DownloadRecord>(ri.item.rowRecords)
                      .each((cellRi: RepeatItem<DownloadRecord>) => {
                        this.AlbumCell(cellRi.item)
                      })
                      .key((record: DownloadRecord) => `${record.key}_${this.gridVersion}`)
                    Repeat<number>(ri.item.padIndexes)
                      .each((_pad: RepeatItem<number>) => {
                        this.PadCell()
                      })
                      .key((_n: number, idx: number) => `album_pad_${ri.index}_${idx}_${this.gridVersion}`)
                  }
                  .width('100%')
                }
              }
            })
            .key((item: AlbumFlatItem): string => {
              if (item.kind === 'tail') return `album_tail_${this.gridVersion}`;
              if (item.kind === 'header') return `album_h_${item.dateKey}_${this.gridVersion}`;
              const first = item.rowRecords[0];
              return first !== undefined
                ? `album_r_${first.key}_${this.gridVersion}` : `album_pad_${this.gridVersion}`;
            })
            .virtualScroll()
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .clip(false)
        .cachedCount(6, true)
        .contentStartOffset(titleBarTotalVp())
        .parallelGesture(
          PinchGesture({ fingers: 2 })
            .onActionStart(() => {
              this.pinchBaseScale = this.pinchScale;
            })
            .onActionUpdate((event: GestureEvent) => {
              this.pinchScale = GalleryZoom.clampScale(this.pinchBaseScale * event.scale);
              const cols = GalleryZoom.columnsForScale(
                this.getDisplayWidthVp(), this.columnCount, this.pinchScale);
              if (cols !== this.activeColumns()) {
                this.appliedColumns = cols;
                this.rebuild();
              }
            })
        )
      }
    }
    .width('100%')
    .height('100%')
    .onAreaChange((_o: Area, n: Area) => {
      const w = n.width as number;
      if (w > 0 && Math.abs(w - this.viewWidthVp) > 0.5) {
        this.viewWidthVp = w;
        this.pinchScale = 1.0;
        this.pinchBaseScale = 1.0;
        this.appliedColumns = 0;
        this.rebuild();
      }
    })
  }
}

/**
 * 一张保存照片的缩略图。
 *
 * 有边框时用 BorderThumbCache 的小图，没有边框时用 SavedThumbCache；
 * 缓存就绪前只显示占位色块。图片按 `objectFit(Cover)` 居中裁切，与相机画廊的
 * `ThumbImage` 一致：格子只显示方形裁切，完整边框在点开后的预览器里看。
 */
@ComponentV2
struct AlbumThumb {
  @Param record: DownloadRecord = {
    key: '',
    filename: '',
    size: 0,
    localPath: '',
    downloadDate: ''
  };
  @Local borderUri: string = '';
  /** 无边框照片的 480px 原图缩略图（保持宽高比、已转正）。 */
  @Local thumbUri: string = '';
  /** 缓存查询/生成是否已有结果：成功前先显示占位色块，避免原图→小图闪一下。 */
  @Local cacheSettled: boolean = false;
  @Event onThumbReady: (uri: string) => void = (_uri: string) => {};
  private destroyed: boolean = false;

  aboutToAppear(): void {
    this.load();
  }

  aboutToDisappear(): void {
    this.destroyed = true;
  }

  private async load(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (!ctx) {
      this.cacheSettled = true;
      return;
    }
    if (hasBorder(this.record)) {
      const cache = BorderThumbCache.getInstance();
      const cached = await cache.cachedUri(this.record, ctx);
      if (this.destroyed) {
        return;
      }
      if (cached !== '') {
        this.borderUri = cached;
        this.cacheSettled = true;
        this.onThumbReady(cached);
        return;
      }
      const uri = await cache.ensure(this.record, ctx);
      if (!this.destroyed && uri !== '') {
        this.borderUri = uri;
        this.onThumbReady(uri);
      }
      if (!this.destroyed) {
        this.cacheSettled = true;
      }
      return;
    }
    // 无边框：缓存一张 480px 原图缩略图，网格/预览器/缩略图条共用。
    const thumbs = SavedThumbCache.getInstance();
    const cached = await thumbs.cachedUri(this.record, ctx);
    if (this.destroyed) {
      return;
    }
    if (cached !== '') {
      this.thumbUri = cached;
      this.cacheSettled = true;
      this.onThumbReady(cached);
      return;
    }
    const uri = await thumbs.ensure(this.record, ctx);
    if (!this.destroyed && uri !== '') {
      this.thumbUri = uri;
      this.onThumbReady(uri);
    }
    if (!this.destroyed) {
      this.cacheSettled = true;
    }
  }

  build() {
    // 与相机侧 `ThumbImage` 同一套格子：铺满、Cover、无底色、无圆角。
    // 有边框时先显示原图，小图就绪后整格换成边框版（不改变任何布局）。
    Stack() {
      // 缓存就绪前只显示占位色块，不先解原图。否则首次进画廊会看到
      // 原图 → 小图两类解码结果先后替换，视觉上就是一下闪烁。
      if (this.borderUri !== '') {
        Image(this.borderUri)
          // 边框小图由 BorderWorkRenderer 解码时已转正；AUTO 只是兜底。
          .orientation(ImageRotateOrientation.AUTO)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .draggable(false)
      } else if (!hasBorder(this.record) && this.thumbUri !== '') {
        Image(this.thumbUri)
          // 缓存小图已按 EXIF 转正，Cover 只做居中裁切。
          .orientation(ImageRotateOrientation.AUTO)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .draggable(false)
      } else if (this.record.localPath !== '') {
        if (this.cacheSettled) {
          // 缓存生成失败才退回原图，避免格子永久空白。
          Image(this.record.localPath)
            .orientation(ImageRotateOrientation.AUTO)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .draggable(false)
        } else {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor($r('app.color.thumbnail_placeholder'))
        }
      } else {
        Column() {
          SymbolGlyph($r('sys.symbol.camera'))
            .fontSize(IconSize.Nav)
            .fontColor([$r('app.color.text_tertiary')])
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor($r('app.color.thumbnail_placeholder'))
      }
    }
    .width('100%')
    .height('100%')
  }
}
