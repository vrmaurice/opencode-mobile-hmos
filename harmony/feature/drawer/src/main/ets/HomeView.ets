// The iPhone app's shell: the session is a card, and the drawer lies underneath, uncovered as the
// card slides right. Sizes are from its `DrawerTunables`.
import { curves } from '@kit.ArkUI';
import { controlGlass, GlassButton, Haptics, KeyValueStore, Metrics, Motion, Store, t, windowInsets } from 'core';
import { AppClient, OpenCodeServer, SessionInfo } from 'server';
import { ProjectChosen, ProjectSheet, SessionAction, SessionState, SessionView } from 'session';
import {
  ArchivedWanted,
  ArchiveTapped,
  CompactTapped,
  Connection,
  DeleteConfirmed,
  ErrorDismissed,
  ForkTapped,
  HomeAction,
  HomeFeature,
  HomeState,
  InSession,
  MoreWanted,
  NewSessionTapped,
  Paused,
  PinToggled,
  RenameConfirmed,
  SearchChanged,
  SessionChosen,
  Started
} from './HomeFeature';
import { ProjectTile, SessionRow } from './SessionRow';

const EDGE = 10;
const LEADING = 20;
const RECEDED = 0.96;
/** From this width the drawer stays beside the session. */
const SIDEBAR_FROM = 840;
const SIDEBAR_WIDTH = 340;

@ComponentV2
export struct HomeView {
  @Require @Param server: OpenCodeServer;
  @Require @Param client: AppClient;
  @Require @Param settings: KeyValueStore;
  @Param serverLabel: string = '';
  @Param isForeground: boolean = true;
  @Event onSettings: () => void = () => {
  };
  /** Cancel was tapped before the server's sessions showed. */
  @Event onCancel: () => void = () => {
  };
  @Local home: HomeState = new HomeState(this.server);
  /** How far the card has slid, 0 to `drawerWidth`. */
  @Local slid: number = 0;
  @Local windowWidth: number = 0;
  @Local searching: boolean = false;
  @Local showsArchived: boolean = false;
  @Local showsProjects: boolean = false;
  private store: Store<HomeState, HomeAction> | null = null;
  private dragStart: number = 0;
  private scroller: ListScroller = new ListScroller();

  aboutToAppear(): void {
    this.store = new Store<HomeState, HomeAction>(this.home, new HomeFeature(this.client, this.settings), () => {
    });
    this.send(new Started());
  }

  aboutToDisappear(): void {
    this.send(new Paused());
  }

  @Monitor('isForeground')
  onForegroundChanged(): void {
    this.send(this.isForeground ? new Started() : new Paused());
  }

  @Monitor('home.error')
  onErrorChanged(): void {
    if (this.home.error !== '') {
      Haptics.error();
      this.getUIContext().getPromptAction().showToast({ message: t(this.home.error) });
      this.send(new ErrorDismissed());
    }
  }

  private send(action: HomeAction): void {
    this.store?.send(action);
  }

  private get isWide(): boolean {
    return this.windowWidth >= SIDEBAR_FROM;
  }

  private get drawerWidth(): number {
    return this.isWide ? SIDEBAR_WIDTH : Math.min(this.windowWidth * 0.75, 400);
  }

  private get progress(): number {
    return this.isWide || this.drawerWidth === 0 ? 1 : this.slid / this.drawerWidth;
  }

  private slide(open: boolean, velocity: number = 0): void {
    if (open) {
      this.getUIContext().getFocusController().clearFocus();
    }
    const target = open ? this.drawerWidth : 0;
    const travel = target - this.slid;
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(travel === 0 ? 0 : velocity / travel, 1, 320, 34)
    }, () => {
      this.slid = target;
    });
  }

  private choose(info: SessionInfo): void {
    this.send(new SessionChosen(info));
    this.slide(false);
  }

  private pin(id: string): void {
    Haptics.selection();
    this.getUIContext().animateTo(Motion.layout, () => this.send(new PinToggled(id)));
  }

  private rename(info: SessionInfo): void {
    // A text field in a system dialog, prefilled.
    let title = info.title ?? '';
    this.getUIContext().getPromptAction().openCustomDialog({
      builder: () => {
        this.renameDialog(title, (text: string) => {
          title = text;
        }, () => {
          if (title.trim() !== '') {
            this.send(new RenameConfirmed(info.id, title.trim()));
          }
        });
      },
      // High enough that the keyboard doesn't cover its buttons.
      alignment: DialogAlignment.Top,
      offset: { dx: 0, dy: windowInsets.top + 90 },
      cornerRadius: 28
    }).then((id: number) => {
      this.dialogID = id;
    });
  }

  private dialogID: number = 0;

  @Builder
  renameDialog(title: string, onText: (text: string) => void, onSave: () => void) {
    Column({ space: 16 }) {
      Text(t('Rename Session')).fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.text'))
      TextInput({ text: title, placeholder: t('Title') })
        .fontSize(17)
        .height(Metrics.control)
        .borderRadius(10)
        .defaultFocus(true)
        .onChange((text: string) => onText(text))
      Row({ space: 10 }) {
        Button(t('Cancel')).layoutWeight(1).buttonStyle(ButtonStyleMode.NORMAL)
          .onClick(() => this.getUIContext().getPromptAction().closeCustomDialog(this.dialogID))
        Button(t('Save')).layoutWeight(1).onClick(() => {
          onSave();
          this.getUIContext().getPromptAction().closeCustomDialog(this.dialogID);
        })
      }
    }
    .padding(20)
  }

  private confirmDelete(info: SessionInfo): void {
    this.getUIContext().showAlertDialog({
      title: t('Delete Session?'),
      message: t('“{0}” will be deleted from the server. This can’t be undone.', info.title ?? t('New Session')),
      autoCancel: true,
      buttons: [{
        value: t('Cancel'), action: () => {
        }
      }, {
        value: t('Delete'), fontColor: $r('app.color.danger'), action: () => {
          Haptics.confirm();
          this.send(new DeleteConfirmed(info.id));
        }
      }]
    });
  }

  private get connectionNote(): string {
    return this.home.connection === Connection.Reconnecting ? t('Reconnecting…') :
      this.home.connection === Connection.Rejected ? t('Sign-in failed') : '';
  }

  // The drawer.

  @Builder
  section(title: string) {
    Text(t(title))
      .fontSize(17)
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.text_weak'))
      .padding({ left: LEADING, top: 14, bottom: 4 })
  }

  @Builder
  row(session: SessionInfo) {
    SessionRow({
      session: session,
      project: this.home.project(session),
      selected: this.home.session?.info?.id === session.id,
      unread: this.home.isUnread(session),
      running: this.home.active.includes(session.id),
      pinned: this.home.pinned.includes(session.id),
      onTap: () => this.choose(session),
      onPin: () => this.pin(session.id),
      onRename: () => this.rename(session),
      onArchive: () => this.send(new ArchiveTapped(session.id, true)),
      onDelete: () => this.confirmDelete(session)
    })
  }

  @Builder
  drawer() {
    Stack({ alignContent: Alignment.Top }) {
      List({ scroller: this.scroller }) {
        if (this.home.pinnedSessions.length > 0 && !this.searching) {
          ListItemGroup({ header: this.section('Pinned') }) {
            ForEach(this.home.pinnedSessions, (session: SessionInfo) => {
              ListItem() {
                this.row(session)
              }
              .padding({ left: EDGE, right: EDGE })
            }, (session: SessionInfo) => this.rowKey(session))
          }
        }
        ListItemGroup({ header: this.section(this.searching ? 'Results' : 'Recents') }) {
          ForEach(this.searching ? this.home.sessions : this.home.recentSessions, (session: SessionInfo) => {
            ListItem() {
              this.row(session)
            }
            .padding({ left: EDGE, right: EDGE })
          }, (session: SessionInfo) => this.rowKey(session))
        }
        if (this.home.loaded && this.home.sessions.length === 0) {
          ListItem() {
            Text(this.searching ? t('No matching sessions') : t('No sessions yet'))
              .fontSize(17)
              .fontColor($r('app.color.text_tertiary'))
              .padding({ left: LEADING, top: 8 })
          }
        }
        if (!this.searching) {
          ListItem() {
            Row({ space: 9 }) {
              SymbolGlyph($r('sys.symbol.archivebox')).fontSize(18).fontColor([$r('app.color.text_weak')]).width(20)
              Text(t('Archived')).fontSize(17).fontColor($r('app.color.text_weak'))
            }
            .height(44)
            .padding({ left: LEADING })
            .margin({ top: 8 })
            .onClick(() => {
              this.send(new ArchivedWanted());
              this.showsArchived = true;
            })
          }
        }
      }
      .width('100%')
      .height('100%')
      .contentStartOffset(windowInsets.top + 60)
      .contentEndOffset(windowInsets.clearBottom + 78)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .onReachEnd(() => this.send(new MoreWanted()))
      // A view keeps only its last sheet, so not beside the Project one.
      .bindSheet($$this.showsArchived, this.archivedSheet(), {
        title: { title: t('Archived') }, detents: [SheetSize.LARGE], showClose: true
      })

      Row({ space: 12 }) {
        if (this.searching) {
          Search({ value: this.home.search, placeholder: t('Search') })
            .layoutWeight(1)
            .height(Metrics.control)
            .defaultFocus(true)
            .borderRadius(Metrics.control / 2)
            .backgroundColor(Color.Transparent)
            .systemMaterial(controlGlass)
            .transition(Motion.arrive())
            .onChange((text: string) => this.send(new SearchChanged(text)))
          GlassButton({
            symbol: $r('sys.symbol.xmark'), label: t('Close Search'), glyphSize: 17, onTap: () => {
              this.searching = false;
              this.send(new SearchChanged(''));
            }
          })
        } else {
          Text(this.serverLabel)
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.home.connection === Connection.Connected ? $r('app.color.text') : $r('app.color.text_weak'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .ellipsisMode(EllipsisMode.CENTER)
            .layoutWeight(1)
            .padding({ left: EDGE })
            .animation({ duration: Motion.swap })
            .transition(Motion.arrive())
          GlassButton({
            symbol: $r('sys.symbol.magnifyingglass'), label: t('Search'), onTap: () => {
              this.searching = true;
            }
          })
        }
      }
      .width('100%')
      .padding({ left: EDGE, right: EDGE, top: windowInsets.top + 8, bottom: 8 })
      .linearGradient({
        direction: GradientDirection.Bottom,
        colors: [[$r('app.color.canvas'), 0], [$r('app.color.canvas'), 0.6], [$r('app.color.canvas_clear'), 1]]
      })

      Row() {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.square_and_pencil')).fontSize(19).fontWeight(FontWeight.Medium)
            .fontColor([$r('app.color.text')])
          Text(t('New Session')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.text'))
        }
        .height(Metrics.footerControl)
        .padding({ left: 18, right: 18 })
        .borderRadius(Metrics.footerControl / 2)
        .systemMaterial(controlGlass)
        .onClick(() => {
          Haptics.tap();
          this.send(new NewSessionTapped());
          this.slide(false);
        })
        .accessibilityGroup(true)
        .accessibilityText(t('New Session'))
        .accessibilityRole(AccessibilityRoleType.BUTTON)

        Blank()
        GlassButton({
          symbol: $r('sys.symbol.gearshape'),
          label: t('Settings'),
          diameter: Metrics.footerControl,
          glyphSize: 21,
          onTap: () => this.onSettings()
        })
      }
      .width('100%')
      .padding({ left: EDGE, right: EDGE, top: 14, bottom: Math.max(14, windowInsets.clearBottom) })
      .linearGradient({
        direction: GradientDirection.Bottom,
        colors: [[$r('app.color.canvas_clear'), 0], [$r('app.color.canvas'), 0.65], [$r('app.color.canvas'), 1]]
      })
      .position({ left: 0, bottom: 0 })
    }
    .width(this.drawerWidth)
    .height('100%')
  }

  private rowKey(session: SessionInfo): string {
    return [session.id, session.title ?? '', this.home.project(session)?.name ?? '',
      this.home.session?.info?.id === session.id, this.home.isUnread(session), this.home.active.includes(session.id),
      this.home.pinned.includes(session.id)].join('\u0000');
  }

  // Sheets.

  @Builder
  archivedSheet() {
    List() {
      ForEach(this.home.archived, (session: SessionInfo) => {
        ListItem() {
          Row({ space: 12 }) {
            ProjectTile({ project: this.home.project(session), side: 24 })
            Text(session.title ?? t('New Session')).fontSize(17).fontColor($r('app.color.text')).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            Text(t('Unarchive')).fontSize(15).fontColor($r('app.color.accent'))
              .height(Metrics.control)
              .onClick(() => this.send(new ArchiveTapped(session.id, false)))
          }
          .width('100%')
          .height(52)
          .padding({ left: 20, right: 20 })
          .onClick(() => {
            this.showsArchived = false;
            this.choose(session);
          })
        }
      }, (session: SessionInfo) => session.id)
      if (this.home.archived.length === 0) {
        ListItem() {
          Text(t('No archived sessions')).fontSize(17).fontColor($r('app.color.text_tertiary')).padding(20)
        }
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  projectSheet() {
    ProjectSheet({
      server: this.server,
      client: this.client,
      projects: this.home.projects,
      current: this.home.session?.directory ?? '',
      onPick: (directory: string, name: string) => {
        this.send(new InSession(new ProjectChosen(directory, name)));
        this.showsProjects = false;
      }
    })
  }

  // The card.

  @Builder
  card() {
    Stack() {
      if (this.home.session !== undefined) {
        SessionView({
          session: this.home.session as SessionState,
          models: this.home.models,
          isPinned: this.home.pinned.includes(this.home.session.info?.id ?? ''),
          connectionNote: this.connectionNote,
          showsMenuButton: !this.isWide,
          send: (action: SessionAction) => this.send(new InSession(action)),
          onMenu: () => this.slide(this.slid === 0),
          onTitle: () => {
            const info = this.home.session?.info;
            if (info === undefined) {
              this.showsProjects = true;
            } else {
              this.rename(info);
            }
          },
          onPin: () => this.pin(this.home.session?.info?.id ?? ''),
          onRename: () => {
            const info = this.home.session?.info;
            if (info !== undefined) {
              this.rename(info);
            }
          },
          onCompact: () => this.send(new CompactTapped()),
          onFork: () => this.send(new ForkTapped()),
          onArchive: () => this.send(new ArchiveTapped(this.home.session?.info?.id ?? '', true)),
          onDelete: () => {
            const info = this.home.session?.info;
            if (info !== undefined) {
              this.confirmDelete(info);
            }
          }
        })
          .id(this.home.session.info?.id ?? 'draft')
      } else {
        Column({ space: 14 }) {
          LoadingProgress().width(36).height(36).color($r('app.color.text_tertiary'))
          Text(this.home.connection === Connection.Rejected ? t('Sign-in failed. Pair again in Settings.') :
            t('Connecting to {0}…', this.serverLabel))
            .fontSize(17)
            .fontColor($r('app.color.text_weak'))
            .textAlign(TextAlign.Center)
          Text(t('Cancel'))
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text'))
            .height(Metrics.control)
            .padding({ left: 24, right: 24 })
            .borderRadius(Metrics.control / 2)
            .systemMaterial(controlGlass)
            .margin({ top: 10 })
            .onClick(() => this.onCancel())
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .id('cancel-connecting')
        }
        .width('100%')
        .height('100%')
        .padding({ left: 28, right: 28 })
        .justifyContent(FlexAlign.Center)
        .backgroundColor($r('app.color.canvas'))
      }

      // While the drawer shows, a tap on what is left of the card closes it.
      if (this.slid > 0 && !this.isWide) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Transparent)
          .onClick(() => this.slide(false))
          .accessibilityText(t('Close Sessions'))
      }
    }
    .width('100%')
    .height('100%')
    .borderRadius(this.slid > 0 ? 40 : 0)
    .clip(true)
    .shadow(this.slid > 0 ? { radius: 30, color: '#33000000', offsetX: -4 } : undefined)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack() {
        this.drawer()
      }
      .scale({ x: RECEDED + (1 - RECEDED) * this.progress, y: RECEDED + (1 - RECEDED) * this.progress })
      .opacity(0.4 + 0.6 * this.progress)
      .hitTestBehavior(this.progress > 0.5 ? HitTestMode.Default : HitTestMode.None)

      Stack() {
        this.card()
      }
      .width(this.isWide ? this.windowWidth - SIDEBAR_WIDTH : '100%')
      .height('100%')
      .translate({ x: this.isWide ? SIDEBAR_WIDTH : this.slid })
      .gesture(
        PanGesture({ direction: PanDirection.Horizontal, distance: 12 })
          .onActionStart(() => {
            this.dragStart = this.slid;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (!this.isWide) {
              this.slid = Math.min(this.drawerWidth, Math.max(0, this.dragStart + event.offsetX));
            }
          })
          .onActionEnd((event: GestureEvent) => {
            if (!this.isWide) {
              // Where it would coast to decides, so a flick is enough.
              const open = this.slid + event.velocityX * 0.15 > this.drawerWidth / 2;
              if (open !== this.dragStart > this.drawerWidth / 2) {
                Haptics.snap();
              }
              this.slide(open, event.velocityX);
            }
          })
          .onActionCancel(() => this.slide(this.slid > this.drawerWidth / 2))
      )
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.canvas'))
    .onAreaChange((_before: Area, area: Area) => {
      this.windowWidth = area.width as number;
    })
    .bindSheet($$this.showsProjects, this.projectSheet(), {
      title: { title: t('Project') }, detents: [SheetSize.MEDIUM, SheetSize.LARGE], showClose: true
    })
  }
}
