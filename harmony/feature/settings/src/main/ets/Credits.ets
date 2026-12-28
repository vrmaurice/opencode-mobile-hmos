// Who made what. The names are the repository's main authors; the notice is its LICENSE, which every
// copy has to carry.
import { Motion, t } from 'core';

const LICENSE = 'Copyright (c) 2026 Anomaly\n\nPermission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:\n\nThe above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.\n\nTHE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.';

class Credit {
  readonly title: string;
  readonly detail: string;

  constructor(title: string, detail: string) {
    this.title = title;
    this.detail = detail;
  }
}

const CREDITS: Credit[] = [
  new Credit('OpenCode', 'By Anomaly and its open source contributors'),
  new Credit('OpenCode for iPhone and Android',
    'The apps this one is ported from, by Dan Smolsky, Kit Langton, Ryan Vogel, Adam Hearn and everyone who contributed'),
  new Credit('OpenCode for HarmonyOS', 'By Maurice Vanrumbeke and Claude 🙂')
];

@ComponentV2
export struct CreditsCard {
  @Local showsLicense: boolean = false;

  build() {
    Column() {
      ForEach(CREDITS, (credit: Credit) => {
        Column({ space: 3 }) {
          Text(t(credit.title)).fontSize(17).fontColor($r('app.color.text'))
          Text(t(credit.detail)).fontSize(15).lineHeight(20).fontColor($r('app.color.text_weak'))
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        .accessibilityGroup(true)
        Divider().color($r('app.color.border')).opacity(0.5).margin({ left: 16 })
      }, (credit: Credit) => credit.title)

      Row() {
        Text(t('MIT License')).fontSize(17).fontColor($r('app.color.text')).layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([$r('app.color.text_tertiary')])
          .rotate({ angle: this.showsLicense ? 90 : 0 })
      }
      .width('100%')
      .height(52)
      .padding({ left: 16, right: 16 })
      .onClick(() => {
        this.getUIContext().animateTo(Motion.disclosure(!this.showsLicense), () => {
          this.showsLicense = !this.showsLicense;
        });
      })
      .accessibilityGroup(true)
      .accessibilityText(t(this.showsLicense ? '{0}, expanded' : '{0}, collapsed', t('MIT License')))

      if (this.showsLicense) {
        Text(LICENSE)
          .fontSize(13)
          .lineHeight(18)
          .fontColor($r('app.color.text_weak'))
          .copyOption(CopyOptions.LocalDevice)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 16 })
          .transition(TransitionEffect.OPACITY)
      }
    }
    .clip(true)
    .borderRadius(18)
    .backgroundColor($r('app.color.quiet_fill'))
  }
}
