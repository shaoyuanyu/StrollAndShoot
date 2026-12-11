import { describe, it, expect } from '@ohos/hypium';
import {
  DownloadActionStore,
  DOWNLOAD_ACTION_ORIGINAL,
  DOWNLOAD_ACTION_BOTH
} from '../main/ets/model/DownloadActionStore';

export default function downloadActionStoreTest() {
  describe('DownloadActionStore', () => {
    it('默认短按仅原图、长按原图 + 边框', 0, () => {
      const store = new DownloadActionStore();
      expect(store.shortAction).assertEqual(DOWNLOAD_ACTION_ORIGINAL);
      expect(store.longAction).assertEqual(DOWNLOAD_ACTION_BOTH);
    });

    it('两项冲突时自动交换另一项', 0, () => {
      const store = new DownloadActionStore();
      store.setShort(DOWNLOAD_ACTION_BOTH);
      expect(store.shortAction).assertEqual(DOWNLOAD_ACTION_BOTH);
      expect(store.longAction).assertEqual(DOWNLOAD_ACTION_ORIGINAL);
      store.setLong(DOWNLOAD_ACTION_BOTH);
      expect(store.longAction).assertEqual(DOWNLOAD_ACTION_BOTH);
      expect(store.shortAction).assertEqual(DOWNLOAD_ACTION_ORIGINAL);
    });
  });
}
