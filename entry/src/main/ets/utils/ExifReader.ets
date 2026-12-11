/**
 * JPEG EXIF 字节级解析（纯逻辑，无 Kit 依赖）。
 *
 * 为什么不用 `ImageSource.getImageProperty`：那个接口返回的是 libexif 给人看的
 * 字符串 —— 光圈 `f/2.8`、快门 `1/400`、焦距 `50.0 mm`、GPS `23/1, 8/1, 0/1`，
 * 各字段格式不统一（2026-12-11 按 OpenHarmony `exif_metadata.cpp` 核对：
 * `ExifMetadata::GetValue` 直接调 `exif_entry_get_value`），而且拿不到边框要用的
 * 等效焦距、焦平面分辨率、镜头型号、GPS 十进制坐标。这里按 TIFF 结构直接读原始
 * 数值，所有字段都是 number / 短字符串，主机侧 Local Test 用真实相机样片就能覆盖。
 *
 * 解析只走 JPEG 的段头，不碰像素：APP1 里的 MakerNote 再大也是按偏移跳过。
 * 非 JPEG（HEIF 等）没有 APP1，返回 `found = false`，调用方退回 ImageSource。
 */

/** GPS 坐标（十进制度）。 */
export class ExifGps {
  /** 有没有有效的经纬度（只有 GPSVersionID 不算）。 */
  hasFix: boolean = false;
  latitude: number = 0;
  longitude: number = 0;
  /** 海拔（米）；没有写 0。 */
  altitude: number = 0;
}

/** 一张照片的 EXIF 原始值。缺失的数值字段一律是 0，字符串是空串。 */
export class ExifData {
  /** 找到了 APP1 Exif 段并且 TIFF 头合法。 */
  found: boolean = false;
  make: string = '';
  model: string = '';
  lensMake: string = '';
  lensModel: string = '';
  /** `DateTimeOriginal` 原始串（`2026:01:10 15:56:00`）。 */
  dateTimeOriginal: string = '';
  /** 曝光时间（秒）。 */
  exposureTime: number = 0;
  /** 光圈 f 值。 */
  fNumber: number = 0;
  iso: number = 0;
  /** 实际焦距（mm）。 */
  focalLength: number = 0;
  /** EXIF 自带的 35mm 等效焦距（`FocalLengthIn35mmFilm`，mm）；没写就是 0。 */
  focalLength35: number = 0;
  /** 焦平面水平分辨率（每 `focalPlaneResUnit` 的像素数）。 */
  focalPlaneXRes: number = 0;
  /** 焦平面分辨率单位：2 = 英寸，3 = 厘米，4 = 毫米。 */
  focalPlaneResUnit: number = 0;
  /** EXIF 里的 PixelXDimension / PixelYDimension。 */
  pixelX: number = 0;
  pixelY: number = 0;
  /** JPEG 帧头（SOF）里的真实像素尺寸；比 PixelXDimension 更可信（修图软件会漏写后者）。 */
  imageWidth: number = 0;
  imageHeight: number = 0;
  gps: ExifGps = new ExifGps();
}

// ---- IFD0 ----
const TAG_MAKE = 0x010F;
const TAG_MODEL = 0x0110;
const TAG_DATE_TIME = 0x0132;
const TAG_EXIF_IFD = 0x8769;
const TAG_GPS_IFD = 0x8825;
// ---- Exif IFD ----
const TAG_EXPOSURE_TIME = 0x829A;
const TAG_F_NUMBER = 0x829D;
const TAG_ISO = 0x8827; // PhotographicSensitivity / ISOSpeedRatings
const TAG_STANDARD_OUTPUT_SENSITIVITY = 0x8831;
const TAG_RECOMMENDED_EXPOSURE_INDEX = 0x8832;
const TAG_ISO_SPEED = 0x8833;
const TAG_DATE_TIME_ORIGINAL = 0x9003;
const TAG_DATE_TIME_DIGITIZED = 0x9004;
const TAG_FOCAL_LENGTH = 0x920A;
const TAG_PIXEL_X = 0xA002;
const TAG_PIXEL_Y = 0xA003;
const TAG_FOCAL_PLANE_X_RES = 0xA20E;
const TAG_FOCAL_PLANE_RES_UNIT = 0xA210;
const TAG_FOCAL_LENGTH_35 = 0xA405;
const TAG_LENS_MAKE = 0xA433;
const TAG_LENS_MODEL = 0xA434;
// ---- GPS IFD ----
const TAG_GPS_LAT_REF = 0x0001;
const TAG_GPS_LAT = 0x0002;
const TAG_GPS_LON_REF = 0x0003;
const TAG_GPS_LON = 0x0004;
const TAG_GPS_ALT_REF = 0x0005;
const TAG_GPS_ALT = 0x0006;

/** TIFF 字段类型 → 单个分量的字节数。 */
const TYPE_SIZE: number[] = [0, 1, 1, 2, 4, 8, 1, 1, 2, 4, 8, 4, 8];
const TYPE_BYTE = 1;
const TYPE_ASCII = 2;
const TYPE_SHORT = 3;
const TYPE_LONG = 4;
const TYPE_RATIONAL = 5;
const TYPE_SBYTE = 6;
const TYPE_UNDEFINED = 7;
const TYPE_SSHORT = 8;
const TYPE_SLONG = 9;
const TYPE_SRATIONAL = 10;

/** 一个 IFD 条目的定位信息。 */
class ExifEntry {
  /** 条目在文件里的起点。 */
  at: number = 0;
  type: number = 0;
  count: number = 0;
  /** 值数据的起点（≤4 字节时就在条目里，否则是 TIFF 内的偏移）。 */
  valueAt: number = 0;
}

/** 一次解析过程的上下文：TIFF 头位置、字节序与数据边界。 */
class Tiff {
  data: Uint8Array;
  /** TIFF 头在 `data` 里的起点。 */
  base: number = 0;
  /** TIFF 数据的终点（不含）。 */
  end: number = 0;
  little: boolean = true;

  constructor(data: Uint8Array, base: number, end: number, little: boolean) {
    this.data = data;
    this.base = base;
    this.end = end;
    this.little = little;
  }

  u16(pos: number): number {
    if (pos < this.base || pos + 2 > this.end) {
      return 0;
    }
    return this.little
      ? this.data[pos] | (this.data[pos + 1] << 8)
      : (this.data[pos] << 8) | this.data[pos + 1];
  }

  u32(pos: number): number {
    if (pos < this.base || pos + 4 > this.end) {
      return 0;
    }
    return this.little
      ? this.data[pos] | (this.data[pos + 1] << 8) | (this.data[pos + 2] << 16) +
        this.data[pos + 3] * 0x1000000
      : this.data[pos] * 0x1000000 +
        ((this.data[pos + 1] << 16) | (this.data[pos + 2] << 8) | this.data[pos + 3]);
  }

  s16(pos: number): number {
    const v = this.u16(pos);
    return v >= 0x8000 ? v - 0x10000 : v;
  }

  s32(pos: number): number {
    const v = this.u32(pos);
    return v >= 0x80000000 ? v - 0x100000000 : v;
  }

  /** 读条目里第 `index` 个数值分量；类型不支持或越界返回 0。 */
  number(entry: ExifEntry, index: number): number {
    const size = TYPE_SIZE[entry.type] !== undefined ? TYPE_SIZE[entry.type] : 0;
    if (size === 0 || index < 0 || index >= entry.count) {
      return 0;
    }
    const pos = entry.valueAt + index * size;
    if (pos < this.base || pos + size > this.end) {
      return 0;
    }
    switch (entry.type) {
      case TYPE_BYTE:
      case TYPE_UNDEFINED:
        return this.data[pos];
      case TYPE_SHORT:
        return this.u16(pos);
      case TYPE_LONG:
        return this.u32(pos);
      case TYPE_RATIONAL: {
        const n = this.u32(pos);
        const d = this.u32(pos + 4);
        return d === 0 ? 0 : n / d;
      }
      case TYPE_SBYTE: {
        const v = this.data[pos];
        return v >= 0x80 ? v - 0x100 : v;
      }
      case TYPE_SSHORT:
        return this.s16(pos);
      case TYPE_SLONG:
        return this.s32(pos);
      case TYPE_SRATIONAL: {
        const n = this.s32(pos);
        const d = this.s32(pos + 4);
        return d === 0 ? 0 : n / d;
      }
      default:
        return 0;
    }
  }

  /** 条目的第一个数值分量。 */
  value(entry: ExifEntry): number {
    return this.number(entry, 0);
  }

  /** 读 ASCII / UNDEFINED 字符串：去掉结尾的 NUL 与空白。 */
  text(entry: ExifEntry): string {
    if (entry.type !== TYPE_ASCII && entry.type !== TYPE_UNDEFINED) {
      return '';
    }
    if (entry.valueAt < this.base || entry.valueAt >= this.end) {
      return '';
    }
    const stop = Math.min(this.end, entry.valueAt + Math.max(0, entry.count));
    return decodeUtf8(this.data, entry.valueAt, stop).replace(/\0/g, '').trim();
  }
}

/** 最小 UTF-8 解码：非法字节直接跳过，不抛异常。 */
function decodeUtf8(data: Uint8Array, start: number, end: number): string {
  let out = '';
  let i = start;
  while (i < end) {
    const b = data[i];
    if (b < 0x80) {
      out += String.fromCharCode(b);
      i += 1;
    } else if (b >= 0xC2 && b <= 0xDF && i + 1 < end) {
      out += String.fromCharCode(((b & 0x1F) << 6) | (data[i + 1] & 0x3F));
      i += 2;
    } else if (b >= 0xE0 && b <= 0xEF && i + 2 < end) {
      out += String.fromCharCode(((b & 0x0F) << 12) | ((data[i + 1] & 0x3F) << 6) |
        (data[i + 2] & 0x3F));
      i += 3;
    } else if (b >= 0xF0 && b <= 0xF4 && i + 3 < end) {
      const cp = ((b & 0x07) << 18) | ((data[i + 1] & 0x3F) << 12) |
        ((data[i + 2] & 0x3F) << 6) | (data[i + 3] & 0x3F);
      out += cp >= 0x10000 ? String.fromCodePoint(cp) : String.fromCharCode(cp);
      i += 4;
    } else {
      i += 1;
    }
  }
  return out;
}

/** 读一个 IFD 的全部条目（越界截断）。 */
function readEntries(tiff: Tiff, ifdAt: number): ExifEntry[] {
  const out: ExifEntry[] = [];
  if (ifdAt < tiff.base || ifdAt + 2 > tiff.end) {
    return out;
  }
  const count = Math.min(tiff.u16(ifdAt), 1024);
  for (let i = 0; i < count; i++) {
    const at = ifdAt + 2 + i * 12;
    if (at + 12 > tiff.end) {
      break;
    }
    const entry = new ExifEntry();
    entry.at = at;
    entry.type = tiff.u16(at + 2);
    entry.count = tiff.u32(at + 4);
    const size = (TYPE_SIZE[entry.type] !== undefined ? TYPE_SIZE[entry.type] : 0) * entry.count;
    entry.valueAt = size <= 4 ? at + 8 : tiff.base + tiff.u32(at + 8);
    out.push(entry);
  }
  return out;
}

/** 度分秒（3 个 RATIONAL）→ 十进制度。 */
function dms(tiff: Tiff, entry: ExifEntry | null): number {
  if (entry === null || entry.count < 3) {
    return NaN;
  }
  const d = tiff.number(entry, 0);
  const m = tiff.number(entry, 1);
  const s = tiff.number(entry, 2);
  if (!Number.isFinite(d) || !Number.isFinite(m) || !Number.isFinite(s)) {
    return NaN;
  }
  return d + m / 60 + s / 3600;
}

export class ExifReader {
  /**
   * 解析一张 JPEG 的 EXIF。失败（非 JPEG、段损坏、没有 EXIF）时 `found = false`。
   */
  static parse(jpeg: Uint8Array): ExifData {
    const out = new ExifData();
    if (jpeg.length < 4 || jpeg[0] !== 0xFF || jpeg[1] !== 0xD8) {
      return out;
    }
    let pos = 2;
    let tiffAt = -1;
    let tiffEnd = -1;
    while (pos + 4 <= jpeg.length) {
      if (jpeg[pos] !== 0xFF) {
        pos++;
        continue;
      }
      const marker = jpeg[pos + 1];
      // SOI、TEM、RSTn 没有长度字段
      if (marker === 0xD8 || marker === 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
        pos += 2;
        continue;
      }
      // 压缩数据开始 / 图像结束：后面没有段头了
      if (marker === 0xDA || marker === 0xD9) {
        break;
      }
      const len = (jpeg[pos + 2] << 8) | jpeg[pos + 3];
      if (len < 2 || pos + 2 + len > jpeg.length) {
        break;
      }
      if (marker === 0xE1 && tiffAt < 0 && len >= 8 &&
        jpeg[pos + 4] === 0x45 && jpeg[pos + 5] === 0x78 &&
        jpeg[pos + 6] === 0x69 && jpeg[pos + 7] === 0x66 &&
        jpeg[pos + 8] === 0x00 && jpeg[pos + 9] === 0x00) {
        tiffAt = pos + 10;
        tiffEnd = pos + 2 + len;
      }
      // SOF0–SOF15（排除 DHT / JPG / DAC）：帧头里是真实像素尺寸
      if (marker >= 0xC0 && marker <= 0xCF && marker !== 0xC4 && marker !== 0xC8 &&
        marker !== 0xCC && len >= 7 && out.imageWidth === 0) {
        out.imageHeight = (jpeg[pos + 5] << 8) | jpeg[pos + 6];
        out.imageWidth = (jpeg[pos + 7] << 8) | jpeg[pos + 8];
      }
      pos += 2 + len;
    }
    if (tiffAt < 0 || tiffEnd - tiffAt < 8) {
      return out;
    }
    const little = jpeg[tiffAt] === 0x49 && jpeg[tiffAt + 1] === 0x49;
    const big = jpeg[tiffAt] === 0x4D && jpeg[tiffAt + 1] === 0x4D;
    if (!little && !big) {
      return out;
    }
    const tiff = new Tiff(jpeg, tiffAt, tiffEnd, little);
    if (tiff.u16(tiffAt + 2) !== 42) {
      return out;
    }
    const ifd0At = tiffAt + tiff.u32(tiffAt + 4);
    const ifd0 = readEntries(tiff, ifd0At);
    if (ifd0.length === 0) {
      return out;
    }
    out.found = true;

    let exifIfdAt = -1;
    let gpsIfdAt = -1;
    for (let i = 0; i < ifd0.length; i++) {
      const entry = ifd0[i];
      const tag = tiff.u16(entry.at);
      switch (tag) {
        case TAG_MAKE:
          out.make = tiff.text(entry);
          break;
        case TAG_MODEL:
          out.model = tiff.text(entry);
          break;
        case TAG_DATE_TIME:
          if (out.dateTimeOriginal === '') {
            out.dateTimeOriginal = tiff.text(entry);
          }
          break;
        case TAG_EXIF_IFD:
          exifIfdAt = tiffAt + tiff.value(entry);
          break;
        case TAG_GPS_IFD:
          gpsIfdAt = tiffAt + tiff.value(entry);
          break;
        default:
          break;
      }
    }

    if (exifIfdAt >= tiffAt) {
      const sub = readEntries(tiff, exifIfdAt);
      let iso = 0;
      for (let i = 0; i < sub.length; i++) {
        const entry = sub[i];
        const tag = tiff.u16(entry.at);
        switch (tag) {
          case TAG_EXPOSURE_TIME:
            out.exposureTime = tiff.value(entry);
            break;
          case TAG_F_NUMBER:
            out.fNumber = tiff.value(entry);
            break;
          case TAG_ISO:
            iso = tiff.value(entry);
            break;
          case TAG_STANDARD_OUTPUT_SENSITIVITY:
            if (iso <= 0) {
              iso = tiff.value(entry);
            }
            break;
          case TAG_RECOMMENDED_EXPOSURE_INDEX:
            if (iso <= 0) {
              iso = tiff.value(entry);
            }
            break;
          case TAG_ISO_SPEED:
            if (iso <= 0) {
              iso = tiff.value(entry);
            }
            break;
          case TAG_DATE_TIME_ORIGINAL:
            out.dateTimeOriginal = tiff.text(entry);
            break;
          case TAG_DATE_TIME_DIGITIZED:
            if (out.dateTimeOriginal === '') {
              out.dateTimeOriginal = tiff.text(entry);
            }
            break;
          case TAG_FOCAL_LENGTH:
            out.focalLength = tiff.value(entry);
            break;
          case TAG_PIXEL_X:
            out.pixelX = tiff.value(entry);
            break;
          case TAG_PIXEL_Y:
            out.pixelY = tiff.value(entry);
            break;
          case TAG_FOCAL_PLANE_X_RES:
            out.focalPlaneXRes = tiff.value(entry);
            break;
          case TAG_FOCAL_PLANE_RES_UNIT:
            out.focalPlaneResUnit = tiff.value(entry);
            break;
          case TAG_FOCAL_LENGTH_35:
            out.focalLength35 = tiff.value(entry);
            break;
          case TAG_LENS_MAKE:
            out.lensMake = tiff.text(entry);
            break;
          case TAG_LENS_MODEL:
            out.lensModel = tiff.text(entry);
            break;
          default:
            break;
        }
      }
      out.iso = iso;
    }

    if (gpsIfdAt >= tiffAt) {
      const gps = readEntries(tiff, gpsIfdAt);
      let latRef = '';
      let lonRef = '';
      let latEntry: ExifEntry | null = null;
      let lonEntry: ExifEntry | null = null;
      let altRef = 0;
      let alt = 0;
      for (let i = 0; i < gps.length; i++) {
        const entry = gps[i];
        const tag = tiff.u16(entry.at);
        switch (tag) {
          case TAG_GPS_LAT_REF:
            latRef = tiff.text(entry).toUpperCase();
            break;
          case TAG_GPS_LAT:
            latEntry = entry;
            break;
          case TAG_GPS_LON_REF:
            lonRef = tiff.text(entry).toUpperCase();
            break;
          case TAG_GPS_LON:
            lonEntry = entry;
            break;
          case TAG_GPS_ALT_REF:
            altRef = tiff.value(entry);
            break;
          case TAG_GPS_ALT:
            alt = tiff.value(entry);
            break;
          default:
            break;
        }
      }
      const lat = dms(tiff, latEntry);
      const lon = dms(tiff, lonEntry);
      const latOk = Number.isFinite(lat) && Math.abs(lat) <= 90 && (latRef === 'N' || latRef === 'S');
      const lonOk = Number.isFinite(lon) && Math.abs(lon) <= 180 && (lonRef === 'E' || lonRef === 'W');
      if (latOk && lonOk) {
        out.gps.hasFix = true;
        out.gps.latitude = latRef === 'S' ? -lat : lat;
        out.gps.longitude = lonRef === 'W' ? -lon : lon;
        out.gps.altitude = altRef === 1 ? -alt : alt;
      }
    }
    return out;
  }

  /**
   * 由焦平面分辨率推传感器宽度（mm）。
   *
   * `像素宽 × 单位毫米 / 焦平面水平分辨率`。修过图（缩过尺寸）的照片算出来会偏小，
   * 所以它只作为「机型表和 EXIF 等效焦距都没有」时的兜底，调用方要对结果做合理性判断。
   */
  static sensorWidthMm(exif: ExifData): number {
    const width = exif.imageWidth > 0 ? exif.imageWidth : exif.pixelX;
    if (width <= 0 || exif.focalPlaneXRes <= 0) {
      return 0;
    }
    let unitMm = 0;
    if (exif.focalPlaneResUnit === 2) {
      unitMm = 25.4;
    } else if (exif.focalPlaneResUnit === 3) {
      unitMm = 10;
    } else if (exif.focalPlaneResUnit === 4) {
      unitMm = 1;
    }
    if (unitMm <= 0) {
      return 0;
    }
    return width * unitMm / exif.focalPlaneXRes;
  }
}
