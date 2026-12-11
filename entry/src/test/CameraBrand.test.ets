import { describe, it, expect } from '@ohos/hypium';
import {
  CameraBrand,
  cameraBrandDisplay,
  cleanCameraModel,
  detectCameraBrand,
  formatCameraTitle,
  parseCameraTitle,
  prettyMakeName
} from '../main/ets/utils/CameraBrand';

export default function cameraBrandTest() {
  describe('CameraBrand', () => {
    it('识别品牌：厂商写法千奇百怪，都归一到枚举', 0, () => {
      expect(detectCameraBrand('NIKON CORPORATION', 'NIKON Z 8')).assertEqual(CameraBrand.Nikon);
      expect(detectCameraBrand('Canon', 'Canon EOS R5')).assertEqual(CameraBrand.Canon);
      expect(detectCameraBrand('SONY', 'ILCE-7M3')).assertEqual(CameraBrand.Sony);
      expect(detectCameraBrand('FUJIFILM', 'X-T5')).assertEqual(CameraBrand.Fujifilm);
      expect(detectCameraBrand('LEICA CAMERA AG', 'LEICA Q3')).assertEqual(CameraBrand.Leica);
      expect(detectCameraBrand('HASSELBLAD', 'X2D 100C')).assertEqual(CameraBrand.Hasselblad);
      expect(detectCameraBrand('DJI', 'FC8482')).assertEqual(CameraBrand.Dji);
      expect(detectCameraBrand('Apple', 'iPhone 15 Pro')).assertEqual(CameraBrand.Apple);
      expect(detectCameraBrand('Panasonic', 'DC-S5M2')).assertEqual(CameraBrand.Panasonic);
      expect(detectCameraBrand('OM Digital Solutions', 'OM-1')).assertEqual(CameraBrand.OmSystem);
    });

    it('型号优先于厂商：宾得的厂商是理光', 0, () => {
      expect(detectCameraBrand('RICOH IMAGING COMPANY, LTD.', 'PENTAX K-3 Mark III'))
        .assertEqual(CameraBrand.Pentax);
      expect(detectCameraBrand('RICOH IMAGING COMPANY, LTD.', 'GR III')).assertEqual(CameraBrand.Ricoh);
    });

    it('认不出的品牌返回 Unknown，不会硬塞一个', 0, () => {
      expect(detectCameraBrand('SIGMA', 'fp L')).assertEqual(CameraBrand.Unknown);
      expect(detectCameraBrand('', '')).assertEqual(CameraBrand.Unknown);
      // 调试用的虚拟相机上报 Mock，别把它当成品牌
      expect(detectCameraBrand('Mock', 'Virtual PTP Camera')).assertEqual(CameraBrand.Unknown);
    });

    it('标题：品牌在前、型号去重、Z 系列去掉空格', 0, () => {
      expect(formatCameraTitle('NIKON CORPORATION', 'NIKON Z 8')).assertEqual('Nikon Z8');
      expect(formatCameraTitle('NIKON CORPORATION', 'NIKON D850')).assertEqual('Nikon D850');
      expect(formatCameraTitle('NIKON CORPORATION', 'Z 8')).assertEqual('Nikon Z8');
      expect(formatCameraTitle('Canon', 'Canon EOS R5')).assertEqual('Canon EOS R5');
      expect(formatCameraTitle('SONY', 'ILCE-7M3')).assertEqual('Sony ILCE-7M3');
      expect(formatCameraTitle('FUJIFILM', 'X-T5')).assertEqual('Fujifilm X-T5');
      expect(formatCameraTitle('LEICA CAMERA AG', 'LEICA Q3')).assertEqual('Leica Q3');
      expect(formatCameraTitle('HASSELBLAD', 'X2D 100C')).assertEqual('Hasselblad X2D 100C');
    });

    it('尼康用 _2 / _3 表示 II / III', 0, () => {
      expect(formatCameraTitle('NIKON CORPORATION', 'NIKON Z 6_2')).assertEqual('Nikon Z6 II');
      expect(formatCameraTitle('NIKON CORPORATION', 'NIKON Z 7_3')).assertEqual('Nikon Z7 III');
    });

    it('EXIF 缺字段时逐项兜底', 0, () => {
      expect(formatCameraTitle('NIKON CORPORATION', '')).assertEqual('Nikon');
      expect(formatCameraTitle('', 'NIKON Z 8')).assertEqual('Nikon Z8');
      expect(formatCameraTitle('', 'Z 8', 'NIKON CORPORATION')).assertEqual('Nikon Z8');
      expect(formatCameraTitle('', '')).assertEqual('');
    });

    it('认不出的品牌用清洗后的厂商名', 0, () => {
      expect(prettyMakeName('SIGMA CORPORATION')).assertEqual('Sigma');
      expect(prettyMakeName('Mock')).assertEqual('');
      expect(formatCameraTitle('SIGMA', 'SIGMA fp L')).assertEqual('Sigma fp L');
      expect(cleanCameraModel('SIGMA fp L', CameraBrand.Unknown, 'Sigma')).assertEqual('fp L');
    });

    it('品牌名与型号拆成两段', 0, () => {
      const n = parseCameraTitle('NIKON CORPORATION', 'NIKON Z 8');
      expect(n.brand).assertEqual('Nikon');
      expect(n.model).assertEqual('Z8');
      expect(n.full).assertEqual('Nikon Z8');

      const s = parseCameraTitle('SIGMA', 'SIGMA fp L');
      expect(s.brand).assertEqual('Sigma');
      expect(s.model).assertEqual('fp L');
      expect(s.full).assertEqual('Sigma fp L');
    });

    it('品牌展示名与单字母并写', 0, () => {
      expect(cameraBrandDisplay(CameraBrand.OmSystem)).assertEqual('OM System');
      expect(cameraBrandDisplay(CameraBrand.Unknown)).assertEqual('');
      expect(formatCameraTitle('NIKON CORPORATION', 'Z f')).assertEqual('Nikon Zf');
      expect(formatCameraTitle('NIKON CORPORATION', 'Z 50_2')).assertEqual('Nikon Z50 II');
    });
  });
}
