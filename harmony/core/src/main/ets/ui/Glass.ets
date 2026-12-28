// The iPhone app's Liquid Glass, as HarmonyOS's immersive material. Glass is for controls and
// navigation, never for message, code or card backgrounds (ios/AGENTS.md).
import { t } from './Words';
import { uiMaterial } from '@kit.ArkUI';

/** Buttons and capsules that answer a touch by flexing and lighting up. */
export const controlGlass: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
  style: uiMaterial.ImmersiveStyle.THIN,
  interactive: true,
  lightEffect: {}
});

/** Larger panels: the composer and what grows out of it. Thicker, so text on it stays legible. */
export const panelGlass: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
  style: uiMaterial.ImmersiveStyle.REGULAR
});

/** Sheets and menus. */
export const sheetGlass: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
  style: uiMaterial.ImmersiveStyle.THICK
});

/** Shared sizes, from the iPhone app's Tunables, in vp (its pt). */
export class Metrics {
  static readonly control: number = 44;
  static readonly footerControl: number = 50;
  static readonly gutter: number = 16;
  static readonly composerRadius: number = 28;
  static readonly bubbleRadius: number = 18;
  static readonly cardRadius: number = 14;
  /** The widest text column on a tablet or an unfolded phone. */
  static readonly readableWidth: number = 720;
}

/** A round glass button, the header's and drawer's one control shape. */
@ComponentV2
export struct GlassButton {
  @Require @Param symbol: Resource;
  @Require @Param label: string;
  @Param diameter: number = Metrics.control;
  @Param glyphSize: number = 19;
  @Param dimmed: boolean = false;
  @Event onTap: () => void = () => {
  };

  build() {
    Stack() {
      SymbolGlyph(this.symbol)
        .fontSize(this.glyphSize)
        .fontWeight(FontWeight.Medium)
        .fontColor([this.dimmed ? $r('app.color.text_tertiary') : $r('app.color.text')])
    }
    .width(this.diameter)
    .height(this.diameter)
    .borderRadius(this.diameter / 2)
    .systemMaterial(controlGlass)
    .onClick(() => this.onTap())
    .accessibilityGroup(true)
    .accessibilityText(t(this.label))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
  }
}
