/**
 * EXIF / PTP 拍摄参数的格式化（纯逻辑，无 Kit 依赖）。
 *
 * 单独拆出来是为了能在主机侧 Local Test 里覆盖：光圈、快门、ISO、焦距、日期
 * 都有「同一语义多种写法」的坑（分数串 / 小数 / 带单位前缀），格式错了会直接
 * 印到导出的照片上。
 *
 * 两类入口都要兼容：
 * - 数值入口（`apertureText` / `shutterText` …）：`utils/ExifReader` 按 TIFF 结构读出的
 *   原始数值，边框的参数行正常走这条；
 * - 字符串入口（`formatAperture` / `formatShutter` …）：非 JPEG（HEIF 等）退回
 *   `ImageSource.getImageProperty` 时拿到的是 libexif 的展示串 —— 光圈 `f/2.8`、
 *   快门 `1/400` / `0.5`、焦距 `50.0 mm`、ISO `100`。**这些串以前是按裸数字解析的，
 *   于是 `f/2.8` 被当成「f 除以 2.8」读成空值，光圈整项消失**（2026-12-11 核对
 *   OpenHarmony `exif_metadata.cpp`：`GetValue` 直接返回 `exif_entry_get_value` 的结果）。
 */

/** 一张照片的拍摄参数。字符串字段可直接上屏，数值字段给等效焦距换算与位置用。 */
export class ShootingInfo {
  /** 厂商（EXIF Make），例如 `NIKON CORPORATION`；有些机型不写。 */
  make: string = '';
  model: string = '';
  lensModel: string = '';
  focal: string = '';
  aperture: string = '';
  shutter: string = '';
  iso: string = '';
  dateTime: string = '';

  /** 实际焦距（mm）；0 = 未知。 */
  focalMm: number = 0;
  /** EXIF `FocalLengthIn35mmFilm`（mm）；0 = 没写。 */
  focal35Mm: number = 0;
  /** 焦平面分辨率推出来的传感器宽度（mm）；0 = 推不出来。 */
  sensorWidthMm: number = 0;
  /** 照片像素尺寸；0 = 未知。 */
  imageWidth: number = 0;
  imageHeight: number = 0;
  /** 有没有 GPS 坐标；为 false 时经纬度无意义。 */
  hasGps: boolean = false;
  latitude: number = 0;
  longitude: number = 0;

  hasAny(): boolean {
    return this.focal !== '' || this.aperture !== '' || this.shutter !== '' || this.iso !== '';
  }

  /** 一行参数：50mm f/1.8 1/1600s ISO 64；缺项自动跳过。 */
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

/** 纯分数串：`18/10`、`1/1600`（前后允许空白）。 */
const PURE_FRACTION = /^\s*(-?\d+(?:\.\d+)?)\s*\/\s*(-?\d+(?:\.\d+)?)\s*$/;
/** 快门常见的「分数 + 单位」写法：`1/400`、`1/400 sec.`、`1/400s`。 */
const SHUTTER_FRACTION = /^\s*(\d+)\s*\/\s*(\d+)\s*(?:sec\.?|s|秒)?\s*$/i;
/** 串里的第一个数字。 */
const FIRST_NUMBER = /-?\d+(?:\.\d+)?/;
/** EXIF 日期：`2026:01:10 15:56:00`（也接受横线与 T 分隔）。 */
const EXIF_DATE = /^(\d{4})[:\-](\d{2})[:\-](\d{2})[ T](\d{2}):(\d{2})/;

/**
 * 任意写法 → 数值：`18/10`、`1.8`、`f/2.8`、`50.0 mm`、`F2.8`；解析失败返回 0。
 *
 * 只有**纯**分数才按分数算；`f/2.8` 这种带前缀的取第一个数字。
 */
export function toNumber(raw: string): number {
  const s = raw.trim();
  if (s === '') {
    return 0;
  }
  const frac = s.match(PURE_FRACTION);
  if (frac !== null) {
    const n = parseFloat(frac[1]);
    const d = parseFloat(frac[2]);
    if (!isNaN(n) && !isNaN(d) && d !== 0) {
      return n / d;
    }
    return 0;
  }
  const num = s.match(FIRST_NUMBER);
  if (num === null) {
    return 0;
  }
  const v = parseFloat(num[0]);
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

/** 光圈 f 值 → `f/2.8`。 */
export function apertureText(fNumber: number): string {
  if (!(fNumber > 0)) {
    return '';
  }
  return `f/${trimDecimal(fNumber, 1)}`;
}

/**
 * 快门秒数 → 相机肩屏的读法：`1/1600s`、`0.5s`、`2s`、`1.6s`。
 *
 * 小于 0.3 秒换算成 1/N（1/3 以上用小数更接近相机写法，0.4s 写成 1/3s 会误导）。
 */
export function shutterText(seconds: number): string {
  if (!(seconds > 0)) {
    return '';
  }
  if (seconds < 0.3) {
    return `1/${Math.round(1 / seconds)}s`;
  }
  return `${trimDecimal(seconds, 1)}s`;
}

/** ISO 数值 → `ISO 64`。 */
export function isoText(iso: number): string {
  if (!(iso > 0)) {
    return '';
  }
  return `ISO ${Math.round(iso)}`;
}

/** 焦距（mm）→ `50mm`、`24.5mm`。 */
export function focalText(mm: number): string {
  if (!(mm > 0)) {
    return '';
  }
  return `${trimDecimal(mm, 1)}mm`;
}

export function formatAperture(raw: string): string {
  return apertureText(toNumber(raw));
}

/**
 * 快门：`1/1600`、`1/1600 sec.`（分数串，约分后保留）与 `0.005`、`4 sec.`（秒）都支持。
 */
export function formatShutter(raw: string): string {
  const s = raw.trim();
  if (s === '') {
    return '';
  }
  const frac = s.match(SHUTTER_FRACTION);
  if (frac !== null) {
    const n = parseInt(frac[1], 10);
    const d = parseInt(frac[2], 10);
    if (isNaN(n) || isNaN(d) || d === 0) {
      return '';
    }
    return shutterText(n / d);
  }
  return shutterText(toNumber(s));
}

export function formatIso(raw: string): string {
  const num = raw.match(FIRST_NUMBER);
  if (num === null) {
    return '';
  }
  return isoText(parseFloat(num[0]));
}

export function formatFocal(raw: string): string {
  return focalText(toNumber(raw));
}

/** `2026:01:10 15:56:00` → `2026-01-10 15:56`；不是日期串返回空串。 */
export function formatExifDate(raw: string): string {
  const m = raw.trim().match(EXIF_DATE);
  if (m === null) {
    return '';
  }
  return `${m[1]}-${m[2]}-${m[3]} ${m[4]}:${m[5]}`;
}

/**
 * libexif 的 GPS 度分秒串 → 十进制度。
 *
 * `getImageProperty(GPS_LATITUDE)` 返回 `53/1, 22/1, 5826/100`（也见过 `53, 22, 58.26`），
 * 解析失败返回 NaN，调用方自己判断。
 */
export function parseDmsText(raw: string): number {
  const parts = raw.split(/[,;]/);
  if (parts.length < 3) {
    return NaN;
  }
  const d = toNumber(parts[0]);
  const m = toNumber(parts[1]);
  const s = toNumber(parts[2]);
  if (!Number.isFinite(d) || !Number.isFinite(m) || !Number.isFinite(s)) {
    return NaN;
  }
  return d + m / 60 + s / 3600;
}
