import { describe, it, expect } from '@ohos/hypium';
import { DownloadRecord } from '../main/ets/model/PhotoEntry';
import { AlbumGroupUtil } from '../main/ets/utils/AlbumGroupUtil';

function record(key: string, downloadDate: string, captureDate?: string): DownloadRecord {
  const r: DownloadRecord = {
    key: key,
    filename: key + '.JPG',
    size: 1000,
    localPath: 'file://media/Photo/' + key,
    downloadDate: downloadDate
  };
  if (captureDate !== undefined) {
    r.captureDate = captureDate;
  }
  return r;
}

export default function albumGroupUtilTest() {
  describe('AlbumGroupUtil', () => {
    it('优先用 captureDate 取日期键', 0, () => {
      expect(AlbumGroupUtil.dateKeyOf(record('a', '2026-11-01T10:00:00', '20261118T101500')))
        .assertEqual('20261118');
    });

    it('带连字符的 captureDate 也能取日期键', 0, () => {
      expect(AlbumGroupUtil.dateKeyOf(record('e', '2026-11-01T10:00:00', '2026-10-20 11:14')))
        .assertEqual('20261020');
    });

    it('没有 captureDate 时退回 ISO 下载时间', 0, () => {
      expect(AlbumGroupUtil.dateKeyOf(record('b', '2026-11-01T10:00:00')))
        .assertEqual('20261101');
      expect(AlbumGroupUtil.dateKeyOf(record('c', '20261102T090000')))
        .assertEqual('20261102');
    });

    it('无日期返回空串', 0, () => {
      expect(AlbumGroupUtil.dateKeyOf(record('d', ''))).assertEqual('');
    });

    it('按日期倒序排，拍摄时间优先于下载时间', 0, () => {
      const list: DownloadRecord[] = [
        record('old', '2026-11-10T10:00:00'),
        record('new', '2026-11-01T10:00:00', '20261118T101500'),
        record('mid', '2026-11-12T10:00:00')
      ];
      const sorted = AlbumGroupUtil.sortRecords(list);
      expect(sorted[0].key).assertEqual('new');
      expect(sorted[1].key).assertEqual('mid');
      expect(sorted[2].key).assertEqual('old');
    });

    it('日期组倒序，未知日期放最后', 0, () => {
      const groups = AlbumGroupUtil.group([
        record('a', '2026-11-10T10:00:00'),
        record('b', '2026-11-12T10:00:00'),
        record('c', '')
      ]);
      expect(groups.length).assertEqual(3);
      expect(groups[0].key).assertEqual('20261112');
      expect(groups[1].key).assertEqual('20261110');
      expect(groups[2].key).assertEqual('');
      expect(groups[2].records[0].key).assertEqual('c');
    });

    it('flatten 按网格视觉顺序压平，未知日期在最后', 0, () => {
      const flat = AlbumGroupUtil.flatten([
        record('a', '2026-11-10T10:00:00'),
        record('b', '2026-11-12T10:00:00'),
        record('c', '')
      ]);
      expect(flat.length).assertEqual(3);
      expect(flat[0].key).assertEqual('b');
      expect(flat[1].key).assertEqual('a');
      expect(flat[2].key).assertEqual('c');
    });
  });
}
