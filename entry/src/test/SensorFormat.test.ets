import { describe, it, expect } from '@ohos/hypium';
import {
  FORMAT_AUTO,
  FORMAT_NONE,
  FORMATS,
  FocalInput,
  FocalSource,
  cropForModel,
  formatByKey,
  resolveFocalEquivalent
} from '../main/ets/utils/SensorFormat';

/** 一条机型断言。 */
class ModelCase {
  make: string;
  model: string;
  crop: number;

  constructor(make: string, model: string, crop: number) {
    this.make = make;
    this.model = model;
    this.crop = crop;
  }
}

const FF = 1.0;
const APS_H = 1.3;
const APS_C = 1.5;
const CANON = 1.6;
const M43 = 2.0;
const ONE_INCH = 2.7;
const MF44 = 0.79;
const MF53 = 0.65;
const F645 = 0.62;
const F6X6 = 0.55;
const F6X7 = 0.48;
const F6X9 = 0.43;

/** 机型表：数字机身、胶片机身、以及容易互相吃掉的型号。 */
const CASES: ModelCase[] = [
  // ---- 尼康 ----
  new ModelCase('NIKON CORPORATION', 'NIKON Z 8', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON Z 9', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON Z 6_2', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON Z 7', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON Z 5', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON Z 90', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON Z f', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON Z 50', APS_C),
  new ModelCase('NIKON CORPORATION', 'NIKON Z 50_2', APS_C),
  new ModelCase('NIKON CORPORATION', 'NIKON Z 30', APS_C),
  new ModelCase('NIKON CORPORATION', 'NIKON Z 70', APS_C),
  new ModelCase('NIKON CORPORATION', 'NIKON Z fc', APS_C),
  new ModelCase('NIKON CORPORATION', 'NIKON D850', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON D750', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON D800', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON D700', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON D4', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON Df', FF),
  new ModelCase('NIKON CORPORATION', 'NIKON D500', APS_C),
  new ModelCase('NIKON CORPORATION', 'NIKON D7500', APS_C),
  new ModelCase('NIKON CORPORATION', 'NIKON D7000', APS_C),
  new ModelCase('NIKON CORPORATION', 'NIKON D5600', APS_C),
  new ModelCase('NIKON CORPORATION', 'NIKON D3500', APS_C),
  new ModelCase('NIKON CORPORATION', 'NIKON D300', APS_C),
  new ModelCase('NIKON CORPORATION', 'NIKON D3000', APS_C),
  new ModelCase('NIKON CORPORATION', 'NIKON D90', APS_C),
  new ModelCase('Nikon', 'FM2', FF),
  new ModelCase('Nikon', 'F3', FF),
  new ModelCase('Nikon', 'F100', FF),
  new ModelCase('Nikon', 'FE2', FF),
  new ModelCase('Nikon', 'F', FF),
  // ---- 佳能 ----
  new ModelCase('Canon', 'Canon EOS R5', FF),
  new ModelCase('Canon', 'Canon EOS R6 Mark II', FF),
  new ModelCase('Canon', 'Canon EOS R8', FF),
  new ModelCase('Canon', 'Canon EOS R3', FF),
  new ModelCase('Canon', 'Canon EOS RP', FF),
  new ModelCase('Canon', 'Canon EOS R1', FF),
  new ModelCase('Canon', 'Canon EOS R7', CANON),
  new ModelCase('Canon', 'Canon EOS R10', CANON),
  new ModelCase('Canon', 'Canon EOS R50', CANON),
  new ModelCase('Canon', 'Canon EOS R100', CANON),
  new ModelCase('Canon', 'Canon EOS 5D Mark IV', FF),
  new ModelCase('Canon', 'Canon EOS 6D Mark II', FF),
  new ModelCase('Canon', 'Canon EOS-1D X Mark III', FF),
  new ModelCase('Canon', 'Canon EOS-1Ds Mark III', FF),
  new ModelCase('Canon', 'Canon EOS-1D Mark IV', APS_H),
  new ModelCase('Canon', 'Canon EOS 7D Mark II', CANON),
  new ModelCase('Canon', 'Canon EOS 80D', CANON),
  new ModelCase('Canon', 'Canon EOS 90D', CANON),
  new ModelCase('Canon', 'Canon EOS 250D', CANON),
  new ModelCase('Canon', 'Canon EOS 700D', CANON),
  new ModelCase('Canon', 'Canon EOS 100D', CANON),
  new ModelCase('Canon', 'Canon EOS 1000D', CANON),
  new ModelCase('Canon', 'Canon EOS 2000D', CANON),
  new ModelCase('Canon', 'Canon EOS M50', CANON),
  new ModelCase('Canon', 'Canon EOS REBEL T3i', CANON),
  new ModelCase('Canon', 'Canon EOS Rebel T5', CANON),
  new ModelCase('Canon', 'Canon EOS Rebel SL1', CANON),
  new ModelCase('Canon', 'Canon EOS Kiss X9i', CANON),
  new ModelCase('Canon', 'Canon PowerShot G1 X Mark III', CANON),
  new ModelCase('Canon', 'Canon PowerShot G7 X Mark II', ONE_INCH),
  new ModelCase('Canon', 'Canon PowerShot G1 X Mark II', 1.85),
  new ModelCase('Canon', 'AE-1 Program', FF),
  new ModelCase('Canon', 'A-1', FF),
  new ModelCase('Canon', 'EOS 5', FF),
  new ModelCase('Canon', 'EOS 3', FF),
  new ModelCase('Canon', 'EOS 1V', FF),
  new ModelCase('Canon', 'EOS 100', FF),
  new ModelCase('Canon', 'EOS Rebel 2000', FF),
  new ModelCase('Canon', 'EOS Rebel T2', FF),
  new ModelCase('Canon', 'EOS Kiss 5', FF),
  new ModelCase('Canon', 'EOS IXUS', 1.44),
  // ---- 索尼 ----
  new ModelCase('SONY', 'ILCE-7M3', FF),
  new ModelCase('SONY', 'ILCE-7RM5', FF),
  new ModelCase('SONY', 'ILCE-7C', FF),
  new ModelCase('SONY', 'ILCE-9M2', FF),
  new ModelCase('SONY', 'ILCE-1', FF),
  new ModelCase('SONY', 'ILCE-99', FF),
  new ModelCase('SONY', 'ILCE-6000', APS_C),
  new ModelCase('SONY', 'ILCE-6400', APS_C),
  new ModelCase('SONY', 'ILCE-6700', APS_C),
  new ModelCase('SONY', 'ILCE-77M2', APS_C),
  new ModelCase('SONY', 'ILCE-5100', APS_C),
  new ModelCase('SONY', 'NEX-5N', APS_C),
  new ModelCase('SONY', 'SLT-A99V', FF),
  new ModelCase('SONY', 'SLT-A77V', APS_C),
  new ModelCase('SONY', 'ZV-E10', APS_C),
  new ModelCase('SONY', 'ZV-E1', FF),
  new ModelCase('SONY', 'ILME-FX3', FF),
  new ModelCase('SONY', 'ILME-FX30', APS_C),
  new ModelCase('SONY', 'DSC-RX100M3', ONE_INCH),
  new ModelCase('SONY', 'DSC-RX10M4', ONE_INCH),
  new ModelCase('SONY', 'DSC-RX1RM2', FF),
  new ModelCase('SONY', 'ZV-1', ONE_INCH),
  new ModelCase('SONY', 'DSC-F828', 3.9),
  // ---- 富士 ----
  new ModelCase('FUJIFILM', 'X-T5', APS_C),
  new ModelCase('FUJIFILM', 'X-T30 II', APS_C),
  new ModelCase('FUJIFILM', 'X100VI', APS_C),
  new ModelCase('FUJIFILM', 'X-Pro3', APS_C),
  new ModelCase('FUJIFILM', 'X-H2S', APS_C),
  new ModelCase('FUJIFILM', 'X-S10', APS_C),
  new ModelCase('FUJIFILM', 'X-S20', APS_C),
  new ModelCase('FUJIFILM', 'X-E4', APS_C),
  new ModelCase('FUJIFILM', 'X70', APS_C),
  new ModelCase('FUJIFILM', 'X30', 3.9),
  new ModelCase('FUJIFILM', 'X10', 3.9),
  new ModelCase('FUJIFILM', 'X-S1', 5.6),
  new ModelCase('FUJIFILM', 'GFX100S', MF44),
  new ModelCase('FUJIFILM', 'GFX100 II', MF44),
  new ModelCase('FUJIFILM', 'GFX50S II', MF44),
  new ModelCase('FUJIFILM', 'GA645', F645),
  new ModelCase('FUJIFILM', 'GF670', F6X7),
  new ModelCase('FUJIFILM', 'GW690', F6X9),
  // ---- 松下 ----
  new ModelCase('Panasonic', 'DMC-GH4', M43),
  new ModelCase('Panasonic', 'DMC-G9', M43),
  new ModelCase('Panasonic', 'DMC-GX9', M43),
  new ModelCase('Panasonic', 'DMC-GF10', M43),
  new ModelCase('Panasonic', 'DC-G9M2', M43),
  new ModelCase('Panasonic', 'DC-GH6', M43),
  new ModelCase('Panasonic', 'DC-G100', M43),
  new ModelCase('Panasonic', 'DC-S5M2', FF),
  new ModelCase('Panasonic', 'DC-S1R', FF),
  new ModelCase('Panasonic', 'DC-S9', FF),
  new ModelCase('Panasonic', 'DMC-LX100', 1.9),
  new ModelCase('Panasonic', 'DMC-LX9', ONE_INCH),
  new ModelCase('Panasonic', 'DMC-FZ1000', ONE_INCH),
  new ModelCase('Panasonic', 'DMC-TZ100', ONE_INCH),
  new ModelCase('Panasonic', 'DMC-FZ200', 5.6),
  new ModelCase('Panasonic', 'DMC-LX7', 4.7),
  // ---- 奥林巴斯 / OM System ----
  new ModelCase('OLYMPUS CORPORATION', 'E-M1MarkII', M43),
  new ModelCase('OLYMPUS IMAGING CORP.', 'E-M5MarkIII', M43),
  new ModelCase('OLYMPUS CORPORATION', 'E-M10MarkIV', M43),
  new ModelCase('OLYMPUS IMAGING CORP.', 'PEN-F', M43),
  new ModelCase('OLYMPUS IMAGING CORP.', 'E-PL9', M43),
  new ModelCase('OLYMPUS CORPORATION', 'E-620', M43),
  new ModelCase('OLYMPUS IMAGING CORP.', 'XZ-2', 4.7),
  new ModelCase('OM Digital Solutions', 'OM-1', M43),
  new ModelCase('OM Digital Solutions', 'OM-5', M43),
  new ModelCase('OLYMPUS', 'OM-1', FF),
  new ModelCase('OLYMPUS', 'PEN-FT', 2.0),
  new ModelCase('OLYMPUS', 'mju-II', FF),
  // ---- 宾得 / 理光 ----
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX K-3 Mark III', APS_C),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX K-1', FF),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX K-1 Mark II', FF),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX K-70', APS_C),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX K-5 II', APS_C),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX KP', APS_C),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX 645Z', MF44),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX K1000', FF),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX K-2', FF),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX MX', FF),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX MX-1', 4.7),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX 67', F6X7),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX 67II', F6X7),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX 645N', F645),
  new ModelCase('RICOH IMAGING COMPANY, LTD.', 'PENTAX 17', 2.0),
  new ModelCase('RICOH', 'GR III', APS_C),
  new ModelCase('RICOH', 'GR IIIx', APS_C),
  new ModelCase('RICOH', 'GR DIGITAL IV', 4.7),
  // ---- 哈苏 / 徕卡 ----
  new ModelCase('Hasselblad', 'X2D 100C', MF44),
  new ModelCase('Hasselblad', 'X1D II 50C', MF44),
  new ModelCase('Hasselblad', '907X 50C', MF44),
  new ModelCase('Hasselblad', 'H6D-100c', MF53),
  new ModelCase('Hasselblad', '500C/M', F6X6),
  new ModelCase('Hasselblad', 'SWC/M', F6X6),
  new ModelCase('Hasselblad', '907SWC', F6X6),
  new ModelCase('LEICA', 'M10', FF),
  new ModelCase('LEICA', 'M11', FF),
  new ModelCase('LEICA', 'M8', 1.33),
  new ModelCase('LEICA', 'M6', FF),
  new ModelCase('LEICA', 'Q2', FF),
  new ModelCase('LEICA', 'SL2-S', FF),
  new ModelCase('LEICA', 'S3', 0.8),
  new ModelCase('LEICA', 'CL', APS_C),
  new ModelCase('LEICA', 'C-LUX', ONE_INCH),
  new ModelCase('LEICA', 'X1', APS_C),
  new ModelCase('LEICA', 'D-LUX 7', M43),
  new ModelCase('LEICA', 'D-LUX 6', 4.7),
  new ModelCase('LEICA', 'V-LUX 5', ONE_INCH),
  // ---- 其它品牌 ----
  new ModelCase('SIGMA', 'dp2 Quattro', APS_C),
  new ModelCase('SIGMA', 'fp L', FF),
  new ModelCase('SIGMA', 'sd Quattro H', APS_H),
  new ModelCase('SAMSUNG', 'NX1', APS_C),
  new ModelCase('SAMSUNG', 'NX mini', ONE_INCH),
  new ModelCase('Contax', 'G2', FF),
  new ModelCase('Contax', 'T2', FF),
  new ModelCase('Contax', '645', F645),
  new ModelCase('Mamiya', 'RB67', F6X7),
  new ModelCase('Mamiya', '7 II', F6X7),
  new ModelCase('Mamiya', '6', F6X6),
  new ModelCase('Mamiya', '645 Pro', F645),
  new ModelCase('Mamiya', 'C330', F6X6),
  new ModelCase('Rolleiflex', '2.8F', F6X6),
  new ModelCase('Rolleiflex', '3.5F', F6X6),
  new ModelCase('Rolleiflex', '6008', F6X6),
  new ModelCase('Rolleiflex', '35', FF),
  new ModelCase('Seagull', '206-A', F6X6),
  new ModelCase('Seagull', 'DF-1', FF),
  new ModelCase('MINOLTA', 'DiMAGE A1', 4.8),
  new ModelCase('MINOLTA', 'X-700', FF),
  new ModelCase('KONICA MINOLTA', 'DYNAX 7D', APS_C),
  new ModelCase('KODAK', 'DCS Pro 14n', FF),
  new ModelCase('Phase One', 'IQ4 150MP', MF53),
  new ModelCase('Linhof', 'Technika', 0.27),
  new ModelCase('DJI', 'L2D-20c', M43),
  new ModelCase('DJI', 'FC7303', 3.8),
  // ---- 没有 Make：按型号前缀认品牌 ----
  new ModelCase('', 'ILCE-7M3', FF),
  new ModelCase('', 'DMC-GH4', M43),
  new ModelCase('', 'EOS R5', FF),
  new ModelCase('', 'GFX100S', MF44),
  new ModelCase('', 'E-M1MarkII', M43),
  new ModelCase('', 'X-T5', APS_C),
  // ---- 认不出来 ----
  new ModelCase('Apple', 'iPhone 15 Pro', 0),
  new ModelCase('HUAWEI', 'VOG-AL00', 0),
  new ModelCase('Mock', 'Virtual PTP Camera', 0),
  new ModelCase('', '', 0)
];

function input(make: string, model: string, focalMm: number): FocalInput {
  const inp = new FocalInput();
  inp.make = make;
  inp.model = model;
  inp.focalMm = focalMm;
  return inp;
}

export default function sensorFormatTest() {
  describe('SensorFormat', () => {
    it('机型表：全画幅 / APS-C / 佳能 APS-C / M43 / 中画幅 / 胶卷', 0, () => {
      for (let i = 0; i < CASES.length; i++) {
        const c = CASES[i];
        const got = cropForModel(c.make, c.model);
        if (Math.abs(got - c.crop) > 0.001) {
          expect(`${c.make} ${c.model} → ${got}`).assertEqual(`${c.make} ${c.model} → ${c.crop}`);
        }
      }
      expect(CASES.length > 150).assertTrue();
    });

    it('手动指定优先于 EXIF 与机型表', 0, () => {
      const inp = input('Canon', 'Canon EOS 700D', 40);
      inp.focal35Mm = 50;
      inp.overrideKey = 'm43';
      const eq = resolveFocalEquivalent(inp);
      expect(eq.mm).assertEqual(80);
      expect(eq.crop).assertEqual(2);
      expect(eq.source).assertEqual(FocalSource.Manual);
      expect(eq.formatKey).assertEqual('m43');
    });

    it('不换算 / 没有焦距 / 不认识的画幅 key', 0, () => {
      const none = input('Canon', 'Canon EOS 700D', 40);
      none.overrideKey = FORMAT_NONE;
      expect(resolveFocalEquivalent(none).mm).assertEqual(0);
      expect(resolveFocalEquivalent(none).source).assertEqual(FocalSource.None);

      expect(resolveFocalEquivalent(input('Canon', 'Canon EOS 700D', 0)).mm).assertEqual(0);

      // 不认识的 key 当作自动识别
      const unknown = input('Canon', 'Canon EOS 700D', 40);
      unknown.overrideKey = 'no-such-format';
      expect(resolveFocalEquivalent(unknown).mm).assertEqual(64);
      expect(resolveFocalEquivalent(unknown).source).assertEqual(FocalSource.Model);
    });

    it('EXIF 自带的 35mm 等效优先于机型表', 0, () => {
      const inp = input('SONY', 'NEX-5N', 55);
      inp.focal35Mm = 82;
      const eq = resolveFocalEquivalent(inp);
      expect(eq.mm).assertEqual(82);
      expect(eq.source).assertEqual(FocalSource.Exif);
      expect(eq.crop).assertClose(82 / 55, 0.0001);

      // 离谱的等效值（增距镜、裁切、写入错误）不可信，退回机型表
      const crazy = input('SONY', 'NEX-5N', 55);
      crazy.focal35Mm = 2000;
      expect(resolveFocalEquivalent(crazy).mm).assertEqual(83);
      expect(resolveFocalEquivalent(crazy).source).assertEqual(FocalSource.Model);
    });

    it('机型表认不出时用焦平面分辨率推出来的传感器宽度', 0, () => {
      const inp = input('', '', 34);
      inp.sensorWidthMm = 23.4;
      inp.imageAspect = 3264 / 4896;
      const eq = resolveFocalEquivalent(inp);
      expect(eq.mm).assertEqual(52);
      expect(eq.source).assertEqual(FocalSource.Sensor);
      expect(eq.crop).assertClose(1.538, 0.001);

      // 4:3 画幅按对角线算：17.3mm 宽 → 2.0×
      const m43 = input('', '', 25);
      m43.sensorWidthMm = 17.3;
      m43.imageAspect = 0.75;
      expect(resolveFocalEquivalent(m43).crop).assertClose(2.0, 0.01);

      // 不合理的传感器宽度（样片只有 8×8 像素）直接放弃
      const tiny = input('Canon', 'Canon EOS DIGITAL REBEL', 34);
      tiny.sensorWidthMm = 0.059;
      expect(resolveFocalEquivalent(tiny).mm).assertEqual(0);
      expect(resolveFocalEquivalent(tiny).source).assertEqual(FocalSource.None);
    });

    it('全画幅：等效值等于实际焦距', 0, () => {
      const eq = resolveFocalEquivalent(input('NIKON CORPORATION', 'NIKON Z 8', 50));
      expect(eq.mm).assertEqual(50);
      expect(eq.crop).assertEqual(1);
      expect(eq.formatKey).assertEqual('ff');
    });

    it('手动可选的画幅表', 0, () => {
      expect(FORMATS.length).assertEqual(14);
      const ff = formatByKey('ff');
      expect(ff !== null).assertTrue();
      if (ff !== null) {
        expect(ff.crop).assertEqual(1);
      }
      const canon = formatByKey('apsc-canon');
      expect(canon !== null).assertTrue();
      if (canon !== null) {
        expect(canon.crop).assertEqual(1.6);
      }
      expect(formatByKey(FORMAT_AUTO)).assertNull();
      expect(formatByKey(FORMAT_NONE)).assertNull();
      expect(formatByKey('nope')).assertNull();
    });
  });
}
