import { describe, it, expect } from '@ohos/hypium';
import {
  ShootingInfo,
  apertureText,
  focalText,
  formatAperture,
  formatExifDate,
  formatFocal,
  formatIso,
  formatShutter,
  isoText,
  parseDmsText,
  shutterText,
  toNumber
} from '../main/ets/utils/PhotoExifText';

export default function photoExifTextTest() {
  describe('PhotoExifText', () => {
    it('toNumber：纯分数按分数，带前缀的展示串取第一个数字', 0, () => {
      expect(toNumber('18/10')).assertClose(1.8, 0.000001);
      expect(toNumber('500/10')).assertEqual(50);
      expect(toNumber('1.8')).assertEqual(1.8);
      expect(toNumber('50.0 mm')).assertEqual(50);
      expect(toNumber('f/2.8')).assertClose(2.8, 0.000001);
      expect(toNumber('F2.8')).assertClose(2.8, 0.000001);
      expect(toNumber('')).assertEqual(0);
      expect(toNumber('abc')).assertEqual(0);
      expect(toNumber('1/0')).assertEqual(0);
    });

    it('光圈：数值入口与 libexif 展示串都归一到 f/x.x', 0, () => {
      expect(formatAperture('18/10')).assertEqual('f/1.8');
      expect(formatAperture('1.8')).assertEqual('f/1.8');
      expect(formatAperture('4')).assertEqual('f/4');
      expect(formatAperture('28/10')).assertEqual('f/2.8');
      // getImageProperty(F_NUMBER) 返回的就是这个串；按裸数字解析会读成空值
      expect(formatAperture('f/2.8')).assertEqual('f/2.8');
      expect(formatAperture('f/4.0')).assertEqual('f/4');
      expect(formatAperture('F1.4')).assertEqual('f/1.4');
      expect(formatAperture('')).assertEqual('');
      expect(formatAperture('abc')).assertEqual('');
      expect(apertureText(2.8)).assertEqual('f/2.8');
      expect(apertureText(4)).assertEqual('f/4');
      expect(apertureText(0)).assertEqual('');
    });

    it('快门：分数串约分，秒数按相机肩屏的读法', 0, () => {
      expect(formatShutter('1/1600')).assertEqual('1/1600s');
      expect(formatShutter('1/200')).assertEqual('1/200s');
      expect(formatShutter('1/200 sec.')).assertEqual('1/200s');
      expect(formatShutter('10/4000')).assertEqual('1/400s');
      expect(formatShutter('0.005')).assertEqual('1/200s');
      expect(formatShutter('0.000625')).assertEqual('1/1600s');
      expect(formatShutter('4 sec.')).assertEqual('4s');
      expect(formatShutter('1.6')).assertEqual('1.6s');
      expect(formatShutter('2')).assertEqual('2s');
      // 0.3 秒以上用小数：0.4s 写成 1/3s 会误导
      expect(formatShutter('0.5')).assertEqual('0.5s');
      expect(formatShutter('1/3')).assertEqual('0.3s');
      expect(formatShutter('')).assertEqual('');
      expect(formatShutter('1/0')).assertEqual('');
      expect(shutterText(0.02)).assertEqual('1/50s');
      expect(shutterText(0.625)).assertEqual('0.6s');
      expect(shutterText(0)).assertEqual('');
    });

    it('ISO：兼容带前缀与重复数值的写法', 0, () => {
      expect(formatIso('64')).assertEqual('ISO 64');
      expect(formatIso('ISO64')).assertEqual('ISO 64');
      expect(formatIso(' 400 400 ')).assertEqual('ISO 400');
      expect(formatIso('')).assertEqual('');
      expect(isoText(2000)).assertEqual('ISO 2000');
      expect(isoText(0)).assertEqual('');
    });

    it('焦距：分数与小数都带 mm', 0, () => {
      expect(formatFocal('500/10')).assertEqual('50mm');
      expect(formatFocal('50')).assertEqual('50mm');
      expect(formatFocal('50.0 mm')).assertEqual('50mm');
      expect(formatFocal('24.5')).assertEqual('24.5mm');
      expect(formatFocal('0')).assertEqual('');
      expect(focalText(3.99)).assertEqual('4mm');
      expect(focalText(0)).assertEqual('');
    });

    it('日期：EXIF 冒号日期转成横线并截到分钟，空白串返回空串', 0, () => {
      expect(formatExifDate('2026:01:10 15:56:00')).assertEqual('2026-01-10 15:56');
      expect(formatExifDate('2026:01:10 15:56')).assertEqual('2026-01-10 15:56');
      expect(formatExifDate('2026:01')).assertEqual('');
      // 胶片扫描件的 DateTimeOriginal 是一串空格
      expect(formatExifDate('                   ')).assertEqual('');
    });

    it('GPS 度分秒串（libexif 展示格式）转十进制度', 0, () => {
      expect(parseDmsText('53/1, 22/1, 5826/100')).assertClose(53.38285, 0.0001);
      expect(parseDmsText('23, 8, 10.8')).assertClose(23.13633, 0.0001);
      expect(parseDmsText('1, 28, 44')).assertClose(1.47889, 0.0001);
      expect(Number.isNaN(parseDmsText('abc'))).assertTrue();
      expect(Number.isNaN(parseDmsText('53/1, 22/1'))).assertTrue();
    });

    it('参数行按焦距 / 光圈 / 快门 / ISO 顺序拼接，缺项跳过', 0, () => {
      const info = new ShootingInfo();
      info.focal = '50mm';
      info.aperture = 'f/1.8';
      info.shutter = '1/1600s';
      info.iso = 'ISO 64';
      expect(info.formatParams()).assertEqual('50mm f/1.8 1/1600s ISO 64');
      expect(info.hasAny()).assertTrue();

      info.shutter = '';
      expect(info.formatParams()).assertEqual('50mm f/1.8 ISO 64');

      const empty = new ShootingInfo();
      expect(empty.formatParams()).assertEqual('');
      expect(empty.hasAny()).assertFalse();
    });
  });
}
