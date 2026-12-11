/**
 * 画幅与 35mm 等效焦距换算（纯逻辑，无 Kit 依赖）。
 *
 * 等效焦距 = 实际焦距 × 画幅倍率（crop factor），倍率按「135 全画幅 36×24 的对角线
 * 43.27mm ÷ 传感器 / 胶片画幅的对角线」算。四个来源按可靠性从高到低：
 *
 * 1. **手动指定**（编辑页「画幅」）：胶片扫描件通常只有扫描仪型号、没有相机型号，
 *    自动识别无从下手，只能让用户自己选画幅。
 * 2. **EXIF `FocalLengthIn35mmFilm`**：相机自己写的等效值。索尼 / 尼康 / 富士 / 奥巴 /
 *    松下 / 手机都写，佳能不写。
 * 3. **机型表**（本文件）：按 Make / Model 查画幅。佳能 APS-C（1.6×）、M43（2.0×）、
 *    尼康 / 索尼 / 富士 / 宾得 APS-C（1.5×）、中画幅、胶卷机身都在这里。
 * 4. **焦平面分辨率**（`FocalPlaneXResolution` + 像素宽）：机型表不认识、EXIF 又没写
 *    等效值时，用它反推传感器宽度。修过图的照片会算错，所以只做兜底并限制在合理范围。
 *
 * 机型表按「品牌 → 归一化型号的前缀 / 全等」匹配，规则顺序即优先级：先写的先命中，
 * 所以 `eos5d`（全画幅）排在 `eos5`（胶片）前面、`eos1dmark`（APS-H）排在 `eos1d` 前面。
 * 型号统一小写并去掉所有非字母数字（`NIKON Z 8` → `z8`，`ILCE-7M3` → `ilce7m3`）。
 */
import { CameraBrand, detectCameraBrand } from './CameraBrand';

/** 135 全画幅（36×24）对角线，mm。 */
const FF_DIAGONAL = 43.2666;

const FF = 1.0;
const APS_H = 1.3;
const APS_C = 1.5;
const APS_C_CANON = 1.6;
const M43 = 2.0;
/** 4/3 画幅多比例机型（松下 LX100、徕卡 D-Lux）：实际成像面积略小。 */
const M43_CROP = 1.9;
const ONE_INCH = 2.7;
const MF_44 = 0.79;
const MF_53 = 0.65;
const FILM_645 = 0.62;
const FILM_6X6 = 0.55;
const FILM_6X7 = 0.48;
const FILM_6X9 = 0.43;
const HALF_FRAME = 2.0;
const APS_FILM = 1.44;
const FILM_4X5 = 0.27;
const LEICA_M8 = 1.33;
const LEICA_S = 0.8;
const SENSOR_1_1_5 = 1.85;
const SENSOR_1_1_3 = 3.8;
const SENSOR_2_3 = 3.9;
const SENSOR_1_1_7 = 4.7;
const SENSOR_1_1_8 = 4.8;
const SENSOR_1_2 = 4.5;
const SENSOR_1_2_3 = 5.6;
const SENSOR_1_2_7 = 5.2;

/** 自动识别（默认）。 */
export const FORMAT_AUTO = '';
/** 不换算：只显示实际焦距。 */
export const FORMAT_NONE = 'none';

/** 一种画幅。`key` 写进边框快照，文字标签由界面按 key 取资源。 */
export class FormatDef {
  key: string;
  crop: number;

  constructor(key: string, crop: number) {
    this.key = key;
    this.crop = crop;
  }
}

/** 手动指定时可选的画幅（顺序 = 下拉里的顺序）。 */
export const FORMATS: FormatDef[] = [
  new FormatDef('ff', FF),
  new FormatDef('apsc', APS_C),
  new FormatDef('apsc-canon', APS_C_CANON),
  new FormatDef('m43', M43),
  new FormatDef('one-inch', ONE_INCH),
  new FormatDef('mf44', MF_44),
  new FormatDef('mf53', MF_53),
  new FormatDef('f645', FILM_645),
  new FormatDef('f6x6', FILM_6X6),
  new FormatDef('f6x7', FILM_6X7),
  new FormatDef('f6x9', FILM_6X9),
  new FormatDef('half', HALF_FRAME),
  new FormatDef('aps-film', APS_FILM),
  new FormatDef('f4x5', FILM_4X5)
];

export function formatByKey(key: string): FormatDef | null {
  for (let i = 0; i < FORMATS.length; i++) {
    if (FORMATS[i].key === key) {
      return FORMATS[i];
    }
  }
  return null;
}

/** 一条机型规则。 */
class CropRule {
  brand: string;
  crop: number;
  match: string;
  /** true = 全等，false = 前缀。 */
  exact: boolean;

  constructor(brand: string, crop: number, match: string, exact: boolean) {
    this.brand = brand;
    this.crop = crop;
    this.match = match;
    this.exact = exact;
  }
}

const RULES: CropRule[] = [];

/** 追加一组规则：空格分隔的前缀串 + 空格分隔的全等串。 */
function add(brand: string, crop: number, prefixes: string, exacts: string = ''): void {
  const p = prefixes.split(' ');
  for (let i = 0; i < p.length; i++) {
    if (p[i] !== '') {
      RULES.push(new CropRule(brand, crop, p[i], false));
    }
  }
  const e = exacts.split(' ');
  for (let i = 0; i < e.length; i++) {
    if (e[i] !== '') {
      RULES.push(new CropRule(brand, crop, e[i], true));
    }
  }
}

// ========== 尼康 ==========
add('nikon', FF, 'z6 z9 z8 zr z72 d3s d3x d4s d800 f3 f4 f100 f80 f70 f60 f50 f65 f75 fm fe fg f2 f301 f401 ' +
  'f501 f601 f701 f801 f401s f401x f50d f60d f65d f70d f75d f80d f100d f4s f4p f3t f3p f3af f3hp f2p f2h f2s ' +
  'f2d f2a f2as el2 elw l35af l35ad l35ti l35tc l35se l35ma l35md fm10 fe10 nikonos 35ti 28ti',
  'z5 z7 zf d3 d4 d5 d6 d700 d750 d780 d600 d610 d810 d850 df f f5 f6 fa em f55');
add('nikon', APS_C, 'z30 z50 z70 zfc d7000 d7100 d7200 d7500 d5600 d5500 d5300 d5200 d5100 d5000 d3500 d3400 d3300 ' +
  'd3200 d3100 d3000 d90 d80 d70 d60 d50 d40 d40x d300 d200 d100 d70s d2x d2h d2hs d1x d1h d1', 'd500');
add('nikon', APS_FILM, 'pronea');

// ========== 佳能 ==========
// R10 / R100 必须排在 R1 前面：它们的归一化型号都以 `eosr1` 开头；胶片 Rebel T2（`eosrebelt2`）与
// 数码 Rebel T2i（`eosrebelt2i`）只差一个字母，全等规则要排在数码前缀前面。
add('canon', FF, '', 'eosrebelt2');
add('canon', APS_C_CANON, 'eosr7 eos7d eos10d eos20d eos30d eos40d eos50d eos60d eos70d eos80d eos90d eos100d eos200d eos250d ' +
  'eos300d eos350d eos400d eos450d eos500d eos550d eos600d eos650d eos700d eos750d eos760d eos800d eos850d eos1000d ' +
  'eos1100d eos1200d eos1300d eos2000d eos4000d eosm eosrebelt eosrebelsl eoskissx eoskissm eoskissf ' +
  'powershotg1xmarkiii', 'eosr10 eosr50 eosr100');
add('canon', FF, 'eosr5 eosr6 eosr3 eosrp eosr1 eos5d eos6d eos1dx eos1ds', 'eosr8');
add('canon', APS_H, 'eos1dmark', 'eos1d');
add('canon', FF, 'eos1v eos1n eosrt eost5 eost50 eost70 eost80 eost90 a1 ae1 at1 av1 t50 t70 t80 t90 t5 prima ' +
  'autoboy sureshot',
  'eos1 eos3 eos5 eos7 eos10 eos20 eos30 eos33 eos50 eos55 eos100 eos300 eos500 eos600 eos620 eos630 eos650 eos700 ' +
  'eos750 eos850 eos1000 eos5000 eos7000 eos10000 eosrebel2000 eosrebelg eosrebelgii eosrebelti ' +
  'eosrebelk2 eosrebelx eosrebelxs eosrebelii eosrebel eoskiss5 eoskiss3 eoskiss7 eoskiss10');
add('canon', APS_FILM, 'eosixus eoselph', 'ixus elph');
add('canon', SENSOR_1_1_5, 'powershotg1xmarkii', 'powershotg1x');
add('canon', ONE_INCH, 'powershotg3x powershotg5x powershotg7x powershotg9x');
add('canon', SENSOR_1_1_7, 'powershotg15 powershotg16 powershotg12 powershotg11 powershotg10 powershotg2 ' +
  'powershots95 powershots100 powershots110 powershots120');
add('canon', SENSOR_1_2_3, 'powershotsx');
add('canon', SENSOR_1_1_8, 'powershots');
add('canon', SENSOR_1_2_3, 'powershot ixus');

// ========== 索尼 ==========
// A77 II（`ilce77`）与 A7（`ilce7`）、RX100（`dscrx100`）与 RX1（`dscrx1`）、ZV-E10 与 ZV-E1、
// FX30 与 FX3 都是前缀包含关系，APS-C / 小画幅的规则必须写在前面。
add('sony', APS_C, 'ilce77 ilce68 ilce65 ilce6 ilce5 ilce3 ilceqx1 nex zve10 ilmefx30 ilmefx1');
add('sony', ONE_INCH, 'dscrx100 dscrx10 zv1');
add('sony', FF, 'ilce1 ilce7 ilce9 slta99 dscrx1 ilmefx3 ilmefx6 ilmefx2 ilmefx9 zve1 pxwfx9 ilxlr1');
add('sony', APS_C, 'slta');
add('sony', SENSOR_2_3, 'dscr1 dscf828');
add('sony', SENSOR_1_1_8, 'dscp');
add('sony', SENSOR_1_2_3, 'dsct dscw dschx dscwx dsc');

// ========== 富士 ==========
add('fujifilm', MF_44, 'gfx');
add('fujifilm', FILM_6X7, 'gf670');
add('fujifilm', FILM_645, 'ga645 gs645');
add('fujifilm', FILM_6X9, 'gw690 gsw690 g690');
add('fujifilm', SENSOR_2_3, 'xf1 xq', 'x10 x20 x30');
add('fujifilm', SENSOR_1_2_3, '', 'xs1 xs2');
add('fujifilm', APS_C, 'x');
add('fujifilm', SENSOR_1_2_3, 'finepix');
add('fujifilm', FF, 'tx1 xpan fujica');

// ========== 松下 ==========
add('panasonic', FF, 'dcs1 dcs5 dcs9 dcbs1h');
add('panasonic', M43, 'dmcg dcg dcbgh1');
add('panasonic', M43_CROP, 'dmclx100 dclx100');
add('panasonic', ONE_INCH, 'dmclx9 dmclx10 dmcfz1000 dmcfz2000 dmcfz2500 dmcfz300 dmcfz330 dcfz1000 dcfz2000 ' +
  'dcfz2500 dcfz300 dcfz330 dmctz100 dmctz101 dmctz110 dmczs100 dmczs110 dmctz200 dmctz202 dmctz220 dmczs200 ' +
  'dmczs220 dctz100 dctz101 dctz110 dczs100 dczs110');
add('panasonic', SENSOR_1_1_7, 'dmclx7 dmclx5 dmclx3 dmclx2 dmclx1 dmclf1');
add('panasonic', SENSOR_1_2_3, 'dmcfz200 dmcfz100 dcfz200 dcfz100 dmcfz50 dmcfz30 dmcfz20 dmcfz10 dmcfz7 dmcfz8 dmcfz5 dmcfz3 dmcfz2 dmcfz1 dmctz ' +
  'dmczs dmcft dmclz dmcsz dmcrx dmcxs dmcfs dmcfx dmc');

// ========== 奥林巴斯 / OM System ==========
// 胶片机身（OM-1、PEN-FT、μ-II）不会写奥林巴斯的 Make，所以同一品牌下先认数码、剩下的才是胶片。
add('olympus', M43, 'em1 em5 em10 ep pen e1 e3 e5 e30 e300 e330 e400 e410 e420 e450 e500 e510 e520 e600 e620 e');
add('olympus', HALF_FRAME, 'penft penfv penee penees peneel peneed penetr penem penw pentrip');
add('olympus', FF, 'om1n om2 om3 om4 om5 om10 om20 om30 om40 om707 om101 om2000 omg om1s om2s om2n om2sp om3ti ' +
  'om4ti om5ti om6 om6ti trip35 tripaf trip505 35rc 35sp 35ec 35ed 35dc 35rd 35ds 35le mju is1 is2 is3 is5 az xa',
  'om1');
add('olympus', SENSOR_1_1_7, 'xz10 xz1 xz2 xz3');
add('olympus', SENSOR_2_3, 'c8080wz');
add('omsystem', M43, 'om1 om5 om3');

// ========== 宾得 ==========
add('pentax', FF, 'k1mark', 'k1');
add('pentax', MF_44, '645z 645d');
add('pentax', FILM_645, '645n 645nii 645af', '645');
add('pentax', FILM_6X7, '67ii 6x7', '67');
add('pentax', APS_C, 'k3 k5 k10d k20d k30 k50 k70 k100d k200d k01 ks1 ks2 ks3 kp kr kx km kf istd istds istdl ' +
  'istds2 istdl2', 'k7');
add('pentax', HALF_FRAME, '', '17');
add('pentax', FF, 'k1000 k2dmd me mef mesuper mg mv mv1 lx superprogram programplus a3 p30 p30t p50 p5 p3 p1 z1 ' +
  'z1p z10 z20 z50p z70 z5 z5p mz3 mz5 mz5n mz6 mz7 mz10 mz30 mz50 mz60 mzs mzl es esii spotmatic sp spii sp500 ' +
  'sp1000 sf sfi sfx', 'k2 k100 k200 k500 ks mx ist ists');
add('pentax', SENSOR_1_1_7, 'mx1');
add('pentax', SENSOR_1_2_3, 'q optio wg xg1 x5 efina');

// ========== 理光 ==========
add('ricoh', SENSOR_1_1_7, 'grdigital');
add('ricoh', APS_C, 'gr gxr');
add('ricoh', SENSOR_1_1_7, 'gx200 gx100 gx8');
add('ricoh', SENSOR_1_2_3, 'cx1 cx2 cx3 cx4 cx5 cx6 r10 r8 r7 r6 r5 r4 r3 r2 r1 px caplio wg theta');

// ========== 哈苏 ==========
add('hasselblad', MF_44, 'x1d x2d 907x cfv 503cwd');
add('hasselblad', MF_53, 'h3d h4d h5d h6d h2d h1d');
add('hasselblad', FILM_6X6, '500 501 503 553 555 203 205 201 202 swc 903 905 907 910 1600 1000 6006 6008 6003 6001 ' +
  '6002 2000 2003');
add('hasselblad', APS_C, 'lunar');
add('hasselblad', ONE_INCH, 'stellar');
add('hasselblad', FF, 'hv xpan');

// ========== 徕卡 ==========
add('leica', LEICA_M8, 'm8 m82');
add('leica', FF, 'm9 m10 m11 m12 me mp md ma m3 m2 m4 m6 m7 m1 r2 r3 r4 r5 r6 r7 r8 r9 q sl hv ke7a m21', 'm ii iii iiig');
add('leica', LEICA_S, 's2 s3 styp s1 se');
add('leica', APS_C, 'tl2 tl ttyp x lunar', 'cl');
add('leica', M43, 'dlux7 dlux8 dluxtyp109 dluxtyp114 digilux3');
add('leica', ONE_INCH, 'vlux4 vlux5 vluxtyp114 clux');
add('leica', SENSOR_1_1_7, 'dlux6 dlux5 dlux4 dlux3 dlux2 ctyp112', 'dlux');
add('leica', SENSOR_2_3, 'digilux2 digilux1');
add('leica', SENSOR_1_2_3, 'vlux3 vlux2 vlux1 digilux43', 'vlux digilux');

// ========== 适马 ==========
add('sigma', FF, 'fp bf');
add('sigma', APS_H, 'sdquattroh');
add('sigma', APS_C, 'sdquattro dp0quattro dp1quattro dp2quattro dp3quattro dp0 dp1 dp2 dp3 dp1merrill dp2merrill ' +
  'dp3merrill sd1 sd1merrill sd9 sd10 sd14 sd15');

// ========== 三星 ==========
add('samsung', ONE_INCH, 'nxmini');
add('samsung', APS_C, 'nx');
add('samsung', SENSOR_1_1_7, 'ex2f ex1 tl500 tl350');
add('samsung', SENSOR_1_1_8, 'pro815');
add('samsung', SENSOR_1_2_3, 'wb st pl es it gx nv digimax');

// ========== 胶片中画幅 ==========
add('contax', FILM_645, '645');
add('contax', FF, 'g1 g2 t2 t3 tix 167mt 139q 159mm 175af 180af aria rx s2 rts rtsii rtsiii 137md 138af 147af ' +
  '150 153af 159af 167af 169af 177af 185af 187af i4r i5 i6 i7 u4r u5 u6 uu w y tvs tvsii tvsiii', 'g t');
add('mamiya', FILM_6X7, 'rb67 rz67 7ii', '7');
add('mamiya', FILM_6X6, '6mf c330 c220 c200 c100 c33 c22 c11 c', '6');
add('mamiya', FILM_645, '645');
add('mamiya', FF, '35');
// Rolleiflex 3.5 系列归一化后是 `35f` / `35t`…，与 35mm 小旁轴同名：前缀归 6×6，全等才是 35mm。
add('rolleiflex', FILM_6X6, '6006 6008 6003 6001 6002 sl66 28 35f 35t 35e 35b 35c 35d 35a 4x4 tlr');
add('rolleiflex', FF, 'sl35 prego xp xps', '35');
add('seagull', FILM_6X6, '205 206 4a 4b 4c 203 201 202 120 130 150 160 170 180 190 200');
add('seagull', FF, '301 302 303 304 305 306 307 df1 df2 df3 300');
add('linhof', FILM_6X7, 'technika6x7 monika');
add('linhof', FILM_6X9, 'technika6x9');
add('linhof', FILM_4X5, 'technika supertechnika kardan');
add('alpa', FILM_6X6, '11si 12si');
add('alpa', FF, '12tc 12stc 12sw 12xy 12plus 9d 8si 7si 6si 5si 4si 3si 2si 1si');

// ========== 其它 ==========
add('minolta', APS_C, 'dimagea100 maxxum7d maxxum5d');
add('minolta', SENSOR_1_1_8, 'dimagea1 dimagea2 dimagea200 dimagea3 dimage7 dimage5 dimage3 dimage7i dimage5i dimage3i ' +
  'dimagex1 dimagef100 dimagef200 dimagef300');
add('minolta', SENSOR_1_2_3, 'dimage');
add('minolta', FF, 'srt srm xe1 xe5 xe7 xg1 xga xgm xd5 xd11 x700 x570 x370 x300 x300s x700s x7a x9 cle 7000 9000 ' +
  '8000i 7000i 5000i 3000i 7xi 5xi 3xi 9xi 600si 700si 800si 500si 404si 303si 101si maxxum dynax', '5 7 9');
add('konica', APS_C, '7d 5d dynax7d dynax5d maxxum7d maxxum5d alpha7digital alpha5digital');
add('konica', SENSOR_1_2_3, 'dimage');
add('kodak', FF, 'dcspro14n dcsproslr');
add('kodak', APS_H, 'dcs760 dcs720x dcs620x dcs660 dcs520 dcs560');
add('kodak', SENSOR_1_2_3, 'easyshare');
add('phaseone', MF_53, 'iq4 iq3 iq2 iq1 p65 p45 p40 p30 p25 p20 p21 h101 h151 h25 xf');
add('phaseone', MF_44, '645');
add('dji', M43, 'l2d20c fc6520 m3e m3t m3m m4e m4t m3c');
add('dji', ONE_INCH, 'l1d20c fc3411 fc6310');
add('dji', SENSOR_1_1_3, 'fc8482 fc7303 m5e m5t');
add('dji', SENSOR_1_2, 'fc9184');
add('dji', SENSOR_1_2_3, 'fc3170 fc220 fc300s fc3303');

/** 归一化：小写、只留字母数字。 */
function normalize(raw: string): string {
  return raw.toLowerCase().replace(/[^a-z0-9]/g, '');
}

/** 型号开头可能自带的品牌 / 公司名（长的在前，剥掉后剩下的才是机型）。 */
const BRAND_PREFIXES: string[] = [
  'ricohimagingcompanyltd', 'olympusimagingcorp', 'nikoncorporation', 'omdigitalsolutions', 'konicaminolta',
  'pentaxcorporation', 'hasselblad', 'panasonic', 'rolleiflex', 'phaseone', 'fujifilm', 'olympus', 'omsystem',
  'samsung', 'minolta', 'nikon', 'canon', 'sony', 'contax', 'mamiya', 'pentax', 'ricoh', 'leica', 'sigma',
  'seagull', 'kodak', 'linhof', 'konica', 'lumix', 'fuji', 'alpa', 'dji', 'apple'
];

/** CameraBrand 之外的厂商：`Make` 的归一化前缀 → 规则里的品牌 key。 */
const EXTRA_BRANDS: string[] = [
  'konicaminolta konica', 'sigma sigma', 'contax contax', 'mamiya mamiya', 'rolleiflex rolleiflex',
  'seagull seagull', 'samsung samsung', 'minolta minolta', 'kodak kodak', 'phaseone phaseone', 'linhof linhof',
  'alpa alpa'
];

/** `Make` 缺失或认不出时，按型号前缀猜品牌（只列不会和别的品牌撞名的系列）。 */
const MODEL_BRANDS: string[] = [
  'ilce sony', 'ilme sony', 'nex sony', 'slt sony', 'dsc sony', 'zv sony', 'pxw sony',
  'dmc panasonic', 'dc panasonic',
  'eos canon', 'powershot canon', 'ixus canon',
  'gfx fujifilm', 'finepix fujifilm', 'x100 fujifilm', 'xt fujifilm', 'xh fujifilm', 'xpro fujifilm',
  'xs fujifilm', 'xe fujifilm', 'xa fujifilm',
  'em olympus', 'ep olympus', 'pen olympus',
  'om omsystem',
  'gr ricoh', 'gxr ricoh',
  'x1d hasselblad', 'x2d hasselblad', '907x hasselblad', 'cfv hasselblad', 'h6d hasselblad', 'h5d hasselblad',
  'h4d hasselblad', 'h3d hasselblad',
  'dlux leica', 'vlux leica', 'clux leica', 'digilux leica',
  'dp sigma', 'sd sigma', 'fp sigma',
  'nx samsung',
  'rb67 mamiya', 'rz67 mamiya', 'm645 mamiya', '645afd mamiya', '645df mamiya',
  '6006 rolleiflex', '6008 rolleiflex', 'sl66 rolleiflex',
  'fm nikon', 'fe nikon', 'f2 nikon', 'f3 nikon', 'f4 nikon', 'f5 nikon', 'f6 nikon', 'f100 nikon',
  't2 contax', 't3 contax', 'g1 contax', 'g2 contax',
  'ae1 canon', 'at1 canon', 'av1 canon'
];

function lookupPair(table: string[], key: string): string {
  for (let i = 0; i < table.length; i++) {
    const space = table[i].indexOf(' ');
    const prefix = table[i].substring(0, space);
    if (key.startsWith(prefix)) {
      return table[i].substring(space + 1);
    }
  }
  return '';
}

/** 品牌 key：先按 CameraBrand 认，再按厂商前缀，最后（没有 Make 时）按型号前缀。 */
function brandKey(make: string, model: string): string {
  const brand = detectCameraBrand(make, model);
  if (brand !== CameraBrand.Unknown) {
    return brand as string;
  }
  const extra = lookupPair(EXTRA_BRANDS, normalize(make));
  if (extra !== '') {
    return extra;
  }
  return lookupPair(MODEL_BRANDS, normalize(model));
}

/** 归一化型号，并剥掉开头的品牌 / 公司名。 */
function modelKey(model: string): string {
  let s = normalize(model);
  for (let round = 0; round < 2; round++) {
    let stripped = false;
    for (let i = 0; i < BRAND_PREFIXES.length; i++) {
      const prefix = BRAND_PREFIXES[i];
      if (s.length > prefix.length && s.startsWith(prefix)) {
        s = s.substring(prefix.length);
        stripped = true;
        break;
      }
    }
    if (!stripped) {
      break;
    }
  }
  return s;
}

/**
 * 按机型查画幅倍率；不认识返回 0。
 *
 * @param make EXIF `Make`（或清洗后的品牌名）
 * @param model EXIF `Model`（或清洗后的型号）
 */
export function cropForModel(make: string, model: string): number {
  const brand = brandKey(make, model);
  if (brand === '') {
    return 0;
  }
  const key = modelKey(model);
  if (key === '') {
    return 0;
  }
  for (let i = 0; i < RULES.length; i++) {
    const rule = RULES[i];
    if (rule.brand !== brand) {
      continue;
    }
    if (rule.exact ? key === rule.match : key.startsWith(rule.match)) {
      return rule.crop;
    }
  }
  return 0;
}

/** 等效焦距的来源。 */
export enum FocalSource {
  /** 算不出来 / 不换算。 */
  None = 0,
  /** 用户手动指定的画幅。 */
  Manual = 1,
  /** EXIF `FocalLengthIn35mmFilm`。 */
  Exif = 2,
  /** 机型表。 */
  Model = 3,
  /** 焦平面分辨率推出来的传感器宽度。 */
  Sensor = 4
}

/** 换算所需的全部输入。 */
export class FocalInput {
  make: string = '';
  model: string = '';
  /** 实际焦距（mm）。 */
  focalMm: number = 0;
  /** EXIF `FocalLengthIn35mmFilm`（mm）；没有写 0。 */
  focal35Mm: number = 0;
  /** 焦平面分辨率推出来的传感器宽度（mm）；推不出来写 0。 */
  sensorWidthMm: number = 0;
  /** 照片高 / 宽：传感器宽高比按它算。 */
  imageAspect: number = 0;
  /** 手动指定的画幅 key；空 = 自动，`none` = 不换算。 */
  overrideKey: string = '';
}

/** 换算结果。 */
export class FocalEquivalent {
  /** 35mm 等效焦距（mm，取整）；0 = 不显示。 */
  mm: number = 0;
  /** 实际用到的倍率；0 = 未知。 */
  crop: number = 0;
  source: FocalSource = FocalSource.None;
  /** 命中的画幅 key（手动指定或机型表命中时才有）。 */
  formatKey: string = '';
}

function keyForCrop(crop: number): string {
  for (let i = 0; i < FORMATS.length; i++) {
    if (Math.abs(FORMATS[i].crop - crop) < 0.001) {
      return FORMATS[i].key;
    }
  }
  return '';
}

/** 等效焦距（mm，取整）。 */
export function equivalentFocal(focalMm: number, crop: number): number {
  return Math.round(focalMm * crop);
}

/**
 * 解析一张照片的 35mm 等效焦距。
 *
 * 优先级：手动指定 > EXIF 等效值 > 机型表 > 传感器宽度。`focalMm` 未知（没有焦距）时
 * 直接返回空结果 —— 没有实际焦距就没有可换算的对象。
 */
export function resolveFocalEquivalent(input: FocalInput): FocalEquivalent {
  const out = new FocalEquivalent();
  const focal = input.focalMm;
  if (!(focal > 0) || input.overrideKey === FORMAT_NONE) {
    return out;
  }
  if (input.overrideKey !== FORMAT_AUTO) {
    const def = formatByKey(input.overrideKey);
    if (def !== null) {
      out.crop = def.crop;
      out.mm = equivalentFocal(focal, def.crop);
      out.source = FocalSource.Manual;
      out.formatKey = def.key;
      return out;
    }
  }
  if (input.focal35Mm > 0) {
    const ratio = input.focal35Mm / focal;
    // 0.1 ~ 20 之外说明这个 tag 不可信（裁切、增距镜、写入错误），继续往下找
    if (ratio >= 0.1 && ratio <= 20) {
      out.mm = Math.round(input.focal35Mm);
      out.crop = ratio;
      out.source = FocalSource.Exif;
      return out;
    }
  }
  const modelCrop = cropForModel(input.make, input.model);
  if (modelCrop > 0) {
    out.crop = modelCrop;
    out.mm = equivalentFocal(focal, modelCrop);
    out.source = FocalSource.Model;
    out.formatKey = keyForCrop(modelCrop);
    return out;
  }
  const width = input.sensorWidthMm;
  if (width >= 4 && width <= 70) {
    const aspect = input.imageAspect > 0 ? input.imageAspect : 2 / 3;
    const crop = FF_DIAGONAL / (width * Math.sqrt(1 + aspect * aspect));
    if (crop >= 0.3 && crop <= 8) {
      out.crop = crop;
      out.mm = equivalentFocal(focal, crop);
      out.source = FocalSource.Sensor;
      return out;
    }
  }
  return out;
}
