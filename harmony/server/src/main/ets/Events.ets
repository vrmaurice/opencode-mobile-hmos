// The live event stream: `data: {json}` lines and `: heartbeat` comments, nothing else.
import { OpenCodeClientError } from './Models';
import { ToolContent, ToolError } from './Payloads';

const MAX_LINE = 16 * 1024 * 1024;

export class SseChunk {
  /** Complete lines seen, heartbeats included: any of them shows the stream is alive. */
  lines: number = 0;
  payloads: string[] = [];
}

/** Joins chunks into lines; a chunk can end anywhere. */
export class SseParser {
  private pending: string = '';

  feed(text: string): SseChunk {
    const chunk = new SseChunk();
    const parts = (this.pending + text).split('\n');
    this.pending = parts.pop() ?? '';
    if (this.pending.length > MAX_LINE) {
      throw new OpenCodeClientError('The event stream sent an oversized frame.');
    }
    parts.forEach((part) => {
      const line = part.endsWith('\r') ? part.substring(0, part.length - 1) : part;
      if (line === '') {
        return;
      }
      chunk.lines += 1;
      if (line.startsWith('data:')) {
        chunk.payloads.push(line.substring(5));
      }
    });
    return chunk;
  }
}

interface EventData {
  sessionID?: string;
  assistantMessageID?: string;
  /** The request a compaction answers: its message's ID. */
  inputID?: string;
  ordinal?: number;
  delta?: string;
  text?: string;
  /** The tool call. */
  id?: string;
  name?: string;
  input?: Record<string, Object>;
  content?: ToolContent[];
  error?: ToolError;
  reason?: string;
}

interface Envelope {
  type?: string;
  data?: EventData;
  _tag?: string;
}

export class ServerEvent {
  readonly type: string;
  readonly sessionID: string | undefined;
  readonly messageID: string | undefined;
  readonly ordinal: number;
  readonly delta: string | undefined;
  readonly text: string | undefined;
  /** Set for `session.tool.*`. */
  toolID: string = '';
  toolName: string | undefined = undefined;
  input: Record<string, Object> | undefined = undefined;
  output: string | undefined = undefined;
  failure: string | undefined = undefined;
  failureType: string | undefined = undefined;
  reason: string | undefined = undefined;
  inputID: string | undefined = undefined;

  constructor(type: string, sessionID?: string, messageID?: string, ordinal: number = 0, delta?: string,
    text?: string) {
    this.type = type;
    this.sessionID = sessionID;
    this.messageID = messageID;
    this.ordinal = ordinal;
    this.delta = delta;
    this.text = text;
  }

  /** `undefined` for a frame that isn't an event; throws for a server failure frame. */
  static decode(payload: string): ServerEvent | undefined {
    let envelope: Envelope;
    try {
      envelope = JSON.parse(payload) as Envelope;
    } catch (error) {
      return undefined;
    }
    if (envelope._tag !== undefined) {
      throw new OpenCodeClientError('The event stream reported a server failure.');
    }
    if (typeof envelope.type !== 'string') {
      return undefined;
    }
    const data = envelope.data;
    const event = new ServerEvent(envelope.type, data?.sessionID, data?.assistantMessageID, data?.ordinal ?? 0,
      data?.delta, data?.text);
    event.toolID = data?.id ?? '';
    event.toolName = data?.name;
    event.input = data?.input;
    event.output = data?.content?.filter((part) => part.type === 'text').map((part) => part.text ?? '').join('\n');
    event.failure = data?.error?.message;
    event.failureType = data?.error?.type;
    event.reason = data?.reason;
    event.inputID = data?.inputID;
    return event;
  }
}
