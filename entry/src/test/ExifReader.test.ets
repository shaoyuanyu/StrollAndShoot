import { describe, it, expect } from '@ohos/hypium';
import { ExifData, ExifReader } from '../main/ets/utils/ExifReader';
import { EXIF_FIXTURES } from './ExifFixtures';

const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/** 纯 TS 的 base64 解码（Local Test 里没有 util.Base64Helper）。 */
function decodeBase64(text: string): Uint8Array {
  const out = new Uint8Array(Math.floor(text.length * 3 / 4) + 3);
  let acc = 0;
  let bits = 0;
  let n = 0;
  for (let i = 0; i < text.length; i++) {
    const v = B64.indexOf(text.charAt(i));
    if (v < 0) {
      continue;
    }
    acc = (acc << 6) | v;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out[n] = (acc >> bits) & 0xFF;
      n++;
    }
  }
  return out.subarray(0, n);
}

function fixtureBytes(key: string): Uint8Array {
  for (let i = 0; i < EXIF_FIXTURES.length; i++) {
    if (EXIF_FIXTURES[i].key === key) {
      return decodeBase64(EXIF_FIXTURES[i].jpegBase64);
    }
  }
  return new Uint8Array(0);
}

function fixture(key: string): ExifData {
  return ExifReader.parse(fixtureBytes(key));
}

export default function exifReaderTest() {
  describe('ExifReader', () => {
    it('非 JPEG、没有 EXIF、TIFF 头非法：found 为 false', 0, () => {
      expect(ExifReader.parse(new Uint8Array(0)).found).assertFalse();
      // PNG 文件头
      expect(ExifReader.parse(new Uint8Array([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])).found).assertFalse();
      // SOI 之后直接进压缩数据
      expect(ExifReader.parse(new Uint8Array([0xFF, 0xD8, 0xFF, 0xDA, 0x00, 0x02])).found).assertFalse();
      // APP1 里有 Exif 头，但 TIFF 字节序与魔数都是乱的
      const bad = new Uint8Array([0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x10, 0x45, 0x78, 0x69, 0x66, 0x00, 0x00,
        0x58, 0x58, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08]);
      expect(ExifReader.parse(bad).found).assertFalse();
      // 真实样片截掉后半段：段长度越界，按没有 EXIF 处理
      const full = fixtureBytes('r5_gps');
      expect(ExifReader.parse(full.subarray(0, 40)).found).assertFalse();
    });

    it('Canon EOS R5：曝光三要素、镜头、GPS、尺寸', 0, () => {
      const d = fixture('r5_gps');
      expect(d.found).assertTrue();
      expect(d.make).assertEqual('Canon');
      expect(d.model).assertEqual('Canon EOS R5');
      expect(d.lensModel).assertEqual('RF24-70mm F2.8 L IS USM');
      expect(d.focalLength).assertEqual(45);
      expect(d.fNumber).assertEqual(4);
      expect(d.exposureTime).assertClose(0.02, 0.000001);
      expect(d.iso).assertEqual(320);
      // 佳能不写 35mm 等效焦距
      expect(d.focalLength35).assertEqual(0);
      expect(d.imageWidth).assertEqual(6863);
      expect(d.imageHeight).assertEqual(4232);
      expect(d.dateTimeOriginal).assertEqual('2023:02:24 10:16:14');
      expect(d.gps.hasFix).assertTrue();
      expect(d.gps.latitude).assertClose(23.13633, 0.0001);
      expect(d.gps.longitude).assertClose(113.32803, 0.0001);
      expect(d.gps.altitude).assertClose(20.97, 0.01);
    });

    it('Canon EOS 700D：焦平面分辨率推出约 22.7mm 的传感器', 0, () => {
      const d = fixture('eos700d');
      expect(d.model).assertEqual('Canon EOS 700D');
      expect(d.lensModel).assertEqual('EF40mm f/2.8 STM');
      expect(d.focalLength).assertEqual(40);
      expect(d.fNumber).assertEqual(8);
      expect(d.exposureTime).assertClose(0.05, 0.000001);
      expect(d.iso).assertEqual(800);
      expect(d.imageWidth).assertEqual(5184);
      expect(d.imageHeight).assertEqual(3456);
      expect(ExifReader.sensorWidthMm(d)).assertClose(22.71, 0.01);
    });

    it('Olympus E-M1MarkII：既没有 35mm 等效也没有焦平面分辨率', 0, () => {
      const d = fixture('em1ii');
      // 厂商串尾部带空格，读出来要去掉
      expect(d.make).assertEqual('OLYMPUS CORPORATION');
      expect(d.model).assertEqual('E-M1MarkII');
      expect(d.lensModel).assertEqual('OLYMPUS M.12-50mm F3.5-6.3');
      expect(d.focalLength).assertEqual(50);
      expect(d.fNumber).assertEqual(22);
      expect(d.exposureTime).assertClose(0.625, 0.000001);
      expect(d.iso).assertEqual(80);
      expect(d.focalLength35).assertEqual(0);
      expect(d.focalPlaneXRes).assertEqual(0);
      expect(ExifReader.sensorWidthMm(d)).assertEqual(0);
      // 只有 GPSVersionID、没有经纬度：不算有定位
      expect(d.gps.hasFix).assertFalse();
    });

    it('Sony NEX-5N：相机自己写了 35mm 等效焦距', 0, () => {
      const d = fixture('nex5n');
      expect(d.make).assertEqual('SONY');
      expect(d.model).assertEqual('NEX-5N');
      expect(d.focalLength).assertEqual(55);
      expect(d.fNumber).assertEqual(10);
      expect(d.exposureTime).assertClose(0.01, 0.000001);
      expect(d.iso).assertEqual(2000);
      expect(d.focalLength35).assertEqual(82);
      expect(d.dateTimeOriginal).assertEqual('2014:03:26 15:11:57');
    });

    it('Nikon D4：照片被缩过尺寸，35mm 等效仍是原值', 0, () => {
      const d = fixture('d4');
      expect(d.make).assertEqual('NIKON CORPORATION');
      expect(d.model).assertEqual('NIKON D4');
      expect(d.lensModel).assertEqual('24.0-70.0 mm f/2.8');
      expect(d.focalLength).assertEqual(50);
      expect(d.fNumber).assertEqual(13);
      expect(d.exposureTime).assertClose(0.125, 0.000001);
      expect(d.iso).assertEqual(100);
      expect(d.focalLength35).assertEqual(50);
      expect(d.imageWidth).assertEqual(3500);
      // 3500 像素宽是缩出来的：按焦平面分辨率算会把全画幅误判成 1.41×
      expect(ExifReader.sensorWidthMm(d)).assertClose(25.57, 0.01);
    });

    it('Make / Model 被抹掉的样片：只剩镜头与焦平面分辨率（大端 TIFF）', 0, () => {
      const d = fixture('nomake');
      expect(d.found).assertTrue();
      expect(d.make).assertEqual('');
      expect(d.model).assertEqual('');
      expect(d.lensMake).assertEqual('FUJIFILM');
      expect(d.lensModel).assertEqual('XC16-50mmF3.5-5.6 OIS');
      expect(d.focalLength).assertEqual(34);
      expect(d.fNumber).assertEqual(9);
      expect(d.exposureTime).assertClose(1 / 60, 0.000001);
      expect(d.iso).assertEqual(0);
      expect(ExifReader.sensorWidthMm(d)).assertClose(23.4, 0.01);
      expect(d.dateTimeOriginal).assertEqual('2018:04:20 12:45:05');
    });

    it('海鸥 206-A 胶片扫描：没有焦距，日期是空白串', 0, () => {
      const d = fixture('seagull');
      expect(d.make).assertEqual('Seagull');
      expect(d.model).assertEqual('206-A');
      expect(d.focalLength).assertEqual(0);
      expect(d.fNumber).assertEqual(0);
      expect(d.exposureTime).assertEqual(0);
      expect(d.iso).assertEqual(200);
      expect(d.dateTimeOriginal).assertEqual('');
      expect(d.imageWidth).assertEqual(3089);
    });

    it('iPhone 7：等效 28mm，GPS 在西经', 0, () => {
      const d = fixture('apple');
      expect(d.make).assertEqual('Apple');
      expect(d.model).assertEqual('iPhone 7');
      expect(d.focalLength).assertClose(3.99, 0.0001);
      expect(d.fNumber).assertClose(1.8, 0.0001);
      expect(d.exposureTime).assertClose(0.05, 0.000001);
      expect(d.iso).assertEqual(40);
      expect(d.focalLength35).assertEqual(28);
      expect(d.gps.hasFix).assertTrue();
      expect(d.gps.latitude).assertClose(53.38285, 0.0001);
      expect(d.gps.longitude).assertClose(-1.45668, 0.0001);
    });

    it('exiftool 样片：宾得 / 松下 / 佳能 300D / 索尼 F828', 0, () => {
      const pentax = fixture('pentax');
      expect(pentax.model).assertEqual('PENTAX K10D');
      expect(pentax.focalLength).assertEqual(10);
      expect(pentax.fNumber).assertEqual(13);
      expect(pentax.exposureTime).assertClose(0.01, 0.000001);
      expect(pentax.focalLength35).assertEqual(15);

      const panasonic = fixture('panasonic');
      expect(panasonic.model).assertEqual('DMC-FZ3');
      expect(panasonic.focalLength).assertClose(4.6, 0.0001);
      expect(panasonic.fNumber).assertEqual(4);
      expect(panasonic.exposureTime).assertClose(0.0025, 0.000001);
      expect(panasonic.iso).assertEqual(80);
      expect(panasonic.focalLength35).assertEqual(35);

      const canon = fixture('canon300d');
      expect(canon.model).assertEqual('Canon EOS DIGITAL REBEL');
      expect(canon.focalLength).assertEqual(34);
      expect(canon.fNumber).assertEqual(14);
      expect(canon.exposureTime).assertEqual(4);
      expect(canon.focalLength35).assertEqual(0);
      // 样片本身只有 8×8 像素：按焦平面分辨率算出来的传感器宽度不成立，调用方要自己判断
      expect(canon.imageWidth).assertEqual(8);
      expect(ExifReader.sensorWidthMm(canon)).assertClose(0.059, 0.001);

      const sony = fixture('sony_f828');
      expect(sony.model).assertEqual('DSC-F828');
      expect(sony.focalLength).assertClose(12.5, 0.0001);
      expect(sony.fNumber).assertClose(7.1, 0.0001);
      expect(sony.exposureTime).assertClose(0.004, 0.000001);
      expect(sony.iso).assertEqual(64);
    });

    it('传感器宽度：英寸 / 厘米 / 毫米三种单位，缺字段返回 0', 0, () => {
      const d = new ExifData();
      d.imageWidth = 5184;
      d.focalPlaneXRes = 5798.66;
      d.focalPlaneResUnit = 2;
      expect(ExifReader.sensorWidthMm(d)).assertClose(22.71, 0.01);
      d.focalPlaneResUnit = 3;
      d.focalPlaneXRes = 2092;
      d.imageWidth = 4896;
      expect(ExifReader.sensorWidthMm(d)).assertClose(23.4, 0.01);
      d.focalPlaneResUnit = 4;
      d.focalPlaneXRes = 100;
      d.imageWidth = 3600;
      expect(ExifReader.sensorWidthMm(d)).assertClose(36, 0.001);
      // 没有单位（1 = 无单位）：算不出来
      d.focalPlaneResUnit = 1;
      expect(ExifReader.sensorWidthMm(d)).assertEqual(0);
      d.focalPlaneResUnit = 2;
      d.focalPlaneXRes = 0;
      expect(ExifReader.sensorWidthMm(d)).assertEqual(0);
      // 没有 SOF 尺寸时退回 EXIF 的 PixelXDimension
      d.focalPlaneXRes = 5798.66;
      d.imageWidth = 0;
      d.pixelX = 5184;
      expect(ExifReader.sensorWidthMm(d)).assertClose(22.71, 0.01);
    });
  });
}
