import { describe, it, expect } from '@ohos/hypium';
import {
  ShootingInfo,
  formatAperture,
  formatExifDate,
  formatFocal,
  formatIso,
  formatShutter
} from '../main/ets/utils/PhotoExifText';

export default function photoExifTextTest() {
  describe('PhotoExifText', () => {
    it('光圈：分数与小数都归一到 f/x.x', 0, () => {
      expect(formatAperture('18/10')).assertEqual('f/1.8');
      expect(formatAperture('1.8')).assertEqual('f/1.8');
      expect(formatAperture('4')).assertEqual('f/4');
      expect(formatAperture('28/10')).assertEqual('f/2.8');
      expect(formatAperture('')).assertEqual('');
      expect(formatAperture('abc')).assertEqual('');
    });

    it('快门：分数串原样，秒数换算成 1/N s', 0, () => {
      expect(formatShutter('1/1600')).assertEqual('1/1600s');
      expect(formatShutter('1/200')).assertEqual('1/200s');
      expect(formatShutter('0.005')).assertEqual('1/200s');
      expect(formatShutter('0.000625')).assertEqual('1/1600s');
      expect(formatShutter('2')).assertEqual('2s');
      expect(formatShutter('1.5')).assertEqual('1.5s');
      expect(formatShutter('')).assertEqual('');
      expect(formatShutter('1/0')).assertEqual('');
    });

    it('ISO：兼容带前缀与重复数值的写法', 0, () => {
      expect(formatIso('64')).assertEqual('ISO64');
      expect(formatIso('ISO64')).assertEqual('ISO64');
      expect(formatIso(' 400 400 ')).assertEqual('ISO400');
      expect(formatIso('')).assertEqual('');
    });

    it('焦距：分数与小数都带 mm', 0, () => {
      expect(formatFocal('500/10')).assertEqual('50mm');
      expect(formatFocal('50')).assertEqual('50mm');
      expect(formatFocal('24.5')).assertEqual('24.5mm');
      expect(formatFocal('0')).assertEqual('');
    });

    it('日期：EXIF 冒号日期转成横线并截到分钟', 0, () => {
      expect(formatExifDate('2026:01:10 15:56:00')).assertEqual('2026-01-10 15:56');
      expect(formatExifDate('2026:01:10 15:56')).assertEqual('2026-01-10 15:56');
      expect(formatExifDate('2026:01')).assertEqual('');
    });

    it('参数行按焦距 / 光圈 / 快门 / ISO 顺序拼接，缺项跳过', 0, () => {
      const info = new ShootingInfo();
      info.focal = '50mm';
      info.aperture = 'f/1.8';
      info.shutter = '1/1600s';
      info.iso = 'ISO64';
      expect(info.formatParams()).assertEqual('50mm f/1.8 1/1600s ISO64');
      expect(info.hasAny()).assertTrue();

      info.shutter = '';
      expect(info.formatParams()).assertEqual('50mm f/1.8 ISO64');

      const empty = new ShootingInfo();
      expect(empty.formatParams()).assertEqual('');
      expect(empty.hasAny()).assertFalse();
    });
  });
}
