// Port of `android/feature/media/.../SyntaxHighlighter.kt`: a regex-free tokenizer for code blocks.
// Keywords, strings, comments, numbers and capitalised type names; not a grammar. Budgets here count
// UTF-16 units, where Android counts UTF-8 bytes, and combining marks are not grouped.

const MAX_LINE = 1000;
const MAX_CODE = 128 * 1024;

export enum TokenKind {
  Keyword,
  Text,
  Number,
  Comment,
  Type
}

/** One coloured run, `[start, end)` in UTF-16 offsets. */
export class SyntaxToken {
  readonly start: number;
  readonly end: number;
  readonly kind: TokenKind;

  constructor(start: number, end: number, kind: TokenKind) {
    this.start = start;
    this.end = end;
    this.kind = kind;
  }
}

/**
 * The tokens, and the prefix (ending just after a newline outside any token) that later text can't
 * recolour, so a streaming block only rescans what follows it.
 */
export class Highlight {
  readonly source: string;
  readonly language: string;
  readonly tokens: SyntaxToken[];
  readonly safeLength: number;

  constructor(source: string, language: string, tokens: SyntaxToken[], safeLength: number) {
    this.source = source;
    this.language = language;
    this.tokens = tokens;
    this.safeLength = safeLength;
  }
}

class Language {
  keywords: Set<string> = new Set<string>();
  slashComments: boolean = true;
  hashComments: boolean = true;
  singleQuotes: boolean = true;
}

const SWIFT: string[] = ['func', 'let', 'var', 'if', 'else', 'guard', 'return', 'for', 'while', 'switch', 'case',
  'break', 'continue', 'struct', 'class', 'enum', 'protocol', 'extension', 'import', 'init', 'self', 'static',
  'private', 'public', 'internal', 'final', 'throws', 'async', 'await', 'try', 'catch', 'do', 'defer', 'in', 'where',
  'nil', 'true', 'false', 'some', 'any', 'typealias', 'inout', 'mutating', 'override', 'default'];
const JS: string[] = ['function', 'const', 'let', 'var', 'if', 'else', 'return', 'for', 'while', 'switch', 'case',
  'break', 'continue', 'class', 'extends', 'import', 'export', 'from', 'default', 'new', 'this', 'static', 'async',
  'await', 'try', 'catch', 'finally', 'throw', 'typeof', 'instanceof', 'in', 'of', 'null', 'undefined', 'true',
  'false', 'interface', 'type', 'enum', 'implements', 'readonly', 'yield'];
const PYTHON: string[] = ['def', 'class', 'if', 'elif', 'else', 'return', 'for', 'while', 'break', 'continue',
  'import', 'from', 'as', 'with', 'try', 'except', 'finally', 'raise', 'lambda', 'pass', 'yield', 'global',
  'nonlocal', 'in', 'is', 'not', 'and', 'or', 'None', 'True', 'False', 'async', 'await', 'self'];
const SHELL: string[] = ['if', 'then', 'else', 'elif', 'fi', 'for', 'while', 'do', 'done', 'case', 'esac',
  'function', 'local', 'export', 'return', 'echo', 'exit', 'set', 'source'];

function makeLanguage(words: string[], slash: boolean, hash: boolean, single: boolean): Language {
  const language = new Language();
  language.keywords = new Set<string>(words);
  language.slashComments = slash;
  language.hashComments = hash;
  language.singleQuotes = single;
  return language;
}

const SWIFT_LANGUAGE = makeLanguage(SWIFT, true, false, false);
const JS_LANGUAGE = makeLanguage(JS, true, false, true);
const PYTHON_LANGUAGE = makeLanguage(PYTHON, false, true, true);
const SHELL_LANGUAGE = makeLanguage(SHELL, false, true, true);
// Unlabelled fences get every general-purpose language's keywords.
const ANY_LANGUAGE = makeLanguage(SWIFT.concat(JS).concat(PYTHON), true, true, true);

function languageFor(hint: string): Language {
  const name = hint.toLowerCase();
  if (name === 'swift') {
    return SWIFT_LANGUAGE;
  }
  if (['js', 'jsx', 'ts', 'tsx', 'javascript', 'typescript'].includes(name)) {
    return JS_LANGUAGE;
  }
  if (name === 'py' || name === 'python') {
    return PYTHON_LANGUAGE;
  }
  if (['sh', 'bash', 'zsh', 'shell', 'yaml', 'yml', 'toml'].includes(name)) {
    return SHELL_LANGUAGE;
  }
  return ANY_LANGUAGE;
}

const LETTER = /^\p{L}$/u;
const DIGIT = /^\p{N}$/u;

function isLetter(code: number): boolean {
  if (code < 128) {
    return (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
  }
  return LETTER.test(String.fromCodePoint(code));
}

function isNumber(code: number): boolean {
  if (code < 128) {
    return code >= 48 && code <= 57;
  }
  return DIGIT.test(String.fromCodePoint(code));
}

/** Digits, hex letters and the marks in `0x1F`, `0b1`, `1_000`, `1.5`. */
function isNumberPart(code: number): boolean {
  return (code >= 48 && code <= 57) || (code >= 65 && code <= 70) || (code >= 97 && code <= 102) ||
    'xXoObB._'.indexOf(String.fromCharCode(code)) >= 0;
}

function after(code: string, index: number): number {
  return index + ((code.codePointAt(index) as number) > 0xFFFF ? 2 : 1);
}

function lineEnd(code: string, from: number, limit: number): number {
  const newline = code.indexOf('\n', from);
  return newline < 0 || newline > limit ? limit : newline;
}

class Scan {
  tokens: SyntaxToken[] = [];
  safeLength: number = 0;
}

function scan(code: string, limit: number, language: Language): Scan {
  const result = new Scan();
  const add = (start: number, end: number, kind: TokenKind): void => {
    if (end > start) {
      result.tokens.push(new SyntaxToken(start, end, kind));
    }
  };
  let index = 0;
  let atLineStart = true;
  while (index < limit) {
    if (atLineStart) {
      // A line over the cap renders plain, so minified blobs never stall streaming.
      const end = lineEnd(code, index, limit);
      if (end - index > MAX_LINE) {
        index = end < limit ? end + 1 : limit;
        if (index > 0 && code.charAt(index - 1) === '\n') {
          result.safeLength = index;
        }
        continue;
      }
      atLineStart = false;
    }
    const character = code.charAt(index);
    const next = code.charAt(index + 1);
    if ((character === '/' && next === '/' && language.slashComments) || (character === '#' && language.hashComments)) {
      const end = lineEnd(code, index, limit);
      add(index, end, TokenKind.Comment);
      index = end;
      continue;
    }
    if (character === '/' && next === '*' && language.slashComments) {
      const close = code.indexOf('*/', index + 2);
      const end = close < 0 || close + 2 > limit ? limit : close + 2;
      add(index, end, TokenKind.Comment);
      index = end;
      continue;
    }
    if (character === '"' || (character === '\'' && language.singleQuotes)) {
      let end = index + 1;
      while (end < limit && code.charAt(end) !== character && code.charAt(end) !== '\n') {
        if (code.charAt(end) === '\\' && end + 1 < limit) {
          end += 1;
        }
        end = after(code, end);
      }
      if (end < limit && code.charAt(end) === character) {
        end += 1;
      }
      add(index, end, TokenKind.Text);
      index = end;
      continue;
    }
    const point = code.codePointAt(index) as number;
    if (isNumber(point)) {
      let end = after(code, index);
      while (end < limit && isNumberPart(code.codePointAt(end) as number)) {
        end += 1;
      }
      add(index, end, TokenKind.Number);
      index = end;
      continue;
    }
    if (isLetter(point) || character === '_') {
      let end = after(code, index);
      while (end < limit) {
        const following = code.codePointAt(end) as number;
        if (!(isLetter(following) || isNumber(following) || following === 95)) {
          break;
        }
        end = after(code, end);
      }
      const word = code.substring(index, end);
      if (language.keywords.has(word)) {
        add(index, end, TokenKind.Keyword);
      } else if (character !== character.toLowerCase()) {
        add(index, end, TokenKind.Type);
      }
      index = end;
      continue;
    }
    index = after(code, index);
    if (character === '\n') {
      result.safeLength = index;
      atLineStart = true;
    }
  }
  return result;
}

export class SyntaxHighlighter {
  /** Reuses `previous`'s safe prefix when `code` still starts with it. */
  static highlight(code: string, language: string, previous?: Highlight): Highlight {
    let reused = 0;
    if (previous !== undefined && previous.language === language && previous.safeLength > 0 &&
      code.startsWith(previous.source.substring(0, previous.safeLength))) {
      reused = previous.safeLength;
    }
    const rest = code.substring(reused);
    const scanned = scan(rest, Math.min(rest.length, Math.max(0, MAX_CODE - reused)), languageFor(language));
    const tokens: SyntaxToken[] = reused === 0 ? [] :
      (previous as Highlight).tokens.filter((token) => token.start < reused);
    scanned.tokens.forEach((token) => tokens.push(
      new SyntaxToken(token.start + reused, token.end + reused, token.kind)));
    return new Highlight(code, language, tokens, reused + scanned.safeLength);
  }
}
