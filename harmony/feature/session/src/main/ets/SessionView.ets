// One session: the transcript edge to edge, with a glass header above it and the glass composer below.
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { promptAction, SymbolGlyphModifier } from '@kit.ArkUI';
import { AppLog, controlGlass, GlassButton, Haptics, Metrics, Motion, t, windowInsets } from 'core';
import { Attachment, AttachmentPicker, ComposerPill, ComposerView, ModelSheet } from 'composer';
import { ModelInfo, ModelRef } from 'server';
import { TranscriptModel, TranscriptSkeleton, TranscriptView } from 'transcript';
import {
  AttachmentAdded,
  AttachmentRemoved,
  DraftChanged,
  FormAnswered,
  FormDismissed,
  ModelPicked,
  OlderWanted,
  Opened,
  PermissionAnswered,
  RetrySendTapped,
  SendTapped,
  SessionAction,
  SessionState,
  StopTapped
} from './SessionFeature';

@ComponentV2
export struct SessionView {
  @Require @Param session: SessionState;
  @Param models: ModelInfo[] = [];
  @Param isPinned: boolean = false;
  /** Words for a connection that isn't up, or empty. */
  @Param connectionNote: string = '';
  @Event send: (action: SessionAction) => void = () => {
  };
  @Event onMenu: () => void = () => {
  };
  @Event onTitle: () => void = () => {
  };
  @Event onPin: () => void = () => {
  };
  @Event onRename: () => void = () => {
  };
  @Event onCompact: () => void = () => {
  };
  @Event onFork: () => void = () => {
  };
  @Event onArchive: () => void = () => {
  };
  @Event onDelete: () => void = () => {
  };
  @Param showsMenuButton: boolean = true;
  @Local following: boolean = true;
  @Local jumps: number = 0;
  @Local footerHeight: number = 80;
  @Local showsModels: boolean = false;

  private get topInset(): number {
    return windowInsets.top + Metrics.control + 20;
  }

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private async attach(pick: () => Promise<Attachment[]>): Promise<void> {
    try {
      (await pick()).forEach((attachment) => this.send(new AttachmentAdded(attachment)));
    } catch (error) {
      AppLog.error('app', `Couldn’t attach: ${(error as Error).message}`);
      this.getUIContext().getPromptAction().showToast({ message: t('Couldn’t add the attachment') });
    }
  }

  private copy(text: string): void {
    Haptics.tap();
    pasteboard.getSystemPasteboard().setDataSync(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text));
    this.getUIContext().getPromptAction().showToast({ message: t('Copied') });
  }

  @Builder
  moreMenu() {
    Menu() {
      MenuItemGroup() {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier(this.isPinned ? $r('sys.symbol.pin_slash') : $r('sys.symbol.pin')),
          content: this.isPinned ? t('Unpin') : t('Pin')
        }).onClick(() => this.onPin())
        MenuItem({ symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.square_and_pencil')), content: t('Rename') })
          .onClick(() => this.onRename())
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.plus_square_on_square')),
          content: t('Copy Session ID')
        }).onClick(() => this.copy(this.session.info?.id ?? ''))
      }

      MenuItemGroup() {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_down_right_and_arrow_up_left')),
          content: t('Compact')
        }).onClick(() => this.onCompact())
        MenuItem({ symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_triangle_divide')), content: t('Fork') })
          .onClick(() => this.onFork())
        MenuItem({ symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.archivebox')), content: t('Archive') })
          .onClick(() => this.onArchive())
        MenuItem({ symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.trash')), content: t('Delete') })
          .contentFontColor($r('app.color.danger'))
          .onClick(() => this.onDelete())
      }
    }
  }

  @Builder
  modelSheet() {
    ModelSheet({
      models: this.models,
      current: this.session.model,
      onPick: (model: ModelRef) => this.send(new ModelPicked(model)),
      onClose: () => {
        this.showsModels = false;
      }
    })
  }

  @Builder
  header() {
    Row({ space: 10 }) {
      if (this.showsMenuButton) {
        GlassButton({ symbol: $r('sys.symbol.line_2_horizontal'), label: t('Sessions'), onTap: () => this.onMenu() })
      }
      Column() {
        Column() {
          Text(this.session.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.session.projectName !== '') {
            Text(this.session.place)
              .fontSize(13)
              .fontColor($r('app.color.text_weak'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .justifyContent(FlexAlign.Center)
        .constraintSize({ minHeight: Metrics.control })
        .padding({ left: 18, right: 18, top: 3, bottom: 3 })
        .borderRadius(Metrics.control / 2)
        .systemMaterial(controlGlass)
        .onClick(() => this.onTitle())
        .accessibilityGroup(true)
        .accessibilityText(`${this.session.title}, ${this.session.projectName}`)
      }
      .layoutWeight(1)

      if (this.session.info !== undefined) {
        Row({ space: 3.5 }) {
          ForEach([0, 1, 2], (_dot: number) => {
            Circle({ width: 4, height: 4 }).fill($r('app.color.text'))
          })
        }
        .justifyContent(FlexAlign.Center)
        .width(Metrics.control)
        .height(Metrics.control)
        .borderRadius(Metrics.control / 2)
        .systemMaterial(controlGlass)
        .bindMenu(this.moreMenu(), { placement: Placement.BottomRight })
        .accessibilityGroup(true)
        .accessibilityText(t('More'))
        .accessibilityRole(AccessibilityRoleType.BUTTON)
      } else {
        // Holds the menu's place, so the title doesn't move when the draft becomes a session.
        Blank().width(Metrics.control)
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: windowInsets.top + 8, bottom: 12 })
  }

  @Builder
  footer() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        if (this.connectionNote !== '') {
          ComposerPill({
            symbol: $r('sys.symbol.exclamationmark_circle'),
            label: this.connectionNote,
            onTap: () => this.send(new Opened())
          })
            .transition(Motion.pop())
        }
        Blank().hitTestBehavior(HitTestMode.None)
        if (!this.following) {
          ComposerPill({ symbol: $r('sys.symbol.arrow_down'), onTap: () => {
            this.jumps += 1;
          } })
            .transition(Motion.pop())
        }
      }
      .width('100%')

      ComposerView({
        text: this.session.draft,
        attachments: this.session.attachments,
        working: this.session.working,
        stopping: this.session.stopping,
        canSend: this.session.canSend,
        models: this.models,
        model: this.session.model,
        permission: this.session.permissions[0],
        form: this.session.forms[0],
        replying: this.session.replying,
        requestError: this.session.requestError,
        onText: (text: string) => this.send(new DraftChanged(text)),
        onSend: () => {
          this.jumps += 1;
          this.send(new SendTapped());
        },
        onStop: () => this.send(new StopTapped()),
        onModel: () => {
          this.showsModels = true;
        },
        onPhotos: () => {
          this.attach(() => AttachmentPicker.photos());
        },
        onCamera: () => {
          this.attach(() => AttachmentPicker.camera(this.context()));
        },
        onFiles: () => {
          this.attach(() => AttachmentPicker.files(this.context()));
        },
        onRemoveAttachment: (id: string) => this.send(new AttachmentRemoved(id)),
        onDecision: (decision: string) => this.send(new PermissionAnswered(decision)),
        onAnswer: (answer: Record<string, Object>) => this.send(new FormAnswered(answer)),
        onDismissForm: () => this.send(new FormDismissed())
      })
    }
    .constraintSize({ maxWidth: Metrics.readableWidth })
    .width('100%')
    // 20 from the sides at rest, 8 with the keyboard up, as on the iPhone.
    .padding(windowInsets.keyboard > 0 ? { left: 8, right: 8, bottom: windowInsets.keyboard + 8 } :
      { left: 20, right: 20, bottom: Math.max(12, windowInsets.bottom - 6) })
    .onAreaChange((_before: Area, area: Area) => {
      this.footerHeight = area.height as number;
    })
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.session.transcript.count > 0) {
        // A new list per session: one that only changes its rows can keep showing the last session's.
        ForEach([this.session.transcript], (transcript: TranscriptModel) => {
          TranscriptView({
            model: transcript,
            topInset: this.topInset,
            bottomInset: this.footerHeight + 12,
            jumpRequests: this.jumps,
            onFollowingChange: (following: boolean) => {
              this.getUIContext().animateTo({ duration: Motion.swap }, () => {
                this.following = following;
              });
            },
            onReachTop: () => this.send(new OlderWanted()),
            onRetry: (id: string) => this.send(new RetrySendTapped(id)),
            onCopy: (text: string) => this.copy(text)
          })
            .transition(Motion.arrive())
        }, (transcript: TranscriptModel) => `${transcript.serial}`)
      } else if (!this.session.loaded && this.session.loadError === '') {
        TranscriptSkeleton({ topInset: this.topInset })
      } else {
        Column({ space: 14 }) {
          if (this.session.loadError !== '') {
            SymbolGlyph($r('sys.symbol.exclamationmark_circle')).fontSize(44).fontColor([$r('app.color.text_tertiary')])
            Text(t('Couldn’t load the session')).fontSize(20).fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text'))
            Text(this.session.loadError).fontSize(15).fontColor($r('app.color.text_weak')).textAlign(TextAlign.Center)
            Button(t('Try Again')).onClick(() => this.send(new Opened()))
          } else {
            if (windowInsets.keyboard === 0) {
              Image($r('app.media.opencode_mark')).width(48).height(48).fillColor($r('app.color.text_tertiary'))
            }
            Text(this.session.info === undefined ? t('New Session') : t('No Messages Yet'))
              .fontSize(20).fontWeight(FontWeight.Medium).fontColor($r('app.color.text'))
            if (this.session.projectName !== '') {
              Text(t('Starts in {0}', this.session.place)).fontSize(15).fontColor($r('app.color.text_weak'))
            }
          }
        }
        .justifyContent(FlexAlign.Center)
        .width('100%')
        .height('100%')
        .padding({ left: 40, right: 40, bottom: this.footerHeight })
        .transition(Motion.arrive())
      }

      // The transcript softens as it runs under the header and the composer.
      Column()
        .width('100%')
        .height(this.topInset + 12)
        .linearGradient({
          direction: GradientDirection.Bottom,
          colors: [[$r('app.color.canvas'), 0], [$r('app.color.canvas'), 0.35], [$r('app.color.canvas_clear'), 1]]
        })
        .hitTestBehavior(HitTestMode.None)

      Column() {
        this.header()
        Blank().hitTestBehavior(HitTestMode.None)
        Column() {
          this.footer()
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .linearGradient({
          direction: GradientDirection.Bottom,
          colors: [[$r('app.color.canvas_clear'), 0], [$r('app.color.canvas'), 0.8], [$r('app.color.canvas'), 1]]
        })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.canvas'))
    .bindSheet($$this.showsModels, this.modelSheet(), {
      title: { title: t('Model') },
      detents: [SheetSize.MEDIUM, SheetSize.LARGE],
      // Room for the matches above the keyboard while searching.
      detentSelection: windowInsets.keyboard > 0 ? SheetSize.LARGE : SheetSize.MEDIUM,
      keyboardAvoidMode: SheetKeyboardAvoidMode.NONE,
      showClose: true,
      dragBar: true
    })
  }
}
