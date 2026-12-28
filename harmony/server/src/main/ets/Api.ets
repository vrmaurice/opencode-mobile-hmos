// REST over Network Kit: the few routes a first connection needs.
import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { HostPolicy } from './HostPolicy';
import { OpenCodeClientError, OpenCodeServer } from './Models';
import { PairingLink } from './PairingLink';
import { MessageInfo, SessionInfo } from './Payloads';

interface ServerInfo {
  version?: string;
  hostname?: string | null;
}

interface SessionPage {
  data: SessionInfo[];
}

interface MessagePage {
  data: MessageInfo[];
}

interface Device {
  name?: string;
}

interface Redeemed {
  token: string;
  device?: Device;
}

export function requestHeaders(server: OpenCodeServer): Record<string, string> {
  // Asked for a page instead, `/auth/connect` redirects and keeps the token to itself.
  const headers: Record<string, string> = { 'Accept': 'application/json' };
  if (server.password !== '') {
    const pair = new util.TextEncoder().encodeInto(`${server.username}:${server.password}`);
    headers['Authorization'] = `Basic ${new util.Base64Helper().encodeToStringSync(pair)}`;
  }
  return headers;
}

export function endpoint(server: OpenCodeServer, path: string): string {
  const url = `${server.url.replace(/\/+$/, '')}${path}`;
  if (!HostPolicy.permits(url)) {
    throw new OpenCodeClientError('Use HTTPS for a server outside your local network.');
  }
  return url;
}

export class OpenCodeApi {
  private server: OpenCodeServer;

  constructor(server: OpenCodeServer) {
    this.server = server;
  }

  async version(): Promise<string> {
    const info = JSON.parse(await this.get('/api/info', 3500)) as ServerInfo;
    return info.version ?? '';
  }

  async hostname(): Promise<string> {
    return (JSON.parse(await this.get('/api/info', 10000)) as ServerInfo).hostname ?? '';
  }

  async sessions(): Promise<SessionInfo[]> {
    const page = JSON.parse(await this.get('/api/session?limit=20&order=desc&parentID=null')) as SessionPage;
    return page.data;
  }

  /** Newest first. */
  async messages(sessionID: string): Promise<MessageInfo[]> {
    const page = JSON.parse(await this.get(
      `/api/session/${encodeURIComponent(sessionID)}/message?limit=40&order=desc`)) as MessagePage;
    return page.data;
  }

  private async get(path: string, timeout: number = 15000): Promise<string> {
    const request = http.createHttp();
    try {
      const response = await request.request(endpoint(this.server, path), {
        method: http.RequestMethod.GET,
        header: requestHeaders(this.server),
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: timeout,
        readTimeout: timeout,
        maxRedirects: 0
      });
      if (response.responseCode === 401) {
        throw new OpenCodeClientError('The server rejected these credentials.', 401);
      }
      if (response.responseCode < 200 || response.responseCode >= 300) {
        throw new OpenCodeClientError(`The server returned HTTP ${response.responseCode}.`, response.responseCode);
      }
      return response.result as string;
    } catch (error) {
      const failure = error as Object;
      if (failure instanceof OpenCodeClientError) {
        throw failure as OpenCodeClientError;
      }
      throw new OpenCodeClientError(`Couldn’t reach the OpenCode server (${(failure as Error).message})`);
    } finally {
      request.destroy();
    }
  }

  /**
   * Spends the single-use code at every listed address at once; at most one succeeds. Sent once per
   * address and never redirected.
   */
  static redeem(link: PairingLink): Promise<OpenCodeServer> {
    const attempts: Promise<OpenCodeServer>[] = link.redeemOrigins.map(async (origin) => {
      const anonymous = new OpenCodeServer(origin, 'opencode', '');
      const body = await new OpenCodeApi(anonymous).get(`/auth/connect/${link.code}`);
      const redeemed = JSON.parse(body) as Redeemed;
      return new OpenCodeServer(origin, 'opencode', redeemed.token, link.name ?? redeemed.device?.name);
    });
    return new Promise<OpenCodeServer>((resolve, reject) => {
      let failures = 0;
      attempts.forEach((attempt) => {
        attempt.then(resolve, (error: Error) => {
          failures += 1;
          if (failures === attempts.length) {
            reject(error);
          }
        });
      });
    });
  }
}
