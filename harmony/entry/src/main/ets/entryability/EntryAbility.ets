import { AbilityConstant, Configuration, UIAbility, Want } from '@kit.AbilityKit';
import { curves, KeyboardAvoidMode, window } from '@kit.ArkUI';
import { AppLog, language, windowInsets } from 'core';
import { launch } from '../spikes/SpikeLaunch';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    launch.read(want);
    language.follow(launch.language || this.context.config.language);
  }

  onConfigurationUpdate(config: Configuration): void {
    if (launch.language === '') {
      language.follow(config.language);
    }
  }

  onForeground(): void {
    launch.moved(true);
  }

  onBackground(): void {
    launch.moved(false);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (error) => {
      if (error.code) {
        AppLog.error('app', `Couldn’t load the home page: ${error.code}`);
        return;
      }
      const main = windowStage.getMainWindowSync();
      main.setWindowKeepScreenOn(launch.spike !== '');
      this.drawEdgeToEdge(main);
    });
  }

  /** The app draws under the status bar and home indicator, and views keep clear by `windowInsets`. */
  private drawEdgeToEdge(main: window.Window): void {
    main.setWindowLayoutFullScreen(true);
    const context = main.getUIContext();
    // Resizing would rebuild the glass page and drop the keyboard, so views rise by `keyboard` instead.
    context.setKeyboardAvoidMode(KeyboardAvoidMode.NONE);
    const update = (): void => {
      windowInsets.top = context.px2vp(main.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height);
      windowInsets.bottom =
        context.px2vp(main.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height);
    };
    update();
    main.on('avoidAreaChange', () => update());
    main.on('keyboardHeightChange', (height: number) => {
      context.animateTo({ curve: curves.interpolatingSpring(0, 1, 340, 36) }, () => {
        windowInsets.keyboard = context.px2vp(height);
      });
    });
  }
}
