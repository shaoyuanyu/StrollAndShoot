/**
 * 捏合手势的性能探针（从 PhotoViewer 抽出的共享工具）。
 *
 * 一次捏合结束时输出一行，用来区分「UI 线程被拖住」和「渲染侧成本高」：
 *   - fps 掉、gapMax 变大 → UI 线程被重建 / GC / 解码回调拖住；
 *   - fps 正常但不跟手   → 渲染侧（模糊、图层、大位图）。
 * 只在手势结束时打一行，不落在逐帧热路径上。
 */
import { displaySync } from '@kit.ArkGraphics2D';

export class PinchPerf {
  private frames: number = 0;
  private lastFrameNs: number = 0;
  private maxFrameGapMs: number = 0;
  private lateFrames: number = 0;
  private updates: number = 0;
  private workMaxMs: number = 0;
  private startMs: number = 0;
  private sync: displaySync.DisplaySync | null = null;

  begin(): void {
    this.frames = 0;
    this.lastFrameNs = 0;
    this.maxFrameGapMs = 0;
    this.lateFrames = 0;
    this.updates = 0;
    this.workMaxMs = 0;
    this.startMs = Date.now();
    try {
      if (this.sync === null) {
        this.sync = displaySync.create();
        this.sync.setExpectedFrameRateRange({ expected: 60, min: 30, max: 120 });
        this.sync.on('frame', (info: displaySync.IntervalInfo) => { this.onFrame(info); });
      }
      this.sync.start();
    } catch (_e) {
      // 拿不到帧回调也不影响手势，只是少了 fps 数据
      this.sync = null;
    }
  }

  private onFrame(info: displaySync.IntervalInfo): void {
    this.frames++;
    if (this.lastFrameNs > 0) {
      const gapMs = (info.timestamp - this.lastFrameNs) / 1000000;
      if (gapMs > this.maxFrameGapMs) { this.maxFrameGapMs = gapMs; }
      if (gapMs > 20) { this.lateFrames++; }
    }
    this.lastFrameNs = info.timestamp;
  }

  /** 记录一次 onActionUpdate 的处理耗时（ms）。 */
  update(workMs: number): void {
    this.updates++;
    if (workMs > this.workMaxMs) { this.workMaxMs = workMs; }
  }

  /** 结束采样并返回帧摘要；不要求有 update() 调用（转场用）。 */
  endFramesOnly(): string {
    if (this.sync !== null) {
      try { this.sync.stop(); } catch (_e) { /* ignore */ }
    }
    if (this.frames === 0) { return ''; }
    const ms = Math.max(1, Date.now() - this.startMs);
    const fps = this.frames * 1000 / ms;
    return `frames=${this.frames}, fps=${fps.toFixed(0)}, ` +
      `lateFrames=${this.lateFrames}, gapMax=${this.maxFrameGapMs.toFixed(0)}ms`;
  }

  /** 结束一次捏合，返回一行摘要；没收到捏合事件时返回空串。 */
  end(): string {
    if (this.sync !== null) {
      try { this.sync.stop(); } catch (_e) { /* ignore */ }
    }
    if (this.updates === 0) { return ''; }
    const ms = Math.max(1, Date.now() - this.startMs);
    const fps = this.frames > 0 ? this.frames * 1000 / ms : 0;
    return `updates=${this.updates}, frames=${this.frames}, fps=${fps.toFixed(0)}, ` +
      `lateFrames=${this.lateFrames}, gapMax=${this.maxFrameGapMs.toFixed(0)}ms, ` +
      `workMax=${this.workMaxMs}ms`;
  }
}
