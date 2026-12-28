// The shape of a conversation while its first read is on the way.
import { Metrics, Motion, t } from 'core';

class Bar {
  readonly width: string;
  readonly isMessage: boolean;

  constructor(width: string, isMessage: boolean = false) {
    this.width = width;
    this.isMessage = isMessage;
  }
}

const BARS: Bar[] = [new Bar('52%', true), new Bar('94%'), new Bar('88%'), new Bar('61%'), new Bar('38%', true),
  new Bar('90%'), new Bar('96%'), new Bar('72%'), new Bar('46%')];

@ComponentV2
export struct TranscriptSkeleton {
  @Param topInset: number = 0;
  @Local dimmed: boolean = false;

  build() {
    Column({ space: 14 }) {
      ForEach(BARS, (bar: Bar) => {
        Row() {
          Row()
            .width(bar.width)
            .height(bar.isMessage ? 42 : 14)
            .borderRadius(bar.isMessage ? Metrics.bubbleRadius : 7)
            .backgroundColor($r('app.color.quiet_fill'))
        }
        .width('100%')
        .justifyContent(bar.isMessage ? FlexAlign.End : FlexAlign.Start)
        .padding({ top: bar.isMessage ? 14 : 0, bottom: bar.isMessage ? 10 : 0 })
      }, (_bar: Bar, index: number) => `${index}`)
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: Metrics.readableWidth })
    .padding({ left: Metrics.gutter, right: Metrics.gutter, top: this.topInset })
    .opacity(this.dimmed ? 0.45 : 1)
    .animation(Motion.isReduced ? { duration: 0 } :
      { duration: 900, curve: Curve.EaseInOut, iterations: -1, playMode: PlayMode.Alternate })
    .onAppear(() => {
      this.dimmed = !Motion.isReduced;
    })
    // A nearby server answers before this is worth showing.
    .transition(TransitionEffect.asymmetric(TransitionEffect.OPACITY.animation({ duration: 200, delay: 150 }),
      TransitionEffect.IDENTITY))
    .accessibilityGroup(true)
    .accessibilityText(t('Loading the session'))
  }
}
