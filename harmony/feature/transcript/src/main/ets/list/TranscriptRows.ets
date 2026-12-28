import { SymbolGlyphModifier } from '@kit.ArkUI';
import { Haptics, Metrics, Motion, t } from 'core';
import { MessageAttachments } from 'media';
import { MarkdownBlock } from '../markdown/MarkdownBlocks';
import { MarkdownBlockView } from '../markdown/MarkdownBlockView';
import { MarkdownStream } from '../markdown/MarkdownStream';
import { ToolCall } from './Messages';
import { RowKind, TranscriptRow } from './TranscriptModel';

/** Three dots that take turns, for the time before a reply's first words. */
@ComponentV2
struct WorkingDots {
  @Local lit: number = 0;
  private timer: number = -1;

  aboutToAppear(): void {
    this.timer = setInterval(() => {
      this.lit = (this.lit + 1) % 3;
    }, 320);
  }

  aboutToDisappear(): void {
    clearInterval(this.timer);
  }

  build() {
    Row({ space: 5 }) {
      ForEach([0, 1, 2], (dot: number) => {
        Circle({ width: 7, height: 7 })
          .fill($r('app.color.text_weak'))
          .opacity(this.lit === dot ? 1 : 0.35)
          .animation({ duration: 300, curve: Curve.EaseInOut })
      })
      Text(t('Working')).fontSize(17).fontColor($r('app.color.text_weak')).margin({ left: 6 })
    }
  }
}

@ComponentV2
struct ToolRow {
  @Require @Param tool: ToolCall;
  @Event onOpened: () => void = () => {
  };
  @Local open: boolean = false;

  private get detail(): string {
    const command = this.tool.command === '' ? '' : `$ ${this.tool.command}\n`;
    return (command + (t(this.tool.failure) || this.tool.output)).trim().substring(0, 4000);
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        if (this.tool.stopped) {
          SymbolGlyph($r('sys.symbol.hand_raised_fingers_spread')).fontSize(15).fontColor([$r('app.color.text_tertiary')])
        } else if (this.tool.status === 'error') {
          SymbolGlyph($r('sys.symbol.exclamationmark_circle')).fontSize(15).fontColor([$r('app.color.danger')])
        } else if (this.tool.status === 'completed') {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(13).fontColor([$r('app.color.text_tertiary')])
        } else {
          LoadingProgress().width(16).height(16).color($r('app.color.text_weak'))
        }
        Text(this.tool.title)
          .fontSize(15)
          .fontColor($r('app.color.text_weak'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .constraintSize({ minHeight: 32 })
      .onClick(() => {
        const open = !this.open && this.detail !== '';
        this.getUIContext().animateTo(Motion.disclosure(open), () => {
          this.open = open;
        });
        if (open) {
          this.onOpened();
        }
      })

      if (this.open) {
        Scroll() {
          Text(this.detail)
            .fontFamily('monospace')
            .fontSize(13)
            .lineHeight(18)
            .fontColor($r('app.color.body_text'))
            .copyOption(CopyOptions.LocalDevice)
            .padding(12)
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.TopStart)
        .width('100%')
        .borderRadius(Metrics.cardRadius)
        .backgroundColor($r('app.color.code_band'))
        .transition(TransitionEffect.OPACITY)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .clip(true)
  }
}

/** A labelled rule: a spinner while the server makes room, then a tap shows what it kept. */
@ComponentV2
struct CompactionRow {
  @Param status: string = '';
  @Param summary: string = '';
  @Event onOpened: () => void = () => {
  };
  @Local open: boolean = false;
  @Local blocks: MarkdownBlock[] = [];

  private get title(): string {
    return this.status === 'running' ? t('Compacting context') :
      this.status === 'failed' ? t('Context not compacted') : t('Context compacted');
  }

  private get canOpen(): boolean {
    return this.status === 'completed' && this.summary !== '';
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Divider().color($r('app.color.border')).layoutWeight(1)
        Row({ space: 6 }) {
          if (this.status === 'running') {
            LoadingProgress().width(18).height(18).color($r('app.color.text_weak'))
          } else {
            SymbolGlyph(this.status === 'failed' ? $r('sys.symbol.exclamationmark_circle') :
            $r('sys.symbol.arrow_down_right_and_arrow_up_left'))
              .fontSize(14)
              .transition(Motion.pop())
              .fontColor([this.status === 'failed' ? $r('app.color.danger') : $r('app.color.text_tertiary')])
          }
          Text(this.title).fontSize(15).fontColor($r('app.color.text_weak')).maxLines(1)
          if (this.canOpen) {
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(12)
              .fontColor([$r('app.color.text_tertiary')])
              .rotate({ angle: this.open ? 90 : 0 })
              .animation({ duration: 200, curve: Curve.EaseOut })
          }
        }
        Divider().color($r('app.color.border')).layoutWeight(1)
      }
      .width('100%')
      .constraintSize({ minHeight: 32 })
      .onClick(() => {
        if (this.canOpen) {
          if (this.blocks.length === 0) {
            this.blocks = new MarkdownStream().append(this.summary, true);
          }
          this.getUIContext().animateTo(Motion.disclosure(!this.open), () => {
            this.open = !this.open;
          });
          if (this.open) {
            this.onOpened();
          }
        }
      })
      .accessibilityGroup(true)
      .accessibilityText(this.canOpen ? t(this.open ? '{0}, expanded' : '{0}, collapsed', this.title) : this.title)

      if (this.open) {
        Column({ space: 12 }) {
          ForEach(this.blocks, (block: MarkdownBlock) => {
            MarkdownBlockView({ block: block })
          }, (block: MarkdownBlock, index: number) => `${index} ${block.key}`)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .opacity(0.75)
        .transition(TransitionEffect.OPACITY)
      }
    }
    .width('100%')
  }
}

@ComponentV2
export struct TranscriptRowView {
  @Require @Param row: TranscriptRow;
  @Event onRetry: (id: string) => void = () => {
  };
  /** It just grew. */
  @Event onOpened: () => void = () => {
  };
  @Event onCopy: (text: string) => void = () => {
  };

  /** 0 as a new row's view is made, then 1. */
  @Local presence: number = 1;
  private moves: boolean = true;

  aboutToAppear(): void {
    if (this.row.takeArrival()) {
      this.moves = !Motion.isReduced;
      this.presence = 0;
    }
  }

  /** A sent message grows from its corner; everything else rises a little. */
  private get lift(): number {
    return this.moves ? (1 - this.presence) * (this.row.kind === RowKind.User ? Motion.rise * 2 : Motion.rise) : 0;
  }

  private get swell(): number {
    return this.moves && this.row.kind === RowKind.User ? 0.94 + 0.06 * this.presence : 1;
  }

  @Builder
  bubbleMenu() {
    Menu() {
      MenuItem({ symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.plus_square_on_square')), content: t('Copy') })
        .onClick(() => this.onCopy(this.row.text))
    }
  }

  private get toolsTitle(): string {
    const tools = this.row.tools;
    const running = tools.find((tool) => tool.status !== 'completed' && tool.status !== 'error');
    if (tools.length === 1 || running !== undefined) {
      return (running ?? tools[0]).title;
    }
    return t('Used {0} tools', tools.length);
  }

  /** Not sent, or not reached yet. */
  private get isUnsettled(): boolean {
    return this.row.delivery === 'sending' || this.row.delivery === 'waiting';
  }

  private get isRunning(): boolean {
    return this.row.tools.some((tool) => tool.status !== 'completed' && tool.status !== 'error');
  }

  private get failedTools(): number {
    return this.row.tools.filter((tool) => tool.status === 'error' && !tool.stopped).length;
  }

  build() {
    Column() {
      if (this.row.kind === RowKind.User) {
        Column({ space: 4 }) {
          if (this.row.files.length > 0) {
            MessageAttachments({ attachments: this.row.files })
              .opacity(this.isUnsettled ? 0.6 : 1)
              .animation({ duration: Motion.swap })
          }
          if (this.row.text.trim() !== '') {
            Text(this.row.text)
              .fontSize(17)
              .lineHeight(23)
              .fontColor($r('app.color.text'))
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .borderRadius(Metrics.bubbleRadius)
              .backgroundColor($r('app.color.user_bubble'))
              .opacity(this.isUnsettled ? 0.6 : 1)
              .animation({ duration: Motion.swap })
              .bindContextMenu(this.bubbleMenu(), ResponseType.LongPress)
          }

          if (this.row.delivery === 'failed') {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill')).fontSize(14).fontColor([$r('app.color.danger')])
              Text(t('Couldn’t send')).fontSize(13).fontColor($r('app.color.danger'))
              Text(t('Try Again')).fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.accent'))
            }
            .height(Metrics.control)
            .onClick(() => {
              Haptics.tap();
              this.onRetry(this.row.id);
            })
            .transition(TransitionEffect.OPACITY.animation({ duration: Motion.swap }))
          }
        }
        .alignItems(HorizontalAlign.End)
        .constraintSize({ maxWidth: '78%' })
      } else if (this.row.kind === RowKind.Block) {
        MarkdownBlockView({ block: this.row.block as MarkdownBlock })
      } else if (this.row.kind === RowKind.Tools) {
        Column({ space: 4 }) {
          Row({ space: 6 }) {
            if (this.isRunning) {
              LoadingProgress().width(16).height(16).color($r('app.color.text_weak')).transition(Motion.pop())
            }
            Text(this.toolsTitle)
              .fontSize(17)
              .fontColor($r('app.color.text_weak'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: '80%' })
            if (this.failedTools > 0) {
              Text(t('{0} failed', this.failedTools)).fontSize(15).fontColor($r('app.color.danger'))
            }
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(13)
              .fontColor([$r('app.color.text_tertiary')])
              .rotate({ angle: this.row.expanded ? 90 : 0 })
              .animation({ duration: 200, curve: Curve.EaseOut })
          }
          .constraintSize({ minHeight: 32 })
          .onClick(() => {
            this.getUIContext().animateTo(Motion.disclosure(!this.row.expanded), () => {
              this.row.expanded = !this.row.expanded;
            });
            if (this.row.expanded) {
              this.onOpened();
            }
          })
          .accessibilityText(t(this.row.expanded ? '{0}, expanded' : '{0}, collapsed', this.toolsTitle))

          if (this.row.expanded) {
            ForEach(this.row.tools, (tool: ToolCall) => {
              ToolRow({ tool: tool, onOpened: () => this.onOpened() })
                .transition(TransitionEffect.OPACITY)
            }, (tool: ToolCall) => `${tool.id} ${tool.status}`)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
      } else if (this.row.kind === RowKind.Compaction) {
        CompactionRow({ status: this.row.status, summary: this.row.summary, onOpened: () => this.onOpened() })
      } else if (this.row.kind === RowKind.Notice) {
        Row({ space: 10 }) {
          Divider().color($r('app.color.border')).layoutWeight(1)
          Text(t(this.row.text)).fontSize(13).fontColor($r('app.color.text_weak')).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '70%' })
          Divider().color($r('app.color.border')).layoutWeight(1)
        }
        .width('100%')
      } else if (this.row.kind === RowKind.Failure) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_triangle')).fontSize(17).fontColor([$r('app.color.danger')])
          Text(t(this.row.text)).fontSize(15).fontColor($r('app.color.danger')).layoutWeight(1)
        }
        .alignItems(VerticalAlign.Top)
        .width('100%')
      } else {
        WorkingDots()
      }
    }
    .alignItems(this.row.kind === RowKind.User ? HorizontalAlign.End : HorizontalAlign.Start)
    .width('100%')
    .constraintSize({ maxWidth: Metrics.readableWidth })
    .padding({ left: Metrics.gutter, right: Metrics.gutter, top: this.row.above })
    .opacity(this.presence)
    .translate({ y: this.lift })
    .scale({ x: this.swell, y: this.swell, centerX: '100%', centerY: '100%' })
    .onAppear(() => {
      if (this.presence === 0) {
        this.getUIContext().animateTo(this.moves ? Motion.layout : { duration: Motion.swap }, () => {
          this.presence = 1;
        });
      }
    })
  }
}
