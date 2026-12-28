// A reply as it streams: blocks that can no longer change are parsed once, and only the tail again.
// Healing the tail follows the idea of Android's `MarkdownTailHeal.kt`, for the common markers.
import { BlockKind, Markdown, MarkdownBlock } from './MarkdownBlocks';

/**
 * Hides or closes a half-written marker at the end of the reply, so it never shows as literal text
 * and then flips into formatting.
 */
export function healTail(text: string): string {
  const lineStart = text.lastIndexOf('\n') + 1;
  // A block marker with no words yet would draw as itself.
  if (/^[ \t]*(?:[-*+]|#{1,6}|\d{1,9}\.|>)[ \t]*$/.test(text.substring(lineStart)) &&
    !/^[ \t]*(?:---+|\*\*\*+)[ \t]*$/.test(text.substring(lineStart))) {
    return text.substring(0, lineStart);
  }
  const start = text.lastIndexOf('\n\n') + 1;
  let tail = text.substring(start);
  // Inside an open code fence everything is literal.
  if ((tail.match(/^ {0,3}(```|~~~)/gm)?.length ?? 0) % 2 === 1) {
    return text;
  }
  // A link shows as its label from the first bracket on; `array[0]` is not one.
  tail = tail.replace(/(^|[\s(])!?\[([^\[\]]*)(?:\]?|\]\([^()\s]*)$/,
    (_match: string, before: string, label: string) => before + (/^[ xX]?$/.test(label) ? '' : label));
  // A marker with nothing after it yet, or half of a closing one.
  tail = tail.replace(/(?:\*{1,3}|_{1,3}|~{1,2}|`+)$/, '');
  // Closers go before trailing space: after one they would not close anything.
  const words = tail.replace(/\s+$/, '');
  return text.substring(0, start) + words + openMarkers(words) + tail.substring(words.length);
}

/** What closes the markers still open at the end of `text`, innermost first. */
function openMarkers(text: string): string {
  const open: string[] = [];
  let code = false;
  let index = 0;
  while (index < text.length) {
    const character = text.charAt(index);
    if (character === '`') {
      code = !code;
      index += 1;
      continue;
    }
    if (code || (character !== '*' && character !== '_' && character !== '~') ) {
      index += character === '\\' && !code ? 2 : 1;
      continue;
    }
    const double = text.charAt(index + 1) === character;
    const marker = double ? character + character : character;
    const before = index === 0 ? ' ' : text.charAt(index - 1);
    const following = text.charAt(index + marker.length);
    index += marker.length;
    if (character === '~' && !double) {
      continue;
    }
    if (open.length > 0 && open[open.length - 1] === marker && !/\s/.test(before)) {
      open.pop();
    } else if (following !== '' && !/\s/.test(following) && !(character === '_' && /[\p{L}\p{N}]/u.test(before))) {
      open.push(marker);
    }
  }
  return (code ? '`' : '') + open.reverse().join('');
}

/** The last place the text can be cut: a blank line outside a fence, before an unindented non-list line. */
function settledLength(text: string, from: number): number {
  let settled = from;
  let offset = from;
  let fenced = false;
  let blank = false;
  const lines = text.substring(from).split('\n');
  // The last line is still arriving.
  for (let i = 0; i < lines.length - 1; i++) {
    const line = lines[i];
    if (!fenced && blank && line !== '' && !/^(\s|[-*+] |\d{1,9}[.)] |>)/.test(line)) {
      settled = offset;
    }
    if (/^ {0,3}(```|~~~)/.test(line)) {
      fenced = !fenced;
    }
    blank = !fenced && line.trim() === '';
    offset += line.length + 1;
  }
  return settled;
}

export class MarkdownStream {
  private text: string = '';
  private settledBlocks: MarkdownBlock[] = [];
  private settled: number = 0;
  private tail: MarkdownBlock[] = [];

  /** Every block so far; settled ones are the same objects as before. */
  append(delta: string, done: boolean = false): MarkdownBlock[] {
    this.text += delta;
    const length = settledLength(this.text, this.settled);
    if (length > this.settled) {
      this.settledBlocks = this.settledBlocks.concat(Markdown.blocks(this.text.substring(this.settled, length)));
      this.settled = length;
      this.tail = [];
    }
    const last = this.tail.length > 0 ? this.tail[this.tail.length - 1] : undefined;
    const rest = this.text.substring(this.settled);
    this.tail = Markdown.blocks(done ? rest : healTail(rest),
      last !== undefined && last.kind === BlockKind.Code ? last.code : undefined);
    return this.settledBlocks.concat(this.tail);
  }
}
