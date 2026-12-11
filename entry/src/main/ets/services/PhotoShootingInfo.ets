/**
 * 从相机原图 EXIF 里读「拍摄参数」，供边框说明文字使用。
 *
 * 为什么不用 `PhotoEntry`：PTP 元数据里只有文件名、大小、尺寸与拍摄时间，
 * 光圈 / 快门 / ISO / 焦距 / GPS 只存在于 JPEG 的 EXIF 里。这里复用预览器已经取到并
 * 缓存的原始字节（`CameraService.getOriginalBytes`），只在主线程读几 KB 的段头，
 * 不重新解码整张图。
 *
 * **JPEG 走 `utils/ExifReader` 的字节级解析**（数值精确、字段齐全，主机侧能用真实
 * 样片做单测）；非 JPEG（HEIF 等没有 APP1 段）才退回 `ImageSource.getImageProperty`，
 * 并用能吃 libexif 展示串的格式化函数兜底。
 */
import { image } from '@kit.ImageKit';
import { ExifData, ExifReader } from '../utils/ExifReader';
import {
  ShootingInfo,
  apertureText,
  focalText,
  formatAperture,
  formatExifDate,
  formatFocal,
  formatIso,
  formatShutter,
  isoText,
  parseDmsText,
  shutterText,
  toNumber
} from '../utils/PhotoExifText';

export class PhotoShootingInfo {
  /**
   * 读取 EXIF。数据不可解析时返回空对象（调用方用 PTP 的拍摄时间兜底）。
   */
  static async read(bytes: Uint8Array): Promise<ShootingInfo> {
    const info = new ShootingInfo();
    const exif = ExifReader.parse(bytes);
    if (exif.found) {
      PhotoShootingInfo.fillFromExif(info, exif);
      return info;
    }
    await PhotoShootingInfo.readViaImageSource(info, bytes);
    return info;
  }

  /** 字节级解析结果 → 拍摄参数。超出物理范围的数值按缺失处理（坏 tag 不上屏）。 */
  private static fillFromExif(info: ShootingInfo, exif: ExifData): void {
    info.make = exif.make;
    info.model = exif.model;
    info.lensModel = exif.lensModel;
    info.focalMm = exif.focalLength > 0 && exif.focalLength < 5000 ? exif.focalLength : 0;
    info.focal35Mm = exif.focalLength35 > 0 && exif.focalLength35 < 5000 ? exif.focalLength35 : 0;
    info.sensorWidthMm = ExifReader.sensorWidthMm(exif);
    info.imageWidth = exif.imageWidth > 0 ? exif.imageWidth : exif.pixelX;
    info.imageHeight = exif.imageHeight > 0 ? exif.imageHeight : exif.pixelY;
    info.focal = focalText(info.focalMm);
    info.aperture = apertureText(exif.fNumber > 0 && exif.fNumber < 100 ? exif.fNumber : 0);
    info.shutter = shutterText(exif.exposureTime > 0 && exif.exposureTime < 10000 ? exif.exposureTime : 0);
    info.iso = isoText(exif.iso > 0 && exif.iso < 10000000 ? exif.iso : 0);
    info.dateTime = formatExifDate(exif.dateTimeOriginal);
    info.hasGps = exif.gps.hasFix;
    info.latitude = exif.gps.latitude;
    info.longitude = exif.gps.longitude;
  }

  /** 非 JPEG 的兜底：ImageSource 的属性串（libexif 展示格式）。 */
  private static async readViaImageSource(info: ShootingInfo, bytes: Uint8Array): Promise<void> {
    let src: image.ImageSource | null = null;
    try {
      const buf = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
      src = image.createImageSource(buf);
      info.make = (await PhotoShootingInfo.prop(src, image.PropertyKey.MAKE)).trim();
      info.model = (await PhotoShootingInfo.prop(src, image.PropertyKey.MODEL)).trim();
      const fNumber = await PhotoShootingInfo.prop(src, image.PropertyKey.F_NUMBER);
      const exposure = await PhotoShootingInfo.prop(src, image.PropertyKey.EXPOSURE_TIME);
      const iso = await PhotoShootingInfo.prop(src, image.PropertyKey.ISO_SPEED_RATINGS);
      const focal = await PhotoShootingInfo.prop(src, image.PropertyKey.FOCAL_LENGTH);
      const focal35 = await PhotoShootingInfo.prop(src, image.PropertyKey.FOCAL_LENGTH_IN_35_MM_FILM);
      const dateTime = await PhotoShootingInfo.prop(src, image.PropertyKey.DATE_TIME_ORIGINAL);

      info.aperture = formatAperture(fNumber);
      info.shutter = formatShutter(exposure);
      info.iso = formatIso(iso);
      info.focal = formatFocal(focal);
      info.dateTime = formatExifDate(dateTime);
      info.focalMm = toNumber(focal);
      info.focal35Mm = toNumber(focal35);

      const lat = parseDmsText(await PhotoShootingInfo.prop(src, image.PropertyKey.GPS_LATITUDE));
      const lon = parseDmsText(await PhotoShootingInfo.prop(src, image.PropertyKey.GPS_LONGITUDE));
      const latRef = (await PhotoShootingInfo.prop(src, image.PropertyKey.GPS_LATITUDE_REF)).trim().toUpperCase();
      const lonRef = (await PhotoShootingInfo.prop(src, image.PropertyKey.GPS_LONGITUDE_REF)).trim().toUpperCase();
      const latOk = Number.isFinite(lat) && Math.abs(lat) <= 90 && (latRef === 'N' || latRef === 'S');
      const lonOk = Number.isFinite(lon) && Math.abs(lon) <= 180 && (lonRef === 'E' || lonRef === 'W');
      if (latOk && lonOk) {
        info.hasGps = true;
        info.latitude = latRef === 'S' ? -lat : lat;
        info.longitude = lonRef === 'W' ? -lon : lon;
      }
    } catch (_e) {
      // 元数据损坏：保留已经读到的字段，缺的按空处理。
    } finally {
      if (src !== null) {
        try {
          src.release();
        } catch (_e) {
          // ignore
        }
      }
    }
  }

  private static async prop(src: image.ImageSource, key: image.PropertyKey): Promise<string> {
    try {
      return await src.getImageProperty(key);
    } catch (_e) {
      return '';
    }
  }
}
