import { ConfigurationConstant } from '@kit.AbilityKit';
import { bundleManager } from '@kit.AbilityKit';
import { AppLog, GlassScope, PreferencesStore, SecretStore, Store, t } from 'core';
import { HomeView } from 'drawer';
import { LiveClient, OpenCodeServer } from 'server';
import {
  Appearance,
  ConnectionCancelled,
  ConnectTapped,
  ConnectView,
  Restored,
  ServerChosen,
  ServerRemoved,
  ServersAction,
  ServersFeature,
  ServersState,
  SettingsView
} from 'settings';
import { DeveloperPage } from '../spikes/DeveloperPage';
import { FrameMeter } from '../spikes/transcript/FrameMeter';
import { launch } from '../spikes/SpikeLaunch';

const APPEARANCE = 'appearance';

@Entry
@ComponentV2
struct Index {
  @Local servers: ServersState = new ServersState();
  @Local adding: boolean = false;
  @Local showsSettings: boolean = false;
  @Local showsDeveloper: boolean = launch.spike !== '';
  @Local isForeground: boolean = true;
  @Local appearance: Appearance = Appearance.System;
  private client: LiveClient = new LiveClient();
  private settings: PreferencesStore = new PreferencesStore(this.getUIContext().getHostContext()!, 'opencode');
  private store: Store<ServersState, ServersAction> | null = null;
  private onMoved: (foreground: boolean) => void = (foreground: boolean) => {
    this.isForeground = foreground;
  };

  aboutToAppear(): void {
    this.store = new Store<ServersState, ServersAction>(this.servers,
      new ServersFeature(this.client, this.settings, new SecretStore()), () => {
      });
    this.setAppearance(Number(this.settings.read(APPEARANCE) ?? '0') as Appearance);
    launch.listen(this.onMoved);
    if (launch.measures) {
      this.measureFrames();
    }
    this.store.send(new Restored());
    if (launch.pair !== '' && launch.spike === '') {
      this.store.send(new ConnectTapped(launch.pair));
    }
  }

  aboutToDisappear(): void {
    launch.unlisten(this.onMoved);
  }

  @Monitor('servers.current')
  onServerChanged(): void {
    this.adding = false;
    this.showsSettings = false;
  }

  private setAppearance(appearance: Appearance): void {
    this.appearance = appearance;
    this.settings.write(APPEARANCE, String(appearance));
    this.getUIContext().getHostContext()?.getApplicationContext().setColorMode(
      appearance === Appearance.Light ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT :
        appearance === Appearance.Dark ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK :
        ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
  }

  private measureFrames(): void {
    const meter = new FrameMeter(this.getUIContext());
    meter.start();
    setTimeout(() => {
      AppLog.info('spike', `FPS ${JSON.stringify(meter.stop())}`);
      this.measureFrames();
    }, 5000);
  }

  private get version(): string {
    return bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName;
  }

  @Builder
  settingsSheet() {
    SettingsView({
      servers: this.servers.servers,
      current: this.servers.current,
      appearance: this.appearance,
      version: this.version,
      onChooseServer: (url: string) => this.store?.send(new ServerChosen(url)),
      onRemoveServer: (url: string) => this.store?.send(new ServerRemoved(url)),
      onAddServer: () => {
        this.showsSettings = false;
        this.adding = true;
      },
      onAppearance: (appearance: Appearance) => this.setAppearance(appearance),
      onDeveloper: () => {
        this.showsSettings = false;
        this.showsDeveloper = true;
      }
    })
  }

  @Builder
  page() {
    Stack() {
      if (this.showsDeveloper) {
        DeveloperPage({
          start: launch.spike, onClose: () => {
            this.showsDeveloper = false;
          }
        })
      } else if (this.servers.current === undefined || this.adding) {
        ConnectView({
          servers: this.adding ? [] : this.servers.servers,
          connecting: this.servers.connecting,
          error: this.servers.error,
          canCancel: this.adding,
          onConnect: (text: string, password: string) => this.store?.send(new ConnectTapped(text, password)),
          onChoose: (url: string) => this.store?.send(new ServerChosen(url)),
          onCancel: () => {
            this.adding = false;
          }
        })
      } else {
        // A new home per server, so nothing carries over between them.
        ForEach([this.servers.current], (server: OpenCodeServer) => {
          HomeView({
            server: server,
            client: this.client,
            settings: this.settings,
            serverLabel: ServersFeature.label(this.servers.current ?? server),
            isForeground: this.isForeground,
            onCancel: () => this.store?.send(new ConnectionCancelled()),
            onSettings: () => {
              this.showsSettings = true;
            }
          })
        }, (server: OpenCodeServer) => `${server.url} ${server.password}`)
      }
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Column() {
      GlassScope() {
        this.page()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.canvas'))
    .bindSheet($$this.showsSettings, this.settingsSheet(), {
      title: { title: t('Settings') }, detents: [SheetSize.LARGE], showClose: true
    })
  }
}
