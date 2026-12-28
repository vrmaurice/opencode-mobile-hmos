import { windowInsets } from 'core';

import { GlassProbe } from './GlassProbe';
import { launch } from './SpikeLaunch';
import { ConnectionSpike } from './connection/ConnectionSpike';
import { StoreSpike } from './store/StoreSpike';
import { TranscriptSpike } from './transcript/TranscriptSpike';

/** The spikes and the test runner, behind Settings › Developer. */
@ComponentV2
export struct DeveloperPage {
  @Param start: string = '';
  @Event onClose: () => void = () => {
  };
  private readonly path: NavPathStack = new NavPathStack();

  aboutToAppear(): void {
    if (this.start !== '') {
      this.path.pushPath({ name: this.start }, false);
    }
  }

  @Builder
  destination(name: string) {
    NavDestination() {
      if (name === 'glass') {
        GlassProbe()
      } else if (name === 'connect') {
        ConnectionSpike()
      } else if (name === 'store') {
        StoreSpike()
      } else {
        TranscriptSpike({ config: launch.transcript })
      }
    }
    .hideTitleBar(name === 'glass')
    .title(name)
  }

  build() {
    Navigation(this.path) {
      Column({ space: 12 }) {
        Button('Tests').onClick(() => this.path.pushPath({ name: 'store' }))
        Button('Transcript Spike').onClick(() => this.path.pushPath({ name: 'transcript' }))
        Button('Connection Spike').onClick(() => this.path.pushPath({ name: 'connect' }))
        Button('Glass').onClick(() => this.path.pushPath({ name: 'glass' }))
        Button('Close').buttonStyle(ButtonStyleMode.NORMAL).onClick(() => this.onClose())
      }
      .width('100%')
      .padding(20)
    }
    .title('Developer')
    .titleMode(NavigationTitleMode.Mini)
    .hideBackButton(true)
    .mode(NavigationMode.Stack)
    .navDestination(this.destination)
    .backgroundColor($r('app.color.canvas'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .padding({ top: windowInsets.top })
  }
}
