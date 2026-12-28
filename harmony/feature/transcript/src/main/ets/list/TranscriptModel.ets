// Messages to rows. One row per reply block, so streaming only lays out the last (spike 1), and
// every change goes through `onDatasetChange` (mixing it with `onDataAdd` crashes LazyForEach).
import { MessageAttachment } from 'media';
import { MarkdownBlock } from '../markdown/MarkdownBlocks';
import { MarkdownStream } from '../markdown/MarkdownStream';
import { LiveMessage, ToolCall } from './Messages';

/** More rows at once are a refresh or a page, not arrivals. */
const MOST_ARRIVALS = 4;
/** How long after it was added a row may still fade in, in ms. */
const ARRIVAL_WINDOW = 500;

export enum RowKind {
  User,
  Block,
  Tools,
  Notice,
  Compaction,
  Failure,
  Working
}

@ObservedV2
export class TranscriptRow {
  readonly id: string;
  readonly kind: RowKind;
  /** Everything shown, as text: rows with equal keys draw the same. */
  key: string = '';
  @Trace text: string = '';
  @Trace files: MessageAttachment[] = [];
  /** A compaction's `running`, `completed` or `failed`, and what it kept. */
  @Trace status: string = '';
  @Trace summary: string = '';
  @Trace delivery: string = '';
  @Trace block: MarkdownBlock | undefined = undefined;
  @Trace tools: ToolCall[] = [];
  @Trace expanded: boolean = false;
  /** When it joined the end of a transcript on screen; 0 for one that was read with the rest. */
  arrived: number = 0;
  /** The gap above, set by what the row follows. */
  @Trace above: number = 8;

  constructor(id: string, kind: RowKind) {
    this.id = id;
    this.kind = kind;
  }

  /** Asked once, as its view is made: a row scrolled back to doesn't arrive again. */
  takeArrival(): boolean {
    const isNew = Date.now() - this.arrived < ARRIVAL_WINDOW;
    this.arrived = 0;
    return isNew;
  }

  /** Takes another build's content, keeping identity and what the person opened. */
  take(other: TranscriptRow): void {
    if (this.above !== other.above) {
      this.above = other.above;
    }
    if (this.key === other.key) {
      return;
    }
    this.key = other.key;
    this.text = other.text;
    this.files = other.files;
    this.status = other.status;
    this.summary = other.summary;
    this.delivery = other.delivery;
    this.block = other.block;
    this.tools = other.tools;
  }
}

class CachedText {
  text: string = '';
  stream: MarkdownStream = new MarkdownStream();
  blocks: MarkdownBlock[] = [];
  done: boolean = false;
}

@ObservedV2
export class TranscriptModel implements IDataSource {
  private static made: number = 0;
  /** Tells one session's transcript from the next. */
  readonly serial: number = ++TranscriptModel.made;
  private rows: TranscriptRow[] = [];
  private listeners: DataChangeListener[] = [];
  private texts: Map<string, CachedText> = new Map<string, CachedText>();
  /** Grows with every change, for the view to follow. */
  @Trace revision: number = 0;
  @Trace count: number = 0;

  totalCount(): number {
    return this.rows.length;
  }

  getData(index: number): TranscriptRow {
    return this.rows[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    this.listeners.push(listener);
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    this.listeners = this.listeners.filter((other) => other !== listener);
  }

  /** Not part of a reducer's state: rows are derived from messages. */
  toJSON(): string {
    return 'TranscriptModel';
  }

  rowIDs(): string[] {
    return this.rows.map((row) => row.id);
  }

  indexOf(row: TranscriptRow): number {
    return this.rows.indexOf(row);
  }

  row(id: string): TranscriptRow | undefined {
    return this.rows.find((candidate) => candidate.id === id);
  }

  clear(): void {
    this.texts.clear();
    this.replace([]);
  }

  /** `liveID` is the message still streaming; `working` shows the Working row. */
  show(messages: LiveMessage[], liveID: string, working: boolean): void {
    this.replace(this.build(messages, liveID, working));
  }

  private build(messages: LiveMessage[], liveID: string, working: boolean): TranscriptRow[] {
    const rows: TranscriptRow[] = [];
    const add = (row: TranscriptRow, key: string): void => {
      row.key = key;
      row.above = TranscriptModel.gap(rows.length > 0 ? rows[rows.length - 1] : undefined, row);
      rows.push(row);
    };
    let group: TranscriptRow | undefined = undefined;
    /** Since the last prompt. The end of a failed run repeats its last step's error. */
    let failure = '';
    for (const message of messages) {
      if (message.type === 'user') {
        const row = new TranscriptRow(message.id, RowKind.User);
        row.text = message.text;
        row.files = message.files;
        row.delivery = message.delivery === '' && message.waiting ? 'waiting' : message.delivery;
        add(row, JSON.stringify([message.text, message.files.map((file) => file.key), row.delivery]));
        group = undefined;
        failure = '';
      } else if (message.type === 'compaction') {
        // Only one runs at a time; its ID here lasts from the tap until it ends.
        const row = new TranscriptRow(message.isCompacting ? 'compacting' : message.id, RowKind.Compaction);
        row.status = message.status;
        row.summary = message.summary.trim();
        add(row, JSON.stringify([row.status, row.summary]));
        group = undefined;
      } else if (message.type === 'synthetic') {
        const row = new TranscriptRow(message.id, RowKind.Notice);
        row.text = message.text;
        if (row.text !== '') {
          add(row, row.text);
          group = undefined;
        }
      } else if (message.type === 'assistant') {
        for (const part of message.parts) {
          const tool = part.tool;
          if (tool !== undefined) {
            // Neighbouring calls share one row, across messages too.
            if (group === undefined) {
              group = new TranscriptRow(`${message.id}:${tool.id}`, RowKind.Tools);
              add(group, '');
            }
            group.tools = group.tools.concat([tool]);
            group.key = JSON.stringify(group.tools);
          } else if (part.text.trim() !== '') {
            group = undefined;
            const blocks = this.blocks(`${message.id}:${part.ordinal}`, part.text, message.id === liveID);
            blocks.forEach((block, index) => {
              const row = new TranscriptRow(`${message.id}:${part.ordinal}:${index}`, RowKind.Block);
              row.block = block;
              add(row, block.key);
            });
          }
        }
      }
      if (message.stopped && message.type === 'assistant') {
        const row = new TranscriptRow(`${message.id}:stopped`, RowKind.Notice);
        row.text = 'Interrupted';
        add(row, row.text);
        group = undefined;
      }
      if (message.failure !== '' && message.failure !== failure) {
        failure = message.failure;
        const row = new TranscriptRow(`${message.id}:failure`, RowKind.Failure);
        row.text = message.failure;
        add(row, row.text);
        group = undefined;
      }
    }
    if (working) {
      add(new TranscriptRow('working', RowKind.Working), '');
    }
    return rows;
  }

  /** The iPhone app's rhythm: 16 between blocks, 24 between turns, list items closer. */
  private static gap(before: TranscriptRow | undefined, row: TranscriptRow): number {
    if (before === undefined) {
      return 0;
    }
    if (row.kind === RowKind.User || before.kind === RowKind.User) {
      return 24;
    }
    const list = row.block?.marker !== undefined && row.block.marker !== '' && before.block?.marker !== undefined &&
      before.block.marker !== '';
    return list ? 8 : 16;
  }

  /** Parses only what was added since the last build. */
  private blocks(key: string, text: string, live: boolean): MarkdownBlock[] {
    let cached = this.texts.get(key);
    if (cached === undefined || !text.startsWith(cached.text) || (cached.done && cached.text !== text)) {
      cached = new CachedText();
      this.texts.set(key, cached);
    }
    if (cached.text !== text || cached.done === live || cached.blocks.length === 0) {
      cached.blocks = cached.stream.append(text.substring(cached.text.length), !live);
      cached.text = text;
      cached.done = !live;
    }
    return cached.blocks;
  }

  /** Changes rows in place where IDs line up, and tells the list only about the rest. */
  private replace(next: TranscriptRow[]): void {
    let start = 0;
    while (start < this.rows.length && start < next.length && this.rows[start].id === next[start].id) {
      this.rows[start].take(next[start]);
      start += 1;
    }
    let end = 0;
    while (end < this.rows.length - start && end < next.length - start &&
      this.rows[this.rows.length - 1 - end].id === next[next.length - 1 - end].id) {
      this.rows[this.rows.length - 1 - end].take(next[next.length - 1 - end]);
      end += 1;
    }
    const removed = this.rows.length - start - end;
    const added = next.length - start - end;
    if (removed > 0 || added > 0) {
      // The first message of a draft arrives; a session's first read is just there.
      const isLive = this.rows.length > 0 || next[0].delivery === 'sending';
      if (isLive && added <= MOST_ARRIVALS && end <= 1) {
        next.slice(start, next.length - end).forEach((row) => {
          row.arrived = Date.now();
        });
      }
      this.rows.splice(start, removed, ...next.slice(start, next.length - end));
      const changes: DataOperation[] = [];
      if (removed > 0) {
        changes.push({ type: DataOperationType.DELETE, index: start, count: removed });
      }
      if (added > 0) {
        changes.push({ type: DataOperationType.ADD, index: start, count: added });
      }
      this.listeners.forEach((listener) => listener.onDatasetChange(changes));
    }
    this.count = this.rows.length;
    this.revision += 1;
  }
}
