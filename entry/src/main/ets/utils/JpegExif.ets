/**
 * JPEG EXIF 搬运：把原图的 APP1/EXIF 段插入到边框合成后的 JPEG 里。
 *
 * 边框是 OffscreenCanvas 重新画的，ImagePacker 编码时不会带原图 EXIF。
 * 系统相册靠 EXIF 识别机型 / 拍摄时间 / 曝光 / GPS，所以保存前要把原图的
 * APP1 段搬过来，并把方向改成 Normal、宽高改成边框画布尺寸：
 *
 * - 原图可能带 Orientation=6/8，边框像素本身已经是正的；直接复制会让
 *   系统图库再转 90°，必须改回 TOP_LEFT(1)。
 * - ImageWidth / ImageLength / PixelXDimension / PixelYDimension 必须与
 *   边框画布一致，否则部分图库会按原图尺寸显示或裁切。
 *
 * 这里只做字节级搬运，不依赖 ImageSource 的 EXIF 写接口（边框 JPEG 本身
 * 没有 EXIF，writeImageMetadata 会直接报不支持）。
 */
export class JpegExif {
  private static readonly ORIENTATION_TAG = 0x0112;
  private static readonly IMAGE_WIDTH_TAG = 0x0100;
  private static readonly IMAGE_LENGTH_TAG = 0x0101;
  private static readonly EXIF_IFD_TAG = 0x8769;
  private static readonly PIXEL_X_TAG = 0xA002;
  private static readonly PIXEL_Y_TAG = 0xA003;

  /**
   * 把 original 的 EXIF 搬进 border。
   *
   * @returns 新 JPEG 字节；原图没有 APP1 时原样返回 border。
   */
  static inject(border: ArrayBuffer, original: Uint8Array,
    width: number, height: number): ArrayBuffer {
    const segment = JpegExif.findExifSegment(original);
    if (segment === null || segment.length <= 6) {
      return border;
    }
    const patched = segment.slice();
    JpegExif.patchSegment(patched, width, height);
    const out = JpegExif.insertSegment(new Uint8Array(border), patched);
    return out.buffer;
  }

  /** 找原图里的 APP1 Exif 段（包含 FF E1 与长度字段）。 */
  static findExifSegment(jpeg: Uint8Array): Uint8Array | null {
    if (jpeg.length < 4 || jpeg[0] !== 0xFF || jpeg[1] !== 0xD8) {
      return null;
    }
    let pos = 2;
    while (pos + 4 <= jpeg.length) {
      if (jpeg[pos] !== 0xFF) {
        pos++;
        continue;
      }
      const marker = jpeg[pos + 1];
      // SOI、TEM、RSTn 没有长度字段
      if (marker === 0xD8 || marker === 0x01 ||
          (marker >= 0xD0 && marker <= 0xD7)) {
        pos += 2;
        continue;
      }
      if (marker === 0xDA) {
        break;
      }
      const len = (jpeg[pos + 2] << 8) | jpeg[pos + 3];
      if (len < 2 || pos + 2 + len > jpeg.length) {
        break;
      }
      if (marker === 0xE1 && len >= 10 &&
          jpeg[pos + 4] === 0x45 && jpeg[pos + 5] === 0x78 &&
          jpeg[pos + 6] === 0x69 && jpeg[pos + 7] === 0x66 &&
          jpeg[pos + 8] === 0x00 && jpeg[pos + 9] === 0x00) {
        return jpeg.slice(pos, pos + 2 + len);
      }
      pos += 2 + len;
    }
    return null;
  }

  /** 在 SOI（以及紧随的 APP0）之后插入 EXIF 段。 */
  static insertSegment(border: Uint8Array, segment: Uint8Array): Uint8Array {
    if (segment.length > 0xFFFF || border.length < 2 ||
        border[0] !== 0xFF || border[1] !== 0xD8) {
      return border;
    }
    let insertAt = 2;
    // 常见顺序是 SOI APP0(JFIF) APP1(Exif)；把 EXIF 放在 APP0 后面。
    if (border.length >= 6 && border[2] === 0xFF && border[3] === 0xE0) {
      const len = (border[4] << 8) | border[5];
      if (len >= 2 && 4 + len <= border.length) {
        insertAt = 4 + len;
      }
    }
    const out = new Uint8Array(border.length + segment.length);
    out.set(border.subarray(0, insertAt), 0);
    out.set(segment, insertAt);
    out.set(border.subarray(insertAt), insertAt + segment.length);
    return out;
  }

  /** 修改 APP1 段里的方向与像素尺寸；其它 EXIF 字段原样保留。 */
  static patchSegment(segment: Uint8Array, width: number, height: number): void {
    if (segment.length < 18 || segment[0] !== 0xFF || segment[1] !== 0xE1) {
      return;
    }
    const tiff = 10; // FF E1 + len(2) + "Exif\0\0"
    const little = segment[tiff] === 0x49 && segment[tiff + 1] === 0x49;
    const big = segment[tiff] === 0x4D && segment[tiff + 1] === 0x4D;
    if (!little && !big) {
      return;
    }
    if (JpegExif.u16(segment, tiff + 2, little) !== 42) {
      return;
    }
    const ifd0 = tiff + JpegExif.u32(segment, tiff + 4, little);
    if (ifd0 + 2 > segment.length) {
      return;
    }
    const count = JpegExif.u16(segment, ifd0, little);
    let exifIfd = -1;
    for (let i = 0; i < count; i++) {
      const entry = ifd0 + 2 + i * 12;
      if (entry + 12 > segment.length) {
        break;
      }
      const tag = JpegExif.u16(segment, entry, little);
      const type = JpegExif.u16(segment, entry + 2, little);
      const n = JpegExif.u32(segment, entry + 4, little);
      if (n !== 1) {
        if (tag === JpegExif.EXIF_IFD_TAG && type === 4) {
          exifIfd = tiff + JpegExif.u32(segment, entry + 8, little);
        }
        continue;
      }
      if (tag === JpegExif.ORIENTATION_TAG) {
        JpegExif.writeShortValue(segment, entry, type, 1, little);
      } else if (tag === JpegExif.IMAGE_WIDTH_TAG) {
        JpegExif.writeShortValue(segment, entry, type, width, little);
      } else if (tag === JpegExif.IMAGE_LENGTH_TAG) {
        JpegExif.writeShortValue(segment, entry, type, height, little);
      } else if (tag === JpegExif.EXIF_IFD_TAG && type === 4) {
        exifIfd = tiff + JpegExif.u32(segment, entry + 8, little);
      }
    }
    if (exifIfd >= 0 && exifIfd + 2 <= segment.length) {
      const subCount = JpegExif.u16(segment, exifIfd, little);
      for (let i = 0; i < subCount; i++) {
        const entry = exifIfd + 2 + i * 12;
        if (entry + 12 > segment.length) {
          break;
        }
        const tag = JpegExif.u16(segment, entry, little);
        if (tag !== JpegExif.PIXEL_X_TAG && tag !== JpegExif.PIXEL_Y_TAG) {
          continue;
        }
        const type = JpegExif.u16(segment, entry + 2, little);
        const n = JpegExif.u32(segment, entry + 4, little);
        if (n !== 1) {
          continue;
        }
        JpegExif.writeShortValue(segment, entry, type,
          tag === JpegExif.PIXEL_X_TAG ? width : height, little);
      }
    }
  }

  /** 把 1 个数值写进 IFD entry 的 value/offset 字段（type 3/4）。 */
  private static writeShortValue(data: Uint8Array, entry: number,
    type: number, value: number, little: boolean): void {
    if (type === 3) {
      if (value < 0 || value > 0xFFFF) {
        return;
      }
      JpegExif.setU16(data, entry + 8, value, little);
      JpegExif.setU16(data, entry + 10, 0, little);
    } else if (type === 4) {
      JpegExif.setU32(data, entry + 8, value, little);
    }
  }

  private static u16(data: Uint8Array, pos: number, little: boolean): number {
    return little
      ? data[pos] | (data[pos + 1] << 8)
      : (data[pos] << 8) | data[pos + 1];
  }

  private static u32(data: Uint8Array, pos: number, little: boolean): number {
    return little
      ? (data[pos] | (data[pos + 1] << 8) | (data[pos + 2] << 16)) +
        data[pos + 3] * 0x1000000
      : data[pos] * 0x1000000 +
        ((data[pos + 1] << 16) | (data[pos + 2] << 8) | data[pos + 3]);
  }

  private static setU16(data: Uint8Array, pos: number, value: number, little: boolean): void {
    if (little) {
      data[pos] = value & 0xFF;
      data[pos + 1] = (value >>> 8) & 0xFF;
    } else {
      data[pos] = (value >>> 8) & 0xFF;
      data[pos + 1] = value & 0xFF;
    }
  }

  private static setU32(data: Uint8Array, pos: number, value: number, little: boolean): void {
    if (little) {
      data[pos] = value & 0xFF;
      data[pos + 1] = (value >>> 8) & 0xFF;
      data[pos + 2] = (value >>> 16) & 0xFF;
      data[pos + 3] = (value >>> 24) & 0xFF;
    } else {
      data[pos] = (value >>> 24) & 0xFF;
      data[pos + 1] = (value >>> 16) & 0xFF;
      data[pos + 2] = (value >>> 8) & 0xFF;
      data[pos + 3] = value & 0xFF;
    }
  }
}
