// Where a new session starts: a recent project, or any folder on the server.
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { Metrics, Store, t } from 'core';
import { OpenCodeClient, OpenCodeServer, ProjectInfo, ServerPath } from 'server';
import {
  AncestorTapped,
  FolderAppeared,
  FolderBrowserAction,
  FolderBrowserFeature,
  FolderBrowserState,
  RetryTapped,
  Route,
  RoutesChanged
} from './FolderBrowserFeature';

@ComponentV2
export struct ProjectSheet {
  @Require @Param server: OpenCodeServer;
  @Require @Param client: OpenCodeClient;
  @Param projects: ProjectInfo[] = [];
  @Param current: string = '';
  @Event onPick: (directory: string, name: string) => void = () => {
  };
  @Local browser: FolderBrowserState = new FolderBrowserState(this.server);
  private store: Store<FolderBrowserState, FolderBrowserAction> | null = null;

  aboutToAppear(): void {
    this.store = new Store<FolderBrowserState, FolderBrowserAction>(this.browser,
      new FolderBrowserFeature(this.client), () => {
      });
  }

  private get route(): Route | undefined {
    const routes = this.browser.routes;
    return routes.length > 0 ? routes[routes.length - 1] : undefined;
  }

  private open(route: Route): void {
    this.store?.send(new RoutesChanged(this.browser.routes.concat([route])));
    this.store?.send(new FolderAppeared(route));
  }

  @Builder
  line(symbol: Resource, title: string, detail: string, checked: boolean, action: () => void) {
    Row({ space: 14 }) {
      SymbolGlyph(symbol).fontSize(20).fontColor([$r('app.color.text_weak')]).width(24)
      Column({ space: 1 }) {
        Text(title).fontSize(17).fontColor($r('app.color.text')).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (detail !== '') {
          Text(detail).fontSize(13).fontColor($r('app.color.text_weak')).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      if (checked) {
        SymbolGlyph($r('sys.symbol.checkmark')).fontSize(17).fontColor([$r('app.color.accent')])
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ left: 20, right: 20 })
    .onClick(() => action())
  }

  private get ancestors(): string[] {
    const directory = this.route === undefined ? undefined : this.browser.directory(this.route);
    return directory === undefined ? [] : FolderBrowserFeature.ancestors(directory).reverse();
  }

  private climb(path: string): void {
    this.store?.send(new AncestorTapped(path));
    if (this.route !== undefined) {
      this.store?.send(new FolderAppeared(this.route));
    }
  }

  @Builder
  titleMenu() {
    Menu() {
      ForEach(this.ancestors, (path: string) => {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.folder')),
          content: ServerPath.lastComponent(path) || '/'
        }).onClick(() => this.climb(path))
      }, (path: string) => path)
    }
  }

  build() {
    Column() {
      if (this.route === undefined) {
        List() {
          ForEach(this.projects, (project: ProjectInfo) => {
            ListItem() {
              this.line($r('sys.symbol.folder'), project.name ?? ServerPath.lastComponent(project.canonical),
                project.canonical, project.canonical === this.current, () => {
                this.onPick(project.canonical, project.name ?? ServerPath.lastComponent(project.canonical));
              })
            }
          }, (project: ProjectInfo) => `${project.id} ${this.current}`)
          ListItem() {
            this.line($r('sys.symbol.magnifyingglass'), t('Browse Folders…'), '', false, () => this.open(new Route()))
          }
        }
        .width('100%')
        .height('100%')
      } else {
        Row({ space: 8 }) {
          Row() {
            SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(20).fontColor([$r('app.color.accent')])
          }
          .width(Metrics.control)
          .height(Metrics.control)
          .justifyContent(FlexAlign.Center)
          .onClick(() => this.store?.send(new RoutesChanged(this.browser.routes.slice(0, -1))))
          .accessibilityText(t('Back'))

          Row() {
            Row({ space: 4 }) {
              Text(ServerPath.lastComponent(this.browser.directory(this.route) ?? '') || '/')
                .fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.text'))
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
              if (this.ancestors.length > 0) {
                SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(13).fontColor([$r('app.color.text_tertiary')])
              }
            }
            .height(Metrics.control)
            .bindMenu(this.titleMenu(), { placement: Placement.BottomLeft })
          }
          .layoutWeight(1)

          Text(t('Choose'))
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.accent'))
            .opacity(this.browser.canSelect(this.route) ? 1 : 0.4)
            .onClick(() => {
              const directory = this.browser.directory(this.route as Route);
              if (directory !== undefined && this.browser.canSelect(this.route as Route)) {
                this.onPick(directory, ServerPath.lastComponent(directory));
              }
            })
        }
        .width('100%')
        .height(Metrics.control)
        .padding({ left: 8, right: 20 })

        if (this.browser.listings.get(Route.key(this.route))?.kind === 'failed') {
          Column({ space: 12 }) {
            Text(t('Couldn’t list this folder')).fontSize(17).fontColor($r('app.color.text'))
            Button(t('Try Again')).onClick(() => this.store?.send(new RetryTapped(this.route as Route)))
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List() {
            ForEach(this.browser.listings.get(Route.key(this.route))?.listing?.folders ?? [], (folder: string) => {
              ListItem() {
                this.line($r('sys.symbol.folder'), ServerPath.lastComponent(folder), '', false,
                  () => this.open(new Route(folder)))
              }
            }, (folder: string) => folder)
          }
          .width('100%')
          .layoutWeight(1)
        }
      }
    }
    .width('100%')
    .height('100%')
  }
}
