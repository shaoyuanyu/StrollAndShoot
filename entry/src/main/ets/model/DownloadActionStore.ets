/**
 * 下载按钮的短按 / 长按行为。
 *
 * 默认短按仅保存原图、长按保存原图 + 边框（省系统相册空间；边框版本留在应用里）。
 * 两项必须不同：用户把一项改成和另一项相同的时候，自动把另一项交换过去，
 * 否则「两种操作」就退化成一个。
 *
 * 单独一个 PersistenceV2 key，不要并进 `SettingsStore`：旧对象恢复时不会补
 * 新加的 `@Trace` 字段（项目里已经踩过）。
 */
import { PersistenceV2 } from '@kit.ArkUI';

export const DOWNLOAD_ACTION_ORIGINAL = 'original';
export const DOWNLOAD_ACTION_BOTH = 'both';

@ObservedV2
export class DownloadActionStore {
  static readonly KEY = 'download_actions';

  /** 短按：仅原图 / 原图 + 边框。 */
  @Trace shortAction: string = DOWNLOAD_ACTION_ORIGINAL;
  /** 长按：默认另一项。 */
  @Trace longAction: string = DOWNLOAD_ACTION_BOTH;

  private static instance_: DownloadActionStore;

  static getInstance(): DownloadActionStore {
    if (!DownloadActionStore.instance_) {
      DownloadActionStore.instance_ = PersistenceV2.globalConnect({
        type: DownloadActionStore,
        key: DownloadActionStore.KEY,
        defaultCreator: () => new DownloadActionStore()
      })!;
    }
    return DownloadActionStore.instance_;
  }

  setShort(action: string): void {
    if (action === this.shortAction) {
      return;
    }
    this.shortAction = action;
    if (this.longAction === action) {
      this.longAction = action === DOWNLOAD_ACTION_ORIGINAL
        ? DOWNLOAD_ACTION_BOTH : DOWNLOAD_ACTION_ORIGINAL;
    }
  }

  setLong(action: string): void {
    if (action === this.longAction) {
      return;
    }
    this.longAction = action;
    if (this.shortAction === action) {
      this.shortAction = action === DOWNLOAD_ACTION_ORIGINAL
        ? DOWNLOAD_ACTION_BOTH : DOWNLOAD_ACTION_ORIGINAL;
    }
  }
}
