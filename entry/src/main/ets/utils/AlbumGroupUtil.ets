/**
 * 「走走拍拍」相册（已保存照片）的日期分组与排序。
 *
 * 画廊相机侧的日期来自 PTP 的 `captureDate`（YYYYMMDDThhmmss），保存记录里
 * 可能只有系统图库的下载时间（ISO `YYYY-MM-DD…`），也可能两者都有。这里统一
 * 换算成 `YYYYMMDD` 分组键，避免相册里一半照片因为缺 EXIF 被扔进「未知日期」。
 *
 * 纯函数、不依赖 UI，单测在 `entry/src/test/AlbumGroupUtil.test.ets`。
 */
import { DownloadRecord } from '../model/PhotoEntry';

export interface AlbumGroup {
  /** YYYYMMDD；没有可用日期时为空串。 */
  key: string;
  records: DownloadRecord[];
}

export class AlbumGroupUtil {
  /**
   * 照片的日期分组键。
   *
   * 优先用相机上报的拍摄时间（`captureDate`），没有时退回下载时间
   * （`downloadDate`，ISO 字符串）。两条路径都只取前 8 位数字，非法输入返回空串。
   */
  static dateKeyOf(record: DownloadRecord): string {
    const capture = record.captureDate !== undefined ? record.captureDate : '';
    // 正常是紧凑的 YYYYMMDDThhmmss；个别旧记录 / 手写快照可能是
    // 「2026-10-20 11:14」，也要认，否则会误按下载日期分组。
    let captured = AlbumGroupUtil.keyFromCompact(capture);
    if (captured === '') {
      captured = AlbumGroupUtil.keyFromIso(capture);
    }
    if (captured !== '') {
      return captured;
    }
    return AlbumGroupUtil.keyFromIso(record.downloadDate);
  }

  /** 组内排序用：拍摄时间优先，其次下载时间；返回空串表示没有可用日期。 */
  static sortKeyOf(record: DownloadRecord): string {
    const capture = record.captureDate !== undefined ? record.captureDate : '';
    if (capture.length >= 8) {
      return capture;
    }
    return record.downloadDate;
  }

  /**
   * 按日期倒序排记录。
   *
   * 同一天里按完整的拍摄时间 / 下载时间倒序，保证每次打开顺序稳定；
   * 时间完全相同时用 key 兜底，避免排序结果随 Map 遍历顺序漂移。
   */
  static sortRecords(records: DownloadRecord[]): DownloadRecord[] {
    return records.slice().sort((a: DownloadRecord, b: DownloadRecord): number => {
      const ka = AlbumGroupUtil.sortKeyOf(a);
      const kb = AlbumGroupUtil.sortKeyOf(b);
      if (ka !== kb) {
        return ka < kb ? 1 : -1;
      }
      return a.key < b.key ? 1 : (a.key > b.key ? -1 : 0);
    });
  }

  /**
   * 分组：日期倒序，「未知日期」放最后。
   *
   * 组内顺序沿用 `sortRecords()`，不在这里再排一次。
   */
  static group(records: DownloadRecord[]): AlbumGroup[] {
    const sorted = AlbumGroupUtil.sortRecords(records);
    const map = new Map<string, DownloadRecord[]>();
    const noDate: DownloadRecord[] = [];
    for (const record of sorted) {
      const key = AlbumGroupUtil.dateKeyOf(record);
      if (key === '') {
        noDate.push(record);
        continue;
      }
      const list = map.get(key);
      if (list !== undefined) {
        list.push(record);
      } else {
        map.set(key, [record]);
      }
    }
    const keys: string[] = [];
    map.forEach((_v: DownloadRecord[], k: string) => { keys.push(k); });
    keys.sort((a: string, b: string) => b.localeCompare(a));
    const groups: AlbumGroup[] = [];
    for (const key of keys) {
      const list = map.get(key);
      if (list !== undefined) {
        groups.push({ key: key, records: list });
      }
    }
    if (noDate.length > 0) {
      groups.push({ key: '', records: noDate });
    }
    return groups;
  }

  /** 按网格的视觉顺序压平：日期倒序，日期未知的组放最后。 */
  static flatten(records: DownloadRecord[]): DownloadRecord[] {
    const out: DownloadRecord[] = [];
    for (const group of AlbumGroupUtil.group(records)) {
      for (const record of group.records) {
        out.push(record);
      }
    }
    return out;
  }

  /** YYYYMMDD… → YYYYMMDD（只接受前 8 位都是数字）。 */
  private static keyFromCompact(value: string): string {
    if (value.length < 8) {
      return '';
    }
    const head = value.substring(0, 8);
    for (let i = 0; i < head.length; i++) {
      const c = head.charCodeAt(i);
      if (c < 48 || c > 57) {
        return '';
      }
    }
    return head;
  }

  /** ISO `YYYY-MM-DD…` → YYYYMMDD；也接受已经去掉横线的紧凑写法。 */
  private static keyFromIso(value: string): string {
    if (value.length >= 10 && value.charAt(4) === '-' && value.charAt(7) === '-') {
      const compact = value.substring(0, 4) + value.substring(5, 7) + value.substring(8, 10);
      return AlbumGroupUtil.keyFromCompact(compact);
    }
    return AlbumGroupUtil.keyFromCompact(value);
  }
}
