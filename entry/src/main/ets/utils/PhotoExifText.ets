/**
 * EXIF / PTP 拍摄参数的格式化（纯逻辑，无 Kit 依赖）。
 *
 * 单独拆出来是为了能在主机侧 Local Test 里覆盖：光圈、快门、ISO、焦距、日期
 * 都有「同一语义多种写法」的坑（分数串 / 小数 / 带单位前缀），格式错了会直接
 * 印到导出的照片上。
 */

/** 一张照片的拍摄参数（全部是可直接上屏的短字符串）。 */
export class ShootingInfo {
  /** 厂商（EXIF Make），例如 `NIKON CORPORATION`；有些机型不写。 */
  make: string = '';
  model: string = '';
  focal: string = '';
  aperture: string = '';
  shutter: string = '';
  iso: string = '';
  dateTime: string = '';

  hasAny(): boolean {
    return this.focal !== '' || this.aperture !== '' || this.shutter !== '' || this.iso !== '';
  }

  /** 一行参数：50mm f/1.8 1/1600s ISO64；缺项自动跳过。 */
  formatParams(): string {
    const parts: string[] = [];
    if (this.focal !== '') {
      parts.push(this.focal);
    }
    if (this.aperture !== '') {
      parts.push(this.aperture);
    }
    if (this.shutter !== '') {
      parts.push(this.shutter);
    }
    if (this.iso !== '') {
      parts.push(this.iso);
    }
    return parts.join(' ');
  }
}

/** "18/10" / "1.8" / "18" → 数字；解析失败返回 0。 */
export function toNumber(raw: string): number {
  const s = raw.trim();
  if (s === '') {
    return 0;
  }
  const slash = s.indexOf('/');
  if (slash > 0) {
    const n = parseFloat(s.substring(0, slash));
    const d = parseFloat(s.substring(slash + 1));
    if (!isNaN(n) && !isNaN(d) && d !== 0) {
      return n / d;
    }
    return 0;
  }
  const v = parseFloat(s);
  return isNaN(v) ? 0 : v;
}

/** 去掉多余小数：2.80 → 2.8、2.00 → 2。 */
function trimDecimal(v: number, digits: number): string {
  const fixed = v.toFixed(digits);
  if (fixed.indexOf('.') >= 0) {
    return fixed.replace(/0+$/, '').replace(/\.$/, '');
  }
  return fixed;
}

export function formatAperture(raw: string): string {
  const v = toNumber(raw);
  if (v <= 0) {
    return '';
  }
  return `f/${trimDecimal(v, 1)}`;
}

/**
 * 快门：EXIF 常见两种写法 —— "1/1600"（分数串）与 "0.005"（秒）。
 * 分数串原样保留；秒数小于 1 时换算成 1/N s，更符合相机肩屏的读法。
 */
export function formatShutter(raw: string): string {
  const s = raw.trim();
  if (s === '') {
    return '';
  }
  if (s.indexOf('/') > 0) {
    const parts = s.split('/');
    const n = parts[0].trim();
    const d = parts[1].trim();
    if (n !== '' && d !== '' && d !== '0') {
      return `${n}/${d}s`;
    }
    return '';
  }
  const v = toNumber(s);
  if (v <= 0) {
    return '';
  }
  if (v < 1) {
    return `1/${Math.round(1 / v)}s`;
  }
  return `${trimDecimal(v, 1)}s`;
}

export function formatIso(raw: string): string {
  const s = raw.trim();
  if (s === '') {
    return '';
  }
  // 有些机型返回 "ISO64" 或 "64 64"，只取第一段数字。
  const match = s.match(/[0-9]+/);
  if (match === null) {
    return '';
  }
  return `ISO${match[0]}`;
}

export function formatFocal(raw: string): string {
  const v = toNumber(raw);
  if (v <= 0) {
    return '';
  }
  return `${trimDecimal(v, 1)}mm`;
}

/** "2026:01:10 15:56:00" → "2026-01-10 15:56"。 */
export function formatExifDate(raw: string): string {
  const s = raw.trim();
  if (s.length < 16) {
    return '';
  }
  const datePart = s.substring(0, 10).replace(/:/g, '-');
  const timePart = s.substring(11, 16);
  return `${datePart} ${timePart}`;
}
