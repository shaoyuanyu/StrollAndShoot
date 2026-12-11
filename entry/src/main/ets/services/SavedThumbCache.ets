/**
 * 「走走拍拍」原图缩略图的磁盘缓存。
 *
 * 网格 / 预览器 / 缩略图条都需要一张**保持宽高比、已按 EXIF 转正**的小图。
 * 直接让 `Image(localPath)` 解原图有两个问题：一张 6–8MB JPEG 在真机上要几百
 * 毫秒，缩略图条会一张张排队加载；而且 ArkUI 的 `sourceSize` 会按指定宽高解码，
 * 方形尺寸会把 4:3 / 3:2 照片压扁。
 *
 * 这里用 CameraService 现有的「读字节 → EXIF 方向 → TaskPool 解码」管线生成
 * 最长边 480px 的 JPEG，写进 filesDir/saved_thumbs。文件几十 KB，网格和预览器
 * 都只读小图；原图仍由预览器按需解码。
 */
import { common } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { BorderComposer } from './BorderComposer';
import { CameraService } from './CameraService';
import { DownloadRecord } from '../model/PhotoEntry';

const THUMB_MAX_EDGE = 480;
const THUMB_DIR = 'saved_thumbs';
const MAX_FILES = 400;
const KEEP_AFTER_PRUNE = 300;
/** 同时最多生成几张：解码 + JPEG 编码都是 CPU 活。 */
const MAX_CONCURRENT = 2;

export class SavedThumbCache {
  private static instance: SavedThumbCache | null = null;

  static getInstance(): SavedThumbCache {
    if (SavedThumbCache.instance === null) {
      SavedThumbCache.instance = new SavedThumbCache();
    }
    return SavedThumbCache.instance;
  }

  private dirPath: string = '';
  private dirReady: boolean = false;
  private inFlight: Map<string, Promise<string>> = new Map();
  private active: number = 0;
  private waiters: (() => void)[] = [];
  private lastPruneAt: number = 0;

  /** 已缓存就直接返回 `file://` URI，没有返回空串。 */
  async cachedUri(record: DownloadRecord, context: common.UIAbilityContext): Promise<string> {
    if (record.localPath === '') {
      return '';
    }
    const path = this.pathFor(record, context);
    try {
      const exists = await fileIo.access(path);
      return exists ? fileUri.getUriFromPath(path) : '';
    } catch (_e) {
      return '';
    }
  }

  /** 确保缩略图存在；同一张图并发请求复用同一个 Promise。 */
  async ensure(record: DownloadRecord, context: common.UIAbilityContext): Promise<string> {
    if (record.localPath === '') {
      return '';
    }
    const path = this.pathFor(record, context);
    const cached = await this.cachedUri(record, context);
    if (cached !== '') {
      return cached;
    }
    const pending = this.inFlight.get(path);
    if (pending !== undefined) {
      return pending;
    }
    const job = this.render(record, context, path);
    this.inFlight.set(path, job);
    try {
      return await job;
    } finally {
      this.inFlight.delete(path);
    }
  }

  private async render(record: DownloadRecord, context: common.UIAbilityContext,
    path: string): Promise<string> {
    await this.acquireSlot();
    try {
      try {
        if (await fileIo.access(path)) {
          return fileUri.getUriFromPath(path);
        }
      } catch (_e) {
        // 继续生成
      }
      await this.ensureDir(context);
      const svc = CameraService.getInstance();
      const bytes = await svc.readImageBytes(record.localPath);
      if (bytes === null) {
        return '';
      }
      const decoded = await svc.decodeImageBytes(bytes, THUMB_MAX_EDGE);
      if (decoded === null) {
        return '';
      }
      let jpeg: ArrayBuffer | null = null;
      try {
        jpeg = await BorderComposer.encodeJpeg(decoded.pixelMap);
      } finally {
        try { decoded.pixelMap.release(); } catch (_e) { /* ignore */ }
      }
      if (jpeg === null || jpeg.byteLength === 0) {
        return '';
      }
      const file = await fileIo.open(path,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        const written = await fileIo.write(file.fd, jpeg);
        if (written !== jpeg.byteLength) {
          throw new Error(`写入 ${written}/${jpeg.byteLength} 字节`);
        }
      } finally {
        try { await fileIo.close(file); } catch (_e) { /* best effort */ }
      }
      await this.pruneIfNeeded();
      return fileUri.getUriFromPath(path);
    } catch (err) {
      CameraService.getInstance().getLog().add(
        `[SavedThumb] 生成失败: ${JSON.stringify(err)}`);
      return '';
    } finally {
      this.releaseSlot();
    }
  }

  private async ensureDir(context: common.UIAbilityContext): Promise<void> {
    if (this.dirPath === '') {
      this.dirPath = `${context.filesDir}/${THUMB_DIR}`;
    }
    if (this.dirReady) {
      return;
    }
    try {
      await fileIo.mkdir(this.dirPath, true);
    } catch (_e) {
      // 已存在
    }
    this.dirReady = true;
  }

  private pathFor(record: DownloadRecord, context: common.UIAbilityContext): string {
    if (this.dirPath === '') {
      this.dirPath = `${context.filesDir}/${THUMB_DIR}`;
    }
    const key = `${record.key}|${record.localPath}|${record.size}|` +
      `${record.border !== undefined ? record.border : ''}`;
    return `${this.dirPath}/thumb_${this.hash(key)}.jpg`;
  }

  /** FNV-1a 32 位：只用于文件名，不要求密码学强度。 */
  private hash(text: string): string {
    let h = 0x811c9dc5;
    for (let i = 0; i < text.length; i++) {
      h ^= text.charCodeAt(i);
      h = Math.imul(h, 0x01000193) >>> 0;
    }
    return h.toString(16).padStart(8, '0');
  }

  private async acquireSlot(): Promise<void> {
    if (this.active < MAX_CONCURRENT) {
      this.active++;
      return;
    }
    await new Promise<void>((resolve: () => void) => {
      this.waiters.push(resolve);
    });
    this.active++;
  }

  private releaseSlot(): void {
    this.active = Math.max(0, this.active - 1);
    const next = this.waiters.shift();
    if (next !== undefined) {
      next();
    }
  }

  private async pruneIfNeeded(): Promise<void> {
    const now = Date.now();
    if (now - this.lastPruneAt < 60000) {
      return;
    }
    this.lastPruneAt = now;
    try {
      const files = await fileIo.listFile(this.dirPath);
      if (files.length <= MAX_FILES) {
        return;
      }
      const stats: string[] = files.map((name: string) => `${this.dirPath}/${name}`);
      const mtimes: number[] = [];
      for (const path of stats) {
        try {
          const stat = await fileIo.stat(path);
          mtimes.push(stat.mtime);
        } catch (_e) {
          mtimes.push(0);
        }
      }
      const order: number[] = stats.map((_p: string, i: number) => i);
      order.sort((a: number, b: number) => mtimes[a] - mtimes[b]);
      const drop = files.length - KEEP_AFTER_PRUNE;
      for (let i = 0; i < drop; i++) {
        try { await fileIo.unlink(stats[order[i]]); } catch (_e) { /* best effort */ }
      }
    } catch (_e) {
      // 清理失败不影响读取
    }
  }
}
