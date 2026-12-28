// A session's messages as the app keeps them: read over REST, then moved along by live events until
// the next read replaces them.
import { t } from 'core';
import { MessageAttachment } from 'media';
import { MessageFailure, MessageFile, MessageInfo, MessagePart, ServerEvent } from 'server';

/** A stop the reader asked for (Stop, or a denied request) is no failure. */
function isStop(type: string | undefined): boolean {
  return type === 'aborted' || type === 'permission.rejected';
}

export class ToolCall {
  id: string;
  name: string;
  /** `running`, `completed` or `error`. */
  status: string = 'running';
  input: Record<string, Object> = {};
  output: string = '';
  failure: string = '';
  /** Someone stopped the run or denied the request: not a failure. */
  stopped: boolean = false;

  constructor(id: string, name: string) {
    this.id = id;
    this.name = name;
  }

  private text(key: string): string {
    const value = this.input[key];
    return typeof value === 'string' ? value : '';
  }

  /** One line naming what it did: “Read SessionView.swift”. */
  get title(): string {
    const path = this.text('path') || this.text('filePath') || this.text('file');
    const file = path.split('/').pop() ?? '';
    const detail = file || this.text('description') || this.text('pattern') || this.text('query') ||
    this.text('url') || this.text('command');
    const verb = this.name.charAt(0).toUpperCase() + this.name.substring(1).replace(/[_-]/g, ' ');
    return detail === '' ? t(verb) : `${t(verb)} ${detail}`;
  }

  get command(): string {
    return this.text('command');
  }
}

export class LivePart {
  /** Among the message's text parts, as events count them; -1 for a tool. */
  ordinal: number = -1;
  text: string = '';
  tool: ToolCall | undefined = undefined;
}

export class LiveMessage {
  readonly id: string;
  readonly type: string;
  text: string = '';
  files: MessageAttachment[] = [];
  /** A compaction's: `running`, `completed` or `failed`. */
  status: string = '';
  /** What a compaction kept, in Markdown. */
  summary: string = '';
  parts: LivePart[] = [];
  failure: string = '';
  /** Someone stopped the run here: not a failure. */
  stopped: boolean = false;
  /** `sending` or `failed` for a message this phone sent that the server hasn't shown yet. */
  delivery: string = '';
  /** The server has it, and the agent hasn't reached it. */
  waiting: boolean = false;

  constructor(id: string, type: string) {
    this.id = id;
    this.type = type;
  }

  static from(info: MessageInfo): LiveMessage {
    const message = new LiveMessage(info.id, info.type);
    message.text = (info.type === 'synthetic' ? info.description : info.text) ?? '';
    message.status = info.status ?? '';
    message.summary = info.summary ?? '';
    message.files = (info.files ?? []).map((file: MessageFile, index: number) =>
    MessageAttachment.from(`${info.id}:${index}`, file));
    message.stopped = isStop(info.error?.type);
    message.failure = info.error === undefined || message.stopped ? '' : LiveMessage.reason(info.error);
    let ordinal = 0;
    (info.content ?? []).forEach((part: MessagePart) => {
      const live = new LivePart();
      if (part.type === 'text') {
        live.ordinal = ordinal;
        ordinal += 1;
        live.text = part.text ?? '';
      } else if (part.type === 'tool') {
        const call = new ToolCall(part.id ?? '', part.name ?? 'tool');
        call.status = part.state?.status ?? 'completed';
        // Text while the model is still writing it.
        call.input = typeof part.state?.input === 'object' ? part.state.input : {};
        call.output = (part.state?.content ?? []).map((content) => content.text ?? '').join('\n');
        call.failure = part.state?.error?.message ?? '';
        call.stopped = isStop(part.state?.error?.type);
        live.tool = call;
      } else {
        return;
      }
      message.parts.push(live);
    });
    return message;
  }

  /** The server is summing up the session to make room. */
  get isCompacting(): boolean {
    return this.type === 'compaction' && this.status === 'running';
  }

  static compacting(id: string): LiveMessage {
    const message = new LiveMessage(id, 'compaction');
    message.status = 'running';
    return message;
  }

  /** Providers put raw JSON after the words. */
  private static reason(error: MessageFailure): string {
    const raw = error.message ?? '';
    return raw.split('{')[0].replace(/[\s:]+$/, '') || raw || 'The run failed';
  }

  /** Applies a live event; false when it changes nothing shown. */
  apply(event: ServerEvent): boolean {
    if (event.type.startsWith('session.text.')) {
      let part = this.parts.find((candidate) => candidate.ordinal === event.ordinal);
      if (part === undefined) {
        part = new LivePart();
        part.ordinal = event.ordinal;
        this.parts.push(part);
      }
      if (event.type === 'session.text.delta') {
        part.text += event.delta ?? '';
      } else if (event.type === 'session.text.ended') {
        part.text = event.text ?? part.text;
      }
      return true;
    }
    if (event.type.startsWith('session.tool.') && event.toolID !== '') {
      let call = this.parts.find((candidate) => candidate.tool?.id === event.toolID)?.tool;
      if (call === undefined) {
        call = new ToolCall(event.toolID, event.toolName ?? 'tool');
        const part = new LivePart();
        part.tool = call;
        this.parts.push(part);
      }
      call.name = event.toolName ?? call.name;
      call.input = event.input ?? call.input;
      if (event.type === 'session.tool.success') {
        call.status = 'completed';
        call.output = event.output ?? call.output;
      } else if (event.type === 'session.tool.failed') {
        call.status = 'error';
        call.failure = event.failure ?? 'Failed';
        call.stopped = isStop(event.failureType);
      }
      return true;
    }
    return false;
  }
}
