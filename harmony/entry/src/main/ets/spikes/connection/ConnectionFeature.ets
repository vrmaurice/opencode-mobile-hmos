// Spike 3 (docs/port-plan.md): connect, list, follow one session's events, and survive losing them.
// REST is authoritative; events fill in the gap until the next read.
import { Effect, EffectContext, Reducer, Send } from 'core';
import { EventStream, MessageInfo, OpenCodeApi, OpenCodeServer, PairingLink, ServerEvent, SessionInfo } from 'server';

const RETRY_MS = 1000;

@ObservedV2
export class MessageRow {
  readonly id: string;
  readonly role: string;
  @Trace text: string;

  constructor(id: string, role: string, text: string) {
    this.id = id;
    this.role = role;
    this.text = text;
  }
}

@ObservedV2
export class ConnectionState {
  @Trace phase: string = 'idle';
  @Trace note: string = '';
  @Trace server: OpenCodeServer | undefined = undefined;
  @Trace sessionID: string = '';
  @Trace title: string = '';
  @Trace rows: MessageRow[] = [];
  /** Times the stream has opened: above 1 means it was lost and recovered. */
  @Trace opens: number = 0;
  @Trace deltas: number = 0;
  /** The reply as the events alone spelled it, to compare with what REST says. */
  @Trace streamedID: string = '';
  @Trace streamed: string = '';
}

export abstract class ConnectionAction {
}

export class Pair extends ConnectionAction {
  readonly link: PairingLink;

  constructor(link: PairingLink) {
    super();
    this.link = link;
  }
}

export class Connect extends ConnectionAction {
  readonly server: OpenCodeServer;

  constructor(server: OpenCodeServer) {
    super();
    this.server = server;
  }
}

export class Connected extends ConnectionAction {
  readonly version: string;
  readonly sessions: SessionInfo[];

  constructor(version: string, sessions: SessionInfo[]) {
    super();
    this.version = version;
    this.sessions = sessions;
  }
}

export class Failed extends ConnectionAction {
  readonly message: string;

  constructor(message: string) {
    super();
    this.message = message;
  }
}

export class Heard extends ConnectionAction {
  readonly event: ServerEvent;

  constructor(event: ServerEvent) {
    super();
    this.event = event;
  }
}

export class StreamLost extends ConnectionAction {
  readonly reason: string;

  constructor(reason: string) {
    super();
    this.reason = reason;
  }
}

export class Reloaded extends ConnectionAction {
  readonly messages: MessageInfo[];

  constructor(messages: MessageInfo[]) {
    super();
    this.messages = messages;
  }
}

export class Backgrounded extends ConnectionAction {
}

export class Foregrounded extends ConnectionAction {
}

function textOf(message: MessageInfo): string {
  if (message.content === undefined) {
    return message.text ?? '';
  }
  return message.content.map((part) => part.type === 'text' ? part.text ?? '' : `› ${part.name ?? part.type}`)
    .join('\n');
}

export class ConnectionFeature implements Reducer<ConnectionState, ConnectionAction> {
  /** 0 is what the stream needs; another value shows what Network Kit does with it. */
  private readTimeout: number;

  constructor(readTimeout: number = 0) {
    this.readTimeout = readTimeout;
  }

  reduce(state: ConnectionState, action: ConnectionAction): Effect<ConnectionAction> {
    if (action instanceof Pair) {
      state.phase = 'pairing';
      return this.pair((action as Pair).link);
    } else if (action instanceof Connect) {
      state.server = (action as Connect).server;
      state.phase = 'connecting';
      return this.connect((action as Connect).server);
    } else if (action instanceof Connected) {
      const connected = action as Connected;
      state.note = `${connected.version} · ${connected.sessions.length} session(s)`;
      const first = connected.sessions.length > 0 ? connected.sessions[0] : undefined;
      state.sessionID = first?.id ?? '';
      state.title = first?.title ?? '';
      state.phase = 'listening';
      return this.listen(state);
    } else if (action instanceof Failed) {
      state.phase = 'failed';
      state.note = (action as Failed).message;
    } else if (action instanceof Heard) {
      return this.heard(state, (action as Heard).event);
    } else if (action instanceof StreamLost) {
      state.phase = 'reconnecting';
      state.note = (action as StreamLost).reason;
    } else if (action instanceof Reloaded) {
      state.rows = (action as Reloaded).messages.slice().reverse()
        .map((message) => new MessageRow(message.id, message.type, textOf(message)));
    } else if (action instanceof Backgrounded) {
      if (state.phase === 'listening' || state.phase === 'reconnecting') {
        state.phase = 'paused';
        return Effect.cancel<ConnectionAction>('events');
      }
    } else if (action instanceof Foregrounded) {
      if (state.phase === 'paused') {
        state.phase = 'listening';
        return this.listen(state);
      }
    }
    return Effect.none<ConnectionAction>();
  }

  private heard(state: ConnectionState, event: ServerEvent): Effect<ConnectionAction> {
    if (event.type === 'server.connected') {
      // There is no replay: whatever was missed is read again.
      state.opens += 1;
      state.phase = 'listening';
      return this.reload(state);
    }
    if (event.sessionID !== state.sessionID) {
      return Effect.none<ConnectionAction>();
    }
    const id = event.messageID ?? '';
    if (event.type === 'session.text.started') {
      state.streamedID = id;
      state.streamed = '';
    } else if (event.type === 'session.text.delta') {
      state.deltas += 1;
      state.streamedID = id;
      state.streamed += event.delta ?? '';
      const row = state.rows.find((candidate) => candidate.id === id);
      if (row === undefined) {
        state.rows.push(new MessageRow(id, 'assistant', event.delta ?? ''));
      } else {
        row.text += event.delta ?? '';
      }
    } else if (event.type === 'session.execution.succeeded' || event.type === 'session.execution.failed' ||
      event.type === 'session.step.ended') {
      return this.reload(state);
    }
    return Effect.none<ConnectionAction>();
  }

  private pair(link: PairingLink): Effect<ConnectionAction> {
    return Effect.run<ConnectionAction>(async (send: Send<ConnectionAction>) => {
      try {
        send(new Connect(await OpenCodeApi.redeem(link)));
      } catch (error) {
        send(new Failed((error as Error).message));
      }
    });
  }

  private connect(server: OpenCodeServer): Effect<ConnectionAction> {
    return Effect.run<ConnectionAction>(async (send: Send<ConnectionAction>) => {
      try {
        const api = new OpenCodeApi(server);
        const version = await api.version();
        send(new Connected(version, await api.sessions()));
      } catch (error) {
        send(new Failed((error as Error).message));
      }
    }).cancellable('connect', true);
  }

  private reload(state: ConnectionState): Effect<ConnectionAction> {
    const server = state.server;
    const sessionID = state.sessionID;
    if (server === undefined || sessionID === '') {
      return Effect.none<ConnectionAction>();
    }
    return Effect.run<ConnectionAction>(async (send: Send<ConnectionAction>) => {
      try {
        send(new Reloaded(await new OpenCodeApi(server).messages(sessionID)));
      } catch (error) {
        send(new StreamLost((error as Error).message));
      }
    }).cancellable('reload', true);
  }

  /** Runs until cancelled, reopening the stream whenever it ends. */
  private listen(state: ConnectionState): Effect<ConnectionAction> {
    const server = state.server;
    if (server === undefined) {
      return Effect.none<ConnectionAction>();
    }
    const readTimeout = this.readTimeout;
    return Effect.run<ConnectionAction>(async (send: Send<ConnectionAction>, context: EffectContext) => {
      while (!context.isCancelled) {
        const reason = await new Promise<string>((resolve) => {
          const stream = new EventStream();
          context.onCancel(() => {
            stream.close();
            resolve('cancelled');
          });
          if (context.isCancelled) {
            return;
          }
          try {
            stream.open(server, (event) => send(new Heard(event)), (ended) => resolve(ended), readTimeout);
          } catch (error) {
            resolve((error as Error).message);
          }
        });
        if (context.isCancelled) {
          return;
        }
        send(new StreamLost(reason));
        await new Promise<void>((resolve) => {
          setTimeout(resolve, RETRY_MS);
        });
      }
    }).cancellable('events', true);
  }
}
