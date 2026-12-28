import { FrameCallback } from '@kit.ArkUI';

export class FrameSummary {
  frames: number = 0;
  p50: number = 0;
  p95: number = 0;
  p99: number = 0;
  max: number = 0;
  over17: number = 0;
  over34: number = 0;
  /** What the app had just done before each frame over 34 ms, counted by label. */
  slow: string = '';
}

/** Records the time between UI-thread frame callbacks; it does not see render-service drops. One use each. */
export class FrameMeter extends FrameCallback {
  private context: UIContext;
  private running: boolean = false;
  private last: number = 0;
  private gaps: number[] = [];
  private event: string = 'none';
  private slow: Map<string, number> = new Map();

  constructor(context: UIContext) {
    super();
    this.context = context;
  }

  mark(event: string): void {
    this.event = event;
  }

  start(): void {
    this.running = true;
    this.context.postFrameCallback(this);
  }

  stop(): FrameSummary {
    this.running = false;
    const sorted = this.gaps.slice().sort((a, b) => a - b);
    const summary = new FrameSummary();
    if (sorted.length === 0) {
      return summary;
    }
    const at = (share: number): number => Math.round(sorted[Math.floor((sorted.length - 1) * share)] * 10) / 10;
    summary.frames = sorted.length;
    summary.p50 = at(0.5);
    summary.p95 = at(0.95);
    summary.p99 = at(0.99);
    summary.max = at(1);
    summary.over17 = sorted.filter((gap) => gap > 17.5).length;
    summary.over34 = sorted.filter((gap) => gap > 34).length;
    const labels: string[] = [];
    this.slow.forEach((count: number, label: string) => {
      labels.push(`${label}:${count}`);
    });
    summary.slow = labels.join(',');
    return summary;
  }

  onFrame(frameTimeInNano: number): void {
    if (!this.running) {
      return;
    }
    if (this.last > 0) {
      const gap = (frameTimeInNano - this.last) / 1000000;
      this.gaps.push(gap);
      if (gap > 34) {
        this.slow.set(this.event, (this.slow.get(this.event) ?? 0) + 1);
      }
      this.event = 'none';
    }
    this.last = frameTimeInNano;
    this.context.postFrameCallback(this);
  }
}
