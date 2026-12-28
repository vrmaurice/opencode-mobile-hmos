// Attached pictures full screen: swipe between them, pinch or double-tap to zoom.
import { curves } from '@kit.ArkUI';
import { Haptics, Metrics, Motion, t, windowInsets } from 'core';
import { MessageAttachment } from './MessageAttachment';
import { Thumbnails } from './Thumbnails';

const CLOSE_UP = 2.5;
const CLOSEST = 6;

@ComponentV2
struct ZoomableImage {
  @Require @Param attachment: MessageAttachment;
  /** Where the picture is: how close, and how far off the middle. */
  @Event onMoved: (zoom: number, left: number, top: number) => void = () => {
  };
  /** It's drawn, or never will be. */
  @Event onReady: () => void = () => {
  };
  @Local zoom: number = 1;
  @Local left: number = 0;
  @Local top: number = 0;
  /** Changes only between gestures: new gesture settings would drop the one in progress. */
  @Local closeUp: boolean = false;
  private startZoom: number = 1;
  private startLeft: number = 0;
  private startTop: number = 0;
  private area: Area | undefined = undefined;

  private settle(zoom: number): void {
    this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
      this.zoom = zoom;
      if (zoom === 1) {
        this.left = 0;
        this.top = 0;
      }
    });
    this.closeUp = zoom > 1;
    this.onMoved(this.zoom, this.left, this.top);
  }

  /** Never further than the picture's own edge. */
  private kept(value: number, side: number): number {
    const room = side * (this.zoom - 1) / 2;
    return Math.max(-room, Math.min(room, value));
  }

  build() {
    Image(this.attachment.uri)
      .objectFit(ImageFit.Contain)
      .onComplete(() => this.onReady())
      .onError(() => this.onReady())
      .width('100%')
      .height('100%')
      .scale({ x: this.zoom, y: this.zoom })
      .translate({ x: this.left, y: this.top })
      .onAreaChange((_before: Area, area: Area) => {
        this.area = area;
      })
      .accessibilityText(this.attachment.name)
      .gesture(GestureGroup(GestureMode.Parallel,
        TapGesture({ count: 2 }).onAction(() => this.settle(this.closeUp ? 1 : CLOSE_UP)),
        PinchGesture()
          .onActionStart(() => {
            this.startZoom = this.zoom;
          })
          .onActionUpdate((event: GestureEvent) => {
            this.zoom = Math.max(0.7, Math.min(CLOSEST, this.startZoom * event.scale));
          })
          .onActionEnd(() => this.settle(Math.max(1, this.zoom))),
        // Out of reach at rest, so the pages swipe.
        PanGesture({ distance: this.closeUp ? 4 : 100000 })
          .onActionStart(() => {
            this.startLeft = this.left;
            this.startTop = this.top;
          })
          .onActionUpdate((event: GestureEvent) => {
            this.left = this.kept(this.startLeft + event.offsetX, this.area?.width as number ?? 0);
            this.top = this.kept(this.startTop + event.offsetY, this.area?.height as number ?? 0);
            this.onMoved(this.zoom, this.left, this.top);
          })
      ))
  }
}

/** A picture's square tile on screen, in vp. */
export class TileFrame {
  readonly centerX: number;
  readonly centerY: number;
  readonly side: number;
  readonly radius: number;

  constructor(centerX: number, centerY: number, side: number, radius: number) {
    this.centerX = centerX;
    this.centerY = centerY;
    this.side = side;
    this.radius = radius;
  }
}

/** Dragged this far, or flung this fast, a picture leaves. */
const AWAY = 110;
const FLUNG = 900;
/** The iPhone app's own springs for this; neither bounces. */
const OPENING = curves.springMotion(0.44, 1);
const CLOSING = curves.springMotion(0.38, 1);
const HELD = curves.responsiveSpringMotion(0.1, 1);
/** One frame and a bit, for a view under this one to be drawn before this goes. */
const HANDOFF = 34;

/**
 * At rest the pages show. On its way in, out, or under a finger, the picture is `flight` instead: one view whose
 * crop, corners and size run from the tile's to the page's, so it always looks like the one or the other or between.
 */
@ComponentV2
export struct ImageViewer {
  @Param images: MessageAttachment[] = [];
  @Param first: number = 0;
  /** Raised to ask it to leave, as the back gesture does. */
  @Param asked: number = 0;
  /** A picture's tile, to fly from and back to; `undefined` when it isn't on screen. */
  @Param frameOf: (index: number) => TileFrame | undefined = () => undefined;
  /** The picture whose tile this one stands in for, -1 for none. */
  @Event onLift: (index: number) => void = () => {
  };
  @Event onClose: () => void = () => {
  };
  @Local shown: number = 0;
  @Local zoomed: boolean = false;
  @Local resting: boolean = false;
  @Local shade: number = 0;
  @Local controls: number = 0;
  @Local presence: number = 0;
  // The flight: its crop, the picture inside the crop, and how far off the middle it is.
  @Local cropAcross: number = 0;
  @Local cropDown: number = 0;
  @Local magnified: number = 1;
  @Local radius: number = 0;
  @Local left: number = 0;
  @Local top: number = 0;
  @Local across: number = 0;
  @Local down: number = 0;
  private page: number[] = [1, 0, 0];
  private ready: boolean = false;
  private landed: boolean = false;
  private leaving: boolean = false;
  /** Tells a flight that was caught on its way that its ending no longer counts. */
  private trip: number = 0;

  aboutToAppear(): void {
    this.shown = this.first;
  }

  @Monitor('asked')
  onAsked(): void {
    this.leave();
  }

  private get picture(): MessageAttachment | undefined {
    return this.images[this.shown];
  }

  /** Width over height; the screen's own until the picture's is known. */
  private get aspect(): number {
    const pixels = this.picture === undefined ? undefined : Thumbnails.cached(this.picture);
    if (pixels === undefined) {
      return this.down === 0 ? 1 : this.across / this.down;
    }
    const size = pixels.getImageInfoSync().size;
    return size.width / size.height;
  }

  private get fittedAcross(): number {
    return Math.min(this.across, this.down * this.aspect);
  }

  private get fittedDown(): number {
    return this.fittedAcross / this.aspect;
  }

  /** The whole picture, off the middle by `left` and `top`. */
  private place(magnified: number, left: number, top: number, radius: number): void {
    this.cropAcross = this.fittedAcross * magnified;
    this.cropDown = this.fittedDown * magnified;
    this.magnified = magnified;
    this.left = left;
    this.top = top;
    this.radius = radius;
  }

  /** Exactly the tile: its square crop, its corners. */
  private placeOver(tile: TileFrame): void {
    this.cropAcross = tile.side;
    this.cropDown = tile.side;
    this.magnified = tile.side / Math.min(this.fittedAcross, this.fittedDown);
    this.left = tile.centerX - this.across / 2;
    this.top = tile.centerY - this.down / 2;
    this.radius = tile.radius;
  }

  private tile(): TileFrame | undefined {
    const tile = Motion.isReduced ? undefined : this.frameOf(this.shown);
    // Scrolled out of sight, it's no place to land.
    return tile === undefined || tile.centerY + tile.side / 2 < 0 || tile.centerY - tile.side / 2 > this.down ?
      undefined : tile;
  }

  private enter(): void {
    const tile = this.tile();
    if (tile !== undefined) {
      this.placeOver(tile);
      this.presence = 1;
      this.onLift(this.shown);
    } else {
      this.place(Motion.isReduced ? 1 : 0.94, 0, 0, 0);
    }
    // An animation starts from what was last drawn, so this has to be drawn first.
    setTimeout(() => {
      if (!this.leaving && this.trip === 0) {
        this.goToRest();
      }
    }, HANDOFF);
  }

  private goToRest(): void {
    this.trip++;
    const trip = this.trip;
    this.landed = false;
    this.getUIContext().animateTo({
      curve: OPENING,
      finishCallbackType: FinishCallbackType.LOGICALLY,
      onFinish: () => {
        if (trip === this.trip) {
          this.landed = true;
          this.land();
        }
      }
    }, () => {
      this.place(1, 0, 0, 0);
      this.shade = 1;
      this.controls = 1;
      this.presence = 1;
    });
  }

  /** The page takes over once it's drawn the picture too. */
  private land(): void {
    if (this.landed && this.ready && !this.leaving) {
      this.resting = true;
    }
  }

  /** The flight takes over from the page, exactly where the page has the picture. */
  private lift(): void {
    if (this.resting) {
      this.place(this.page[0], this.page[1], this.page[2], 0);
      this.resting = false;
      this.onLift(this.shown);
    }
    this.landed = false;
    this.trip++;
  }

  private leave(): void {
    if (this.leaving) {
      return;
    }
    this.leaving = true;
    this.lift();
    const tile = this.tile();
    this.getUIContext().animateTo({
      curve: CLOSING,
      finishCallbackType: FinishCallbackType.LOGICALLY,
      onFinish: () => {
        this.onLift(-1);
        setTimeout(() => this.onClose(), HANDOFF);
      }
    }, () => {
      this.shade = 0;
      this.controls = 0;
      if (tile !== undefined) {
        this.placeOver(tile);
      } else {
        this.presence = 0;
      }
    });
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column().width('100%').height('100%').backgroundColor('#FF000000').opacity(this.shade)

      Stack() {
        Stack() {
          if (this.picture !== undefined) {
            // The tile's own pixels, there from the first frame, and the sharp ones over them when they're ready.
            Image(Thumbnails.cached(this.picture))
              .objectFit(ImageFit.Contain)
              .width(this.fittedAcross)
              .height(this.fittedDown)
              .scale({ x: this.magnified, y: this.magnified })
            Image(this.picture.uri)
              .objectFit(ImageFit.Contain)
              .width(this.fittedAcross)
              .height(this.fittedDown)
              .scale({ x: this.magnified, y: this.magnified })
          }
        }
        .width(this.cropAcross)
        .height(this.cropDown)
        .borderRadius(this.radius)
        .clip(true)
        .translate({ x: this.left, y: this.top })
      }
      .width('100%')
      .height('100%')
      .opacity(this.resting ? 0 : this.presence)
      .hitTestBehavior(HitTestMode.None)
      .accessibilityLevel('no-hide-descendants')

      Swiper() {
        ForEach(this.images, (attachment: MessageAttachment, index: number) => {
          ZoomableImage({
            attachment: attachment,
            onMoved: (zoom: number, left: number, top: number) => {
              if (index === this.shown) {
                this.page = [zoom, left, top];
                this.zoomed = zoom > 1;
              }
            },
            onReady: () => {
              if (index === this.first) {
                this.ready = true;
                this.land();
              }
            }
          })
        }, (attachment: MessageAttachment) => attachment.key)
      }
      .index(this.first)
      .loop(false)
      .indicator(false)
      .disableSwipe(this.zoomed || !this.resting)
      .onChange((index: number) => {
        this.shown = index;
        this.onLift(index);
      })
      .width('100%')
      .height('100%')
      .opacity(this.resting ? 1 : 0)

      if (this.images.length > 1) {
        Row({ space: 7 }) {
          ForEach(this.images, (attachment: MessageAttachment, index: number) => {
            Circle({ width: 7, height: 7 })
              .fill('#FFFFFFFF')
              .opacity(index === this.shown ? 1 : 0.4)
              .animation({ duration: Motion.swap })
          }, (attachment: MessageAttachment) => attachment.key)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Bottom)
        .padding({ bottom: windowInsets.bottom + 12 })
        .opacity(this.controls)
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no-hide-descendants')
      }

      SymbolGlyph($r('sys.symbol.xmark'))
        .fontSize(19)
        .fontWeight(FontWeight.Medium)
        .fontColor(['#FFFFFFFF'])
        .padding(12)
        .borderRadius(22)
        .backgroundColor('#66000000')
        .margin({ top: windowInsets.top + 8, right: 16 })
        .opacity(this.controls)
        .onClick(() => this.leave())
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .accessibilityText(t('Close'))
        .accessibilityRole(AccessibilityRoleType.BUTTON)
    }
    .width('100%')
    .height('100%')
    .onAreaChange((_before: Area, area: Area) => {
      const isFirst = this.across === 0;
      this.across = area.width as number;
      this.down = area.height as number;
      if (isFirst && this.across > 0) {
        this.enter();
      }
    })
    // Up or down takes the picture away; a zoomed one pans instead.
    .gesture(PanGesture({ direction: PanDirection.Vertical, distance: 12 })
      .onActionStart(() => {
        if (!this.zoomed && !this.leaving) {
          this.lift();
        }
      })
      .onActionUpdate((event: GestureEvent) => {
        if (this.zoomed || this.leaving) {
          return;
        }
        const pulled = Math.min(1, Math.abs(event.offsetY) / (this.down / 2));
        this.getUIContext().animateTo({ curve: HELD }, () => {
          this.place(1 - 0.25 * pulled, event.offsetX, event.offsetY, Metrics.cardRadius * Math.min(1, pulled * 4));
          this.shade = 1 - 0.8 * pulled;
          this.controls = 0;
        });
      })
      .onActionEnd((event: GestureEvent) => {
        if (this.zoomed || this.leaving) {
          return;
        }
        if (Math.abs(event.offsetY) > AWAY || Math.abs(event.velocityY) > FLUNG) {
          Haptics.snap();
          this.leave();
        } else {
          this.goToRest();
        }
      })
      .onActionCancel(() => {
        if (!this.zoomed && !this.leaving) {
          this.goToRest();
        }
      }))
  }
}
