// The connected server: its sessions, the one on screen, and the event stream they share.
import { Effect, EffectContext, KeyValueStore, Reducer, Send } from 'core';
import {
  AppClient,
  EventStream,
  ModelInfo,
  OpenCodeClientError,
  OpenCodeServer,
  ProjectInfo,
  ServerEvent,
  SessionInfo
} from 'server';
import {
  CompactAsked,
  CompactFailed,
  Created,
  EventArrived,
  Opened,
  ProjectChosen,
  SessionAction,
  SessionFeature,
  SessionState
} from 'session';

const RETRY_MS = [1000, 2000, 4000, 8000];
const SETTLE_MS = 250;
/** Sessions left recently that open again at once. */
const KEPT_SESSIONS = 10;

export enum Connection {
  Connecting,
  Connected,
  Reconnecting,
  /** The server refused the token; trying again can't help. */
  Rejected
}

/** Opens the event stream; tests give one they drive by hand. */
export type OpenStream = (server: OpenCodeServer, onEvent: (event: ServerEvent) => void,
  onEnd: (reason: string) => void) => () => void;

export const liveStream: OpenStream = (server: OpenCodeServer, onEvent: (event: ServerEvent) => void,
  onEnd: (reason: string) => void) => {
  const stream = new EventStream();
  stream.open(server, onEvent, onEnd);
  return () => stream.close();
};

@ObservedV2
export class HomeState {
  readonly server: OpenCodeServer;
  @Trace connection: Connection = Connection.Connecting;
  @Trace sessions: SessionInfo[] = [];
  @Trace loaded: boolean = false;
  @Trace active: string[] = [];
  @Trace pinned: string[] = [];
  @Trace projects: ProjectInfo[] = [];
  @Trace models: ModelInfo[] = [];
  @Trace defaultModel: ModelInfo | undefined = undefined;
  /** The folder `models` is for. */
  modelsFolder: string = '';
  @Trace search: string = '';
  @Trace archived: SessionInfo[] = [];
  @Trace error: string = '';
  @Trace session: SessionState | undefined = undefined;
  /** Left recently, the latest last: shown at once on return, then read again. */
  kept: SessionState[] = [];
  next: string | undefined = undefined;

  constructor(server: OpenCodeServer) {
    this.server = server;
  }

  project(session: SessionInfo): ProjectInfo | undefined {
    return this.projects.find((project) => project.id === session.projectID);
  }

  projectName(directory: string): string {
    const project = this.projects.find((candidate) => candidate.canonical === directory);
    return project?.name ?? directory.replace(/[\\/]+$/, '').split(/[\\/]/).pop() ?? directory;
  }

  isUnread(session: SessionInfo): boolean {
    return (session.time?.idle ?? 0) > (session.time?.viewed ?? 0) && session.id !== this.session?.info?.id;
  }

  get pinnedSessions(): SessionInfo[] {
    return this.sessions.filter((session) => this.pinned.includes(session.id));
  }

  get recentSessions(): SessionInfo[] {
    return this.sessions.filter((session) => !this.pinned.includes(session.id));
  }
}

export abstract class HomeAction {
}

export class Started extends HomeAction {
}

export class Paused extends HomeAction {
}

export class ListWanted extends HomeAction {
}

export class ListLoaded extends HomeAction {
  readonly search: string;
  readonly sessions: SessionInfo[];
  readonly active: string[];
  readonly next: string | undefined;

  constructor(search: string, sessions: SessionInfo[], active: string[], next: string | undefined) {
    super();
    this.search = search;
    this.sessions = sessions;
    this.active = active;
    this.next = next;
  }
}

export class MoreWanted extends HomeAction {
}

export class MoreLoaded extends HomeAction {
  readonly sessions: SessionInfo[];
  readonly next: string | undefined;

  constructor(sessions: SessionInfo[], next: string | undefined) {
    super();
    this.sessions = sessions;
    this.next = next;
  }
}

export class CatalogLoaded extends HomeAction {
  readonly projects: ProjectInfo[];
  readonly models: ModelInfo[];
  readonly defaultModel: ModelInfo | undefined;

  constructor(projects: ProjectInfo[], models: ModelInfo[], defaultModel: ModelInfo | undefined) {
    super();
    this.projects = projects;
    this.models = models;
    this.defaultModel = defaultModel;
  }
}

export class StreamHeard extends HomeAction {
  readonly event: ServerEvent;

  constructor(event: ServerEvent) {
    super();
    this.event = event;
  }
}

export class StreamLost extends HomeAction {
  readonly rejected: boolean;

  constructor(rejected: boolean) {
    super();
    this.rejected = rejected;
  }
}

export class SearchChanged extends HomeAction {
  readonly text: string;

  constructor(text: string) {
    super();
    this.text = text;
  }
}

export class SessionChosen extends HomeAction {
  readonly info: SessionInfo;

  constructor(info: SessionInfo) {
    super();
    this.info = info;
  }
}

export class NewSessionTapped extends HomeAction {
}

export class PinToggled extends HomeAction {
  readonly id: string;

  constructor(id: string) {
    super();
    this.id = id;
  }
}

export class RenameConfirmed extends HomeAction {
  readonly id: string;
  readonly title: string;

  constructor(id: string, title: string) {
    super();
    this.id = id;
    this.title = title;
  }
}

export class ArchiveTapped extends HomeAction {
  readonly id: string;
  readonly archived: boolean;

  constructor(id: string, archived: boolean) {
    super();
    this.id = id;
    this.archived = archived;
  }
}

export class DeleteConfirmed extends HomeAction {
  readonly id: string;

  constructor(id: string) {
    super();
    this.id = id;
  }
}

export class CompactTapped extends HomeAction {
}

/** The server didn't take a session's compaction. */
export class CompactRefused extends HomeAction {
  readonly id: string;

  constructor(id: string) {
    super();
    this.id = id;
  }
}

export class ForkTapped extends HomeAction {
}

export class ArchivedWanted extends HomeAction {
}

export class ArchivedLoaded extends HomeAction {
  readonly sessions: SessionInfo[];

  constructor(sessions: SessionInfo[]) {
    super();
    this.sessions = sessions;
  }
}

export class ChangeFailed extends HomeAction {
  readonly message: string;

  constructor(message: string) {
    super();
    this.message = message;
  }
}

export class ErrorDismissed extends HomeAction {
}

/** An action inside the session on screen. */
export class InSession extends HomeAction {
  readonly action: SessionAction;

  constructor(action: SessionAction) {
    super();
    this.action = action;
  }
}

export class HomeFeature implements Reducer<HomeState, HomeAction> {
  private client: AppClient;
  private settings: KeyValueStore;
  private openStream: OpenStream;
  private session: SessionFeature;

  constructor(client: AppClient, settings: KeyValueStore, openStream: OpenStream = liveStream) {
    this.client = client;
    this.settings = settings;
    this.openStream = openStream;
    this.session = new SessionFeature(client);
  }

  reduce(state: HomeState, action: HomeAction): Effect<HomeAction> {
    if (action instanceof InSession) {
      return this.inSession(state, (action as InSession).action);
    } else if (action instanceof Started) {
      state.pinned = JSON.parse(this.settings.read(this.pinKey(state)) ?? '[]') as string[];
      return this.listen(state);
    } else if (action instanceof Paused) {
      return Effect.cancel<HomeAction>('events');
    } else if (action instanceof StreamHeard) {
      return this.heard(state, (action as StreamHeard).event);
    } else if (action instanceof StreamLost) {
      state.connection = (action as StreamLost).rejected ? Connection.Rejected : Connection.Reconnecting;
    } else if (action instanceof ListWanted) {
      return this.loadList(state, 0);
    } else if (action instanceof ListLoaded) {
      const loaded = action as ListLoaded;
      if (loaded.search === state.search) {
        state.sessions = loaded.sessions;
        state.active = loaded.active;
        state.next = loaded.next;
        const first = !state.loaded;
        state.loaded = true;
        this.refreshOpenSession(state);
        if (first && state.session === undefined) {
          return this.openFirst(state);
        }
        // A run that ended on screen has been read.
        const open = state.session?.info;
        return open === undefined ? Effect.none<HomeAction>() : this.markRead(state, open);
      }
    } else if (action instanceof MoreWanted) {
      return this.loadMore(state);
    } else if (action instanceof MoreLoaded) {
      const more = action as MoreLoaded;
      const known = new Set<string>(state.sessions.map((session) => session.id));
      state.sessions = state.sessions.concat(more.sessions.filter((session) => !known.has(session.id)));
      state.next = more.next;
    } else if (action instanceof CatalogLoaded) {
      const catalog = action as CatalogLoaded;
      state.projects = catalog.projects;
      state.models = catalog.models;
      const last = state.defaultModel;
      const preferred = catalog.defaultModel;
      state.defaultModel = preferred;
      const session = state.session;
      if (session !== undefined && session.info === undefined && preferred !== undefined &&
        (session.model === undefined || (session.model.id === last?.id && session.model.providerID === last?.providerID))) {
        // A draft nobody picked a model for starts with its folder's default.
        session.model = { id: preferred.id, providerID: preferred.providerID };
      }
      if (session !== undefined && (session.directory !== '' || state.projects.length > 0)) {
        // The session can open before the projects are known, named by its folder.
        session.directory = session.directory || state.projects[0].canonical;
        session.projectName = state.projectName(session.directory);
      }
      return this.followFolder(state);
    } else if (action instanceof SearchChanged) {
      state.search = (action as SearchChanged).text;
      return this.loadList(state, SETTLE_MS);
    } else if (action instanceof SessionChosen) {
      return this.open(state, (action as SessionChosen).info);
    } else if (action instanceof NewSessionTapped) {
      return this.startDraft(state);
    } else if (action instanceof PinToggled) {
      const id = (action as PinToggled).id;
      state.pinned = state.pinned.includes(id) ? state.pinned.filter((other) => other !== id) :
        state.pinned.concat([id]);
      this.settings.write(this.pinKey(state), JSON.stringify(state.pinned));
    } else if (action instanceof RenameConfirmed) {
      const rename = action as RenameConfirmed;
      return this.change(state, () => this.client.rename(state.server, rename.id, rename.title));
    } else if (action instanceof ArchiveTapped) {
      return this.archive(state, action as ArchiveTapped);
    } else if (action instanceof DeleteConfirmed) {
      const id = (action as DeleteConfirmed).id;
      const leave = this.leave(state, id);
      return Effect.merge<HomeAction>([leave,
        this.change(state, () => this.client.deleteSession(state.server, id))]);
    } else if (action instanceof CompactTapped) {
      return this.compact(state);
    } else if (action instanceof CompactRefused) {
      const id = (action as CompactRefused).id;
      const session = [state.session].concat(state.kept).find((open) => open?.info?.id === id);
      if (session !== undefined) {
        this.session.reduce(session, new CompactFailed());
      }
    } else if (action instanceof ForkTapped) {
      return this.fork(state);
    } else if (action instanceof ArchivedWanted) {
      const server = state.server;
      const client = this.client;
      return Effect.run<HomeAction>(async (send: Send<HomeAction>) => {
        try {
          send(new ArchivedLoaded((await client.sessions(server, '', true)).sessions));
        } catch (error) {
          send(new ChangeFailed((error as Error).message));
        }
      }).cancellable('archived', true);
    } else if (action instanceof ArchivedLoaded) {
      state.archived = (action as ArchivedLoaded).sessions;
    } else if (action instanceof ChangeFailed) {
      state.error = (action as ChangeFailed).message;
      return this.loadList(state, 0);
    } else if (action instanceof ErrorDismissed) {
      state.error = '';
    }
    return Effect.none<HomeAction>();
  }

  private pinKey(state: HomeState): string {
    return `pinned:${state.server.url}`;
  }

  // The session on screen.

  private inSession(state: HomeState, action: SessionAction): Effect<HomeAction> {
    const session = state.session;
    if (session === undefined) {
      return Effect.none<HomeAction>();
    }
    const effect = this.session.reduce(session, action)
      .scoped<HomeAction>('session', (inner: SessionAction) => new InSession(inner));
    if (action instanceof Created) {
      const info = (action as Created).info;
      state.sessions = [info].concat(state.sessions.filter((other) => other.id !== info.id));
    }
    return action instanceof ProjectChosen ? Effect.merge<HomeAction>([effect, this.followFolder(state)]) : effect;
  }

  private show(state: HomeState, session: SessionState): Effect<HomeAction> {
    const last = state.session;
    if (last?.info !== undefined) {
      state.kept = state.kept.concat([last]).slice(-KEPT_SESSIONS);
    }
    state.session = session;
    // What the last session was reading must not land in this one.
    return Effect.merge<HomeAction>([Effect.cancel<HomeAction>('session'), this.inSession(state, new Opened()),
      this.followFolder(state)]);
  }

  private open(state: HomeState, info: SessionInfo): Effect<HomeAction> {
    if (state.session?.info?.id === info.id) {
      return Effect.none<HomeAction>();
    }
    const directory = info.location?.directory ?? '';
    const name = state.project(info)?.name ?? (directory === '' ? '' : state.projectName(directory));
    const kept = state.kept.find((session) => session.info?.id === info.id);
    if (kept !== undefined) {
      state.kept = state.kept.filter((session) => session !== kept);
      kept.info = info;
      kept.model = info.model ?? kept.model;
      kept.directory = directory;
      kept.projectName = name;
      kept.resume();
    }
    return Effect.merge<HomeAction>([
      this.show(state, kept ?? new SessionState(state.server, info, directory, name)), this.markRead(state, info)]);
  }

  private openFirst(state: HomeState): Effect<HomeAction> {
    return state.sessions.length > 0 ? this.open(state, state.sessions[0]) : this.startDraft(state);
  }

  private startDraft(state: HomeState): Effect<HomeAction> {
    const directory = state.session?.directory || state.sessions[0]?.location?.directory ||
      state.projects[0]?.canonical || '';
    const draft = new SessionState(state.server, undefined, directory,
      directory === '' ? '' : state.projectName(directory));
    const model = state.defaultModel;
    if (model !== undefined) {
      draft.model = { id: model.id, providerID: model.providerID };
    }
    return this.show(state, draft);
  }

  /** Leaves a session that is going away. */
  private leave(state: HomeState, id: string): Effect<HomeAction> {
    state.sessions = state.sessions.filter((session) => session.id !== id);
    const effect = state.session?.info?.id === id ? this.openFirst(state) : Effect.none<HomeAction>();
    state.kept = state.kept.filter((session) => session.info?.id !== id);
    return effect;
  }

  private refreshOpenSession(state: HomeState): void {
    const open = state.session;
    const fresh = state.sessions.find((session) => session.id === open?.info?.id);
    if (open !== undefined && fresh !== undefined) {
      open.info = fresh;
      open.model = fresh.model ?? open.model;
    }
  }

  private markRead(state: HomeState, info: SessionInfo): Effect<HomeAction> {
    const idle = info.time?.idle ?? 0;
    if (idle <= (info.time?.viewed ?? 0)) {
      return Effect.none<HomeAction>();
    }
    const server = state.server;
    const client = this.client;
    return Effect.run<HomeAction>(async () => {
      try {
        await client.markViewed(server, info.id, idle);
      } catch (error) {
        // It stays unread; opening it again marks it.
      }
    });
  }

  // The list.

  private loadList(state: HomeState, delay: number): Effect<HomeAction> {
    const server = state.server;
    const client = this.client;
    const search = state.search;
    return Effect.run<HomeAction>(async (send: Send<HomeAction>, context: EffectContext) => {
      if (delay > 0) {
        await new Promise<void>((resolve) => {
          setTimeout(resolve, delay);
        });
        if (context.isCancelled) {
          return;
        }
      }
      try {
        const active = client.activeSessions(server);
        const page = await client.sessions(server, search, false);
        send(new ListLoaded(search, page.sessions, await active, page.next));
      } catch (error) {
        send(new StreamLost((error as OpenCodeClientError).statusCode === 401));
      }
    }).cancellable('list', true);
  }

  private loadMore(state: HomeState): Effect<HomeAction> {
    const cursor = state.next;
    if (cursor === undefined) {
      return Effect.none<HomeAction>();
    }
    state.next = undefined;
    const server = state.server;
    const client = this.client;
    return Effect.run<HomeAction>(async (send: Send<HomeAction>) => {
      try {
        const page = await client.sessions(server, '', false, cursor);
        send(new MoreLoaded(page.sessions, page.next));
      } catch (error) {
        send(new MoreLoaded([], cursor));
      }
    }).cancellable('more', true);
  }

  /** Projects can add their own models. */
  private followFolder(state: HomeState): Effect<HomeAction> {
    const directory = state.session?.directory ?? '';
    return directory === '' || directory === state.modelsFolder ? Effect.none<HomeAction>() : this.loadCatalog(state);
  }

  private loadCatalog(state: HomeState): Effect<HomeAction> {
    const server = state.server;
    const directory = state.session?.directory ?? '';
    state.modelsFolder = directory;
    const client = this.client;
    return Effect.run<HomeAction>(async (send: Send<HomeAction>) => {
      try {
        const projects = client.projects(server);
        const models = client.models(server, directory);
        const preferred = await client.defaultModel(server, directory);
        send(new CatalogLoaded(await projects, await models, preferred));
      } catch (error) {
        // The list's read reports a server that can't be reached.
      }
    }).cancellable('catalog', true);
  }

  private archive(state: HomeState, tapped: ArchiveTapped): Effect<HomeAction> {
    const leave = tapped.archived ? this.leave(state, tapped.id) : Effect.none<HomeAction>();
    state.archived = state.archived.filter((session) => session.id !== tapped.id);
    return Effect.merge<HomeAction>([leave,
      this.change(state, () => this.client.setArchived(state.server, tapped.id, tapped.archived))]);
  }

  private fork(state: HomeState): Effect<HomeAction> {
    const id = state.session?.info?.id;
    if (id === undefined) {
      return Effect.none<HomeAction>();
    }
    const server = state.server;
    const client = this.client;
    return Effect.run<HomeAction>(async (send: Send<HomeAction>) => {
      try {
        send(new SessionChosen(await client.fork(server, id)));
        send(new ListWanted());
      } catch (error) {
        send(new ChangeFailed((error as Error).message));
      }
    });
  }

  private compact(state: HomeState): Effect<HomeAction> {
    const id = state.session?.info?.id;
    if (id === undefined) {
      return Effect.none<HomeAction>();
    }
    const server = state.server;
    const client = this.client;
    const asked = this.inSession(state, new CompactAsked());
    return Effect.merge<HomeAction>([asked, Effect.run<HomeAction>(async (send: Send<HomeAction>) => {
      try {
        await client.compact(server, id);
      } catch (error) {
        send(new CompactRefused(id));
        send(new ChangeFailed((error as Error).message));
      }
    })]);
  }

  private change(state: HomeState, request: () => Promise<void>): Effect<HomeAction> {
    return Effect.run<HomeAction>(async (send: Send<HomeAction>) => {
      try {
        await request();
        send(new ListWanted());
      } catch (error) {
        send(new ChangeFailed((error as Error).message));
      }
    });
  }

  // Events.

  private heard(state: HomeState, event: ServerEvent): Effect<HomeAction> {
    const type = event.type;
    if (type === 'server.connected') {
      // Nothing is replayed, so everything on screen is read again.
      state.connection = Connection.Connected;
      return Effect.merge<HomeAction>([this.loadList(state, 0), this.loadCatalog(state),
        this.inSession(state, new Opened())]);
    }
    const effects: Effect<HomeAction>[] = [this.inSession(state, new EventArrived(event))];
    const id = event.sessionID;
    if (type === 'session.deleted') {
      state.kept = state.kept.filter((session) => session.info?.id !== id);
    }
    const away = id === undefined ? undefined : state.kept.find((session) => session.info?.id === id);
    if (away !== undefined) {
      // Its reply keeps growing out of sight; what the effects would read is read on return.
      this.session.reduce(away, new EventArrived(event));
    }
    if (id !== undefined && type === 'session.execution.started' && !state.active.includes(id)) {
      state.active = state.active.concat([id]);
    } else if (type.startsWith('session.execution.') && type !== 'session.execution.started') {
      state.active = state.active.filter((other) => other !== id);
    }
    if (type.startsWith('session.execution.') || ['session.created', 'session.renamed', 'session.deleted',
      'session.archived', 'session.unarchived', 'session.viewed', 'session.forked', 'session.model.selected']
      .includes(type)) {
      effects.push(this.loadList(state, SETTLE_MS));
    } else if (type === 'project.updated') {
      effects.push(this.loadCatalog(state));
    }
    return Effect.merge<HomeAction>(effects);
  }

  /** Runs until paused, reopening the stream whenever it ends. */
  private listen(state: HomeState): Effect<HomeAction> {
    const server = state.server;
    const open = this.openStream;
    return Effect.run<HomeAction>(async (send: Send<HomeAction>, context: EffectContext) => {
      let failures = 0;
      while (!context.isCancelled) {
        const reason = await new Promise<string>((resolve) => {
          const close = open(server, (event: ServerEvent) => {
            failures = 0;
            send(new StreamHeard(event));
          }, resolve);
          context.onCancel(() => {
            close();
            resolve('cancelled');
          });
        });
        if (context.isCancelled) {
          return;
        }
        const rejected = reason === 'HTTP 401';
        send(new StreamLost(rejected));
        if (rejected) {
          return;
        }
        const delay = RETRY_MS[Math.min(failures, RETRY_MS.length - 1)];
        failures += 1;
        await new Promise<void>((resolve) => {
          setTimeout(resolve, delay);
        });
      }
    }).cancellable('events', true);
  }
}
