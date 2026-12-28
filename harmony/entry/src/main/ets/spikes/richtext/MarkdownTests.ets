// Ports from Android's `MarkdownBlockTests` (media and transcript) under their names, then checks on
// the streaming path.
import { BlockKind, healTail, Markdown, MarkdownBlock, MarkdownStream, SyntaxHighlighter, TableAlignment } from 'transcript';
import { assertEqual, Suite } from '../store/TestKit';

function coloured(source: string, language: string): string[] {
  return SyntaxHighlighter.highlight(source, language).tokens.map((token) => source.substring(token.start, token.end));
}

function includes(words: string[], wanted: string[]): void {
  wanted.forEach((word) => assertEqual(`${word} ${words.includes(word)}`, `${word} true`));
}

function kinds(text: string): string[] {
  return Markdown.blocks(text).map((block) => block.kind === BlockKind.Divider ? 'divider' :
    block.kind === BlockKind.Paragraph ? 'paragraph' : block.kind === BlockKind.Table ? 'table' : 'other');
}

function shape(text: string): string[] {
  return Markdown.blocks(text).map((block) =>
  block.kind === BlockKind.NumberedItem ? `${block.marker}0` :
    block.kind === BlockKind.ListItem ? `${block.marker}${block.level}` :
      block.kind === BlockKind.Paragraph ? 'p' : 'other');
}

function cellTexts(block: MarkdownBlock, row: number): string[] {
  return block.rows[row].map((cell) => cell.text);
}

const REPLY = '## What changed\n\nThe **transcript** grows in `place`, see [the plan](https://example.com/p).\n\n' +
  '- One item.\n- Two *items*.\n\n1. First\n2. Second\n\n> Quoted\n\n```swift\nlet x = 1 // one\n\nlet y = "two"\n```\n\n' +
  '| a | b |\n|---|---|\n| 1 | 2 |\n\n---\n\nThe end.';

export function markdownSuite(): Suite {
  const suite = new Suite();

  suite.it('highlightingPreservesTextAndColorsKeywords', async () => {
    includes(coloured('// add\nfunc add(a: Int) -> Int { return a + 1 }', 'swift'),
      ['func', 'return', 'Int', '// add', '1']);
  });

  suite.it('highlightingHandlesStringsAndUnknownLanguage', async () => {
    includes(coloured('print("hi there") # note', ''), ['"hi there"', '# note']);
  });

  suite.it('highlightingKeepsUnicodeAndPartialTokenBoundaries', async () => {
    assertEqual(coloured('🧑🏽‍💻 let café = "e\u0301 🐈" // τέλος\nreturn café', 'swift'),
      ['let', '"e\u0301 🐈"', '// τέλος', 'return']);
    assertEqual(coloured('const café = \'it\\\'s 🐈\'; /* 注釈 */ return 42', 'typescript'),
      ['const', '\'it\\\'s 🐈\'', '/* 注釈 */', 'return', '42']);
    assertEqual(coloured('def résumé():\n  return \'👋\' # 끝', 'python'), ['def', 'return', '\'👋\'', '# 끝']);
    assertEqual(coloured('let value = "unfinished 🐈', 'swift'), ['let', '"unfinished 🐈']);
    assertEqual(coloured('', 'swift'), []);
  });

  suite.it('thematicBreaksRenderAsDividersNotText', async () => {
    assertEqual(kinds('First answer.\n\n---\n\nSecond answer.'), ['paragraph', 'divider', 'paragraph']);
    assertEqual(kinds('A\n\n***\n\nB\n\n_ _ _\n\nC'), ['paragraph', 'divider', 'paragraph', 'divider', 'paragraph']);
    assertEqual(kinds('A\n\n- - -\n\nB'), ['paragraph', 'divider', 'paragraph']);
    assertEqual(kinds('A\n\n--'), ['paragraph', 'paragraph']);
    assertEqual(kinds('| a | b |\n|---|---|\n| 1 | 2 |'), ['table']);
    assertEqual(kinds('- item').includes('divider'), false);
  });

  suite.it('numberedMarkersAreSeparateFromWrappedContent', async () => {
    const blocks = Markdown.blocks('9. A **bold** item\n   with a continuation\n10. Next item\n\nAfter');
    assertEqual(blocks.length, 3);
    assertEqual([blocks[0].marker, blocks[1].marker], ['9.', '10.']);
    assertEqual(blocks[2].kind, BlockKind.Paragraph);
    assertEqual(blocks[0].text!.text.includes('with a continuation'), true);
    assertEqual(blocks[0].text!.runs.some((run) => run.bold), true);
  });

  suite.it('blockquoteSeparatesProseAndPreservesInlineFormatting', async () => {
    const blocks = Markdown.blocks('Before\n> A **quoted** line\n> continuation\n>\n> Second paragraph\nAfter');
    assertEqual(blocks.length, 3);
    assertEqual(blocks[1].kind, BlockKind.Blockquote);
    assertEqual(blocks[1].text!.text, 'A quoted line\ncontinuation\n\nSecond paragraph');
    assertEqual(blocks[1].text!.runs.some((run) => run.bold), true);
  });

  suite.it('splitsParagraphsAndFencedCode', async () => {
    const blocks = Markdown.blocks('Here is **bold** text.\n\n```swift\nlet x = 1\n```\n\nTrailing paragraph.');
    assertEqual(blocks.map((block) => block.kind), [BlockKind.Paragraph, BlockKind.Code, BlockKind.Paragraph]);
    assertEqual(blocks[1].code!.source, 'let x = 1');
  });

  suite.it('plainTextIsASingleParagraph', async () => {
    assertEqual(Markdown.blocks('just text').length, 1);
  });

  suite.it('blankLinesAndListItemsSplitBlocks', async () => {
    const blocks = Markdown.blocks('First paragraph.\n\nSecond paragraph.\n- item one\n- item two');
    assertEqual(blocks.length, 4);
    assertEqual([blocks[2].marker, blocks[2].text!.text], ['•', 'item one']);
    assertEqual(blocks[2].level, 0);
  });

  suite.it('nestedListItemsKeepTheirLevel', async () => {
    assertEqual(shape('1. **Architecture:** thin\n2. **Routing:** focus first\n   - The focused session\n' +
      '   - `HOME` is bound\n3. Last'), ['1.0', '2.0', '•1', '•1', '3.0']);
    assertEqual(shape('- a\n  - b\n    - c\n- d'), ['•0', '•1', '•2', '•0']);
    assertEqual(shape('- a\n    - b\n- c'), ['•0', '•1', '•0']);
    assertEqual(shape('- a\n  1. b\n  2. c'), ['•0', '1.1', '2.1']);
    assertEqual(shape('- a\n  - b\n\nAfter\n\n  - c'), ['•0', '•1', 'p', '•0']);
  });

  suite.it('parsesPipeTables', async () => {
    const blocks = Markdown.blocks(
      'Intro.\n\n| Runtime | Notes |\n|---|---|\n| gVisor | default |\n| runc | weaker isolation |\n\nAfter.');
    assertEqual(blocks.length, 3);
    assertEqual(blocks[1].header.map((cell) => cell.text), ['Runtime', 'Notes']);
    assertEqual(blocks[1].rows.length, 2);
    assertEqual(cellTexts(blocks[1], 1), ['runc', 'weaker isolation']);
  });

  suite.it('escapedPipesStayInsideTheirTableCell', async () => {
    const blocks = Markdown.blocks(
      '| Parameter | Purpose |\n| --- | --- |\n| `--format zip\\|tar\\|tar.gz` | Archive format |\n| a \\| b | c |');
    assertEqual(cellTexts(blocks[0], 0), ['--format zip|tar|tar.gz', 'Archive format']);
    assertEqual(blocks[0].rows[0][0].runs[0].code, true);
    assertEqual(cellTexts(blocks[0], 1), ['a | b', 'c']);
  });

  suite.it('aTableColumnOfNumbersLeavesItsRoomToTheWords', async () => {
    const words = 'One commit: repair tests that no longer match main';
    const table = Markdown.blocks(`| Branch | Ahead / behind | What |\n|---|---|---|\n| fix/tests | 1 / 6 | ${words} |`)[0];
    assertEqual(table.weights, [11, 9, 26]);
  });

  suite.it('tableColumnsAlignAndCellsPastTheHeaderAreDropped', async () => {
    const blocks = Markdown.blocks('| Name | Count | Share |\n| --- | :---: | ---: |\n| a | 1 | 2 | extra |');
    assertEqual(blocks[0].alignments, [TableAlignment.Default, TableAlignment.Center, TableAlignment.Right]);
    assertEqual(cellTexts(blocks[0], 0), ['a', '1', '2']);
  });

  suite.it('pipeTableAppearsAndAddsRowsBeforeTheStreamEnds', async () => {
    let streamed = '';
    const counts = [0, 0, 1, 2, 2];
    ['| Fruit | Color |\n', '|---|---|\n', '| Apple | Red |\n', '| Pear | Gre', 'en |\n'].forEach((chunk, index) => {
      streamed += chunk;
      const table = Markdown.blocks(streamed).find((block) => block.kind === BlockKind.Table);
      if (index === 0) {
        assertEqual(table === undefined, true);
        return;
      }
      assertEqual(table!.rows.length, counts[index]);
      if (index === 3) {
        assertEqual(table!.rows[1][1].text, 'Gre');
      }
      if (index === 4) {
        assertEqual(table!.rows[1][1].text, 'Green');
      }
    });
  });

  suite.it('extractsHeadings', async () => {
    const blocks = Markdown.blocks('## Section\n\nBody text.');
    assertEqual([blocks.length, blocks[0].level], [2, 2]);
    assertEqual(blocks[0].text!.text, 'Section');
  });

  suite.it('hashesWithoutASpaceStayProse', async () => {
    assertEqual(kinds('#114 merged, #26 closed — both stories unlocked.\n\n##not a heading either'),
      ['paragraph', 'paragraph']);
  });

  suite.it('aTabAfterTheHashesStillMakesAHeading', async () => {
    const heading = Markdown.blocks('###\tSection')[0];
    assertEqual([heading.kind, heading.level], [BlockKind.Heading, 3]);
    assertEqual(heading.text!.text, 'Section');
  });

  // Streaming.

  suite.it('aStreamedReplyEndsAsTheWholeReplyParses', async () => {
    for (const size of [1, 7, 23]) {
      const stream = new MarkdownStream();
      let blocks: MarkdownBlock[] = [];
      for (let at = 0; at < REPLY.length; at += size) {
        blocks = stream.append(REPLY.substring(at, at + size));
      }
      blocks = stream.append('', true);
      assertEqual(blocks.map((block) => block.key), Markdown.blocks(REPLY).map((block) => block.key));
    }
  });

  suite.it('aHalfWrittenMarkerNeverShows', async () => {
    const reply = 'Some **bold words** and `a span`, then [a label](https://example.com) and ~~gone~~.';
    for (let length = 1; length <= reply.length; length++) {
      const shown = Markdown.blocks(healTail(reply.substring(0, length)))
        .map((block) => block.text?.text ?? '')
        .join(' ');
      assertEqual(`${length} ${/[*`\[\]~]|https:/.test(shown)}`, `${length} false`);
    }
  });

  suite.it('incrementalHighlightingMatchesAFreshPass', async () => {
    const code = 'const a = "x" // y\n/* open\nstill */ let B = 0x1F;\nfunction f() {\n  return `t`\n}\n';
    let previous = SyntaxHighlighter.highlight('', 'ts');
    for (let length = 1; length <= code.length; length++) {
      previous = SyntaxHighlighter.highlight(code.substring(0, length), 'ts', previous);
      assertEqual(previous.tokens, SyntaxHighlighter.highlight(code.substring(0, length), 'ts').tokens);
    }
  });

  return suite;
}
