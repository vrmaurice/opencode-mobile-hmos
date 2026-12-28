// Spikes 1 and 4 (docs/port-plan.md): can ArkUI's List follow a streaming transcript and hold its
// place, with plain rows and with rendered Markdown?
import { systemDateTime } from '@kit.BasicServicesKit';
import { MarkdownBlockView, MarkdownStream, MarkdownBlock } from 'transcript';
import { AppLog } from 'core';
import { FrameMeter } from './FrameMeter';
import { blockRow, makeRow, markdownReply, markdownRows, Random, RowKind, Transcript, TranscriptRow } from './Rows';

export class SpikeConfig {
  rows: number = 2000;
  repeat: boolean = false;
  /** Bottom-anchored layout; off, because it moves the reader's text while a visible row grows. */
  stackFromEnd: boolean = false;
  keepPosition: boolean = true;
  /** Scroll to the end after each change, instead of relying on the List to stay there. */
  scrollToFollow: boolean = true;
  /** New row per paragraph, instead of one row that grows without limit. */
  blocks: boolean = true;
  auto: boolean = false;
  /** Rows are Markdown blocks, and the reply streams as Markdown. */
  markdown: boolean = false;
  /** Start streaming on open, for trying gestures by hand. */
  stream: boolean = false;
  /** Starting length of the streaming row, to model one very long reply. */
  preload: number = 0;
}

const TICK_MS = 50;
const BLOCK_CHARS = 400;

function pause(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(resolve, ms);
  });
}

@ComponentV2
struct TranscriptRowView {
  @Require @Param row: TranscriptRow;

  private head(): string {
    const cut = this.row.text.indexOf(' ', 12);
    return cut < 0 ? this.row.text : this.row.text.substring(0, cut);
  }

  private tail(): string {
    return this.row.text.substring(this.head().length);
  }

  build() {
    Column() {
      if (this.row.kind === RowKind.User) {
        Text(this.row.text)
          .fontSize(15)
          .padding(10)
          .borderRadius(8)
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .alignSelf(ItemAlign.End)
      } else if (this.row.kind === RowKind.Code) {
        Scroll() {
          Text(this.row.text).fontFamily('monospace').fontSize(12).padding(10)
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.Start)
        .width('100%')
        .borderRadius(6)
        .backgroundColor($r('sys.color.comp_background_tertiary'))
      } else if (this.row.kind === RowKind.Tool) {
        Text(`› ${this.row.text}`)
          .fontSize(13)
          .fontColor($r('sys.color.font_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      } else if (this.row.kind === RowKind.Block) {
        MarkdownBlockView({ block: this.row.block as MarkdownBlock })
      } else {
        Text() {
          Span(this.head()).fontWeight(FontWeight.Medium)
          Span(this.tail())
        }
        .fontSize(15)
        .lineHeight(22)
        .fontColor($r('sys.color.font_primary'))
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 16, right: 16 })
  }
}

@ComponentV2
export struct TranscriptSpike {
  @Param config: SpikeConfig = new SpikeConfig();
  @Local transcript: Transcript = new Transcript();
  @Local following: boolean = true;
  @Local streaming: boolean = false;
  @Local note: string = '';
  private scroller: ListScroller = new ListScroller();
  private random: Random = new Random(7);
  private ready: boolean = false;
  private created: number = 0;
  private timer: number = -1;
  private ticks: number = 0;
  private sequence: number = 0;
  private older: number = 0;
  private listHeight: number = 0;
  private firstIndex: number = 0;
  private lastIndex: number = 0;
  private scrolling: boolean = false;
  /** Which way the person last moved the list. */
  private forward: boolean = false;
  private maxGap: number = 0;
  private anchorId: string = '';
  private anchorY: number = 0;
  private maxDrift: number = 0;
  private anchorIndex: number = 0;
  private anchorOlder: number = 0;
  /** No sampling until the List has laid out a prepend. */
  private settleUntil: number = 0;
  private meter: FrameMeter | null = null;
  private stream: MarkdownStream = new MarkdownStream();
  private reply: string = '';
  private sent: number = 0;
  private liveStart: number = 0;
  private liveCount: number = 0;
  private parses: number = 0;
  private parseMicros: number = 0;
  private slowestParse: number = 0;

  aboutToAppear(): void {
    this.created = Date.now();
    if (this.config.markdown) {
      markdownRows(this.random, 'r', this.config.rows).forEach((row) => this.transcript.append(row));
      this.startReply();
      return;
    }
    for (let i = 0; i < this.config.rows; i++) {
      this.transcript.append(makeRow(this.random, `r${i}`));
    }
    let start = 'live · ';
    while (start.length < this.config.preload) {
      start += ` ${this.random.words(20)}`;
    }
    this.transcript.append(new TranscriptRow('live0', RowKind.Text, start));
  }

  aboutToDisappear(): void {
    this.setStreaming(false);
  }

  private report(line: string): void {
    this.note = line;
    AppLog.info('spike', line);
  }

  private setStreaming(on: boolean): void {
    this.streaming = on;
    if (on && this.timer < 0) {
      this.timer = setInterval(() => this.tick(), TICK_MS);
    } else if (!on && this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private tick(): void {
    this.sample();
    this.ticks += 1;
    if (this.config.markdown) {
      this.streamMarkdown();
      this.follow();
      return;
    }
    const live = this.transcript.rows[this.transcript.rows.length - 1];
    if (this.config.blocks && live.text.length > BLOCK_CHARS) {
      this.sequence += 1;
      if (this.sequence % 3 === 0) {
        this.transcript.append(new TranscriptRow(`tool${this.sequence}`, RowKind.Tool, `Edit ${this.random.words(3)}`));
      }
      this.transcript.append(new TranscriptRow(`live${this.sequence}`, RowKind.Text, 'live · '));
      this.meter?.mark('append');
    } else {
      live.text += ` ${this.random.words(3)}`;
      this.meter?.mark('token');
    }
    this.follow();
  }

  private startReply(): void {
    this.sequence += 1;
    this.reply = markdownReply(this.random, `live${this.sequence}`);
    this.stream = new MarkdownStream();
    this.sent = 0;
    this.liveStart = this.transcript.rows.length;
    this.liveCount = 0;
    this.addBlocks(this.stream.append('# '));
  }

  /** Puts the reply's blocks into its rows: change what differs, add or drop at the end. */
  private addBlocks(blocks: MarkdownBlock[]): void {
    const shared = Math.min(blocks.length, this.liveCount);
    for (let i = 0; i < shared; i++) {
      const row = this.transcript.rows[this.liveStart + i];
      if (row.block?.key !== blocks[i].key) {
        row.block = blocks[i];
      }
    }
    for (let i = this.liveCount; i < blocks.length; i++) {
      this.transcript.append(blockRow(`live${this.sequence}:${i}`, blocks[i]));
      this.meter?.mark('append');
    }
    if (blocks.length < this.liveCount) {
      this.transcript.removeLast(this.liveCount - blocks.length);
    }
    this.liveCount = blocks.length;
  }

  private streamMarkdown(): void {
    if (this.sent >= this.reply.length) {
      this.addBlocks(this.stream.append('', true));
      this.startReply();
      return;
    }
    const delta = this.reply.substring(this.sent, this.sent + 15);
    this.sent += delta.length;
    const from = systemDateTime.getUptime(systemDateTime.TimeType.STARTUP, true);
    const blocks = this.stream.append(delta);
    const micros = (systemDateTime.getUptime(systemDateTime.TimeType.STARTUP, true) - from) / 1000;
    this.parses += 1;
    this.parseMicros += micros;
    this.slowestParse = Math.max(this.slowestParse, micros);
    this.addBlocks(blocks);
    this.meter?.mark('token');
  }

  private follow(): void {
    if (this.following && this.config.scrollToFollow) {
      this.scroller.scrollToIndex(this.transcript.rows.length - 1, false, ScrollAlign.END);
    }
  }

  /** How far the last row's bottom sits below the viewport, in vp. 9999 when it isn't laid out. */
  private gap(): number {
    const rect = this.scroller.getItemRect(this.transcript.rows.length - 1);
    return rect.height === 0 ? 9999 : Math.round(rect.y + rect.height - this.listHeight);
  }

  /** Runs before each change, so it reads the layout the previous change produced. */
  private sample(): void {
    if (this.following) {
      if (this.ticks > 1) {
        this.maxGap = Math.max(this.maxGap, Math.abs(this.gap()));
      }
      return;
    }
    if (this.scrolling || this.anchorId === '' || Date.now() < this.settleUntil) {
      return;
    }
    const rect = this.scroller.getItemRect(this.anchorIndex + this.older - this.anchorOlder);
    const drift = rect.height === 0 ? 9999 : Math.abs(rect.y - this.anchorY);
    this.maxDrift = Math.max(this.maxDrift, Math.round(drift));
  }

  private holdAnchor(): void {
    const index = Math.min(this.firstIndex + 1, this.lastIndex);
    this.anchorId = this.transcript.rows[index].id;
    this.anchorIndex = index;
    this.anchorOlder = this.older;
    this.anchorY = this.scroller.getItemRect(index).y;
    this.maxDrift = 0;
  }

  private prependOlder(count: number): void {
    let batch: TranscriptRow[] = [];
    if (this.config.markdown) {
      batch = markdownRows(this.random, `old${this.older}-`, count).slice(0, count);
    } else {
      for (let i = count; i > 0; i--) {
        batch.push(makeRow(this.random, `old${this.older + i}`));
      }
    }
    this.older += count;
    this.liveStart += count;
    this.settleUntil = Date.now() + 200;
    this.transcript.prepend(batch);
    this.meter?.mark('prepend');
  }

  private jumpToLatest(): void {
    this.following = true;
    this.anchorId = '';
    this.scroller.scrollToIndex(this.transcript.rows.length - 1, false, ScrollAlign.END);
  }

  private measure(): void {
    this.meter = new FrameMeter(this.getUIContext());
    this.meter.start();
  }

  private frames(): string {
    const summary = JSON.stringify(this.meter?.stop());
    this.meter = null;
    return summary;
  }

  private async browse(name: string, distance: number): Promise<void> {
    this.following = false;
    this.anchorId = '';
    this.scroller.scrollBy(0, -distance);
    await pause(600);
    this.holdAnchor();
    const first = this.firstIndex;
    this.measure();
    await pause(5000);
    this.sample();
    this.report(`RESULT ${name} first=${first}->${this.firstIndex} driftVp=${this.maxDrift} frames=${this.frames()}`);
  }

  private async run(): Promise<void> {
    await pause(1500);
    this.report(`RESULT open rows=${this.transcript.rows.length} gapVp=${this.gap()} last=${this.lastIndex}`);

    this.measure();
    await pause(5000);
    this.report(`RESULT idle frames=${this.frames()}`);

    this.maxGap = 0;
    this.measure();
    this.setStreaming(true);
    await pause(5000);
    this.report(`RESULT pinned maxGapVp=${this.maxGap} frames=${this.frames()}`);

    await this.browse('near-bottom', 150);
    await this.browse('far-up', 3000);

    this.holdAnchor();
    this.measure();
    for (let i = 0; i < 4; i++) {
      this.prependOlder(200);
      await pause(700);
      this.sample();
    }
    this.report(`RESULT prepend driftVp=${this.maxDrift} rows=${this.transcript.rows.length} ` +
      `frames=${this.frames()}`);

    this.anchorId = '';
    this.setStreaming(false);
    const before = this.firstIndex;
    this.measure();
    for (let i = 0; i < 6; i++) {
      this.scroller.fling(i < 4 ? 6000 : -6000);
      await pause(1200);
      AppLog.info('spike', `fling ${i} first=${this.firstIndex}`);
    }
    this.report(`RESULT fling from=${before} to=${this.firstIndex} frames=${this.frames()}`);

    this.jumpToLatest();
    await pause(800);
    this.report(`RESULT jump gapVp=${this.gap()}`);
    if (this.parses > 0) {
      this.report(`RESULT parse ticks=${this.parses} meanUs=${Math.round(this.parseMicros / this.parses)} ` +
        `maxUs=${Math.round(this.slowestParse)}`);
    }
    this.report('DONE');
  }

  @Builder
  item(row: TranscriptRow) {
    ListItem() {
      TranscriptRowView({ row: row })
    }
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Button(this.streaming ? 'Stop' : 'Stream').fontSize(13).onClick(() => this.setStreaming(!this.streaming))
        Button('Load Older').fontSize(13).onClick(() => this.prependOlder(200))
        Button('Jump to Latest').fontSize(13).enabled(!this.following).onClick(() => this.jumpToLatest())
      }
      .padding(8)

      Text(this.note).fontSize(10).maxLines(2).padding({ left: 16, right: 16 })

      List({ scroller: this.scroller, space: 10, initialIndex: this.config.rows }) {
        if (this.config.repeat) {
          Repeat<TranscriptRow>(this.transcript.rows)
            .each((repeated: RepeatItem<TranscriptRow>) => {
              ListItem() {
                TranscriptRowView({ row: repeated.item })
              }
            })
            .key((row: TranscriptRow) => row.id)
            .virtualScroll()
        } else {
          LazyForEach(this.transcript, (row: TranscriptRow) => {
            this.item(row)
          }, (row: TranscriptRow) => row.id)
        }
      }
      .layoutWeight(1)
      .width('100%')
      .cachedCount(6)
      .stackFromEnd(this.config.stackFromEnd)
      .maintainVisibleContentPosition(this.config.keepPosition)
      .onAreaChange((_previous: Area, area: Area) => {
        this.listHeight = area.height as number;
      })
      .onScrollIndex((start: number, end: number) => {
        this.firstIndex = start;
        this.lastIndex = end;
        if (!this.ready) {
          this.ready = true;
          AppLog.info('spike', `RESULT first-layout ms=${Date.now() - this.created}`);
          // initialIndex shows the top of a tall last row; this shows its end.
          this.follow();
          this.setStreaming(this.config.stream);
          if (this.config.auto) {
            this.run();
          }
        }
      })
      .onWillScroll((offset: number, _state: ScrollState, source: ScrollSource) => {
        if (offset !== 0 && (source === ScrollSource.DRAG || source === ScrollSource.FLING)) {
          this.forward = offset > 0;
        }
        if (source === ScrollSource.DRAG && offset < 0 && this.following) {
          this.following = false;
          this.anchorId = '';
          AppLog.info('spike', 'follow=false by drag');
        }
      })
      // Not only isAtEnd() at scroll stop: a row can arrive between reaching the end and stopping.
      .onReachEnd(() => {
        if (this.forward && !this.following) {
          this.following = true;
          this.anchorId = '';
          AppLog.info('spike', 'follow=true at reach-end');
        }
      })
      .onScrollStart(() => {
        this.scrolling = true;
      })
      .onScrollStop(() => {
        this.scrolling = false;
        if (this.following) {
          return;
        }
        if (this.scroller.isAtEnd()) {
          this.following = true;
          this.anchorId = '';
          AppLog.info('spike', 'follow=true at end');
        } else if (!this.config.auto) {
          this.holdAnchor();
          AppLog.info('spike', `browse first=${this.firstIndex}`);
          setTimeout(() => AppLog.info('spike', `browse driftVp=${this.maxDrift} streaming=${this.streaming}`), 2000);
        }
      })
    }
    .width('100%')
    .height('100%')
  }
}
