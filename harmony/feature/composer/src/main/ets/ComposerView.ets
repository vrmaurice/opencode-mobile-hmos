// The composer: one 28 vp glass shape. At rest it is a 56 vp bar; with words or the keyboard it grows
// a row of controls below the text. Requests are answered inside the same shape.
import { controlGlass, Haptics, Metrics, Motion, panelGlass, t } from 'core';
import { FormInfo, ModelInfo, ModelRef, PermissionInfo } from 'server';
import { Attachment } from './Attachment';
import { FormDock, PermissionDock } from './RequestDock';
import { SymbolGlyphModifier } from '@kit.ArkUI';

const BAR = 56;
const BUTTON = 34;

@ComponentV2
struct SendButton {
  @Require @Param symbol: Resource;
  @Require @Param label: string;
  @Param usable: boolean = true;
  @Event onTap: () => void = () => {
  };
  @Local changes: number = 0;

  @Monitor('symbol')
  onSymbolChanged(): void {
    this.changes += 1;
  }

  build() {
    Stack() {
      Stack() {
        SymbolGlyph(this.symbol).fontSize(17).fontWeight(FontWeight.Bold).fontColor([$r('app.color.send_glyph')])
          .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.changes)
      }
      .width(BUTTON)
      .height(BUTTON)
      .borderRadius(BUTTON / 2)
      .backgroundColor($r('app.color.send_fill'))
      .opacity(this.usable ? 1 : 0.3)
      .animation({ duration: Motion.swap })
    }
    // The button looks 34 wide and takes touches over 44.
    .width(Metrics.control)
    .height(Metrics.control)
    .clickEffect(this.usable ? { level: ClickEffectLevel.LIGHT, scale: 0.88 } : null)
    .onClick(() => {
      if (this.usable) {
        this.onTap();
      }
    })
    .accessibilityGroup(true)
    .accessibilityText(this.label)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
  }
}

@ComponentV2
export struct ComposerView {
  @Param text: string = '';
  @Param attachments: Attachment[] = [];
  @Param working: boolean = false;
  @Param stopping: boolean = false;
  @Param canSend: boolean = false;
  @Param models: ModelInfo[] = [];
  @Param model: ModelRef | undefined = undefined;
  @Param permission: PermissionInfo | undefined = undefined;
  @Param form: FormInfo | undefined = undefined;
  @Param replying: boolean = false;
  @Param requestError: string = '';
  @Event onText: (text: string) => void = () => {
  };
  @Event onSend: () => void = () => {
  };
  @Event onStop: () => void = () => {
  };
  @Event onModel: () => void = () => {
  };
  @Event onPhotos: () => void = () => {
  };
  @Event onCamera: () => void = () => {
  };
  @Event onFiles: () => void = () => {
  };
  @Event onRemoveAttachment: (id: string) => void = () => {
  };
  @Event onDecision: (decision: string) => void = () => {
  };
  @Event onAnswer: (answer: Record<string, Object>) => void = () => {
  };
  @Event onDismissForm: () => void = () => {
  };
  @Local focused: boolean = false;
  @Local menuOpen: boolean = false;

  private get expanded(): boolean {
    return this.focused || this.text !== '' || this.attachments.length > 0;
  }

  private get stops(): boolean {
    return this.working && !this.canSend;
  }

  private get modelName(): string {
    const known = this.models.find((model) => model.id === this.model?.id &&
      model.providerID === this.model?.providerID);
    const name = known?.name ?? this.model?.id ?? t('Model');
    const variant = this.model?.variant;
    return variant === undefined ? name : `${name} · ${t(variant.charAt(0).toUpperCase() + variant.substring(1))}`;
  }

  @Monitor('permission.id', 'form.id')
  onRequested(): void {
    if (this.permission !== undefined || this.form !== undefined) {
      Haptics.attention();
    }
  }

  @Builder
  plusMenu() {
    Menu() {
      MenuItem({ symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.camera')), content: t('Camera') })
        .onClick(() => this.onCamera())
      MenuItem({ symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.picture')), content: t('Photos') })
        .onClick(() => this.onPhotos())
      MenuItem({ symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.folder')), content: t('Files') })
        .onClick(() => this.onFiles())
    }
  }

  build() {
    Column() {
      if (this.permission !== undefined) {
        PermissionDock({
          request: this.permission,
          replying: this.replying,
          error: this.requestError,
          onAnswer: (decision: string) => this.onDecision(decision)
        })
      } else if (this.form !== undefined) {
        FormDock({
          form: this.form,
          replying: this.replying,
          error: this.requestError,
          onAnswer: (answer: Record<string, Object>) => this.onAnswer(answer),
          onDismiss: () => this.onDismissForm()
        })
      } else {
        if (this.attachments.length > 0) {
          Scroll() {
            Row({ space: 10 }) {
              ForEach(this.attachments, (attachment: Attachment) => {
                Stack({ alignContent: Alignment.TopEnd }) {
                  if (attachment.isImage) {
                    Image(attachment.uri).width(64).height(64).objectFit(ImageFit.Cover).borderRadius(12)
                  } else {
                    Row({ space: 6 }) {
                      SymbolGlyph($r('sys.symbol.doc')).fontSize(18).fontColor([$r('app.color.text_weak')])
                      Text(attachment.name).fontSize(15).fontColor($r('app.color.text')).maxLines(1)
                        .constraintSize({ maxWidth: 140 }).textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .height(64)
                    .padding({ left: 12, right: 30 })
                    .borderRadius(12)
                    .backgroundColor($r('app.color.quiet_fill'))
                  }
                  SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                    .fontSize(20)
                    .fontColor([$r('app.color.text_weak')])
                    .padding(4)
                    .onClick(() => this.onRemoveAttachment(attachment.id))
                    .accessibilityText(t('Remove {0}', attachment.name))
                }
                .transition(Motion.pop())
              }, (attachment: Attachment) => attachment.id)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .align(Alignment.Start)
          .width('100%')
          .padding({ left: 16, right: 16, top: 14 })
        }

        Stack({ alignContent: Alignment.Bottom }) {
          // One field for both shapes, so growing never drops the keyboard.
          TextArea({ text: this.text, placeholder: t('Message') })
            .id('composer-field')
            .fontSize(17)
            .fontColor($r('app.color.text'))
            .placeholderColor($r('app.color.text_tertiary'))
            .caretColor($r('app.color.accent'))
            .backgroundColor(Color.Transparent)
            .borderRadius(0)
            .constraintSize({ minHeight: this.expanded ? 48 : BAR, maxHeight: 190 })
            .padding(this.expanded ? { left: 18, right: 18, top: 16, bottom: 6 } :
              { left: 52, right: 56, top: 17, bottom: 17 })
            .margin({ bottom: this.expanded ? 50 : 0 })
            .enterKeyType(EnterKeyType.NEW_LINE)
            .onChange((text: string) => this.onText(text))
            .onFocus(() => {
              this.focused = true;
            })
            .onBlur(() => {
              this.focused = false;
            })

          Row({ space: 2 }) {
            Stack() {
              SymbolGlyph($r('sys.symbol.plus')).fontSize(21).fontWeight(FontWeight.Medium)
                .fontColor([$r('app.color.text')])
            }
            .width(Metrics.control)
            .height(Metrics.control)
            .bindMenu(this.plusMenu(), { placement: Placement.TopLeft })
            .accessibilityGroup(true)
            .accessibilityText(t('Add'))
            .accessibilityRole(AccessibilityRoleType.BUTTON)

            if (this.expanded) {
              Row({ space: 4 }) {
                Text(this.modelName)
                  .fontSize(15)
                  .fontColor($r('app.color.text_weak'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 190 })
              }
              .height(Metrics.control)
              .padding({ left: 4, right: 8 })
              .onClick(() => this.onModel())
              .accessibilityText(t('Choose model, {0}', this.modelName))
              .transition(TransitionEffect.OPACITY.animation({ duration: Motion.swap }))
            }
            Blank().hitTestBehavior(HitTestMode.None)
            // One button for all three, so its glyph changes in place.
            SendButton({
              symbol: this.stops ? $r('sys.symbol.square_fill') : $r('sys.symbol.arrow_up'),
              label: this.stops ? t('Stop') : this.working ? t('Steer') : t('Send'),
              usable: this.stops ? !this.stopping : this.canSend,
              onTap: () => {
                if (this.stops) {
                  Haptics.cancel();
                  this.onStop();
                } else {
                  Haptics.tap();
                  this.onSend();
                }
              }
            })
          }
          .width('100%')
          .height(BAR)
          .padding({ left: 6, right: 6 })
          .hitTestBehavior(HitTestMode.Transparent)
        }
        .width('100%')
      }
    }
    .width('100%')
    .clip(true)
    .borderRadius(Metrics.composerRadius)
    .systemMaterial(panelGlass)
    .animation({ curve: Curve.EaseOut, duration: 220 })
  }
}

/** A glass capsule above the composer: a glyph and a few words. */
@ComponentV2
export struct ComposerPill {
  @Require @Param symbol: Resource;
  @Param label: string = '';
  @Event onTap: () => void = () => {
  };

  build() {
    Row({ space: 5 }) {
      SymbolGlyph(this.symbol).fontSize(15).fontWeight(FontWeight.Medium).fontColor([$r('app.color.text')])
      if (this.label !== '') {
        Text(this.label).fontSize(15).fontColor($r('app.color.text'))
      }
    }
    .justifyContent(FlexAlign.Center)
    .height(BUTTON)
    .constraintSize({ minWidth: BUTTON })
    .padding(this.label === '' ? 0 : { left: 12, right: 14 })
    .borderRadius(BUTTON / 2)
    .systemMaterial(controlGlass)
    .onClick(() => this.onTap())
  }
}
