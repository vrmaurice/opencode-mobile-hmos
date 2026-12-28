import { Haptics, Metrics, t, windowInsets } from 'core';
import { ModelInfo, ModelRef, ModelVariant } from 'server';

/** Every model by provider, with the current one's thinking levels under it. */
@ComponentV2
export struct ModelSheet {
  @Param models: ModelInfo[] = [];
  @Param current: ModelRef | undefined = undefined;
  @Event onPick: (model: ModelRef) => void = () => {
  };
  @Event onClose: () => void = () => {
  };
  @Local search: string = '';

  private get providers(): string[] {
    const names = this.matching.map((model) => model.providerID);
    return names.filter((name, index) => names.indexOf(name) === index);
  }

  private get matching(): ModelInfo[] {
    const wanted = this.search.trim().toLowerCase();
    return wanted === '' ? this.models :
      this.models.filter((model) => `${model.name} ${model.providerID}`.toLowerCase().includes(wanted));
  }

  private isCurrent(model: ModelInfo): boolean {
    return this.current?.id === model.id && this.current?.providerID === model.providerID;
  }

  private pick(model: ModelInfo, variant?: string): void {
    Haptics.selection();
    this.onPick(variant === undefined ? { id: model.id, providerID: model.providerID } :
      { id: model.id, providerID: model.providerID, variant: variant });
  }

  /** The server names the default level `default` once a session has used it. */
  private isLevel(variant: string | undefined): boolean {
    return (this.current?.variant ?? 'default') === (variant ?? 'default');
  }

  @Builder
  level(model: ModelInfo, name: string, variant: string | undefined) {
    Text(name)
      .fontSize(15)
      .fontColor(this.isLevel(variant) ? $r('app.color.send_glyph') : $r('app.color.text'))
      .padding({ left: 14, right: 14 })
      .height(34)
      .textAlign(TextAlign.Center)
      .borderRadius(17)
      .backgroundColor(this.isLevel(variant) ? $r('app.color.send_fill') : $r('app.color.quiet_fill'))
      .onClick(() => this.pick(model, variant))
  }

  @Builder
  providerHeader(name: string) {
    Text(name)
      .fontSize(13)
      .fontColor($r('app.color.text_weak'))
      .padding({ left: 20, top: 14, bottom: 6 })
  }

  build() {
    Column() {
      Search({ value: this.search, placeholder: t('Search Models') })
        .height(Metrics.control)
        .margin({ left: 16, right: 16, bottom: 4 })
        .backgroundColor($r('app.color.quiet_fill'))
        .onChange((text: string) => {
          this.search = text;
        })
      List() {
        ForEach(this.providers, (provider: string) => {
          ListItemGroup({ header: this.providerHeader(provider) }) {
            ForEach(this.matching.filter((model) => model.providerID === provider), (model: ModelInfo) => {
              ListItem() {
                Column({ space: 8 }) {
                  Row() {
                    Text(model.name).fontSize(17).fontColor($r('app.color.text')).layoutWeight(1)
                    if (this.isCurrent(model)) {
                      SymbolGlyph($r('sys.symbol.checkmark')).fontSize(17).fontColor([$r('app.color.accent')])
                    }
                  }
                  .width('100%')
                  .height(Metrics.control)
                  .onClick(() => {
                    this.pick(model);
                    if ((model.variants ?? []).length === 0) {
                      this.onClose();
                    }
                  })

                  if (this.isCurrent(model) && (model.variants ?? []).length > 0) {
                    Scroll() {
                      Row({ space: 8 }) {
                        this.level(model, t('Default'), undefined)
                        ForEach(model.variants ?? [], (variant: ModelVariant) => {
                          this.level(model, t(variant.id.charAt(0).toUpperCase() + variant.id.substring(1)), variant.id)
                        }, (variant: ModelVariant) => variant.id)
                      }
                    }
                    .scrollable(ScrollDirection.Horizontal)
                    .scrollBar(BarState.Off)
                    .align(Alignment.Start)
                    .width('100%')
                    .padding({ bottom: 10 })
                  }
                }
                .padding({ left: 20, right: 20 })
              }
            }, (model: ModelInfo) => `${model.providerID}/${model.id} ${this.isCurrent(model)} ${this.current?.variant ?? ''}`)
          }
        }, (provider: string) => `${provider} ${this.search}`)
      }
      .layoutWeight(1)
      .width('100%')
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .padding({ bottom: windowInsets.keyboard })
  }
}
