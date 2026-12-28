// `GET /api/event` over `requestInStream`. One use: open once, and it ends once.
import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { endpoint, requestHeaders } from './Api';
import { ServerEvent, SseParser } from './Events';
import { OpenCodeServer } from './Models';

/** To the first line, and then between lines (heartbeats come every 15 s). */
const CONNECT_DEADLINE_MS = 4500;
const IDLE_DEADLINE_MS = 45000;

export class EventStream {
  private request: http.HttpRequest = http.createHttp();
  private parser: SseParser = new SseParser();
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  private watchdog: number = -1;
  private done: boolean = false;
  private onEvent: (event: ServerEvent) => void = () => {
  };
  private onEnd: (reason: string) => void = () => {
  };

  /**
   * `readTimeout` must be 0: it caps the whole transfer, not the gap between chunks, so any other
   * value cuts a healthy stream.
   */
  open(server: OpenCodeServer, onEvent: (event: ServerEvent) => void, onEnd: (reason: string) => void,
    readTimeout: number = 0): void {
    this.onEvent = onEvent;
    this.onEnd = onEnd;
    const headers = requestHeaders(server);
    headers['Accept'] = 'text/event-stream';
    this.request.on('dataReceive', (data: ArrayBuffer) => this.receive(data));
    this.request.on('dataEnd', () => this.finish('ended'));
    this.arm(CONNECT_DEADLINE_MS);
    this.request.requestInStream(endpoint(server, '/api/event'), {
      header: headers,
      connectTimeout: CONNECT_DEADLINE_MS,
      readTimeout: readTimeout
    }).then((code: number) => this.finish(code === 200 ? 'ended' : `HTTP ${code}`),
      (error: Error) => this.finish(`error ${error.message}`));
  }

  /** Stops quietly: `onEnd` is not called. */
  close(): void {
    this.done = true;
    clearTimeout(this.watchdog);
    this.request.off('dataReceive');
    this.request.off('dataEnd');
    this.request.destroy();
  }

  private receive(data: ArrayBuffer): void {
    if (this.done) {
      return;
    }
    try {
      // `stream: true` keeps a character split across chunks for the next one.
      const chunk = this.parser.feed(this.decoder.decodeToString(new Uint8Array(data), { stream: true }));
      if (chunk.lines > 0) {
        this.arm(IDLE_DEADLINE_MS);
      }
      chunk.payloads.forEach((payload) => {
        const event = ServerEvent.decode(payload);
        if (event !== undefined && !this.done) {
          this.onEvent(event);
        }
      });
    } catch (error) {
      this.finish((error as Error).message);
    }
  }

  private arm(delay: number): void {
    clearTimeout(this.watchdog);
    this.watchdog = setTimeout(() => this.finish('silent past its deadline'), delay);
  }

  private finish(reason: string): void {
    if (this.done) {
      return;
    }
    this.close();
    this.onEnd(reason);
  }
}
