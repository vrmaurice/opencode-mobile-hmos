// The app's shared timings, from the iPhone app's Tunables, and its haptics. Movement goes away under
// the system's reduced motion; fades stay.
import { accessibility } from '@kit.AccessibilityKit';
import { curves } from '@kit.ArkUI';
import { vibrator } from '@kit.SensorServiceKit';

export class Motion {
  /** One thing taking another's place. */
  static readonly swap: number = 180;
  /** How far a new row rises, in vp. */
  static readonly rise: number = 10;

  static get isReduced(): boolean {
    try {
      return accessibility.isAnimationReduceEnabledSync();
    } catch (error) {
      return false;
    }
  }

  /** Opening settles without overshoot; closing is quicker. */
  static disclosure(opening: boolean): AnimateParam {
    return { duration: opening ? 260 : 200, curve: Curve.EaseOut };
  }

  static get layout(): AnimateParam {
    return { curve: curves.springMotion(0.34, 0.9) };
  }

  /** A small control appearing beside others. */
  static pop(): TransitionEffect {
    const fade = TransitionEffect.OPACITY.animation({ duration: Motion.swap, curve: Curve.EaseOut });
    return Motion.isReduced ? fade : fade.combine(TransitionEffect.scale({ x: 0.85, y: 0.85 }));
  }

  /** Content that fades in and leaves at once, so two never overlap. */
  static arrive(): TransitionEffect {
    return TransitionEffect.asymmetric(TransitionEffect.OPACITY.animation({ duration: Motion.swap, curve: Curve.EaseOut }),
      TransitionEffect.IDENTITY);
  }
}

/**
 * Haptics confirm what the finger did, as on the iPhone. Navigation, scrolling and anything arriving in
 * the background stay quiet. The system's own touch-vibration setting silences them.
 */
export class Haptics {
  /** A control acted: Send, Copy. */
  static tap(): void {
    Haptics.play(vibrator.HapticFeedback.EFFECT_SOFT, 70);
  }

  /** A choice changed: a model, a pin. */
  static selection(): void {
    Haptics.play(vibrator.HapticFeedback.EFFECT_SHARP, 40);
  }

  /** A firm commit: deleting a session. */
  static confirm(): void {
    Haptics.play(vibrator.HapticFeedback.EFFECT_HARD, 75);
  }

  /** Backing out of something in progress: Stop. */
  static cancel(): void {
    Haptics.play(vibrator.HapticFeedback.EFFECT_SOFT, 85);
  }

  /** The drawer committed to opening or closing, or a picture to leaving. */
  static snap(): void {
    Haptics.play(vibrator.HapticFeedback.EFFECT_SOFT, 50);
  }

  /** Something on screen needs an answer. */
  static attention(): void {
    Haptics.play(vibrator.HapticFeedback.EFFECT_SHARP, 70);
  }

  static error(): void {
    Haptics.play(vibrator.HapticFeedback.EFFECT_NOTICE_FAILURE, 100);
  }

  private static play(effect: string, intensity: number): void {
    try {
      vibrator.startVibration({ type: 'preset', effectId: effect, count: 1, intensity: intensity },
        { id: 0, usage: 'touch' }).catch(() => {
      });
    } catch (error) {
      // A device without the effect stays quiet.
    }
  }
}
