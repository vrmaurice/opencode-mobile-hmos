// Spikes 1 and 4 (docs/port-plan.md): throwaway data for the streaming transcript.
import { Markdown, MarkdownBlock } from 'transcript';

export enum RowKind {
  User,
  Text,
  Code,
  Tool,
  Block
}

@ObservedV2
export class TranscriptRow {
  readonly id: string;
  readonly kind: RowKind;
  @Trace text: string;
  @Trace block: MarkdownBlock | undefined = undefined;

  constructor(id: string, kind: RowKind, text: string) {
    this.id = id;
    this.kind = kind;
    this.text = text;
  }
}

const WORDS: string[] = ['the', 'session', 'reads', 'a', 'file', 'and', 'writes', 'patches', 'to', 'server', 'stream',
  'events', 'arrive', 'in', 'order', 'so', 'each', 'row', 'keeps', 'its', 'place', 'while', 'tokens', 'grow',
  'below', 'reducer', 'state', 'test', 'build', 'passes'];

/** Deterministic, so every run lays out the same transcript. */
export class Random {
  private state: number;

  constructor(seed: number) {
    this.state = seed;
  }

  next(limit: number): number {
    this.state = (this.state * 48271) % 2147483647;
    return this.state % limit;
  }

  words(count: number): string {
    const picked: string[] = [];
    for (let i = 0; i < count; i++) {
      picked.push(WORDS[this.next(WORDS.length)]);
    }
    return picked.join(' ');
  }
}

export function makeRow(random: Random, id: string): TranscriptRow {
  const roll = random.next(10);
  if (roll === 0) {
    return new TranscriptRow(id, RowKind.User, `${id} · ${random.words(4 + random.next(20))}`);
  }
  if (roll === 1 || roll === 2) {
    const lines: string[] = [`// ${id}`];
    const count = 3 + random.next(22);
    for (let i = 0; i < count; i++) {
      lines.push(`  const ${random.words(1)} = ${random.words(2 + random.next(8))};`);
    }
    return new TranscriptRow(id, RowKind.Code, lines.join('\n'));
  }
  if (roll === 3 || roll === 4) {
    return new TranscriptRow(id, RowKind.Tool, `Read ${id} · ${random.words(3)}`);
  }
  return new TranscriptRow(id, RowKind.Text, `${id} · ${random.words(8 + random.next(80))}.`);
}

/** One source for both list variants: LazyForEach listens, Repeat observes `rows`. */
@ObservedV2
export class Transcript implements IDataSource {
  @Trace rows: TranscriptRow[] = [];
  private listeners: DataChangeListener[] = [];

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
    const index = this.listeners.indexOf(listener);
    if (index >= 0) {
      this.listeners.splice(index, 1);
    }
  }

  append(row: TranscriptRow): void {
    this.rows.push(row);
    this.added(this.rows.length - 1, 1);
  }

  prepend(batch: TranscriptRow[]): void {
    this.rows.splice(0, 0, ...batch);
    this.added(0, batch.length);
  }

  removeLast(count: number): void {
    const index = this.rows.length - count;
    this.rows.splice(index, count);
    this.listeners.forEach((listener) => listener.onDatasetChange(
      [{ type: DataOperationType.DELETE, index: index, count: count }]));
  }

  // LazyForEach throws if one source mixes onDatasetChange with onDataAdd, so every change goes through here.
  private added(index: number, count: number): void {
    this.listeners.forEach((listener) => listener.onDatasetChange(
      [{ type: DataOperationType.ADD, index: index, count: count }]));
  }
}

export function blockRow(id: string, block: MarkdownBlock): TranscriptRow {
  const row = new TranscriptRow(id, RowKind.Block, '');
  row.block = block;
  return row;
}

/** A reply as a model writes one: every construct the renderer draws. */
export function markdownReply(random: Random, id: string): string {
  return `## ${id} · ${random.words(3)}\n\n` +
    `The **${random.words(2)}** reads \`${random.words(1)}.ts\` and ${random.words(18)}, then *${random.words(2)}* ` +
    `([notes](https://example.com/${id})).\n\n` +
    `- ${random.words(6)}\n- \`${random.words(1)}\` ${random.words(9)}\n  - ${random.words(5)}\n\n` +
    '```ts\n' + `// ${random.words(4)}\nexport function ${random.words(1)}(value: number): string {\n` +
    `  const label = "${random.words(3)}"\n  if (value > 42) {\n    return label\n  }\n` +
    `  return ${random.words(1)}.join(", ")\n}\n` + '```\n\n' +
    `> ${random.words(12)}\n\n` +
    `| File | Change |\n|---|---:|\n| ${random.words(1)}.ts | 12 |\n| ${random.words(1)}.ets | 4 |\n\n` +
    `1. ${random.words(8)}\n2. ${random.words(7)}\n\n${random.words(30)}.`;
}

/** At least `count` block rows of history, ids unique under `prefix`. */
export function markdownRows(random: Random, prefix: string, count: number): TranscriptRow[] {
  const rows: TranscriptRow[] = [];
  for (let reply = 0; rows.length < count; reply++) {
    Markdown.blocks(markdownReply(random, `${prefix}${reply}`))
      .forEach((block, index) => rows.push(blockRow(`${prefix}${reply}:${index}`, block)));
  }
  return rows;
}
