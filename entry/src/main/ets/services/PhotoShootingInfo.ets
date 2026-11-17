/**
 * 从相机原图 EXIF 里读「拍摄参数」，供边框说明文字使用。
 *
 * 为什么不用 `PhotoEntry`：PTP 元数据里只有文件名、大小、尺寸与拍摄时间，
 * 光圈 / 快门 / ISO / 焦距只存在于 JPEG 的 EXIF 里。这里复用预览器已经取到并
 * 缓存的原始字节（`CameraService.getOriginalBytes`），只在主线程做几十 KB 的
 * 元数据读取，不重新解码整张图。
 *
 * 每个 tag 单独 try：相机型号、镜头不同，某些机型确实缺 FNumber / ISO，
 * 一个读不到不能让整行参数消失。纯格式化逻辑在 `utils/PhotoExifText`。
 */
import { image } from '@kit.ImageKit';
import {
  ShootingInfo,
  formatAperture,
  formatExifDate,
  formatFocal,
  formatIso,
  formatShutter
} from '../utils/PhotoExifText';

export class PhotoShootingInfo {
  /**
   * 读取 EXIF。数据不可解析时返回空对象（调用方用 PTP 的拍摄时间兜底）。
   */
  static async read(bytes: Uint8Array): Promise<ShootingInfo> {
    const info = new ShootingInfo();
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
      const dateTime = await PhotoShootingInfo.prop(src, image.PropertyKey.DATE_TIME_ORIGINAL);

      info.aperture = formatAperture(fNumber);
      info.shutter = formatShutter(exposure);
      info.iso = formatIso(iso);
      info.focal = formatFocal(focal);
      info.dateTime = formatExifDate(dateTime);
    } catch (_e) {
      // 非 JPEG / 元数据损坏：返回空参数，边框只显示机型与日期。
    } finally {
      if (src !== null) {
        try {
          src.release();
        } catch (_e) {
          // ignore
        }
      }
    }
    return info;
  }

  private static async prop(src: image.ImageSource, key: image.PropertyKey): Promise<string> {
    try {
      return await src.getImageProperty(key);
    } catch (_e) {
      return '';
    }
  }
}
