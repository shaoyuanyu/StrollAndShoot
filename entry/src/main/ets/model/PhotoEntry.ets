/**
 * Photo entry model — extracted from PtpHost for shared use across pages.
 */
export interface PhotoEntry {
  handle: number;
  filename: string;
  size: number;
  // Extended fields from NAPI PtpObjectInfo (populated when available)
  captureDate?: string;
  modificationDate?: string;
  objectFormat?: number;
  imagePixWidth?: number;
  imagePixHeight?: number;
  storageId?: number;
  /**
   * 扫描时读到的 EXIF 方向，缓存在 metadata_cache.json 里。
   * 有这三个字段的条目在后续快速扫描中不必再读 16KB EXIF 头（ISSUE-007）。
   */
  exifRotate?: number;
  exifFlipH?: boolean;
  exifFlipV?: boolean;
}

/**
 * Unified display group for both content-first and file-first modes.
 * In file-first mode, each PhotoEntry maps to one group (alternates empty).
 * In content-first mode, photos with the same basename are merged into one group.
 */
export interface DisplayGroup {
  basename: string;
  displayPhoto: PhotoEntry;
  alternates: PhotoEntry[];
  allPhotos: PhotoEntry[];
}

/**
 * Persistent record of a downloaded photo.
 * Keyed by `${cameraId}::${filename}::${size}`: PTP handles are not stable
 * across sessions, and the same filename/size can appear on two cameras.
 */
export interface DownloadRecord {
  key: string;
  /** 相机身份；旧版记录没有该字段，读取时按无相机记录兼容。 */
  cameraId?: string;
  filename: string;
  size: number;
  localPath: string;
  downloadDate: string;
  /**
   * 系统图库中暂时找不到（通常是进了「最近删除」）。
   * 只影响绿点显示，不删除记录；恢复后下一次校验会自动清掉。
   */
  missingSince?: number;

  // ---- 以下字段用于「下载后再编辑边框」 ----
  // 旧记录没有这些字段，读取时按「没有 EXIF 兜底信息、没有边框」兼容。

  /** 下载时相机上报的厂商；相册照片读不到 EXIF 时兜底品牌识别。 */
  cameraMake?: string;
  /** 下载时相机上报的型号；相册照片读不到 EXIF 时兜底机型标题。 */
  cameraModel?: string;
  /** PTP 上报的拍摄时间（YYYYMMDDThhmmss），EXIF 日期缺失时兜底。 */
  captureDate?: string;
  /**
   * 边框快照（JSON，见 model/BorderRecord.ets）：选项 + 元数据 + 成片标题。
   * 没有该字段表示这张下载照片还没在边框页保存过。
   */
  border?: string;
  /**
   * 边框成片在系统图库里的 URI（用户明确「保存到系统相册」后才写入；
   * 旧版本的边框保存也会写这里）。边框版本本身不落盘，按参数 + 原图实时渲染。
   */
  borderUri?: string;

  /**
   * 原图的本地沙箱路径。只有「还没下载、直接加边框」时才有值：
   * 原图先存在应用里，等用户下载时再写进系统相册；写成功后清空并删本地文件。
   */
  localSourcePath?: string;
}

/**
 * Progress snapshot emitted during batch download.
 * USB bulkTransfer is opaque — progress granularity is per-file, not per-byte.
 */
export interface DownloadProgress {
  phase: 'idle' | 'downloading' | 'saving' | 'complete' | 'error';
  currentIndex: number;
  totalCount: number;
  currentFilename: string;
  currentSizeBytes: number;
  downloadedCount: number;
  totalBytes: number;
  downloadedBytes: number;
  errors: string[];
}

export interface DownloadResult {
  handle: number;
  key: string;
  success: boolean;
  localPath: string;
  /**
   * 原图本来就在系统相册，本次跳过传输，`localPath` 是相册 URI 而不是沙箱文件。
   * 相册阶段不能把这类结果再送一次 `showAssetsCreationDialog`，更不能拿这条 URI
   * 当临时文件删除；它只用于进度统计。
   */
  alreadyInAlbum?: boolean;
  error?: string;
}

export interface GpsRecord {
  timestamp: number;   // epoch ms，最后一次定位的时间
  latitude: number;
  longitude: number;
  altitude: number;     // meters, 0 if unavailable
  /**
   * 这一轮「原地不动」的起点时间（epoch ms）。合并心跳按它计算：
   * 从起点起满 10 分钟就补一条新记录，否则静止一整天只剩最后一个点，
   * 当天早些时候拍的照片会匹配不到 GPS。旧数据没有该字段时视为 timestamp。
   */
  runStart?: number;
  /** 调试包「模拟 GPS 轨迹」注入的点；只影响显示，不写入 gps_records.jsonl。 */
  mock?: boolean;
}

export interface GpsDailyGroup {
  day: string;    // "YYYY-MM-DD"
  count: number;
  first: number;  // 当天第一条记录的时间戳（epoch ms）
  last: number;   // 当天最后一条记录的时间戳
  /** 这一天当前显示的是否为模拟轨迹（仅调试包）。 */
  mock?: boolean;
}
