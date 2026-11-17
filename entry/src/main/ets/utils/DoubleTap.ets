/**
 * 预览器里「双击 / 单击」的时间与落点判据。
 *
 * 官方 TapGesture 的多击规则（API 11+）：上一次的最后一根手指抬起和下一次的
 * 第一根手指按下的超时时间为 300ms；上次点击的位置与当前点击的位置距离超过
 * 60vp 时手势识别失败。预览器的「单击显隐标题栏/操作栏」与「双击放大/复原」
 * 会同时出现，必须按同一套判据区分：窗口内、落点相近的第二次按下，就是双击的
 * 第二击，不能再当成一次新的单击。
 *
 * 本类不依赖 ArkUI，可在 Local Test 里直接用。
 */
export class DoubleTap {
  /** 多击判定的时间窗口（ms）：上一根手指抬起 → 下一根手指按下。 */
  static readonly WINDOW_MS: number = 300;
  /** 多击判定的落点容差（vp，两点间直线距离）。 */
  static readonly POSITION_VP: number = 60;
  /**
   * 单击显隐的防抖时长（ms）：比判定窗口多留 80ms。
   *
   * 第二击的「按下」可能晚于定时器才送到页面（UI 线程在解码/布局时会忙），
   * 余量太小会让双击的两下各触发一次显隐，观感就是闪一下。不要把它调到
   * 等于 WINDOW_MS。
   */
  static readonly TOGGLE_DELAY_MS: number = DoubleTap.WINDOW_MS + 80;

  /**
   * 判断这次按下（now / x / y）是不是上一次单击抬手（lastUpAt / lastX / lastY）
   * 的双击第二击。
   *
   * `lastUpAt <= 0` 表示没有待判定的上一击（刚完成一次显隐、或这一笔是新一轮
   * 触摸的第一击）。
   */
  static isSecondTap(lastUpAt: number, lastX: number, lastY: number,
    now: number, x: number, y: number): boolean {
    if (!(lastUpAt > 0) || !(now >= lastUpAt)) {
      return false;
    }
    if (now - lastUpAt > DoubleTap.WINDOW_MS) {
      return false;
    }
    const dx = x - lastX;
    const dy = y - lastY;
    return dx * dx + dy * dy <= DoubleTap.POSITION_VP * DoubleTap.POSITION_VP;
  }
}
