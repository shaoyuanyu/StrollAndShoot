/**
 * 「原图 + 边框」两版照片的导出 / 分享。
 *
 * 边框版本不落盘，需要时由 `BorderWorkRenderer` 渲染。本服务负责：
 * - 下载按钮短按 / 长按：把原图、或原图 + 边框写进系统相册；
 * - 详情页「保存边框到相册」；
 * - 详情页分享原图 / 边框。
 *
 * 原图可能已经在系统相册（`file://media/...`），也可能还只在应用沙箱
 * （没先下载就直接加边框）。后者写进相册后要把记录的源换成相册 URI，并删掉
 * 应用本地那份，避免两处各存一份。
 */
import { common } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { CameraService } from './CameraService';
import { BorderWorkRenderer } from './BorderWorkRenderer';
import { parseBorderRecord } from '../model/BorderRecord';
import type { DownloadRecord } from '../model/PhotoEntry';

export class RecordSaveOutcome {
  ok: boolean = false;
  savedOriginal: boolean = false;
  savedBorder: boolean = false;
  cancelled: boolean = false;
  constructor(ok: boolean = false, savedOriginal: boolean = false,
    savedBorder: boolean = false, cancelled: boolean = false) {
    this.ok = ok;
    this.savedOriginal = savedOriginal;
    this.savedBorder = savedBorder;
    this.cancelled = cancelled;
  }
}

export class PhotoWorkService {
  private static lastSharePath: string = '';

  static hasBorder(record: DownloadRecord): boolean {
    return record.border !== undefined && record.border !== '';
  }

  /** 原图标题：与正常下载链路一致（相机名_原名）。 */
  static originalTitle(record: DownloadRecord): string {
    const base = PhotoWorkService.baseName(record.filename);
    const prefix = PhotoWorkService.sanitize(
      record.cameraModel !== undefined && record.cameraModel !== ''
        ? record.cameraModel : CameraService.getInstance().cameraName);
    return prefix !== '' ? `${prefix}_${base}` : base;
  }

  /** 边框成片标题：品牌机型 + 原名 + _border。 */
  static borderTitle(record: DownloadRecord): string {
    const base = PhotoWorkService.baseName(record.filename);
    let model = record.cameraModel !== undefined ? record.cameraModel : '';
    if (record.border !== undefined) {
      const saved = parseBorderRecord(record.border);
      if (saved !== null && saved.meta.model !== '') {
        model = saved.meta.model;
      }
    }
    const prefix = PhotoWorkService.sanitize(model);
    return prefix !== '' ? `${prefix}_${base}_border` : `${base}_border`;
  }

  /**
   * 按 includeBorder 把一条记录写进系统相册。
   *
   * - 原图还在应用本地：原图 + 边框一次确认框保存（或只存原图），成功后换成相册 URI；
   * - 原图已在相册：只处理边框，已有边框资产就覆盖，没有就走新建确认框；
   * - 没有边框：长按也只保存原图，不报错。
   */
  static async saveToGallery(key: string, includeBorder: boolean,
    context: common.UIAbilityContext): Promise<RecordSaveOutcome> {
    const svc = CameraService.getInstance();
    const record = svc.getDownloadRecord(key);
    if (record === null) {
      return new RecordSaveOutcome(false);
    }
    // missingSince 的记录原图已从图库删除，不能走「原图已在相册」分支；
    // 那种情况应由预览器重新下载，而不是在这里静默返回成功。
    const originalInAlbum = svc.isRecordOriginalInAlbum(record);
    const hasBorder = PhotoWorkService.hasBorder(record);
    let borderBytes: ArrayBuffer | null = null;
    if (includeBorder && hasBorder) {
      borderBytes = await BorderWorkRenderer.renderJpeg(record, context, 3072);
      if (borderBytes === null) {
        svc.getLog().add(`[PhotoWork] 边框渲染失败: ${record.filename}`);
        return new RecordSaveOutcome(false);
      }
    }

    if (!originalInAlbum) {
      const bytes = await svc.readImageBytes(record.localPath);
      if (bytes === null) {
        return new RecordSaveOutcome(false);
      }
      if (borderBytes !== null) {
        const pair = await svc.saveImagesWithOriginal(bytes, borderBytes,
          PhotoWorkService.originalTitle(record), PhotoWorkService.borderTitle(record),
          record.captureDate !== undefined ? record.captureDate : '', context);
        if (!pair.ok) {
          return new RecordSaveOutcome(false, false, false, true);
        }
        await svc.markRecordOriginalInAlbum(key, pair.originalUri);
        await svc.setDownloadBorderUri(key, pair.borderUri);
        return new RecordSaveOutcome(true, true, true, false);
      }
      const originalBuf = bytes.buffer.slice(
        bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
      const res = await svc.saveImageToGallery(originalBuf,
        PhotoWorkService.originalTitle(record), context, '');
      if (!res.ok) {
        return new RecordSaveOutcome(false, false, false, true);
      }
      await svc.markRecordOriginalInAlbum(key, res.uri);
      return new RecordSaveOutcome(true, true, false, false);
    }

    if (borderBytes === null) {
      // 原图已经在相册；没有边框可存，视为已完成。
      return new RecordSaveOutcome(true, true, false, false);
    }
    const res = await svc.saveImageToGallery(borderBytes,
      PhotoWorkService.borderTitle(record), context, record.borderUri !== undefined ? record.borderUri : '');
    if (!res.ok) {
      return new RecordSaveOutcome(false, true, false, true);
    }
    await svc.setDownloadBorderUri(key, res.uri);
    return new RecordSaveOutcome(true, true, true, false);
  }

  /** 详情页「保存边框到相册」：只处理边框版本。 */
  static async saveBorderToAlbum(key: string, context: common.UIAbilityContext): Promise<boolean> {
    const svc = CameraService.getInstance();
    const record = svc.getDownloadRecord(key);
    if (record === null || !PhotoWorkService.hasBorder(record)) {
      return false;
    }
    const bytes = await BorderWorkRenderer.renderJpeg(record, context, 3072);
    if (bytes === null) {
      return false;
    }
    if (record.borderUri !== undefined && record.borderUri !== '') {
      const ok = await svc.overwriteGalleryAsset(bytes, record.borderUri, context);
      if (ok) {
        return true;
      }
      // 旧成片被删 / 授权失效：退回系统确认框另存一张，不要让「保存到相册」静默失败。
      svc.getLog().add(`[PhotoWork] 覆盖边框失败，改为另存: ${record.filename}`);
    }
    const res = await svc.saveImageToGallery(bytes, PhotoWorkService.borderTitle(record), context, '');
    if (!res.ok) {
      return false;
    }
    await svc.setDownloadBorderUri(key, res.uri);
    return true;
  }

  /** 分享原图或边框版本。border=true 时实时渲染。 */
  static async share(record: DownloadRecord, border: boolean,
    context: common.UIAbilityContext): Promise<boolean> {
    const svc = CameraService.getInstance();
    let bytes: ArrayBuffer | null = null;
    if (border) {
      bytes = await BorderWorkRenderer.renderJpeg(record, context, 3072);
    } else {
      const raw = await svc.readImageBytes(record.localPath);
      if (raw !== null) {
        bytes = raw.buffer.slice(raw.byteOffset, raw.byteOffset + raw.byteLength) as ArrayBuffer;
      }
    }
    if (bytes === null) {
      return false;
    }
    try {
      if (PhotoWorkService.lastSharePath !== '') {
        try { await fileIo.unlink(PhotoWorkService.lastSharePath); } catch (_e) { /* best effort */ }
      }
      const dot = record.filename.lastIndexOf('.');
      const ext = !border && dot >= 0 && dot < record.filename.length - 1
        ? record.filename.substring(dot + 1).toLowerCase() : 'jpg';
      const path = `${context.cacheDir}/share_work_${Date.now()}.${ext}`;
      const buf = bytes as ArrayBuffer;
      const f = await fileIo.open(path,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      try {
        await fileIo.write(f.fd, buf);
      } finally {
        fileIo.closeSync(f);
      }
      PhotoWorkService.lastSharePath = path;
      const title = border ? PhotoWorkService.borderTitle(record) : record.filename;
      const shareData: systemShare.SharedData = new systemShare.SharedData({
        utd: utd.UniformDataType.IMAGE,
        uri: fileUri.getUriFromPath(path),
        title: title
      });
      const controller = new systemShare.ShareController(shareData);
      await controller.show(context, {
        previewMode: systemShare.SharePreviewMode.DEFAULT,
        selectionMode: systemShare.SelectionMode.SINGLE
      });
      svc.getLog().add(`[PhotoWork] 分享${border ? '边框' : '原图'}: ${record.filename}`);
      return true;
    } catch (err) {
      svc.getLog().add(`[PhotoWork] 分享失败: ${JSON.stringify(err)}`);
      return false;
    }
  }

  private static baseName(filename: string): string {
    const dot = filename.lastIndexOf('.');
    return dot > 0 ? filename.substring(0, dot) : filename;
  }

  private static sanitize(name: string): string {
    return name.replace(/[\\/:*?"'`<>|{}\[\] ]/g, '_');
  }
}
