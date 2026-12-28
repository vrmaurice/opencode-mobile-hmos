import { t } from 'core';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { ProjectInfo, SessionInfo } from 'server';

const TILES: string[] = ['#5B8DEF', '#E0719C', '#4FA97D', '#C98A3B', '#8B74E0', '#3FA3B5'];

/** A project's icon, or its first letter on a colour that stays the same for its name. */
@ComponentV2
export struct ProjectTile {
  @Param project: ProjectInfo | undefined = undefined;
  @Param side: number = 20;
  @Local source: string = '';

  aboutToAppear(): void {
    this.load();
  }

  @Monitor('project')
  onProjectChanged(): void {
    this.load();
  }

  /** `Image` draws an SVG from a file but not from a `data:` URI, so it goes through the cache. */
  private load(): void {
    const url = this.project?.icon?.url ?? '';
    if (!url.startsWith('data:')) {
      this.source = '';
      return;
    }
    const comma = url.indexOf(',');
    const head = url.substring(5, comma);
    if (!head.includes('svg')) {
      this.source = url;
      return;
    }
    try {
      const body = url.substring(comma + 1);
      const svg = head.includes('base64') ?
        util.TextDecoder.create('utf-8').decodeToString(new util.Base64Helper().decodeSync(body)) :
        (body.startsWith('<') ? body : decodeURIComponent(body));
      const path = `${this.getUIContext().getHostContext()?.cacheDir}/icon-${this.project?.id}.svg`;
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, svg);
      fileIo.closeSync(file);
      this.source = `file://${path}`;
    } catch (error) {
      this.source = '';
    }
  }

  private get name(): string {
    return this.project?.name ?? this.project?.canonical?.split('/').pop() ?? '?';
  }

  private get colour(): string {
    let sum = 0;
    for (let i = 0; i < this.name.length; i++) {
      sum += this.name.charCodeAt(i);
    }
    return TILES[sum % TILES.length];
  }

  build() {
    Stack() {
      if (this.source !== '') {
        Image(this.source).width('100%').height('100%').objectFit(ImageFit.Cover)
          .onError(() => {
            this.source = '';
          })
      } else {
        Text(this.name.charAt(0).toUpperCase())
          .fontSize(this.side * 0.6)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
      }
    }
    .width(this.side)
    .height(this.side)
    .borderRadius(this.side * 0.275)
    .backgroundColor(this.source === '' ? this.colour : Color.Transparent)
    .clip(true)
  }
}

/** One session in the drawer: 44 high, its highlight 10 in from the sides. */
@ComponentV2
export struct SessionRow {
  @Require @Param session: SessionInfo;
  @Param project: ProjectInfo | undefined = undefined;
  @Param selected: boolean = false;
  @Param unread: boolean = false;
  @Param running: boolean = false;
  @Param pinned: boolean = false;
  @Event onTap: () => void = () => {
  };
  @Event onPin: () => void = () => {
  };
  @Event onRename: () => void = () => {
  };
  @Event onArchive: () => void = () => {
  };
  @Event onDelete: () => void = () => {
  };

  private get title(): string {
    const title = (this.session.title ?? '').trim();
    return title === '' || title.toLowerCase() === 'new session' ? t('New Session') : title;
  }

  @Builder
  menu() {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(this.pinned ? $r('sys.symbol.pin_slash') : $r('sys.symbol.pin')),
        content: this.pinned ? t('Unpin') : t('Pin')
      }).onClick(() => this.onPin())
      MenuItem({ symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.square_and_pencil')), content: t('Rename') })
        .onClick(() => this.onRename())
      MenuItem({ symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.archivebox')), content: t('Archive') })
        .onClick(() => this.onArchive())
      MenuItem({ symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.trash')), content: t('Delete') })
        .contentFontColor($r('app.color.danger'))
        .onClick(() => this.onDelete())
    }
  }

  build() {
    Row({ space: 9 }) {
      ProjectTile({ project: this.project })
      Text(this.title)
        .fontSize(17)
        .fontWeight(this.selected ? FontWeight.Bold : this.unread || this.running ? FontWeight.Medium : FontWeight.Regular)
        .fontColor($r('app.color.text'))
        .opacity(this.selected || this.unread || this.running ? 1 : 0.86)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.running) {
        LoadingProgress().width(20).height(20).color($r('app.color.text_weak'))
      } else if (this.unread) {
        Circle({ width: 9, height: 9 }).fill($r('app.color.accent')).margin({ right: 5 })
      }
    }
    .width('100%')
    .height(44)
    .padding({ left: 10, right: 12 })
    .borderRadius(10)
    .backgroundColor(this.selected ? $r('app.color.selection_fill') : Color.Transparent)
    .clickEffect({ level: ClickEffectLevel.HEAVY, scale: 0.98 })
    .onClick(() => this.onTap())
    .bindContextMenu(this.menu(), ResponseType.LongPress)
    .accessibilityGroup(true)
    .accessibilityText(this.running ? t('{0}, working', this.title) : this.unread ? t('{0}, unread', this.title) : this.title)
    .accessibilitySelected(this.selected)
  }
}
