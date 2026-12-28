// Inline Markdown to styled runs: code spans, emphasis, strikethrough, links, autolinks and escapes.
// The common subset of Android's `InlineMarkdownParser.kt`; no HTML, entities or direction handling.

export class InlineRun {
  text: string;
  bold: boolean = false;
  italic: boolean = false;
  code: boolean = false;
  strike: boolean = false;
  link: string | undefined = undefined;

  constructor(text: string) {
    this.text = text;
  }
}

class Style {
  bold: boolean = false;
  italic: boolean = false;
  strike: boolean = false;
  link: string | undefined = undefined;
}

const PUNCTUATION = '\\`*_{}[]<>()#+-.!|~';
const WORD = /[\p{L}\p{N}]/u;

function run(text: string, style: Style): InlineRun {
  const result = new InlineRun(text);
  result.bold = style.bold;
  result.italic = style.italic;
  result.strike = style.strike;
  result.link = style.link;
  return result;
}

function withMarker(style: Style, marker: string): Style {
  const next = new Style();
  next.bold = style.bold || marker.length === 2 && marker !== '~~';
  next.italic = style.italic || marker.length === 1;
  next.strike = style.strike || marker === '~~';
  next.link = style.link;
  return next;
}

/** Where `marker` closes: after non-space, and for `_` not inside a word. */
function closing(text: string, marker: string, from: number): number {
  let index = text.indexOf(marker, from);
  while (index >= 0) {
    const before = text.charAt(index - 1);
    const following = text.charAt(index + marker.length);
    const inWord = marker.startsWith('_') && following !== '' && WORD.test(following);
    // A single `*` must not close on the first of a `**`.
    const half = marker.length === 1 && (following === marker || before === marker);
    if (before !== ' ' && before !== '\n' && before !== '\\' && !inWord && !half) {
      return index;
    }
    index = text.indexOf(marker, index + 1);
  }
  return -1;
}

function parseInto(text: string, style: Style, runs: InlineRun[]): void {
  let plain = '';
  let index = 0;
  const flush = (): void => {
    if (plain !== '') {
      runs.push(run(plain, style));
      plain = '';
    }
  };
  while (index < text.length) {
    const character = text.charAt(index);
    if (character === '\\' && index + 1 < text.length && PUNCTUATION.indexOf(text.charAt(index + 1)) >= 0) {
      plain += text.charAt(index + 1);
      index += 2;
      continue;
    }
    if (character === '`') {
      let ticks = 1;
      while (text.charAt(index + ticks) === '`') {
        ticks += 1;
      }
      const fence = text.substring(index, index + ticks);
      const close = text.indexOf(fence, index + ticks);
      if (close >= 0) {
        flush();
        let code = text.substring(index + ticks, close).replace(/\n/g, ' ');
        if (code.length > 2 && code.startsWith(' ') && code.endsWith(' ')) {
          code = code.substring(1, code.length - 1);
        }
        const codeRun = run(code, style);
        codeRun.code = true;
        runs.push(codeRun);
        index = close + ticks;
        continue;
      }
      plain += fence;
      index += ticks;
      continue;
    }
    if (character === '[') {
      const link = /^\[((?:[^\[\]]|\[[^\]]*\])*)\]\((<[^>]*>|[^()\s]*(?:\([^()\s]*\))?[^()\s]*)(?:\s+"[^"]*")?\)/
        .exec(text.substring(index));
      if (link !== null) {
        flush();
        const inner = new Style();
        inner.bold = style.bold;
        inner.italic = style.italic;
        inner.strike = style.strike;
        inner.link = link[2].replace(/^<|>$/g, '');
        parseInto(link[1], inner, runs);
        index += link[0].length;
        continue;
      }
    }
    if ((character === 'h' || character === '<') && style.link === undefined &&
      (index === 0 || !WORD.test(text.charAt(index - 1)))) {
      const auto = /^(<?)(https?:\/\/[^\s<>"'`]+)(>?)/.exec(text.substring(index));
      if (auto !== null) {
        const bracketed = auto[1] === '<' && auto[3] === '>';
        // Sentence punctuation after a bare address isn't part of it.
        const address = bracketed ? auto[2] : auto[2].replace(/[.,;:!?)\]*_~]+$/, '');
        if (bracketed || auto[1] === '') {
          flush();
          const linked = run(address, style);
          linked.link = address;
          runs.push(linked);
          index += bracketed ? auto[0].length : address.length;
          continue;
        }
      }
    }
    if (character === '*' || character === '_' || (character === '~' && text.charAt(index + 1) === '~')) {
      const marker = text.charAt(index + 1) === character ? character + character : character;
      const opensOn = text.charAt(index + marker.length);
      const inWord = character === '_' && index > 0 && WORD.test(text.charAt(index - 1));
      if (opensOn !== '' && opensOn !== ' ' && opensOn !== '\n' && !inWord) {
        const close = closing(text, marker, index + marker.length + 1);
        if (close >= 0) {
          flush();
          parseInto(text.substring(index + marker.length, close), withMarker(style, marker), runs);
          index = close + marker.length;
          continue;
        }
      }
      plain += marker;
      index += marker.length;
      continue;
    }
    plain += character;
    index += 1;
  }
  flush();
}

export class InlineText {
  /** The Markdown as written, for copying. */
  readonly source: string;
  readonly runs: InlineRun[];

  constructor(source: string) {
    this.source = source;
    this.runs = [];
    parseInto(source, new Style(), this.runs);
  }

  get text(): string {
    return this.runs.map((part) => part.text).join('');
  }
}
