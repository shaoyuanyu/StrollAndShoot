/**
 * 下载照片的边框快照。
 *
 * 存进 `DownloadRecord.border` 的 JSON 字符串里，**不要单独建一个持久化 store**：
 * 边框状态天然跟着「这张照片的下载记录」走，照片记录被清理时快照也一起消失，
 * 不会留下孤儿；而下载注册表已经有 journal + 快照两层落盘，比新开一个
 * PersistenceV2 key 更耐崩溃。
 *
 * 快照里同时保存「选项」和「元数据」：
 * - 选项用于再次打开时恢复上次的边距 / 圆角 / 底色 / 开关；
 * - 元数据用于相机已经断开、相册里的照片又读不到 EXIF（模拟相机就是这样）时，
 *   仍然能画出品牌机型与拍摄参数。真机照片优先用 EXIF，快照只补空字段。
 *
 * 所有字段都是原始值（字符串 / 数字 / 布尔），JSON 往返不依赖类原型；
 * 解析时逐字段校验并夹回合法范围，坏数据最多退回默认值，不会让编辑页打不开。
 */
import {
  BorderAlign,
  BorderOptions,
  BorderPhotoMeta,
  BorderPreset,
  borderOptionsFor
} from './BorderSpec';
import { CameraBrand } from '../utils/CameraBrand';

/** 快照版本。以后加字段时递增，旧版本仍按默认值兼容。 */
const RECORD_VERSION = 2;

const DEFAULT_BACKGROUND = '#FFFFFF';

/** 可直接 JSON 化的边框选项。 */
export interface BorderOptionsData {
  preset: string;
  marginRatio: number;
  radiusRatio: number;
  backgroundColor: string;
  blurRadius: number;
  textScale: number;
  showModel: boolean;
  showBrandName: boolean;
  showParams: boolean;
  showDate: boolean;
  showLocation: boolean;
  showFocalEq: boolean;
  /** 手动指定的画幅 key；空 = 自动识别。 */
  formatKey: string;
  showPhotographer: boolean;
  showBrandLogo: boolean;
  logoVariant: number;
  align: string;
  shadow: boolean;
}

/** 可直接 JSON 化的说明文字元数据。 */
export interface BorderMetaData {
  model: string;
  brandName: string;
  modelName: string;
  brand: string;
  logoAvailable: boolean;
  params: string;
  date: string;
  /** 位置（城市）；旧快照没有，按空串处理。 */
  location: string;
  /** EXIF 自带的 35mm 等效焦距 / 传感器宽度（mm）；旧快照没有，按 0 处理。 */
  focal35: number;
  sensorWidthMm: number;
  baseName: string;
}

/** `DownloadRecord.border` 的完整结构。 */
export interface BorderRecordData {
  version: number;
  options: BorderOptionsData;
  meta: BorderMetaData;
  /** 最近一次导出的成片在图库里的 URI；空串表示还没导出。 */
  outputUri: string;
  /** 成片标题，重新保存时沿用。 */
  outputTitle: string;
  /** 最近一次保存时间（ISO 8601）。 */
  savedAt: string;
}

// ========== 校验与归一化 ==========

function asString(v: Object | undefined, fallback: string): string {
  return typeof v === 'string' ? v : fallback;
}

function asBool(v: Object | undefined, fallback: boolean): boolean {
  return typeof v === 'boolean' ? v : fallback;
}

/** 数字字段先验类型，再夹回合法范围；NaN / 字符串一律用默认值。 */
function asNumber(v: Object | undefined, fallback: number, min: number, max: number): number {
  if (typeof v !== 'number' || !Number.isFinite(v)) {
    return fallback;
  }
  return Math.min(max, Math.max(min, v));
}

function asPreset(v: Object | undefined): BorderPreset {
  const s = asString(v, '');
  if (s === BorderPreset.Original) {
    return BorderPreset.Original;
  }
  if (s === BorderPreset.Card) {
    return BorderPreset.Card;
  }
  if (s === BorderPreset.Polaroid) {
    return BorderPreset.Polaroid;
  }
  if (s === BorderPreset.Blur) {
    return BorderPreset.Blur;
  }
  return BorderPreset.Album;
}

function asAlign(v: Object | undefined): BorderAlign {
  const s = asString(v, '');
  if (s === BorderAlign.Center) {
    return BorderAlign.Center;
  }
  if (s === BorderAlign.Right) {
    return BorderAlign.Right;
  }
  return BorderAlign.Left;
}

function asBrand(v: Object | undefined): CameraBrand {
  const s = asString(v, '');
  switch (s) {
    case 'nikon':
      return CameraBrand.Nikon;
    case 'canon':
      return CameraBrand.Canon;
    case 'sony':
      return CameraBrand.Sony;
    case 'fujifilm':
      return CameraBrand.Fujifilm;
    case 'panasonic':
      return CameraBrand.Panasonic;
    case 'olympus':
      return CameraBrand.Olympus;
    case 'omsystem':
      return CameraBrand.OmSystem;
    case 'pentax':
      return CameraBrand.Pentax;
    case 'ricoh':
      return CameraBrand.Ricoh;
    case 'hasselblad':
      return CameraBrand.Hasselblad;
    case 'leica':
      return CameraBrand.Leica;
    case 'dji':
      return CameraBrand.Dji;
    case 'apple':
      return CameraBrand.Apple;
    default:
      return CameraBrand.Unknown;
  }
}

/** 底色只接受 #RRGGBB（含小写）；其他串退回默认白。 */
function asColor(v: Object | undefined): string {
  const s = asString(v, '');
  if (/^#[0-9A-Fa-f]{6}$/.test(s)) {
    return s.toUpperCase();
  }
  return DEFAULT_BACKGROUND;
}

/** 空白的元数据模板。 */
function emptyMeta(): BorderMetaData {
  return {
    model: '',
    brandName: '',
    modelName: '',
    brand: CameraBrand.Unknown,
    logoAvailable: false,
    params: '',
    date: '',
    location: '',
    focal35: 0,
    sensorWidthMm: 0,
    baseName: ''
  };
}

// ========== 写 ==========

/** 把当前选项转成可序列化结构。 */
export function borderOptionsToData(opt: BorderOptions): BorderOptionsData {
  return {
    preset: opt.preset,
    marginRatio: opt.marginRatio,
    radiusRatio: opt.radiusRatio,
    backgroundColor: opt.backgroundColor,
    blurRadius: opt.blurRadius,
    textScale: opt.textScale,
    showModel: opt.showModel,
    showBrandName: opt.showBrandName,
    showParams: opt.showParams,
    showDate: opt.showDate,
    showLocation: opt.showLocation,
    showFocalEq: opt.showFocalEq,
    formatKey: opt.formatKey,
    showPhotographer: opt.showPhotographer,
    showBrandLogo: opt.showBrandLogo,
    logoVariant: opt.logoVariant,
    align: opt.align,
    shadow: opt.shadow
  };
}

/** 把当前元数据转成可序列化结构。 */
export function borderMetaToData(meta: BorderPhotoMeta): BorderMetaData {
  return {
    model: meta.model,
    brandName: meta.brandName,
    modelName: meta.modelName,
    brand: meta.brand,
    logoAvailable: meta.logoAvailable,
    params: meta.params,
    date: meta.date,
    location: meta.location,
    focal35: meta.focal35,
    sensorWidthMm: meta.sensorWidthMm,
    baseName: meta.baseName
  };
}

/** 生成 `DownloadRecord.border` 的 JSON。 */
export function borderRecordToJson(opt: BorderOptions, meta: BorderPhotoMeta,
  outputUri: string, outputTitle: string, savedAt: string): string {
  const data: BorderRecordData = {
    version: RECORD_VERSION,
    options: borderOptionsToData(opt),
    meta: borderMetaToData(meta),
    outputUri: outputUri,
    outputTitle: outputTitle,
    savedAt: savedAt
  };
  return JSON.stringify(data);
}

// ========== 读 ==========

/** 解析 `DownloadRecord.border`；坏数据 / 缺字段返回 null 或默认值。 */
export function parseBorderRecord(text: string): BorderRecordData | null {
  if (text === '') {
    return null;
  }
  try {
    const raw = JSON.parse(text) as Record<string, Object>;
    if (raw === null || raw === undefined) {
      return null;
    }
    const optRaw = raw['options'] as Record<string, Object> | undefined;
    if (optRaw === undefined || optRaw === null) {
      return null;
    }
    const metaRaw = raw['meta'] as Record<string, Object> | undefined;
    const opt: BorderOptionsData = {
      preset: asPreset(optRaw['preset']),
      marginRatio: asNumber(optRaw['marginRatio'], 0, 0, 0.3),
      radiusRatio: asNumber(optRaw['radiusRatio'], 0, 0, 0.08),
      backgroundColor: asColor(optRaw['backgroundColor']),
      blurRadius: asNumber(optRaw['blurRadius'], 26, 4, 80),
      textScale: asNumber(optRaw['textScale'], 1, 0.7, 1.5),
      showModel: asBool(optRaw['showModel'], true),
      showBrandName: asBool(optRaw['showBrandName'], false),
      showParams: asBool(optRaw['showParams'], true),
      showDate: asBool(optRaw['showDate'], true),
      showLocation: asBool(optRaw['showLocation'], true),
      showFocalEq: asBool(optRaw['showFocalEq'], true),
      formatKey: asString(optRaw['formatKey'], ''),
      showPhotographer: asBool(optRaw['showPhotographer'], true),
      showBrandLogo: asBool(optRaw['showBrandLogo'], true),
      logoVariant: Math.round(asNumber(optRaw['logoVariant'], 0, 0, 99)),
      align: asAlign(optRaw['align']),
      shadow: asBool(optRaw['shadow'], false)
    };
    let meta = emptyMeta();
    if (metaRaw !== undefined && metaRaw !== null) {
      meta = {
        model: asString(metaRaw['model'], ''),
        brandName: asString(metaRaw['brandName'], ''),
        modelName: asString(metaRaw['modelName'], ''),
        brand: asBrand(metaRaw['brand']),
        logoAvailable: asBool(metaRaw['logoAvailable'], false),
        params: asString(metaRaw['params'], ''),
        date: asString(metaRaw['date'], ''),
        location: asString(metaRaw['location'], ''),
        focal35: asNumber(metaRaw['focal35'], 0, 0, 5000),
        sensorWidthMm: asNumber(metaRaw['sensorWidthMm'], 0, 0, 200),
        baseName: asString(metaRaw['baseName'], '')
      };
    }
    return {
      version: RECORD_VERSION,
      options: opt,
      meta: meta,
      outputUri: asString(raw['outputUri'], ''),
      outputTitle: asString(raw['outputTitle'], ''),
      savedAt: asString(raw['savedAt'], '')
    };
  } catch (_e) {
    return null;
  }
}

/** 选项数据 → 可编辑对象（预设默认值打底，再覆盖快照字段）。 */
export function borderOptionsFromData(data: BorderOptionsData): BorderOptions {
  const opt = borderOptionsFor(asPreset(data.preset));
  opt.marginRatio = data.marginRatio;
  opt.radiusRatio = data.radiusRatio;
  opt.backgroundColor = data.backgroundColor;
  opt.blurRadius = data.blurRadius;
  opt.textScale = data.textScale;
  opt.showModel = data.showModel;
  opt.showBrandName = data.showBrandName;
  opt.showParams = data.showParams;
  opt.showDate = data.showDate;
  opt.showLocation = data.showLocation;
  opt.showFocalEq = data.showFocalEq;
  opt.formatKey = data.formatKey;
  opt.showPhotographer = data.showPhotographer;
  opt.showBrandLogo = data.showBrandLogo;
  opt.logoVariant = data.logoVariant;
  opt.align = data.align as BorderAlign;
  opt.shadow = data.shadow;
  return opt;
}

/** 元数据数据 → 说明文字对象（拍摄人仍取当前设置，不落进快照）。 */
export function borderMetaFromData(data: BorderMetaData): BorderPhotoMeta {
  const meta = new BorderPhotoMeta();
  meta.model = data.model;
  meta.brandName = data.brandName;
  meta.modelName = data.modelName;
  meta.brand = asBrand(data.brand);
  meta.logoAvailable = data.logoAvailable;
  meta.params = data.params;
  meta.date = data.date;
  meta.location = data.location;
  meta.focal35 = data.focal35;
  meta.sensorWidthMm = data.sensorWidthMm;
  meta.baseName = data.baseName;
  return meta;
}
