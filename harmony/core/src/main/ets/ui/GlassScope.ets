// HarmonyOS draws the immersive material only inside a page's title bar (or a tab bar); anywhere else
// it logs “Material inactive: out of scope” and shows nothing. So a glass page is laid out as a
// full-height title bar over an empty page. Putting only the chrome there doesn't work: the bar takes
// every touch, so the content has to be inside it too. Changing the height rebuilds the bar and
// everything in it, so the page must not resize for the keyboard (`EntryAbility`).
import { LengthMetrics } from '@kit.ArkUI';

@ComponentV2
export struct GlassScope {
  @BuilderParam content: () => void = this.empty;
  @Local pageHeight: number = 0;

  @Builder
  empty() {
  }

  @Builder
  bar() {
    Stack() {
      this.content()
    }
    .width('100%')
    .height(this.pageHeight)
    // The bar starts below the status bar; the page draws under it.
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
  }

  build() {
    Navigation() {
    }
    .title({ builder: this.bar(), height: this.pageHeight }, {
      barStyle: BarStyle.STACK, paddingStart: LengthMetrics.vp(0), paddingEnd: LengthMetrics.vp(0)
    })
    .titleMode(NavigationTitleMode.Mini)
    .hideBackButton(true)
    .hideToolBar(true)
    .mode(NavigationMode.Stack)
    .width('100%')
    .height('100%')
    .onAreaChange((_before: Area, area: Area) => {
      this.pageHeight = area.height as number;
    })
  }
}
