// Saved servers and connecting to one. Addresses and names are plain settings; tokens and passwords
// live only in the secret store.
import { Effect, KeyValueStore, Reducer, Send, t } from 'core';
import { AppClient, HostPolicy, OpenCodeServer, PairingLink, ParsedUrl } from 'server';

const SERVERS = 'servers';
const CURRENT = 'currentServer';

interface SavedServer {
  url: string;
  username: string;
  name?: string;
}

@ObservedV2
export class ServersState {
  @Trace servers: OpenCodeServer[] = [];
  /** `undefined` shows the connection screen. */
  @Trace current: OpenCodeServer | undefined = undefined;
  @Trace connecting: boolean = false;
  @Trace error: string = '';
}

export abstract class ServersAction {
}

export class Restored extends ServersAction {
}

/** A pairing link, a scanned code, or an address typed by hand. */
export class ConnectTapped extends ServersAction {
  readonly text: string;
  readonly password: string;

  constructor(text: string, password: string = '') {
    super();
    this.text = text;
    this.password = password;
  }
}

export class ServerReached extends ServersAction {
  readonly server: OpenCodeServer;

  constructor(server: OpenCodeServer) {
    super();
    this.server = server;
  }
}

/** A saved server from before it had a name said what it's called. */
export class ServerNamed extends ServersAction {
  readonly url: string;
  readonly name: string;

  constructor(url: string, name: string) {
    super();
    this.url = url;
    this.name = name;
  }
}

export class ConnectFailed extends ServersAction {
  readonly message: string;

  constructor(message: string) {
    super();
    this.message = message;
  }
}

export class ServerChosen extends ServersAction {
  readonly url: string;

  constructor(url: string) {
    super();
    this.url = url;
  }
}

/** Shows the saved servers, and stays there on later launches until one is chosen. */
export class ConnectionCancelled extends ServersAction {
}

export class ServerRemoved extends ServersAction {
  readonly url: string;

  constructor(url: string) {
    super();
    this.url = url;
  }
}

export class ServersFeature implements Reducer<ServersState, ServersAction> {
  private client: AppClient;
  private settings: KeyValueStore;
  private secrets: KeyValueStore;

  constructor(client: AppClient, settings: KeyValueStore, secrets: KeyValueStore) {
    this.client = client;
    this.settings = settings;
    this.secrets = secrets;
  }

  reduce(state: ServersState, action: ServersAction): Effect<ServersAction> {
    if (action instanceof Restored) {
      const saved = JSON.parse(this.settings.read(SERVERS) ?? '[]') as SavedServer[];
      state.servers = saved.map((server) => new OpenCodeServer(server.url, server.username,
        this.secrets.read(server.url) ?? '', server.name));
      const url = this.settings.read(CURRENT);
      state.current = state.servers.find((server) => server.url === url);
      return this.askName(state.current);
    } else if (action instanceof ServerNamed) {
      const named = action as ServerNamed;
      state.servers = state.servers.map((server) => server.url === named.url ?
        new OpenCodeServer(server.url, server.username, server.password, named.name) : server);
      state.current = state.servers.find((server) => server.url === state.current?.url);
      this.save(state);
    } else if (action instanceof ConnectTapped) {
      return this.connect(state, action as ConnectTapped);
    } else if (action instanceof ServerReached) {
      const server = (action as ServerReached).server;
      state.connecting = false;
      state.error = '';
      state.servers = state.servers.filter((other) => other.url !== server.url).concat([server]);
      state.current = server;
      this.secrets.write(server.url, server.password === '' ? undefined : server.password);
      this.save(state);
    } else if (action instanceof ConnectFailed) {
      state.connecting = false;
      state.error = (action as ConnectFailed).message;
    } else if (action instanceof ServerChosen) {
      state.current = state.servers.find((server) => server.url === (action as ServerChosen).url);
      this.save(state);
    } else if (action instanceof ConnectionCancelled) {
      state.current = undefined;
      this.save(state);
    } else if (action instanceof ServerRemoved) {
      const url = (action as ServerRemoved).url;
      state.servers = state.servers.filter((server) => server.url !== url);
      this.secrets.write(url, undefined);
      if (state.current?.url === url) {
        state.current = undefined;
      }
      this.save(state);
    }
    return Effect.none<ServersAction>();
  }

  private save(state: ServersState): void {
    this.settings.write(SERVERS, JSON.stringify(state.servers.map((server): SavedServer => {
      return { url: server.url, username: server.username, name: server.name };
    })));
    this.settings.write(CURRENT, state.current?.url);
  }

  private askName(server: OpenCodeServer | undefined): Effect<ServersAction> {
    if (server === undefined || (server.name ?? '') !== '') {
      return Effect.none<ServersAction>();
    }
    const client = this.client;
    return Effect.run<ServersAction>(async (send: Send<ServersAction>) => {
      try {
        const name = ServersFeature.displayName(await client.hostname(server));
        if (name !== undefined) {
          send(new ServerNamed(server.url, name));
        }
      } catch (error) {
        // Its address names it until the next launch.
      }
    });
  }

  private connect(state: ServersState, tapped: ConnectTapped): Effect<ServersAction> {
    if (state.connecting) {
      return Effect.none<ServersAction>();
    }
    const client = this.client;
    const text = tapped.text.trim();
    const link = PairingLink.decode(text);
    if (link === undefined && PairingLink.isPairingEndpoint(text)) {
      state.error = 'Couldn’t read this pairing link';
      return Effect.none<ServersAction>();
    }
    const address = ServersFeature.address(text);
    if (link === undefined && address === undefined) {
      state.error = 'Enter a server address or a pairing link';
      return Effect.none<ServersAction>();
    }
    if (link === undefined && !HostPolicy.permits(address as string)) {
      state.error = 'Use HTTPS for a server outside your local network';
      return Effect.none<ServersAction>();
    }
    state.connecting = true;
    state.error = '';
    return Effect.run<ServersAction>(async (send: Send<ServersAction>) => {
      try {
        const server = link !== undefined ? await client.redeem(link) :
          new OpenCodeServer(address as string, 'opencode', tapped.password);
        const hostname = await client.hostname(server);
        const name = server.name ?? ServersFeature.displayName(hostname);
        send(new ServerReached(new OpenCodeServer(server.url, server.username, server.password, name)));
      } catch (error) {
        send(new ConnectFailed((error as Error).message));
      }
    }).cancellable('connect', true);
  }

  /** `box:4096` means `http://box:4096` on a private host and HTTPS anywhere else. */
  static address(text: string): string | undefined {
    if (text === '' || /\s/.test(text)) {
      return undefined;
    }
    const hasScheme = text.includes('://');
    const host = ParsedUrl.parse(hasScheme ? text : `http://${text}`);
    if (host === undefined || host.host === '' || (hasScheme && host.scheme !== 'http' && host.scheme !== 'https')) {
      return undefined;
    }
    const full = hasScheme ? text : `${HostPolicy.allowsCleartext(host.host) ? 'http' : 'https'}://${text}`;
    return full.replace(/\/+$/, '');
  }

  /** `my-mac.local` reads “My Mac”; `undefined` for an address or a name that says nothing. */
  static displayName(hostname: string): string | undefined {
    const first = hostname.trim().split('.')[0];
    if (first === '' || /^[0-9.]+$/.test(hostname) || hostname.includes(':') || first.toLowerCase() === 'localhost' ||
      /^ip(-\d+){4}$/i.test(first)) {
      return undefined;
    }
    return first.split(/[-_]+/).filter((word) => word !== '')
      .map((word) => word.charAt(0).toUpperCase() + word.substring(1)).join(' ');
  }

  /** What to call a server: its own name, else its host. */
  static label(server: OpenCodeServer): string {
    if (server.name !== undefined && server.name !== '') {
      return server.name;
    }
    const host = ParsedUrl.parse(server.url)?.host ?? '';
    if (host.endsWith('.opentunnel.xyz')) {
      return t('OpenCode Server');
    }
    // An address reads “Server” and its last part, never the address itself.
    return /^[0-9.]+$/.test(host) ? t('Server {0}', host.split('.').pop() ?? '') : host === '' ? t('Server') : host.split('.')[0];
  }
}
