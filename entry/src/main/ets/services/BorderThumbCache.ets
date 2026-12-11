/**
 * 「走走拍拍」相册里边框版缩略图的磁盘缓存。
 *
 * 边框成片仍然不落盘：这里只把按参数渲染出来的**小图**（最长边 480px）写进
 * `filesDir/border_thumbs`，给网格快速显示用。文件只有几十 KB，和动辄几 MB 的
 * 成片不是一回事；系统清缓存、改边框后参数哈希变化，都会自然重建。
 *
 * 为什么落盘而不是只放内存：网格滚动时 `Image` 需要稳定的 URI，PixelMap 由
 * 缓存持有就会被释放、被单元格引用又会被提前回收；小图写文件后交给 Image，
 * 生命周期由系统管，滚动返回也不用重渲染。
 */
import { common } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { BorderWorkRenderer } from './BorderWorkRenderer';
import { CameraService } from './CameraService';
import { DownloadRecord } from '../model/PhotoEntry';

const THUMB_MAX_EDGE = 480;
const THUMB_DIR = 'border_thumbs';
/** 最多保留多少张小图；超过后按修改时间删掉最旧的一批。 */
const MAX_FILES = 240;
const KEEP_AFTER_PRUNE = 180;
/** 同时最多渲染几张。BorderComposer 一次要解码 + 合成，开太多会抢 CPU。 */
const MAX_CONCURRENT = 2;

export class BorderThumbCache {
  private static instance: BorderThumbCache | null = null;

  static getInstance(): BorderThumbCache {
    if (BorderThumbCache.instance === null) {
      BorderThumbCache.instance = new BorderThumbCache();
    }
    return BorderThumbCache.instance;
  }

  private dirPath: string = '';
  private dirReady: boolean = false;
  private inFlight: Map<string, Promise<string>> = new Map();
  private active: number = 0;
  private waiters: (() => void)[] = [];
  private lastPruneAt: number = 0;

  /** 已缓存就直接返回 `file://` URI，没有返回空串。调用方先画原图，再换边框版。 */
  async cachedUri(record: DownloadRecord, context: common.UIAbilityContext): Promise<string> {
    if (!BorderThumbCache.hasBorder(record)) {
      return '';
    }
    const path = this.pathFor(record, context);
    try {
      // 注意：`fileIo.access` 返回 Promise<boolean>，文件不存在时 resolve(false)，
      // 不会 reject；漏掉这个判断会把不存在的文件当成缓存命中。
      const exists = await fileIo.access(path);
      return exists ? fileUri.getUriFromPath(path) : '';
    } catch (_e) {
      return '';
    }
  }

  /**
   * 确保缩略图存在，返回 `file://` URI；渲染失败返回空串。
   *
   * 同一张图并发请求会复用同一个 Promise；渲染并发由 `acquireSlot()` 限流。
   */
  async ensure(record: DownloadRecord, context: common.UIAbilityContext): Promise<string> {
    if (!BorderThumbCache.hasBorder(record)) {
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
      // 排队期间可能已经被另一条任务写好
      try {
        if (await fileIo.access(path)) {
          return fileUri.getUriFromPath(path);
        }
      } catch (_e) {
        // 继续渲染
      }
      await this.ensureDir(context);
      const bytes = await BorderWorkRenderer.renderJpeg(record, context, THUMB_MAX_EDGE);
      if (bytes === null) {
        return '';
      }
      const file = await fileIo.open(path,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        const written = await fileIo.write(file.fd, bytes);
        if (written !== bytes.byteLength) {
          throw new Error(`写入 ${written}/${bytes.byteLength} 字节`);
        }
      } finally {
        try { await fileIo.close(file); } catch (_e) { /* best effort */ }
      }
      await this.pruneIfNeeded();
      return fileUri.getUriFromPath(path);
    } catch (err) {
      CameraService.getInstance().getLog().add(`[BorderThumb] 渲染失败: ${JSON.stringify(err)}`);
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
    const border = record.border !== undefined ? record.border : '';
    return `${this.dirPath}/${BorderThumbCache.fileStem(record.filename)}_${BorderThumbCache.hash(record.key + '|' + border)}.jpg`;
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
    this.active--;
    const next = this.waiters.shift();
    if (next !== undefined) {
      next();
    }
  }

  /**
   * 小图目录限容：每 10 分钟最多检查一次，超过 `MAX_FILES` 时按修改时间
   * 删到 `KEEP_AFTER_PRUNE`。不阻塞渲染结果返回（调用方已经拿到 URI）。
   */
  private async pruneIfNeeded(): Promise<void> {
    const now = Date.now();
    if (now - this.lastPruneAt < 10 * 60 * 1000) {
      return;
    }
    this.lastPruneAt = now;
    try {
      const names = await fileIo.listFile(this.dirPath);
      if (names.length <= MAX_FILES) {
        return;
      }
      const entries: FileStamp[] = [];
      for (const name of names) {
        const st = await fileIo.stat(`${this.dirPath}/${name}`);
        entries.push({ path: `${this.dirPath}/${name}`, mtime: st.mtime });
      }
      entries.sort((a: FileStamp, b: FileStamp) => a.mtime - b.mtime);
      const remove = entries.length - KEEP_AFTER_PRUNE;
      for (let i = 0; i < remove; i++) {
        try { await fileIo.unlink(entries[i].path); } catch (_e) { /* best effort */ }
      }
    } catch (_e) {
      // 清缓存失败不影响显示
    }
  }

  private static hasBorder(record: DownloadRecord): boolean {
    return record.border !== undefined && record.border !== '';
  }

  /** 文件名只保留安全字符，避免钥匙里的 / : 之类把路径打断。 */
  private static fileStem(filename: string): string {
    const base = filename.lastIndexOf('.') > 0
      ? filename.substring(0, filename.lastIndexOf('.')) : filename;
    let out = '';
    for (let i = 0; i < base.length && out.length < 40; i++) {
      const c = base.charAt(i);
      if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
          (c >= '0' && c <= '9') || c === '_' || c === '-') {
        out += c;
      } else {
        out += '_';
      }
    }
    return out !== '' ? out : 'thumb';
  }

  /** FNV-1a 32 位：只用于缓存键，不做安全用途。 */
  private static hash(value: string): string {
    let h = 0x811c9dc5;
    for (let i = 0; i < value.length; i++) {
      h ^= value.charCodeAt(i);
      h = Math.imul(h, 0x01000193);
    }
    return (h >>> 0).toString(16);
  }
}

interface FileStamp {
  path: string;
  mtime: number;
}
