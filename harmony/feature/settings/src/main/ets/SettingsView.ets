// Settings as grouped cards, the iPhone's inset grouped list.
import { Haptics, Metrics, Motion, t } from 'core';
import { OpenCodeServer } from 'server';
import { CreditsCard } from './Credits';
import { ServersFeature } from './ServersFeature';

export enum Appearance {
  System,
  Light,
  Dark
}

@ComponentV2
export struct SettingsView {
  @Param servers: OpenCodeServer[] = [];
  @Param current: OpenCodeServer | undefined = undefined;
  @Param appearance: Appearance = Appearance.System;
  @Param version: string = '';
  @Event onChooseServer: (url: string) => void = () => {
  };
  @Event onRemoveServer: (url: string) => void = () => {
  };
  @Event onAddServer: () => void = () => {
  };
  @Event onAppearance: (appearance: Appearance) => void = () => {
  };
  @Event onDeveloper: () => void = () => {
  };

  private confirmRemove(server: OpenCodeServer): void {
    this.getUIContext().showAlertDialog({
      title: t('Remove {0}?', ServersFeature.label(server)),
      message: t('This phone forgets its address and sign-in. Nothing changes on the computer.'),
      autoCancel: true,
      buttons: [{
        value: t('Cancel'), action: () => {
        }
      }, {
        value: t('Remove'), fontColor: $r('app.color.danger'), action: () => this.onRemoveServer(server.url)
      }]
    });
  }

  @Builder
  heading(title: string) {
    Text(t(title)).fontSize(13).fontColor($r('app.color.text_weak')).width('100%')
      .padding({ left: 20, top: 22, bottom: 7 })
  }

  build() {
    Scroll() {
      Column() {
        this.heading('Servers')
        Column() {
          ForEach(this.servers, (server: OpenCodeServer) => {
            Row({ space: 14 }) {
              SymbolGlyph($r('sys.symbol.desktop')).fontSize(20).fontColor([$r('app.color.text_weak')]).width(24)
              Text(ServersFeature.label(server)).fontSize(17).fontColor($r('app.color.text')).layoutWeight(1)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              if (server.url === this.current?.url) {
                SymbolGlyph($r('sys.symbol.checkmark')).fontSize(17).fontColor([$r('app.color.accent')])
              }
              SymbolGlyph($r('sys.symbol.trash')).fontSize(18).fontColor([$r('app.color.text_tertiary')])
                .width(Metrics.control)
                .height(Metrics.control)
                .onClick(() => this.confirmRemove(server))
                .accessibilityText(t('Remove {0}', ServersFeature.label(server)))
            }
            .width('100%')
            .height(52)
            .padding({ left: 16, right: 6 })
            .onClick(() => this.onChooseServer(server.url))
            Divider().color($r('app.color.border')).opacity(0.5).margin({ left: 54 })
          }, (server: OpenCodeServer) => `${server.url} ${server.url === this.current?.url}`)
          Row({ space: 14 }) {
            SymbolGlyph($r('sys.symbol.plus')).fontSize(20).fontColor([$r('app.color.accent')]).width(24)
            Text(t('Add Server')).fontSize(17).fontColor($r('app.color.accent'))
          }
          .width('100%')
          .height(52)
          .padding({ left: 16 })
          .onClick(() => this.onAddServer())
        }
        .borderRadius(18)
        .backgroundColor($r('app.color.quiet_fill'))

        this.heading('Appearance')
        Row() {
          ForEach([Appearance.System, Appearance.Light, Appearance.Dark], (choice: Appearance) => {
            Text([t('System'), t('Light'), t('Dark')][choice])
              .fontSize(15)
              .fontWeight(this.appearance === choice ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.appearance === choice ? $r('app.color.text') : $r('app.color.text_weak'))
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .height(36)
              .borderRadius(18)
              .backgroundColor(this.appearance === choice ? $r('app.color.surface_strong') : Color.Transparent)
              .animation({ duration: Motion.swap })
              .onClick(() => {
                Haptics.selection();
                this.onAppearance(choice);
              })
              .accessibilitySelected(this.appearance === choice)
          }, (choice: Appearance) => `${choice}`)
        }
        .width('100%')
        .padding(4)
        .borderRadius(22)
        .backgroundColor($r('app.color.quiet_fill'))

        this.heading('About')
        Column() {
          Row() {
            Text(t('Version')).fontSize(17).fontColor($r('app.color.text')).layoutWeight(1)
            Text(this.version).fontSize(17).fontColor($r('app.color.text_weak'))
          }
          .width('100%')
          .height(52)
          .padding({ left: 16, right: 16 })
          Divider().color($r('app.color.border')).opacity(0.5).margin({ left: 16 })
          Row() {
            Text(t('Developer')).fontSize(17).fontColor($r('app.color.text')).layoutWeight(1)
            SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14).fontColor([$r('app.color.text_tertiary')])
          }
          .width('100%')
          .height(52)
          .padding({ left: 16, right: 16 })
          .onClick(() => this.onDeveloper())
        }
        .borderRadius(18)
        .backgroundColor($r('app.color.quiet_fill'))

        CreditsCard().margin({ top: 14 })

        Text(t('A personal experiment, not an official Anomaly app.'))
          .fontSize(13).fontColor($r('app.color.text_tertiary')).padding({ top: 12 })
      }
      .padding({ left: 16, right: 16, bottom: 40 })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}
