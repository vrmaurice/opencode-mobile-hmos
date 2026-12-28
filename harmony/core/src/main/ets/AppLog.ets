import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0C0D;

/** The only way to log. IDs, counts, statuses and timings; never tokens, addresses or message text. */
export class AppLog {
  static info(category: string, message: string): void {
    hilog.info(DOMAIN, category, '%{public}s', message);
  }

  static error(category: string, message: string): void {
    hilog.error(DOMAIN, category, '%{public}s', message);
  }
}
