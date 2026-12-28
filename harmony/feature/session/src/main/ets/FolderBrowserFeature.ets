// Port of `ios/OpenCode/Session/FolderBrowserFeature.swift`: browsing the server's folders for a new
// session, from the Project sheet. Each folder is read only when opened, so browsing never reads ahead.
import { Effect, Reducer, Send } from 'core';
import {
  OpenCodeClient,
  OpenCodeClientError,
  OpenCodeDirectoryListing,
  OpenCodeServer,
  sanitizedDetail,
  ServerPath
} from 'server';

/** A folder pushed in the Project sheet; an `undefined` path is where browsing starts. */
export class Route {
  readonly path: string | undefined;

  constructor(path?: string) {
    this.path = path;
  }

  /** Stands in for Swift's `Hashable`: ArkTS maps compare objects by identity. */
  static key(route: Route): string {
    return route.path === undefined ? 'start' : `path:${route.path}`;
  }
}

/** Swift's enum with associated values. */
export class Listing {
  readonly kind: string;
  readonly listing: OpenCodeDirectoryListing | undefined;
  readonly message: string | undefined;

  private constructor(kind: string, listing?: OpenCodeDirectoryListing, message?: string) {
    this.kind = kind;
    this.listing = listing;
    this.message = message;
  }

  static loading(): Listing {
    return new Listing('loading');
  }

  static loaded(listing: OpenCodeDirectoryListing): Listing {
    return new Listing('loaded', listing);
  }

  static failed(message: string): Listing {
    return new Listing('failed', undefined, message);
  }
}

@ObservedV2
export class FolderBrowserState {
  readonly server: OpenCodeServer;
  /** The Project sheet's navigation path. */
  @Trace routes: Route[];
  @Trace listings: Map<string, Listing> = new Map<string, Listing>();

  constructor(server: OpenCodeServer, routes: Route[] = []) {
    this.server = server;
    this.routes = routes;
  }

  /** A route's absolute path, once known. */
  directory(route: Route): string | undefined {
    return route.path ?? this.listings.get(Route.key(route))?.listing?.directory;
  }

  /** The folder can be chosen once the server has listed it. */
  canSelect(route: Route): boolean {
    return this.listings.get(Route.key(route))?.listing !== undefined;
  }
}

export abstract class FolderBrowserAction {
}

export class RoutesChanged extends FolderBrowserAction {
  readonly routes: Route[];

  constructor(routes: Route[]) {
    super();
    this.routes = routes;
  }
}

export class FolderAppeared extends FolderBrowserAction {
  readonly route: Route;

  constructor(route: Route) {
    super();
    this.route = route;
  }
}

export class RetryTapped extends FolderBrowserAction {
  readonly route: Route;

  constructor(route: Route) {
    super();
    this.route = route;
  }
}

export class Listed extends FolderBrowserAction {
  readonly route: Route;
  readonly listing: OpenCodeDirectoryListing;

  constructor(route: Route, listing: OpenCodeDirectoryListing) {
    super();
    this.route = route;
    this.listing = listing;
  }
}

export class ListFailed extends FolderBrowserAction {
  readonly route: Route;
  readonly error: OpenCodeClientError;

  constructor(route: Route, error: OpenCodeClientError) {
    super();
    this.route = route;
    this.error = error;
  }
}

/** A folder above the current one, from the title menu. */
export class AncestorTapped extends FolderBrowserAction {
  readonly path: string;

  constructor(path: string) {
    super();
    this.path = path;
  }
}

export class SelectTapped extends FolderBrowserAction {
  readonly route: Route;

  constructor(route: Route) {
    super();
    this.route = route;
  }
}

/** Delegate: the parent handles it. */
export class Selected extends FolderBrowserAction {
  readonly directory: string;

  constructor(directory: string) {
    super();
    this.directory = directory;
  }
}

export class FolderBrowserFeature implements Reducer<FolderBrowserState, FolderBrowserAction> {
  private client: OpenCodeClient;

  constructor(client: OpenCodeClient) {
    this.client = client;
  }

  reduce(state: FolderBrowserState, action: FolderBrowserAction): Effect<FolderBrowserAction> {
    if (action instanceof RoutesChanged) {
      state.routes = (action as RoutesChanged).routes;
    } else if (action instanceof FolderAppeared) {
      // Coming back to a folder shows what it showed; a failure waits for Try Again.
      const route = (action as FolderAppeared).route;
      if (!state.listings.has(Route.key(route))) {
        return this.load(route, state);
      }
    } else if (action instanceof RetryTapped) {
      return this.load((action as RetryTapped).route, state);
    } else if (action instanceof Listed) {
      const listed = action as Listed;
      state.listings.set(Route.key(listed.route), Listing.loaded(listed.listing));
    } else if (action instanceof ListFailed) {
      const failed = action as ListFailed;
      state.listings.set(Route.key(failed.route), Listing.failed(sanitizedDetail(failed.error.message) ?? ''));
    } else if (action instanceof AncestorTapped) {
      return this.climb((action as AncestorTapped).path, state);
    } else if (action instanceof SelectTapped) {
      const route = (action as SelectTapped).route;
      const directory = state.directory(route);
      if (state.canSelect(route) && directory !== undefined) {
        return Effect.send<FolderBrowserAction>(new Selected(directory));
      }
    }
    return Effect.none<FolderBrowserAction>();
  }

  private climb(path: string, state: FolderBrowserState): Effect<FolderBrowserAction> {
    for (let index = state.routes.length - 1; index >= 0; index--) {
      if (state.directory(state.routes[index]) === path) {
        state.routes.splice(index + 1);
        return Effect.none<FolderBrowserAction>();
      }
    }
    // Above where browsing started: it replaces the stack, and loads.
    const route = new Route(path);
    state.routes = [route];
    if (!state.listings.has(Route.key(route))) {
      return this.load(route, state);
    }
    return Effect.none<FolderBrowserAction>();
  }

  private load(route: Route, state: FolderBrowserState): Effect<FolderBrowserAction> {
    state.listings.set(Route.key(route), Listing.loading());
    const server = state.server;
    const client = this.client;
    return Effect.run<FolderBrowserAction>(async (send: Send<FolderBrowserAction>) => {
      try {
        const listing = await client.listDirectory(server, route.path);
        send(new Listed(route, listing));
      } catch (error) {
        const failure = error as Object;
        send(new ListFailed(route, failure instanceof OpenCodeClientError ?
          failure as OpenCodeClientError : new OpenCodeClientError((failure as Error).message)));
      }
    }).cancellable(`list:${Route.key(route)}`, true);
  }

  /** The folders above `path`, nearest last, for the title menu. */
  static ancestors(path: string): string[] {
    const result: string[] = [];
    let current = ServerPath.parent(path);
    while (current !== undefined && current !== path && !result.includes(current)) {
      result.unshift(current);
      current = ServerPath.parent(current);
    }
    return result;
  }
}
