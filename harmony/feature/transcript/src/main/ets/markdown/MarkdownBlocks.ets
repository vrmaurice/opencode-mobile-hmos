// Markdown to blocks, one transcript row each. The common constructs of Android's
// `OpenCodeMarkdownBlock.kt`; cards, math, Mermaid and HTML are left as text or code.
import { InlineText } from './InlineMarkdown';
import { Highlight, SyntaxHighlighter } from './SyntaxHighlighter';

export enum BlockKind {
  Paragraph,
  Heading,
  NumberedItem,
  ListItem,
  Blockquote,
  Code,
  Table,
  Image,
  Divider
}

export enum TableAlignment {
  Default,
  Left,
  Center,
  Right
}

export class MarkdownBlock {
  readonly kind: BlockKind;
  /** Everything the block was made from: equal keys mean equal blocks. */
  readonly key: string;
  text: InlineText | undefined = undefined;
  /** Heading level, or list depth from 0. */
  level: number = 0;
  marker: string = '';
  code: Highlight | undefined = undefined;
  header: InlineText[] = [];
  rows: InlineText[][] = [];
  alignments: TableAlignment[] = [];
  /** Each table column's share of the width. */
  weights: number[] = [];
  source: string = '';

  constructor(kind: BlockKind, key: string) {
    this.kind = kind;
    this.key = `${kind}\u0000${key}`;
  }
}

/** The cell padding, in characters. */
const CELL_PADDING = 3;
/** A column with more words than this wraps instead of taking more width. */
const WIDEST_COLUMN = 28;
/** A longer word breaks, as a URL would take the whole table. */
const LONGEST_WORD = 14;
/** What fits side by side on a phone. */
const TABLE_CHARACTERS = 46;

/**
 * Column widths in characters: the longest cell, so numbers leave their room to sentences. Where that
 * doesn't fit, each keeps its longest word and shares what is left. A header may always wrap.
 */
function columnWeights(header: InlineText[], rows: InlineText[][]): number[] {
  const word = (text: string): number => Math.max(...text.split(/[\s\-\/]+/).map((part) => part.length));
  const least = header.map((title: InlineText, column: number) => CELL_PADDING +
  Math.min(LONGEST_WORD, Math.max(word(title.text), ...rows.map((row) => word(row[column].text)))));
  const wanted = header.map((_: InlineText, column: number) => Math.max(least[column],
    CELL_PADDING + Math.min(WIDEST_COLUMN, Math.max(0, ...rows.map((row) => row[column].text.length)))));
  const sum = (widths: number[]): number => widths.reduce((total, width) => total + width, 0);
  const spare = Math.max(0, TABLE_CHARACTERS - sum(least));
  const extra = sum(wanted) - sum(least);
  const share = extra <= spare ? 1 : spare / extra;
  return least.map((width, column) => Math.round(width + (wanted[column] - width) * share));
}

const FENCE = /^ {0,3}(`{3,}|~{3,})\s*([^`\s]*)[^`]*$/;
const HEADING = /^ {0,3}(#{1,6})(?:[ \t]+|$)(.*)$/;
const DIVIDER = /^ {0,3}(?:(?:-[ \t]*){3,}|(?:\*[ \t]*){3,}|(?:_[ \t]*){3,})$/;
const BULLET = /^([ \t]*)[-*+•](?:[ \t]+)(.*)$/;
const NUMBERED = /^([ \t]*)(\d{1,9}[.)])[ \t]+(.*)$/;
const SEPARATOR = /^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$/;
const IMAGE = /^\s*!\[([^\]]*)\]\(([^()\s]+)\)\s*$/;

/** Splits on unescaped pipes; `\|` stays in its cell as a pipe. */
function cells(line: string): string[] {
  const trimmed = line.trim();
  const result: string[] = [];
  let cell = '';
  for (let i = 0; i < trimmed.length; i++) {
    if (trimmed.charAt(i) === '\\' && trimmed.charAt(i + 1) === '|') {
      cell += '|';
      i += 1;
    } else if (trimmed.charAt(i) === '|') {
      result.push(cell.trim());
      cell = '';
    } else {
      cell += trimmed.charAt(i);
    }
  }
  result.push(cell.trim());
  if (trimmed.startsWith('|')) {
    result.shift();
  }
  if (trimmed.endsWith('|') && !trimmed.endsWith('\\|')) {
    result.pop();
  }
  return result;
}

function alignment(separator: string): TableAlignment {
  if (separator.startsWith(':')) {
    return separator.endsWith(':') ? TableAlignment.Center : TableAlignment.Left;
  }
  return separator.endsWith(':') ? TableAlignment.Right : TableAlignment.Default;
}

function width(indent: string): number {
  return indent.replace(/\t/g, '    ').length;
}

class Builder {
  blocks: MarkdownBlock[] = [];
  private prose: string[] = [];
  private quote: string[] = [];
  private item: MarkdownBlock | undefined = undefined;
  private itemLines: string[] = [];
  private indents: number[] = [];

  addProse(line: string): void {
    if (this.item !== undefined && /^\s/.test(line)) {
      this.itemLines.push(line.trim());
      return;
    }
    this.flushItem();
    this.flushQuote();
    this.indents = [];
    this.prose.push(line.trim());
  }

  addQuote(line: string): void {
    this.flushProse();
    this.flushItem();
    this.indents = [];
    this.quote.push(line.replace(/^ {0,3}> ?/, ''));
  }

  addItem(indent: string, marker: string, first: string, numbered: boolean): void {
    this.flushProse();
    this.flushQuote();
    this.flushItem();
    const at = width(indent);
    while (this.indents.length > 0 && this.indents[this.indents.length - 1] > at) {
      this.indents.pop();
    }
    if (this.indents.length === 0 || at > this.indents[this.indents.length - 1]) {
      this.indents.push(at);
    }
    const level = this.indents.length - 1;
    let shown = marker;
    let body = first;
    const task = /^\[([ xX])\][ \t]+(.*)$/.exec(first);
    if (!numbered && task !== null) {
      shown = task[1] === ' ' ? '[ ]' : '[x]';
      body = task[2];
    }
    const block = new MarkdownBlock(numbered && level === 0 ? BlockKind.NumberedItem : BlockKind.ListItem, '');
    block.level = level;
    block.marker = shown;
    this.item = block;
    this.itemLines = [body];
  }

  add(block: MarkdownBlock): void {
    this.flush();
    this.indents = [];
    this.blocks.push(block);
  }

  /** A blank line ends prose and quotes' paragraphs, but not a list's nesting. */
  blank(): void {
    this.flushProse();
    this.flushItem();
    this.flushQuote();
  }

  flush(): void {
    this.flushProse();
    this.flushItem();
    this.flushQuote();
  }

  private flushProse(): void {
    if (this.prose.length > 0) {
      const source = this.prose.join('\n');
      const block = new MarkdownBlock(BlockKind.Paragraph, source);
      block.text = new InlineText(source);
      this.blocks.push(block);
      this.prose = [];
    }
  }

  private flushQuote(): void {
    if (this.quote.length > 0) {
      const source = this.quote.join('\n').trim();
      const block = new MarkdownBlock(BlockKind.Blockquote, source);
      block.text = new InlineText(source);
      this.blocks.push(block);
      this.quote = [];
    }
  }

  private flushItem(): void {
    const item = this.item;
    if (item === undefined) {
      return;
    }
    const source = this.itemLines.join('\n').trim();
    const block = new MarkdownBlock(item.kind, `${item.level} ${item.marker} ${source}`);
    block.level = item.level;
    block.marker = item.marker;
    block.text = new InlineText(source);
    this.blocks.push(block);
    this.item = undefined;
  }
}

export class Markdown {
  /**
   * `previous` is the block that was last in the streaming reply, so a growing code block only
   * highlights what is new.
   */
  static blocks(text: string, previous?: Highlight): MarkdownBlock[] {
    const lines = text.replace(/\r\n/g, '\n').split('\n');
    const builder = new Builder();
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      const fence = FENCE.exec(line);
      if (fence !== null) {
        const body: string[] = [];
        const closes = new RegExp(`^ {0,3}${fence[1].charAt(0)}{${fence[1].length},}\\s*$`);
        for (i += 1; i < lines.length && !closes.test(lines[i]); i++) {
          body.push(lines[i]);
        }
        const source = body.join('\n').replace(/\n+$/, '');
        const block = new MarkdownBlock(BlockKind.Code, `${fence[2]}\u0000${source}`);
        block.code = SyntaxHighlighter.highlight(source, fence[2], previous);
        builder.add(block);
        continue;
      }
      if (line.trim() === '') {
        builder.blank();
        continue;
      }
      const heading = HEADING.exec(line);
      if (heading !== null) {
        const block = new MarkdownBlock(BlockKind.Heading, `${heading[1].length} ${heading[2]}`);
        block.level = heading[1].length;
        block.text = new InlineText(heading[2].replace(/[ \t]+#+[ \t]*$/, '').trim());
        builder.add(block);
        continue;
      }
      if (DIVIDER.test(line)) {
        builder.add(new MarkdownBlock(BlockKind.Divider, ''));
        continue;
      }
      const next = i + 1 < lines.length ? lines[i + 1] : '';
      if (line.includes('|') && SEPARATOR.test(next) && next.includes('-') && cells(line).length === cells(next).length) {
        const header = cells(line);
        const rows: string[][] = [];
        const separators = cells(next);
        for (i += 2; i < lines.length && lines[i].includes('|') && lines[i].trim() !== ''; i++) {
          const row = cells(lines[i]).slice(0, header.length);
          while (row.length < header.length) {
            row.push('');
          }
          rows.push(row);
        }
        i -= 1;
        const block = new MarkdownBlock(BlockKind.Table, JSON.stringify([header, separators, rows]));
        block.header = header.map((cell) => new InlineText(cell));
        block.alignments = separators.map((cell) => alignment(cell));
        block.rows = rows.map((row) => row.map((cell) => new InlineText(cell)));
        block.weights = columnWeights(block.header, block.rows);
        builder.add(block);
        continue;
      }
      const image = IMAGE.exec(line);
      if (image !== null) {
        const block = new MarkdownBlock(BlockKind.Image, line.trim());
        block.marker = image[1];
        block.source = image[2];
        builder.add(block);
        continue;
      }
      if (/^ {0,3}>/.test(line)) {
        builder.addQuote(line);
        continue;
      }
      const bullet = BULLET.exec(line);
      if (bullet !== null) {
        builder.addItem(bullet[1], '•', bullet[2], false);
        continue;
      }
      const numbered = NUMBERED.exec(line);
      if (numbered !== null) {
        builder.addItem(numbered[1], numbered[2], numbered[3], true);
        continue;
      }
      builder.addProse(line);
    }
    builder.flush();
    return builder.blocks;
  }
}
