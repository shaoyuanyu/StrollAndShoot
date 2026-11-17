/**
 * 预览器里「双击 / 单击」的时间与落点判据。
 *
 * 预览器的「单击显隐标题栏/操作栏」与「双击放大/复原」会同时出现：双击在触摸层
 * 就是两次完整点击（每次抬手都会走 `onTouch` Up）。单击先等 `WINDOW_MS`，窗口内
 * 没有第二击才按单击显隐；第二击在窗口内按下则撤销这次单击。
 *
 * 窗口取 200ms，比系统 TapGesture 的多击超时（300ms，见官方 `count` 说明）更紧：
 * 系统仍会在 300ms 内识别双击（缩放照旧），200–300ms 之间的第二次点击在本页
 * 会被当成一次新的单击——两下各翻一次，控件净状态不变。要改等待时长只改这里。
 *
 * 落点容差 60vp 与官方 TapGesture 的多击位置判据一致（超出 60vp 不算双击）。
 *
 * 本类不依赖 ArkUI，可在 Local Test 里直接用。
 */
export class DoubleTap {
  /** 双击判定窗口（ms），也是单击显隐的等待时长：上一根手指抬起 → 下一根手指按下。 */
  static readonly WINDOW_MS: number = 200;
  /** 多击判定的落点容差（vp，两点间直线距离）。 */
  static readonly POSITION_VP: number = 60;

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
