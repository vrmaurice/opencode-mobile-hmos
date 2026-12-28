// Which parts of a page HarmonyOS lets the immersive material draw in, over stripes that show it.
import { uiMaterial } from '@kit.ArkUI';
import { GlassScope, panelGlass, windowInsets } from 'core';

@ComponentV2
export struct GlassProbe {
  @Builder
  capsule(name: string, style: uiMaterial.ImmersiveStyle) {
    Text(name).fontSize(17).padding({ left: 18, right: 18 }).height(44).borderRadius(22)
      .systemMaterial(new uiMaterial.ImmersiveMaterial({ style: style, interactive: true }))
  }

  @Local taps: number = 0;

  /** The whole page's chrome in the title bar: a header at the top and a panel at the bottom. */
  @Builder
  title() {
    Column() {
      Row({ space: 10 }) {
        this.capsule('Title', uiMaterial.ImmersiveStyle.THIN)
        this.capsule('Ultra', uiMaterial.ImmersiveStyle.ULTRA_THIN)
        this.capsule('Thick', uiMaterial.ImmersiveStyle.THICK)
      }.padding({ top: windowInsets.top })
      Blank()
      Column() {
        TextArea({ placeholder: 'Message' }).backgroundColor(Color.Transparent)
        Text(`Taps through: ${this.taps}`).fontSize(15)
      }
      .width('100%').padding(12).borderRadius(28).systemMaterial(panelGlass)
    }
    .width('100%').height('100%').padding({ left: 16, right: 16, bottom: 30 })
    .hitTestBehavior(HitTestMode.Transparent)
  }

  build() {
    GlassScope() {
      Stack() {
        List() {
          ForEach([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23], (n: number) => {
            ListItem() {
              Text(`Stripe ${n} of words to see through`).fontSize(17).width('100%').height(52)
                .onClick(() => {
                  this.taps += 1;
                })
                .backgroundColor(n % 3 === 0 ? '#5B8DEF' : n % 3 === 1 ? '#F8F8F8' : '#E0719C')
            }
          })
        }
        this.title()
      }
      .width('100%').height('100%')
    }
  }
}
