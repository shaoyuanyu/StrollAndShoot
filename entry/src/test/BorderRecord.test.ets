import { describe, it, expect } from '@ohos/hypium';
import {
  BorderAlign,
  BorderPhotoMeta,
  BorderPreset,
  borderOptionsFor
} from '../main/ets/model/BorderSpec';
import { CameraBrand } from '../main/ets/utils/CameraBrand';
import {
  borderMetaFromData,
  borderOptionsFromData,
  borderRecordToJson,
  parseBorderRecord
} from '../main/ets/model/BorderRecord';

function meta(): BorderPhotoMeta {
  const m = new BorderPhotoMeta();
  m.model = 'Nikon Z8';
  m.brandName = 'Nikon';
  m.modelName = 'Z8';
  m.brand = CameraBrand.Nikon;
  m.logoAvailable = true;
  m.params = '50mm f/1.8 1/1600s ISO64';
  m.date = '2026-01-10 15:56';
  m.baseName = 'DSC_1006';
  m.photographer = '张三';
  return m;
}

export default function borderRecordTest() {
  describe('BorderRecord', () => {
    it('边框快照往返保留全部选项与元数据', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Polaroid);
      opt.marginRatio = 0.12;
      opt.radiusRatio = 0.025;
      opt.backgroundColor = '#F6F1E7';
      opt.blurRadius = 30;
      opt.textScale = 1.2;
      opt.showBrandName = true;
      opt.showPhotographer = false;
      opt.logoVariant = 1;
      opt.align = BorderAlign.Center;
      opt.shadow = true;
      const json = borderRecordToJson(opt, meta(), 'file://media/Photo/1/x.jpg',
        'Nikon_Z8_DSC_1006_border', '2026-11-17T12:00:00.000Z');
      const data = parseBorderRecord(json);
      expect(data === null).assertFalse();
      if (data === null) {
        return;
      }
      expect(data.options.preset).assertEqual(BorderPreset.Polaroid);
      expect(data.options.marginRatio).assertEqual(0.12);
      expect(data.options.radiusRatio).assertEqual(0.025);
      expect(data.options.backgroundColor).assertEqual('#F6F1E7');
      expect(data.options.showBrandName).assertTrue();
      expect(data.options.showPhotographer).assertFalse();
      expect(data.options.align).assertEqual(BorderAlign.Center);
      expect(data.meta.model).assertEqual('Nikon Z8');
      expect(data.meta.brand).assertEqual(CameraBrand.Nikon);
      expect(data.meta.params).assertEqual('50mm f/1.8 1/1600s ISO64');
      expect(data.outputUri).assertEqual('file://media/Photo/1/x.jpg');
      expect(data.outputTitle).assertEqual('Nikon_Z8_DSC_1006_border');
      expect(data.savedAt).assertEqual('2026-11-17T12:00:00.000Z');

      const back = borderOptionsFromData(data.options);
      expect(back.preset).assertEqual(BorderPreset.Polaroid);
      expect(back.marginRatio).assertEqual(0.12);
      expect(back.showPhotographer).assertFalse();
      expect(back.align).assertEqual(BorderAlign.Center);

      const backMeta = borderMetaFromData(data.meta);
      expect(backMeta.model).assertEqual('Nikon Z8');
      expect(backMeta.brand).assertEqual(CameraBrand.Nikon);
      expect(backMeta.logoAvailable).assertTrue();
      // 拍摄人是当前设置，不写进快照：恢复出来的对象保持空串。
      expect(backMeta.photographer).assertEqual('');
    });

    it('位置、等效焦距与画幅：往返保留，旧快照按默认值补齐', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Album);
      opt.showLocation = false;
      opt.showFocalEq = false;
      opt.formatKey = 'f6x7';
      const m = meta();
      m.location = '杭州';
      m.focal35 = 82;
      m.sensorWidthMm = 23.4;
      const data = parseBorderRecord(borderRecordToJson(opt, m, '', 'title', '2026-12-11T00:00:00.000Z'));
      expect(data === null).assertFalse();
      if (data === null) {
        return;
      }
      expect(data.options.showLocation).assertFalse();
      expect(data.options.showFocalEq).assertFalse();
      expect(data.options.formatKey).assertEqual('f6x7');
      expect(data.meta.location).assertEqual('杭州');
      expect(data.meta.focal35).assertEqual(82);
      expect(data.meta.sensorWidthMm).assertEqual(23.4);

      const back = borderOptionsFromData(data.options);
      expect(back.showLocation).assertFalse();
      expect(back.showFocalEq).assertFalse();
      expect(back.formatKey).assertEqual('f6x7');
      const backMeta = borderMetaFromData(data.meta);
      expect(backMeta.location).assertEqual('杭州');
      expect(backMeta.focal35).assertEqual(82);
      expect(backMeta.sensorWidthMm).assertEqual(23.4);

      // 旧版本（1）快照没有这些字段：位置为空、等效焦距与画幅回到默认
      const legacy = parseBorderRecord('{"version":1,"options":{"preset":"album"},"meta":{"params":"50mm f/1.8"}}');
      expect(legacy === null).assertFalse();
      if (legacy === null) {
        return;
      }
      expect(legacy.options.showLocation).assertTrue();
      expect(legacy.options.showFocalEq).assertTrue();
      expect(legacy.options.formatKey).assertEqual('');
      expect(legacy.meta.location).assertEqual('');
      expect(legacy.meta.focal35).assertEqual(0);
      expect(legacy.meta.sensorWidthMm).assertEqual(0);
    });

    it('卡片预设：快照往返保留', 0, () => {
      const opt = borderOptionsFor(BorderPreset.Card);
      const data = parseBorderRecord(borderRecordToJson(opt, meta(), '', 'title', '2026-12-12T00:00:00.000Z'));
      expect(data === null).assertFalse();
      if (data === null) {
        return;
      }
      expect(data.options.preset).assertEqual(BorderPreset.Card);
      const back = borderOptionsFromData(data.options);
      expect(back.preset).assertEqual(BorderPreset.Card);
      expect(back.marginRatio).assertEqual(0.05);
      expect(back.radiusRatio).assertEqual(0.02);
      expect(back.shadow).assertTrue();
    });

    it('空串 / 坏 JSON / 缺 options 返回 null', 0, () => {
      expect(parseBorderRecord('') === null).assertTrue();
      expect(parseBorderRecord('{') === null).assertTrue();
      expect(parseBorderRecord('{}') === null).assertTrue();
      expect(parseBorderRecord('{"meta":{}}') === null).assertTrue();
    });

    it('缺字段时退回预设默认值', 0, () => {
      const data = parseBorderRecord('{"options":{}}');
      expect(data === null).assertFalse();
      if (data === null) {
        return;
      }
      expect(data.options.preset).assertEqual(BorderPreset.Album);
      expect(data.options.marginRatio).assertEqual(0);
      expect(data.options.backgroundColor).assertEqual('#FFFFFF');
      expect(data.options.showModel).assertTrue();
      expect(data.options.showBrandName).assertFalse();
      expect(data.meta.model).assertEqual('');
      const opt = borderOptionsFromData(data.options);
      expect(opt.preset).assertEqual(BorderPreset.Album);
      expect(opt.marginRatio).assertEqual(0);
    });

    it('非法枚举与越界数字被收回合法范围', 0, () => {
      const data = parseBorderRecord(
        '{"options":{"preset":"nope","align":"diagonal","marginRatio":9,' +
        '"radiusRatio":-1,"blurRadius":999,"textScale":0,"backgroundColor":"red"},' +
        '"meta":{"brand":"nikon","model":"Nikon Z8"}}');
      expect(data === null).assertFalse();
      if (data === null) {
        return;
      }
      expect(data.options.preset).assertEqual(BorderPreset.Album);
      expect(data.options.align).assertEqual(BorderAlign.Left);
      expect(data.options.marginRatio).assertEqual(0.3);
      expect(data.options.radiusRatio).assertEqual(0);
      expect(data.options.blurRadius).assertEqual(80);
      expect(data.options.textScale).assertEqual(0.7);
      expect(data.options.backgroundColor).assertEqual('#FFFFFF');
      expect(data.meta.brand).assertEqual(CameraBrand.Nikon);
      expect(data.meta.model).assertEqual('Nikon Z8');
    });

    it('十六进制小写底色统一成大写，非法底色退回白色', 0, () => {
      const lower = parseBorderRecord('{"options":{"backgroundColor":"#ffeedd"}}');
      expect(lower === null).assertFalse();
      if (lower !== null) {
        expect(lower.options.backgroundColor).assertEqual('#FFEEDD');
      }
      const invalid = parseBorderRecord('{"options":{"backgroundColor":"#12345"}}');
      expect(invalid === null).assertFalse();
      if (invalid !== null) {
        expect(invalid.options.backgroundColor).assertEqual('#FFFFFF');
      }
    });
  });
}
