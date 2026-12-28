import { AppLog, Effect, Reducer, Store } from 'core';
import { OpenCodeServer, PairingLink } from 'server';
import { launch } from '../SpikeLaunch';
import {
  Backgrounded,
  Connect,
  ConnectionAction,
  ConnectionFeature,
  ConnectionState,
  Foregrounded,
  Heard,
  MessageRow,
  Pair,
  Reloaded,
  StreamLost
} from './ConnectionFeature';

/** Logs what a script needs to judge a run: counts and lengths, never text or addresses. */
class Logged implements Reducer<ConnectionState, ConnectionAction> {
  private base: ConnectionFeature;
  private phase: string = '';

  constructor(base: ConnectionFeature) {
    this.base = base;
  }

  reduce(state: ConnectionState, action: ConnectionAction): Effect<ConnectionAction> {
    const effect = this.base.reduce(state, action);
    if (state.phase !== this.phase) {
      this.phase = state.phase;
      AppLog.info('spike', `conn phase=${state.phase} opens=${state.opens}`);
    }
    if (action instanceof StreamLost) {
      AppLog.info('spike', `conn lost reason=${(action as StreamLost).reason}`);
    } else if (action instanceof Heard) {
      const type = (action as Heard).event.type;
      if (type !== 'session.text.delta') {
        AppLog.info('spike', `conn event=${type} deltas=${state.deltas}`);
      }
    } else if (action instanceof Reloaded) {
      const saved = state.rows.find((row) => row.id === state.streamedID);
      const match = saved === undefined ? 'none' : String(saved.text === state.streamed);
      AppLog.info('spike', `conn reload rows=${state.rows.length} deltas=${state.deltas} ` +
        `streamedChars=${state.streamed.length} savedChars=${saved?.text.length ?? 0} match=${match}`);
    }
    return effect;
  }
}

@ComponentV2
export struct ConnectionSpike {
  @Local state: ConnectionState = new ConnectionState();
  @Local input: string = launch.pair !== '' ? '' : launch.address;
  private store: Store<ConnectionState, ConnectionAction> | null = null;
  private listener: (foreground: boolean) => void = (foreground: boolean) => {
    this.store?.send(foreground ? new Foregrounded() : new Backgrounded());
  };

  aboutToAppear(): void {
    this.store = new Store<ConnectionState, ConnectionAction>(this.state,
      new Logged(new ConnectionFeature(launch.readTimeout)),
      (error: Error) => AppLog.error('spike', `conn effect failed: ${error.message}`));
    launch.listen(this.listener);
    const given = launch.pair !== '' ? launch.pair : launch.address;
    if (given !== '') {
      this.submit(given);
    }
  }

  aboutToDisappear(): void {
    launch.unlisten(this.listener);
    // Stops the stream with the screen.
    this.store?.send(new Backgrounded());
  }

  /** A pairing link, or a server address typed by hand. */
  private submit(text: string): void {
    const link = PairingLink.decode(text);
    this.store?.send(link !== undefined ? new Pair(link) : new Connect(new OpenCodeServer(text.trim())));
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        TextInput({ text: this.input, placeholder: 'Pairing Link or Server Address' })
          .layoutWeight(1)
          .fontSize(13)
          .onChange((value: string) => {
            this.input = value;
          })
        Button('Connect').fontSize(13).onClick(() => this.submit(this.input))
      }
      .padding({ left: 12, right: 12 })

      Text(`${this.state.phase} · ${this.state.note}`)
        .fontSize(12)
        .fontColor($r('sys.color.font_secondary'))
      Text(this.state.title).fontSize(15).fontWeight(FontWeight.Medium)

      List({ space: 10 }) {
        ForEach(this.state.rows, (row: MessageRow) => {
          ListItem() {
            Column({ space: 2 }) {
              Text(row.role).fontSize(11).fontColor($r('sys.color.font_secondary'))
              Text(row.text).fontSize(14).width('100%')
            }
            .alignItems(HorizontalAlign.Start)
            .padding({ left: 16, right: 16 })
          }
        }, (row: MessageRow) => row.id)
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
  }
}
