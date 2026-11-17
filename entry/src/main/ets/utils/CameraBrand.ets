/**
 * 相机品牌识别与「品牌 + 型号」标题拼接（纯逻辑，无 Kit 依赖）。
 *
 * 为什么要单独一层：EXIF 的 `Make` / `Model` 两套字段各家写法都不统一——
 * - 尼康 `Make` = `NIKON CORPORATION`，`Model` = `NIKON Z 8`；
 * - 宾得被理光收购后 `Make` = `RICOH IMAGING COMPANY, LTD.`，品牌只在 `Model` 里；
 * - 索尼只给 `SONY` + `ILCE-7M3`，型号里没有品牌。
 *
 * 边框说明文字要显示成「Nikon Z8」这种品牌在前、型号在后的写法，品牌 Logo
 * 还要按品牌取素材，所以识别与清洗都放在这里，主机侧单测能直接覆盖。
 */

/** 能识别出来的相机品牌。`Unknown` 表示认不出（不显示 Logo，标题退回型号）。 */
export enum CameraBrand {
  Unknown = '',
  Nikon = 'nikon',
  Canon = 'canon',
  Sony = 'sony',
  Fujifilm = 'fujifilm',
  Panasonic = 'panasonic',
  Olympus = 'olympus',
  /** OM Digital Solutions：接收奥林巴斯影像业务后的品牌，Logo 素材暂时缺。 */
  OmSystem = 'omsystem',
  Pentax = 'pentax',
  Ricoh = 'ricoh',
  Hasselblad = 'hasselblad',
  Leica = 'leica',
  Dji = 'dji',
  Apple = 'apple'
}

interface BrandDef {
  brand: CameraBrand;
  /** 展示名（品牌 Logo 的替代写法，也参与型号前缀剥离）。 */
  display: string;
  /** 归一化后的匹配串（小写、无分隔符）。 */
  aliases: string[];
}

/**
 * 匹配顺序 = 枚举顺序。**长别名放在它的前缀前面**，否则 `Olympus` 会先命中
 * `OM Digital` 之类的串。识别时先看型号再看厂商：宾得的厂商是理光。
 */
const BRANDS: BrandDef[] = [
  { brand: CameraBrand.Nikon, display: 'Nikon', aliases: ['nikon'] },
  { brand: CameraBrand.Canon, display: 'Canon', aliases: ['canon'] },
  { brand: CameraBrand.Sony, display: 'Sony', aliases: ['sony'] },
  { brand: CameraBrand.Fujifilm, display: 'Fujifilm', aliases: ['fujifilm', 'fuji'] },
  { brand: CameraBrand.Panasonic, display: 'Panasonic', aliases: ['panasonic', 'lumix'] },
  { brand: CameraBrand.Olympus, display: 'Olympus', aliases: ['olympus'] },
  { brand: CameraBrand.OmSystem, display: 'OM System', aliases: ['omdigitalsolutions', 'omsystem'] },
  { brand: CameraBrand.Pentax, display: 'Pentax', aliases: ['pentax'] },
  { brand: CameraBrand.Ricoh, display: 'Ricoh', aliases: ['ricoh'] },
  { brand: CameraBrand.Hasselblad, display: 'Hasselblad', aliases: ['hasselblad'] },
  { brand: CameraBrand.Leica, display: 'Leica', aliases: ['leica'] },
  { brand: CameraBrand.Dji, display: 'DJI', aliases: ['dji'] },
  { brand: CameraBrand.Apple, display: 'Apple', aliases: ['apple'] }
];

/** 公司后缀：从认不出的厂商名里去掉，免得标题里出现「Sigma Corporation」。 */
const COMPANY_WORDS = ['corporation', 'corp', 'incorporated', 'inc', 'limited', 'ltd',
  'company', 'gmbh', 'co', 'ag', 'camera'];

/** 占位厂商名：调试用的虚拟相机上报 Mock，还有一些相机缺 EXIF 时写 Unknown。 */
const PLACEHOLDER_MAKES = ['mock', 'unknown', 'none', 'na', 'n/a', 'camera'];

function normalize(raw: string): string {
  return raw.toLowerCase().replace(/[^a-z0-9]/g, '');
}

function brandDef(brand: CameraBrand): BrandDef | null {
  for (let i = 0; i < BRANDS.length; i++) {
    if (BRANDS[i].brand === brand) {
      return BRANDS[i];
    }
  }
  return null;
}

function matchBrand(text: string): CameraBrand {
  const s = normalize(text);
  if (s === '') {
    return CameraBrand.Unknown;
  }
  for (let i = 0; i < BRANDS.length; i++) {
    const def = BRANDS[i];
    for (let j = 0; j < def.aliases.length; j++) {
      if (s.includes(def.aliases[j])) {
        return def.brand;
      }
    }
  }
  return CameraBrand.Unknown;
}

/**
 * 识别品牌。型号优先于厂商：理光机身也会上报 `RICOH IMAGING COMPANY, LTD.`，
 * 但宾得机型只在型号里写 `PENTAX`。
 *
 * @param fallbackModel PTP 机型名：EXIF 完全没有时用它兜底
 */
export function detectCameraBrand(make: string, model: string, fallbackModel: string = ''): CameraBrand {
  const fromModel = matchBrand(model);
  if (fromModel !== CameraBrand.Unknown) {
    return fromModel;
  }
  const fromMake = matchBrand(make);
  if (fromMake !== CameraBrand.Unknown) {
    return fromMake;
  }
  return matchBrand(fallbackModel);
}

/** 品牌展示名；认不出返回空串。 */
export function cameraBrandDisplay(brand: CameraBrand): string {
  const def = brandDef(brand);
  return def !== null ? def.display : '';
}

function isWordBoundary(ch: string): boolean {
  return !/[a-z0-9]/.test(ch);
}

/** `text` 是否以 `prefix` 开头（忽略大小写，且 prefix 之后是词边界）。 */
function startsWithWord(text: string, prefix: string): boolean {
  if (text.length < prefix.length) {
    return false;
  }
  if (text.substring(0, prefix.length).toLowerCase() !== prefix.toLowerCase()) {
    return false;
  }
  return text.length === prefix.length || isWordBoundary(text.charAt(prefix.length));
}

function stripLeadingBrand(model: string, brand: CameraBrand, display: string): string {
  let out = model;
  for (let round = 0; round < 3; round++) {
    let stripped = false;
    const def = brandDef(brand);
    const candidates: string[] = [];
    if (def !== null) {
      candidates.push(def.display);
      for (let i = 0; i < def.aliases.length; i++) {
        candidates.push(def.aliases[i]);
      }
    }
    if (display !== '') {
      candidates.push(display);
    }
    for (let i = 0; i < candidates.length; i++) {
      const cand = candidates[i];
      if (startsWithWord(out, cand)) {
        out = out.substring(cand.length).replace(/^[\s\-–—:._]+/, '');
        stripped = true;
        break;
      }
    }
    if (!stripped) {
      break;
    }
  }
  return out;
}

function titleCaseWords(text: string): string {
  const parts = text.split(' ');
  const out: string[] = [];
  for (let i = 0; i < parts.length; i++) {
    const w = parts[i];
    if (w === '') {
      continue;
    }
    out.push(w.charAt(0).toUpperCase() + w.substring(1).toLowerCase());
  }
  return out.join(' ');
}

/** 认不出的厂商名：去掉公司后缀并首字母大写。 */
export function prettyMakeName(make: string): string {
  let s = make.replace(/\s+/g, ' ').trim();
  if (s === '') {
    return '';
  }
  const key = s.toLowerCase();
  for (let i = 0; i < PLACEHOLDER_MAKES.length; i++) {
    if (key === PLACEHOLDER_MAKES[i]) {
      return '';
    }
  }
  for (let i = 0; i < COMPANY_WORDS.length; i++) {
    const re = new RegExp(`\\b${COMPANY_WORDS[i]}\\b\\.?`, 'gi');
    s = s.replace(re, ' ');
  }
  s = s.replace(/\s+/g, ' ').trim();
  return s === '' ? '' : titleCaseWords(s);
}

/**
 * 清洗型号：去掉开头的厂商标记、把 `Z 8` 并成 `Z8`、`Z 6_2` 还原成 `Z6 II`。
 *
 * @param extraBrandName 认不出的品牌：标题里用的是清洗后的厂商名（`Sigma`），
 *                       型号里也可能自带这个前缀，一并剥掉
 */
export function cleanCameraModel(model: string, brand: CameraBrand,
  extraBrandName: string = ''): string {
  let m = model.replace(/\s+/g, ' ').trim();
  if (m === '') {
    return '';
  }
  const def = brandDef(brand);
  const known = def !== null ? def.display : '';
  m = stripLeadingBrand(m, brand, known !== extraBrandName ? extraBrandName : '');
  // 尼康把 II / III 写成 `_2` / `_3`（PTP 与 EXIF 都是）
  m = m.replace(/_2$/i, ' II').replace(/_3$/i, ' III');
  // `Z 8` → `Z8`、`Z f` → `Zf`；只处理开头那个孤立字母
  m = m.replace(/^([A-Z])\s+(?=[0-9A-Za-z])/, '$1');
  return m.replace(/\s+/g, ' ').trim();
}

/** 品牌名与型号拆开后的标题零件：说明文字里可以分别开关。 */
export class CameraTitleParts {
  /** 品牌展示名（`Nikon`、`Sigma`…）；认不出品牌时可能是空串。 */
  brand: string = '';
  /** 去掉品牌前缀后的型号（`Z8`、`EOS R5`…）。 */
  model: string = '';
  /** 品牌 + 型号的完整写法，页面副标题用它。 */
  full: string = '';
}

/**
 * 把 EXIF 的厂商 / 型号拆成「品牌名 + 型号」两段，供说明文字分别开关。
 *
 * - 品牌认不出就用清洗后的厂商名（`Sigma`），型号里若自带这个前缀会剥掉；
 * - 型号里已经带品牌（`Canon EOS R5`）时不会再重复成 `Canon Canon EOS R5`。
 */
export function parseCameraTitle(make: string, model: string,
  fallbackModel: string = ''): CameraTitleParts {
  const out = new CameraTitleParts();
  const brand = detectCameraBrand(make, model, fallbackModel);
  const brandName = cameraBrandDisplay(brand);
  const display = brandName !== '' ? brandName : prettyMakeName(make);
  const rawModel = model.trim() !== '' ? model : fallbackModel;
  const tail = cleanCameraModel(rawModel, brand, display);
  out.brand = display;
  out.model = tail;
  if (display === '') {
    out.full = tail;
  } else if (tail === '') {
    out.full = display;
  } else if (tail.toLowerCase().startsWith(display.toLowerCase())) {
    out.brand = '';
    out.full = tail;
  } else {
    out.full = `${display} ${tail}`;
  }
  return out;
}

/** 拼出说明文字里的标题：`Nikon Z8`（= 品牌名 + 型号）。 */
export function formatCameraTitle(make: string, model: string, fallbackModel: string = ''): string {
  return parseCameraTitle(make, model, fallbackModel).full;
}
