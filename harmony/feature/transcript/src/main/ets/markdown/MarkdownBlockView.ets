// One block as ArkUI. Code colours and text colours come from resources, so dark mode works.
import { Metrics } from 'core';
import { InlineText, InlineRun } from './InlineMarkdown';
import { BlockKind, MarkdownBlock, TableAlignment } from './MarkdownBlocks';
import { Highlight, SyntaxToken, TokenKind } from './SyntaxHighlighter';

class CodeRun {
  readonly text: string;
  readonly kind: number;

  constructor(text: string, kind: number) {
    this.text = text;
    this.kind = kind;
  }
}

/** The source cut at token edges, uncoloured stretches included. */
function codeRuns(code: Highlight): CodeRun[] {
  const runs: CodeRun[] = [];
  let at = 0;
  code.tokens.forEach((token: SyntaxToken) => {
    if (token.start > at) {
      runs.push(new CodeRun(code.source.substring(at, token.start), -1));
    }
    runs.push(new CodeRun(code.source.substring(token.start, token.end), token.kind));
    at = token.end;
  });
  if (at < code.source.length) {
    runs.push(new CodeRun(code.source.substring(at), -1));
  }
  return runs;
}

function codeColor(kind: number): Resource {
  if (kind === TokenKind.Keyword) {
    return $r('app.color.syntax_keyword');
  }
  if (kind === TokenKind.Text) {
    return $r('app.color.syntax_string');
  }
  if (kind === TokenKind.Number) {
    return $r('app.color.syntax_number');
  }
  if (kind === TokenKind.Comment) {
    return $r('app.color.syntax_comment');
  }
  if (kind === TokenKind.Type) {
    return $r('app.color.syntax_type');
  }
  return $r('app.color.body_text');
}

function textAlign(alignment: TableAlignment): TextAlign {
  if (alignment === TableAlignment.Center) {
    return TextAlign.Center;
  }
  return alignment === TableAlignment.Right ? TextAlign.End : TextAlign.Start;
}

/** A component, not a `@Builder`: a builder's arguments are copied once, so streamed words froze. */
@ComponentV2
struct InlineTextView {
  @Param text: InlineText | undefined = undefined;
  @Param points: number = 17;
  @Param weight: FontWeight = FontWeight.Normal;
  @Param alignment: TextAlign = TextAlign.Start;

  build() {
    Text() {
      ForEach(this.text?.runs ?? [], (run: InlineRun) => {
        Span(run.text)
          .fontWeight(run.bold ? FontWeight.Bold : this.weight)
          .fontStyle(run.italic ? FontStyle.Italic : FontStyle.Normal)
          .fontFamily(run.code ? 'monospace' : 'HarmonyOS Sans')
          .decoration({ type: run.strike ? TextDecorationType.LineThrough : TextDecorationType.None })
          .fontColor(run.link !== undefined ? $r('app.color.link') : $r('app.color.body_text'))
          .textBackgroundStyle({
            color: run.code ? $r('app.color.code_band') : Color.Transparent,
            radius: 4
          })
      }, (run: InlineRun, index: number) =>
      `${index} ${run.bold} ${run.italic} ${run.code} ${run.strike} ${run.link ?? ''} ${run.text}`)
    }
    .fontSize(this.points)
    .lineHeight(Math.round(this.points * 1.2 + 4.5))
    .copyOption(CopyOptions.LocalDevice)
    .textAlign(this.alignment)
    .width('100%')
  }
}

@ComponentV2
export struct MarkdownBlockView {
  @Require @Param block: MarkdownBlock;

  private headingSize(): number {
    return this.block.level === 1 ? 22 : this.block.level === 2 ? 20 : 18;
  }

  build() {
    Column() {
      if (this.block.kind === BlockKind.Heading) {
        InlineTextView({ text: this.block.text, points: this.headingSize(), weight: FontWeight.Bold, alignment: TextAlign.Start })
      } else if (this.block.kind === BlockKind.NumberedItem || this.block.kind === BlockKind.ListItem) {
        Row({ space: 8 }) {
          Text(this.block.marker).fontSize(this.block.kind === BlockKind.NumberedItem ? 15 : 17).lineHeight(25).fontColor($r('app.color.text_weak'))
          Column() {
            InlineTextView({ text: this.block.text, points: 17, weight: FontWeight.Normal, alignment: TextAlign.Start })
          }
          .layoutWeight(1)
        }
        .alignItems(VerticalAlign.Top)
        .width('100%')
        .padding({ left: this.block.level * 18 })
      } else if (this.block.kind === BlockKind.Blockquote) {
        Column() {
          InlineTextView({ text: this.block.text, points: 17, weight: FontWeight.Normal, alignment: TextAlign.Start })
        }
        .width('100%')
        .padding({ left: 12 })
        .border({ width: { left: 3 }, color: $r('app.color.border') })
      } else if (this.block.kind === BlockKind.Code) {
        Scroll() {
          Text() {
            ForEach(codeRuns(this.block.code as Highlight), (run: CodeRun) => {
              Span(run.text).fontColor(codeColor(run.kind))
            }, (run: CodeRun, index: number) => `${index} ${run.kind} ${run.text}`)
          }
          .fontFamily('monospace')
          .fontSize(14)
          .lineHeight(20)
          .copyOption(CopyOptions.LocalDevice)
          .padding(14)
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.Start)
        .width('100%')
        .borderRadius(Metrics.cardRadius)
        .backgroundColor($r('app.color.code_band'))
      } else if (this.block.kind === BlockKind.Table) {
        Column() {
          Row() {
            ForEach(this.block.header, (cell: InlineText, column: number) => {
              Column() {
                InlineTextView({ text: cell, points: 15, weight: FontWeight.Medium, alignment: textAlign(this.block.alignments[column]) })
              }
              .layoutWeight(this.block.weights[column])
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            })
          }
          ForEach(this.block.rows, (row: InlineText[]) => {
            Divider()
            Row() {
              ForEach(row, (cell: InlineText, column: number) => {
                Column() {
                  InlineTextView({ text: cell, points: 15, weight: FontWeight.Normal, alignment: textAlign(this.block.alignments[column]) })
                }
                .layoutWeight(this.block.weights[column])
                .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              })
            }
            .alignItems(VerticalAlign.Top)
          })
        }
        .width('100%')
        .border({ width: 0.5, color: $r('app.color.border'), radius: Metrics.cardRadius })
        .clip(true)
      } else if (this.block.kind === BlockKind.Divider) {
        Divider().margin({ top: 6, bottom: 6 })
      } else if (this.block.kind === BlockKind.Image) {
        // Loading it belongs to the media module.
        Text(`[image] ${this.block.marker}`).fontSize(13).fontColor($r('app.color.text_weak'))
      } else {
        InlineTextView({ text: this.block.text, points: 17, weight: FontWeight.Normal, alignment: TextAlign.Start })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }
}
