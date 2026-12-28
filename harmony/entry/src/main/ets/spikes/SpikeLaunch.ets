// Lets a script open a spike: aa start ... --ps spike transcript --ps list repeat
import { Want } from '@kit.AbilityKit';
import { SpikeConfig } from './transcript/TranscriptSpike';

class SpikeLaunch {
  spike: string = '';
  transcript: SpikeConfig = new SpikeConfig();
  address: string = '';
  pair: string = '';
  /** Shows the app in another language than the phone's, such as `zh-Hans` or `en`. */
  language: string = '';
  readTimeout: number = 0;
  /** Logs frame timing of the real app every five seconds. */
  measures: boolean = false;
  private listeners: ((foreground: boolean) => void)[] = [];

  listen(listener: (foreground: boolean) => void): void {
    this.listeners.push(listener);
  }

  unlisten(listener: (foreground: boolean) => void): void {
    this.listeners = this.listeners.filter((other) => other !== listener);
  }

  /** Told by the ability when the app leaves or returns to the screen. */
  moved(foreground: boolean): void {
    this.listeners.forEach((listener) => listener(foreground));
  }

  read(want: Want): void {
    this.spike = this.value(want, 'spike', '');
    this.address = this.value(want, 'address', '');
    this.pair = this.value(want, 'pair', '');
    this.language = this.value(want, 'language', '');
    this.measures = this.value(want, 'fps', 'no') === 'yes';
    this.readTimeout = Number(this.value(want, 'readTimeout', '0'));
    const config = new SpikeConfig();
    config.rows = Number(this.value(want, 'rows', '2000'));
    config.preload = Number(this.value(want, 'preload', '0'));
    config.stream = this.value(want, 'stream', 'no') === 'yes';
    config.markdown = this.value(want, 'markdown', 'no') === 'yes';
    config.auto = this.value(want, 'auto', 'no') === 'yes';
    config.repeat = this.value(want, 'list', 'lazy') === 'repeat';
    config.stackFromEnd = this.value(want, 'stack', 'no') === 'yes';
    config.keepPosition = this.value(want, 'keep', 'yes') === 'yes';
    config.scrollToFollow = this.value(want, 'follow', 'scroll') === 'scroll';
    config.blocks = this.value(want, 'blocks', 'yes') === 'yes';
    this.transcript = config;
  }

  private value(want: Want, key: string, fallback: string): string {
    const found = want.parameters?.[key];
    return typeof found === 'string' ? found : fallback;
  }
}

export const launch = new SpikeLaunch();
