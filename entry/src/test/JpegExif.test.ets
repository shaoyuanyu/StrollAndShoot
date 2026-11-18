import { describe, it, expect } from '@ohos/hypium';
import { JpegExif } from '../main/ets/utils/JpegExif';

function u16(data: Uint8Array, pos: number): number {
  return data[pos] | (data[pos + 1] << 8);
}

function u32(data: Uint8Array, pos: number): number {
  return (data[pos] | (data[pos + 1] << 8) | (data[pos + 2] << 16)) +
    data[pos + 3] * 0x1000000;
}

function putU16(data: Uint8Array, pos: number, v: number): void {
  data[pos] = v & 0xFF;
  data[pos + 1] = (v >>> 8) & 0xFF;
}

function putU32(data: Uint8Array, pos: number, v: number): void {
  data[pos] = v & 0xFF;
  data[pos + 1] = (v >>> 8) & 0xFF;
  data[pos + 2] = (v >>> 16) & 0xFF;
  data[pos + 3] = (v >>> 24) & 0xFF;
}

/** 构造一张最小的 APP1/Exif 段：IFD0 + Exif SubIFD。 */
function makeExifSegment(): Uint8Array {
  const tiffLen = 80;
  const segment = new Uint8Array(4 + 6 + tiffLen);
  segment[0] = 0xFF;
  segment[1] = 0xE1;
  const app1Len = segment.length - 2;
  segment[2] = (app1Len >>> 8) & 0xFF;
  segment[3] = app1Len & 0xFF;
  segment[4] = 0x45; // E
  segment[5] = 0x78; // x
  segment[6] = 0x69; // i
  segment[7] = 0x66; // f
  segment[8] = 0;
  segment[9] = 0;
  const t = 10;
  segment[t] = 0x49; // II
  segment[t + 1] = 0x49;
  putU16(segment, t + 2, 42);
  putU32(segment, t + 4, 8); // IFD0
  const ifd0 = t + 8;
  putU16(segment, ifd0, 3);
  let e = ifd0 + 2;
  // Orientation = 6 (被拍立得/竖拍原图常见)
  putU16(segment, e, 0x0112); putU16(segment, e + 2, 3); putU32(segment, e + 4, 1);
  putU16(segment, e + 8, 6);
  e += 12;
  // ImageWidth = 4000
  putU16(segment, e, 0x0100); putU16(segment, e + 2, 4); putU32(segment, e + 4, 1);
  putU32(segment, e + 8, 4000);
  e += 12;
  // ExifIFD 指针
  putU16(segment, e, 0x8769); putU16(segment, e + 2, 4); putU32(segment, e + 4, 1);
  putU32(segment, e + 8, 50);
  putU32(segment, ifd0 + 2 + 3 * 12, 0); // 没有 IFD1
  const sub = t + 50;
  putU16(segment, sub, 2);
  e = sub + 2;
  putU16(segment, e, 0xA002); putU16(segment, e + 2, 4); putU32(segment, e + 4, 1);
  putU32(segment, e + 8, 4000);
  e += 12;
  putU16(segment, e, 0xA003); putU16(segment, e + 2, 4); putU32(segment, e + 4, 1);
  putU32(segment, e + 8, 3000);
  putU32(segment, sub + 2 + 2 * 12, 0);
  return segment;
}

function toBuffer(data: Uint8Array): ArrayBuffer {
  const out = new ArrayBuffer(data.length);
  new Uint8Array(out).set(data);
  return out;
}

function makeBorderJpeg(): Uint8Array {
  const app0Len = 16;
  const data = new Uint8Array(2 + 2 + app0Len + 2 + 2);
  data[0] = 0xFF; data[1] = 0xD8;
  data[2] = 0xFF; data[3] = 0xE0;
  data[4] = (app0Len >>> 8) & 0xFF;
  data[5] = app0Len & 0xFF;
  data[6] = 0x4A; data[7] = 0x46; data[8] = 0x49; data[9] = 0x46; // JFIF
  putU16(data, 2 + 2 + app0Len, 0xFFD9); // EOI
  return data;
}

function makeOriginal(): Uint8Array {
  const segment = makeExifSegment();
  const out = new Uint8Array(2 + segment.length + 2);
  out[0] = 0xFF; out[1] = 0xD8;
  out.set(segment, 2);
  out[2 + segment.length] = 0xFF;
  out[3 + segment.length] = 0xD9;
  return out;
}

export default function jpegExifTest() {
  describe('JpegExif', () => {
    it('能从原图找到 APP1 段', 0, () => {
      const seg = JpegExif.findExifSegment(makeOriginal());
      expect(seg !== null).assertTrue();
      expect(seg!.length).assertEqual(makeExifSegment().length);
      expect(seg![1]).assertEqual(0xE1);
    });

    it('插入边框后方向归一并更新画布尺寸', 0, () => {
      const out = new Uint8Array(JpegExif.inject(toBuffer(makeBorderJpeg()),
        makeOriginal(), 1200, 800));
      // APP0 结束在 20，EXIF 从 20 开始
      const seg = 20;
      expect(out[seg]).assertEqual(0xFF);
      expect(out[seg + 1]).assertEqual(0xE1);
      const t = seg + 10;
      const ifd0 = t + u32(out, t + 4);
      let e = ifd0 + 2;
      expect(u16(out, e)).assertEqual(0x0112);
      expect(u16(out, e + 8)).assertEqual(1);
      e += 12;
      expect(u16(out, e)).assertEqual(0x0100);
      expect(u32(out, e + 8)).assertEqual(1200);
      e += 12;
      const sub = t + u32(out, e + 8);
      expect(u16(out, sub)).assertEqual(2);
      expect(u32(out, sub + 2 + 8)).assertEqual(1200);
      expect(u32(out, sub + 2 + 12 + 8)).assertEqual(800);
    });

    it('原图没有 EXIF 时原样返回边框', 0, () => {
      const border = makeBorderJpeg();
      const original = new Uint8Array([0xFF, 0xD8, 0xFF, 0xD9]);
      const out = JpegExif.inject(toBuffer(border), original, 1200, 800);
      expect(out.byteLength).assertEqual(border.length);
    });
  });
}
