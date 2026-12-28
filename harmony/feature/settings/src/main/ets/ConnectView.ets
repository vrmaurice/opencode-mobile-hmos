import { common } from '@kit.AbilityKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { controlGlass, GlassButton, Metrics, t, windowInsets } from 'core';
import { OpenCodeServer } from 'server';
import { ServersFeature } from './ServersFeature';

/** First run, or adding a server: scan a pairing code, paste a link, or type an address. */
@ComponentV2
export struct ConnectView {
  @Param servers: OpenCodeServer[] = [];
  @Param connecting: boolean = false;
  @Param error: string = '';
  @Param canCancel: boolean = false;
  @Event onConnect: (text: string, password: string) => void = () => {
  };
  @Event onChoose: (url: string) => void = () => {
  };
  @Event onCancel: () => void = () => {
  };
  @Local text: string = '';
  @Local password: string = '';

  private async scan(): Promise<void> {
    try {
      const result = await scanBarcode.startScanForResult(this.getUIContext().getHostContext() as common.Context,
        { scanTypes: [scanCore.ScanType.QR_CODE], enableMultiMode: false, enableAlbum: true });
      if (result.originalValue !== '') {
        this.onConnect(result.originalValue, '');
      }
    } catch (error) {
      // Closing the scanner ends up here too.
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Scroll() {
        Column({ space: 14 }) {
          Image($r('app.media.opencode_mark')).width(64).height(64).fillColor($r('app.color.text')).margin({ bottom: 6 })
          Text(t('Connect to OpenCode')).fontSize(28).fontWeight(FontWeight.Bold).fontColor($r('app.color.text'))
          Text(t('Run “opencode pair” on your computer, then scan the code it shows.'))
            .fontSize(17)
            .lineHeight(24)
            .fontColor($r('app.color.text_weak'))
            .textAlign(TextAlign.Center)

          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.qrcode')).fontSize(20).fontColor([$r('app.color.send_glyph')])
            Text(t('Scan Code')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.send_glyph'))
          }
          .justifyContent(FlexAlign.Center)
          .width('100%')
          .height(Metrics.footerControl)
          .borderRadius(Metrics.footerControl / 2)
          .backgroundColor($r('app.color.send_fill'))
          .margin({ top: 14 })
          .onClick(() => {
            this.scan();
          })
          .accessibilityGroup(true)
          .accessibilityRole(AccessibilityRoleType.BUTTON)

          Text(t('or enter it yourself')).fontSize(13).fontColor($r('app.color.text_tertiary')).margin({ top: 6 })

          Column() {
            TextInput({ text: this.text, placeholder: t('Pairing link or address') })
              .id('connect-address')
              .fontSize(17)
              .height(52)
              .backgroundColor(Color.Transparent)
              .type(InputType.URL)
              .onChange((text: string) => {
                this.text = text;
              })
              .onSubmit(() => this.onConnect(this.text, this.password))
            Divider().color($r('app.color.border')).margin({ left: 16 })
            TextInput({ text: this.password, placeholder: t('Password (optional)') })
              .fontSize(17)
              .height(52)
              .backgroundColor(Color.Transparent)
              .type(InputType.Password)
              .onChange((text: string) => {
                this.password = text;
              })
              .onSubmit(() => this.onConnect(this.text, this.password))
          }
          .borderRadius(18)
          .backgroundColor($r('app.color.quiet_fill'))

          if (this.error !== '') {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.exclamationmark_circle')).fontSize(16).fontColor([$r('app.color.danger')])
              Text(t(this.error)).fontSize(15).fontColor($r('app.color.danger')).layoutWeight(1)
            }
            .width('100%')
          }

          Row({ space: 8 }) {
            if (this.connecting) {
              LoadingProgress().width(20).height(20).color($r('app.color.text'))
            }
            Text(this.connecting ? t('Connecting…') : t('Connect'))
              .fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.text'))
          }
          .justifyContent(FlexAlign.Center)
          .width('100%')
          .height(Metrics.footerControl)
          .borderRadius(Metrics.footerControl / 2)
          .systemMaterial(controlGlass)
          .opacity(this.text.trim() === '' || this.connecting ? 0.5 : 1)
          .onClick(() => {
            if (this.text.trim() !== '' && !this.connecting) {
              this.onConnect(this.text, this.password);
            }
          })
          .id('connect-button')

          ForEach(this.servers, (server: OpenCodeServer) => {
            Row({ space: 12 }) {
              SymbolGlyph($r('sys.symbol.desktop')).fontSize(20).fontColor([$r('app.color.text_weak')])
              Text(ServersFeature.label(server)).fontSize(17).fontColor($r('app.color.text')).layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14).fontColor([$r('app.color.text_tertiary')])
            }
            .width('100%')
            .height(52)
            .padding({ left: 16, right: 16 })
            .borderRadius(18)
            .backgroundColor($r('app.color.quiet_fill'))
            .onClick(() => this.onChoose(server.url))
          }, (server: OpenCodeServer) => server.url)
        }
        .width('100%')
        .constraintSize({ maxWidth: 440, minHeight: '100%' })
        .justifyContent(FlexAlign.Center)
        .padding({ left: 28, right: 28, top: windowInsets.top + 60, bottom: windowInsets.clearBottom + 24 })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Center)
      .scrollBar(BarState.Off)

      if (this.canCancel) {
        GlassButton({ symbol: $r('sys.symbol.chevron_left'), label: t('Back'), onTap: () => this.onCancel() })
          .margin({ left: 12, top: windowInsets.top + 8 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.canvas'))
  }
}
