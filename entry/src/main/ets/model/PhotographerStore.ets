import { PersistenceV2 } from '@kit.ArkUI';

/**
 * 拍摄人姓名（署名）。
 *
 * 单独一个 PersistenceV2 key，**不要并进 `SettingsStore`**：它是早期落盘的全局对象，
 * 旧对象恢复时不会补新加的 `@Trace` 字段（见 PAGES.md 的教训）。
 *
 * 只有边框用到：设置页一次填好，边框编辑页读进 `BorderPhotoMeta`，由面板里的
 * 「拍摄人」开关决定说明文字里那一行出不出现。不写进 EXIF——导出的 JPEG 目前
 * 不带 Artist / Copyright。
 */
@ObservedV2
export class PhotographerStore {
  static readonly KEY = 'photographer';

  /** 空串 = 未设置；写入前已 trim，所以空串与「只有空格」是同一个状态。 */
  @Trace name: string = '';

  private static instance_: PhotographerStore;

  static getInstance(): PhotographerStore {
    if (!PhotographerStore.instance_) {
      PhotographerStore.instance_ = PersistenceV2.globalConnect({
        type: PhotographerStore,
        key: PhotographerStore.KEY,
        defaultCreator: () => new PhotographerStore()
      })!;
    }
    return PhotographerStore.instance_;
  }
}
