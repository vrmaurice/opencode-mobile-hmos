// How attachments look with a message: pictures as tiles, files as cards. A tap opens either.
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { AppLog, Metrics, Motion, t } from 'core';
import { LengthMetrics } from '@kit.ArkUI';
import { ImageViewer, TileFrame } from './ImageViewer';
import { MessageAttachment } from './MessageAttachment';
import { AttachmentFiles, Thumbnails } from './Thumbnails';

const GAP = 6;

@ComponentV2
export struct PictureTile {
  @Require @Param attachment: MessageAttachment;
  @Param side: number = 100;
  @Local pixels: image.PixelMap | undefined = undefined;
  @Local failed: boolean = false;

  aboutToAppear(): void {
    // One seen before is there from the first frame.
    this.pixels = Thumbnails.cached(this.attachment);
    if (this.pixels === undefined) {
      Thumbnails.load(this.attachment, this.getUIContext().getHostContext() as common.UIAbilityContext)
        .then((pixels) => {
          this.pixels = pixels;
          this.failed = pixels === undefined;
        });
    }
  }

  build() {
    Stack() {
      if (this.pixels !== undefined) {
        Image(this.pixels).width('100%').height('100%').objectFit(ImageFit.Cover)
          .transition(TransitionEffect.OPACITY.animation({ duration: Motion.swap }))
      } else if (this.failed) {
        SymbolGlyph($r('sys.symbol.picture')).fontSize(24).fontColor([$r('app.color.text_tertiary')])
      }
    }
    .width(this.side)
    .height(this.side)
    .borderRadius(Metrics.cardRadius)
    .clip(true)
    .backgroundColor($r('app.color.quiet_fill'))
    // A white screenshot still has an edge on a white page.
    .border({ width: 0.5, color: $r('app.color.border'), radius: Metrics.cardRadius })
  }
}

@ComponentV2
export struct FileCard {
  @Require @Param attachment: MessageAttachment;
  /** The first lines of a text file under its name. */
  @Param showsSnippet: boolean = true;
  @Local page: image.PixelMap | undefined = undefined;

  aboutToAppear(): void {
    if (this.attachment.isPdf) {
      Thumbnails.load(this.attachment, this.getUIContext().getHostContext() as common.UIAbilityContext)
        .then((pixels) => {
          this.page = pixels;
        });
    }
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        if (this.page !== undefined) {
          Image(this.page).width(38).height(48).objectFit(ImageFit.Cover).borderRadius(6)
            .border({ width: 0.5, color: $r('app.color.border'), radius: 6 })
        } else {
          Stack() {
            SymbolGlyph(this.attachment.isText ? $r('sys.symbol.doc_plaintext') : $r('sys.symbol.doc'))
              .fontSize(20).fontColor([$r('app.color.accent')])
          }
          .width(38)
          .height(38)
          .borderRadius(10)
          .backgroundColor($r('app.color.quiet_fill'))
        }
        Column({ space: 2 }) {
          Text(this.attachment.name).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).ellipsisMode(EllipsisMode.CENTER)
          Text(this.attachment.summary).fontSize(13).fontColor($r('app.color.text_weak')).maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding(10)

      if (this.showsSnippet && this.attachment.snippet !== '') {
        Text(this.attachment.snippet)
          .fontFamily('monospace')
          .fontSize(11)
          .lineHeight(15)
          .fontColor($r('app.color.text_weak'))
          .maxLines(4)
          .textOverflow({ overflow: TextOverflow.Clip })
          .wordBreak(WordBreak.BREAK_ALL)
          .width('100%')
          .padding({ left: 10, right: 10, top: 8, bottom: 10 })
          .border({ width: { top: 0.5 }, color: $r('app.color.border') })
      }
    }
    .borderRadius(Metrics.cardRadius)
    .clip(true)
    .backgroundColor($r('app.color.user_bubble'))
    .accessibilityGroup(true)
    .accessibilityText(`${this.attachment.name}, ${this.attachment.summary}`)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
  }
}

/** Everything attached to one message, against the trailing edge. */
@ComponentV2
export struct MessageAttachments {
  @Param attachments: MessageAttachment[] = [];
  @Local viewing: boolean = false;
  @Local first: number = 0;
  /** Up full screen, so its tile is empty: a picture is never in two places. */
  @Local lifted: number = -1;
  @Local asked: number = 0;

  private get pictures(): MessageAttachment[] {
    return this.attachments.filter((attachment) => attachment.isImage);
  }

  private get files(): MessageAttachment[] {
    return this.attachments.filter((attachment) => !attachment.isImage);
  }

  private get side(): number {
    return this.across === 1 ? 220 : this.across === 2 ? 140 : 98;
  }

  /** Four make a square; other numbers fill rows of three. */
  private get across(): number {
    return this.pictures.length === 4 ? 2 : Math.min(3, this.pictures.length);
  }

  private tileID(picture: MessageAttachment): string {
    return `tile-${picture.id}`;
  }

  /** Read as it's needed: the list may have moved since. */
  private frame(index: number): TileFrame | undefined {
    const picture = this.pictures[index];
    if (picture === undefined || Thumbnails.cached(picture) === undefined) {
      return undefined;
    }
    const context = this.getUIContext();
    const place = context.getComponentUtils().getRectangleById(this.tileID(picture));
    const side = context.px2vp(place.size.width);
    const top = context.px2vp(place.windowOffset.y);
    if (side === 0) {
      return undefined;
    }
    return new TileFrame(context.px2vp(place.windowOffset.x) + side / 2, top + side / 2, side, Metrics.cardRadius);
  }

  private open(file: MessageAttachment): void {
    if (file.data === '') {
      return;
    }
    AttachmentFiles.preview(file, this.getUIContext().getHostContext() as common.UIAbilityContext)
      .catch((error: Error) => {
        AppLog.error('app', `Couldn’t preview: ${error.message}`);
        this.getUIContext().getPromptAction().showToast({ message: t('Couldn’t open the file') });
      });
  }

  @Builder
  viewer() {
    ImageViewer({
      images: this.pictures,
      first: this.first,
      asked: this.asked,
      frameOf: (index: number) => this.frame(index),
      onLift: (index: number) => {
        this.lifted = index;
      },
      onClose: () => {
        this.viewing = false;
      }
    })
  }

  build() {
    Column({ space: GAP }) {
      if (this.pictures.length > 0) {
        Flex({
          wrap: FlexWrap.Wrap,
          justifyContent: FlexAlign.End,
          space: { main: LengthMetrics.vp(GAP), cross: LengthMetrics.vp(GAP) }
        }) {
          ForEach(this.pictures, (picture: MessageAttachment, index: number) => {
            PictureTile({ attachment: picture, side: this.side })
              .id(this.tileID(picture))
              .opacity(index === this.lifted ? 0 : 1)
              .clickEffect({ level: ClickEffectLevel.MIDDLE, scale: 0.97 })
              .onClick(() => {
                this.first = index;
                this.viewing = true;
              })
              .accessibilityGroup(true)
              .accessibilityText(this.pictures.length === 1 ? t('Open attached image') :
                t('Open attached image {0} of {1}', index + 1, this.pictures.length))
              .accessibilityRole(AccessibilityRoleType.BUTTON)
          }, (picture: MessageAttachment) => picture.key)
        }
        .width(this.across * (this.side + GAP) - GAP)
      }
      ForEach(this.files, (file: MessageAttachment) => {
        FileCard({ attachment: file })
          .width(260)
          .clickEffect({ level: ClickEffectLevel.MIDDLE, scale: 0.97 })
          .onClick(() => this.open(file))
      }, (file: MessageAttachment) => file.key)
    }
    .alignItems(HorizontalAlign.End)
    .bindContentCover($$this.viewing, this.viewer(), {
      modalTransition: ModalTransition.NONE,
      onWillDismiss: () => {
        this.asked++;
      }
    })
  }
}
