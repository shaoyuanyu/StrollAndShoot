import { describe, it, expect } from '@ohos/hypium';
import { DoubleTap } from '../main/ets/utils/DoubleTap';

const UP_AT = 1000;

export default function doubleTapTest() {
  describe('DoubleTap', () => {
    it('300ms 内、落点相同的第二击算双击', 0, () => {
      expect(DoubleTap.isSecondTap(UP_AT, 200, 300, UP_AT + 200, 200, 300)).assertTrue();
      // 轻微抖动也还算同一点
      expect(DoubleTap.isSecondTap(UP_AT, 200, 300, UP_AT + 120, 204, 296)).assertTrue();
    });

    it('超过 300ms 就不再算双击', 0, () => {
      expect(DoubleTap.isSecondTap(UP_AT, 200, 300, UP_AT + 301, 200, 300)).assertFalse();
      expect(DoubleTap.isSecondTap(UP_AT, 200, 300, UP_AT + 800, 200, 300)).assertFalse();
    });

    it('时间窗口边界正好 300ms 仍算双击（官方多击规则是「不超过 300ms」）', 0, () => {
      expect(DoubleTap.isSecondTap(UP_AT, 200, 300, UP_AT + DoubleTap.WINDOW_MS, 200, 300))
        .assertTrue();
    });

    it('落点距离超过 60vp 不算双击', 0, () => {
      expect(DoubleTap.isSecondTap(UP_AT, 200, 300, UP_AT + 100, 261, 300)).assertFalse();
      expect(DoubleTap.isSecondTap(UP_AT, 200, 300, UP_AT + 100, 200, 239)).assertFalse();
      // 斜向按直线距离算：43,43 已经超过 60vp
      expect(DoubleTap.isSecondTap(UP_AT, 200, 300, UP_AT + 100, 243, 343)).assertFalse();
      // 42,42 的直线距离约 59.4vp，仍在容差内
      expect(DoubleTap.isSecondTap(UP_AT, 200, 300, UP_AT + 100, 242, 342)).assertTrue();
    });

    it('落点距离边界正好 60vp 仍算双击', 0, () => {
      expect(DoubleTap.isSecondTap(UP_AT, 200, 300, UP_AT + 100, 260, 300)).assertTrue();
    });

    it('没有上一击时不算双击', 0, () => {
      expect(DoubleTap.isSecondTap(0, 200, 300, UP_AT, 200, 300)).assertFalse();
      expect(DoubleTap.isSecondTap(-1, 200, 300, UP_AT, 200, 300)).assertFalse();
    });

    it('时间倒退（系统时间被改）时不算双击', 0, () => {
      expect(DoubleTap.isSecondTap(UP_AT, 200, 300, UP_AT - 1, 200, 300)).assertFalse();
    });

    it('显隐防抖必须比双击判定窗口长', 0, () => {
      expect(DoubleTap.TOGGLE_DELAY_MS > DoubleTap.WINDOW_MS).assertTrue();
      // 余量至少 40ms：第二击的按下事件可能晚于定时器送达
      expect(DoubleTap.TOGGLE_DELAY_MS - DoubleTap.WINDOW_MS >= 40).assertTrue();
    });
  });
}
