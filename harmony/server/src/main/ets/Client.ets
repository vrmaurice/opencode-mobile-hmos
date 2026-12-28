// Every request the app makes, behind one interface so tests can answer instead of a server.
import { http } from '@kit.NetworkKit';
import { endpoint, OpenCodeApi, requestHeaders } from './Api';
import {
  FormInfo,
  InboxItem,
  JobInfo,
  MessageInfo,
  ModelInfo,
  ModelRef,
  PermissionInfo,
  ProjectInfo,
  SessionInfo,
  SessionPageInfo
} from './Payloads';
import { OpenCodeClient, OpenCodeClientError, OpenCodeDirectoryListing, OpenCodeServer } from './Models';
import { PairingLink } from './PairingLink';

export interface PromptFile {
  uri: string;
  name?: string;
}

interface DataOf<T> {
  data: T;
}

interface FailureBody {
  message?: string;
  data?: FailureData;
}

interface FailureData {
  message?: string;
}

interface FolderEntry {
  path: string;
  type: string;
}

interface FolderLocation {
  directory: string;
}

interface FolderPage {
  location: FolderLocation;
  data: FolderEntry[];
}

export interface AppClient extends OpenCodeClient {
  redeem(link: PairingLink): Promise<OpenCodeServer>;
  /** What the computer calls itself, '' from an older server. Throws when it can't be reached. */
  hostname(server: OpenCodeServer): Promise<string>;
  projects(server: OpenCodeServer): Promise<ProjectInfo[]>;
  /** Root sessions, newest first. */
  sessions(server: OpenCodeServer, search: string, archived: boolean, cursor?: string): Promise<SessionPageInfo>;
  session(server: OpenCodeServer, sessionID: string): Promise<SessionInfo>;
  /** IDs of sessions the agent is working in. */
  activeSessions(server: OpenCodeServer): Promise<string[]>;
  /** Newest first. */
  messages(server: OpenCodeServer, sessionID: string, cursor?: string): Promise<MessagePageInfo>;
  /** Accepted but not yet reached, oldest first. */
  inbox(server: OpenCodeServer, sessionID: string): Promise<InboxItem[]>;
  createSession(server: OpenCodeServer, id: string, directory: string): Promise<SessionInfo>;
  sendPrompt(server: OpenCodeServer, sessionID: string, messageID: string, text: string, files: PromptFile[],
    delivery: string | undefined): Promise<void>;
  interrupt(server: OpenCodeServer, sessionID: string): Promise<void>;
  rename(server: OpenCodeServer, sessionID: string, title: string): Promise<void>;
  setArchived(server: OpenCodeServer, sessionID: string, archived: boolean): Promise<void>;
  deleteSession(server: OpenCodeServer, sessionID: string): Promise<void>;
  compact(server: OpenCodeServer, sessionID: string): Promise<void>;
  fork(server: OpenCodeServer, sessionID: string): Promise<SessionInfo>;
  markViewed(server: OpenCodeServer, sessionID: string, idle: number): Promise<void>;
  /** What `directory` can use, its own providers included; '' for the server's own folder. */
  models(server: OpenCodeServer, directory: string): Promise<ModelInfo[]>;
  defaultModel(server: OpenCodeServer, directory: string): Promise<ModelInfo | undefined>;
  setModel(server: OpenCodeServer, sessionID: string, model: ModelRef): Promise<void>;
  permissions(server: OpenCodeServer, directory: string): Promise<PermissionInfo[]>;
  forms(server: OpenCodeServer, directory: string): Promise<FormInfo[]>;
  replyPermission(server: OpenCodeServer, request: PermissionInfo, decision: string, message: string): Promise<void>;
  replyForm(server: OpenCodeServer, form: FormInfo, answer: Record<string, Object>): Promise<void>;
  cancelForm(server: OpenCodeServer, form: FormInfo): Promise<void>;
  commands(server: OpenCodeServer, directory: string): Promise<CommandInfo[]>;
  runCommand(server: OpenCodeServer, sessionID: string, command: string, argumentText: string): Promise<void>;
  findFiles(server: OpenCodeServer, directory: string, query: string): Promise<string[]>;
}

export interface MessagePageInfo {
  messages: MessageInfo[];
  next: string | undefined;
}

export interface CommandInfo {
  name: string;
  description?: string;
}

interface CursorOf {
  /** `null` on the last page. */
  next?: string | null;
}

interface PageOf<T> {
  data: T[];
  cursor?: CursorOf;
}

type Query = Record<string, string>;

function isArchived(session: SessionInfo): boolean {
  return typeof session.time?.archived === 'number';
}

function withQuery(path: string, query: Query): string {
  const parts: string[] = [];
  Object.keys(query).forEach((key) => parts.push(`${encodeURIComponent(key)}=${encodeURIComponent(query[key])}`));
  return parts.length === 0 ? path : `${path}?${parts.join('&')}`;
}

const RETRY_DELAYS = [400, 1200];

export class LiveClient implements AppClient {
  redeem(link: PairingLink): Promise<OpenCodeServer> {
    return OpenCodeApi.redeem(link);
  }

  hostname(server: OpenCodeServer): Promise<string> {
    return new OpenCodeApi(server).hostname();
  }

  async projects(server: OpenCodeServer): Promise<ProjectInfo[]> {
    return JSON.parse(await this.send(server, 'GET', '/api/project')) as ProjectInfo[];
  }

  async sessions(server: OpenCodeServer, search: string, archived: boolean, cursor?: string): Promise<SessionPageInfo> {
    const query: Query = { 'limit': '40' };
    if (cursor !== undefined) {
      query['cursor'] = cursor;
    } else {
      query['order'] = 'desc';
      query['parentID'] = 'null';
      if (search !== '') {
        query['search'] = search;
      }
      query['archived'] = `${archived}`;
    }
    const page = JSON.parse(await this.send(server, 'GET', withQuery('/api/session', query))) as PageOf<SessionInfo>;
    // A server from before archiving ignores `archived` and lists everything.
    const sessions = page.data.filter((session) => isArchived(session) === archived);
    return { sessions: sessions, next: page.cursor?.next ?? undefined };
  }

  async session(server: OpenCodeServer, sessionID: string): Promise<SessionInfo> {
    return (JSON.parse(await this.send(server, 'GET', `/api/session/${sessionID}`)) as DataOf<SessionInfo>).data;
  }

  async activeSessions(server: OpenCodeServer): Promise<string[]> {
    const active = JSON.parse(await this.send(server, 'GET', '/api/session/active')) as DataOf<Record<string, JobInfo>>;
    return Object.keys(active.data);
  }

  async messages(server: OpenCodeServer, sessionID: string, cursor?: string): Promise<MessagePageInfo> {
    const query: Query = { 'limit': '40' };
    if (cursor === undefined) {
      query['order'] = 'desc';
    } else {
      query['cursor'] = cursor;
    }
    const page = JSON.parse(await this.send(server, 'GET',
      withQuery(`/api/session/${sessionID}/message`, query))) as PageOf<MessageInfo>;
    return { messages: page.data, next: page.cursor?.next ?? undefined };
  }

  async inbox(server: OpenCodeServer, sessionID: string): Promise<InboxItem[]> {
    return (JSON.parse(await this.send(server, 'GET', `/api/session/${sessionID}/inbox`)) as DataOf<InboxItem[]>).data;
  }

  async createSession(server: OpenCodeServer, id: string, directory: string): Promise<SessionInfo> {
    const body: Record<string, Object> = { 'id': id, 'location': { 'directory': directory } as Record<string, string> };
    // The client's own ID makes a repeat return the session already made.
    return (JSON.parse(await this.send(server, 'POST', '/api/session', body, true)) as DataOf<SessionInfo>).data;
  }

  async sendPrompt(server: OpenCodeServer, sessionID: string, messageID: string, text: string, files: PromptFile[],
    delivery: string | undefined): Promise<void> {
    const body: Record<string, Object> = { 'id': messageID, 'text': text };
    if (files.length > 0) {
      body['files'] = files;
    }
    if (delivery !== undefined) {
      body['delivery'] = delivery;
    }
    // The server admits a message ID once, so a retry can't make a second copy.
    await this.send(server, 'POST', `/api/session/${sessionID}/prompt`, body, true, 30000);
  }

  async interrupt(server: OpenCodeServer, sessionID: string): Promise<void> {
    await this.send(server, 'POST', `/api/session/${sessionID}/interrupt`, {}, true);
  }

  async rename(server: OpenCodeServer, sessionID: string, title: string): Promise<void> {
    await this.send(server, 'PATCH', `/api/session/${sessionID}`, { 'title': title }, true);
  }

  async setArchived(server: OpenCodeServer, sessionID: string, archived: boolean): Promise<void> {
    await this.send(server, 'PATCH', `/api/session/${sessionID}`, { 'archived': archived }, true);
    // A server from before archiving answers 204 and changes nothing.
    if (isArchived(await this.session(server, sessionID)) !== archived) {
      throw new OpenCodeClientError('Update OpenCode on your computer to archive sessions.');
    }
  }

  async deleteSession(server: OpenCodeServer, sessionID: string): Promise<void> {
    await this.send(server, 'DELETE', `/api/session/${sessionID}`);
  }

  async compact(server: OpenCodeServer, sessionID: string): Promise<void> {
    await this.send(server, 'POST', `/api/session/${sessionID}/compact`, {});
  }

  async fork(server: OpenCodeServer, sessionID: string): Promise<SessionInfo> {
    return (JSON.parse(await this.send(server, 'POST', `/api/session/${sessionID}/fork`,
      {})) as DataOf<SessionInfo>).data;
  }

  async markViewed(server: OpenCodeServer, sessionID: string, idle: number): Promise<void> {
    await this.send(server, 'POST', `/api/session/${sessionID}/view`, { 'idle': idle }, true);
  }

  async models(server: OpenCodeServer, directory: string): Promise<ModelInfo[]> {
    const query: Query = directory === '' ? {} : { 'location[directory]': directory };
    const models = JSON.parse(await this.send(server, 'GET', withQuery('/api/model', query))) as DataOf<ModelInfo[]>;
    return models.data.filter((model) => model.enabled !== false && (model.type ?? 'chat') === 'chat');
  }

  async defaultModel(server: OpenCodeServer, directory: string): Promise<ModelInfo | undefined> {
    const query: Query = directory === '' ? {} : { 'location[directory]': directory };
    return (JSON.parse(await this.send(server, 'GET',
      withQuery('/api/model/default', query))) as DataOf<ModelInfo | undefined>).data;
  }

  async setModel(server: OpenCodeServer, sessionID: string, model: ModelRef): Promise<void> {
    await this.send(server, 'POST', `/api/session/${sessionID}/model`, { 'model': model }, true);
  }

  async permissions(server: OpenCodeServer, directory: string): Promise<PermissionInfo[]> {
    return (JSON.parse(await this.send(server, 'GET', withQuery('/api/permission/request',
      { 'location[directory]': directory }))) as DataOf<PermissionInfo[]>).data;
  }

  async forms(server: OpenCodeServer, directory: string): Promise<FormInfo[]> {
    return (JSON.parse(await this.send(server, 'GET', withQuery('/api/form',
      { 'location[directory]': directory }))) as DataOf<FormInfo[]>).data;
  }

  async replyPermission(server: OpenCodeServer, request: PermissionInfo, decision: string,
    message: string): Promise<void> {
    const body: Record<string, Object> = { 'decision': decision };
    if (message !== '') {
      body['message'] = message;
    }
    await this.send(server, 'POST', `/api/session/${request.sessionID}/permission/${request.id}/reply`, body);
  }

  async replyForm(server: OpenCodeServer, form: FormInfo, answer: Record<string, Object>): Promise<void> {
    await this.send(server, 'POST', `/api/session/${form.sessionID}/form/${form.id}/reply`, { 'answer': answer });
  }

  async cancelForm(server: OpenCodeServer, form: FormInfo): Promise<void> {
    await this.send(server, 'DELETE', `/api/session/${form.sessionID}/form/${form.id}`);
  }

  async commands(server: OpenCodeServer, directory: string): Promise<CommandInfo[]> {
    return (JSON.parse(await this.send(server, 'GET', withQuery('/api/command',
      { 'location[directory]': directory }))) as DataOf<CommandInfo[]>).data;
  }

  async runCommand(server: OpenCodeServer, sessionID: string, command: string, argumentText: string): Promise<void> {
    await this.send(server, 'POST', `/api/session/${sessionID}/command`,
      { 'name': command, 'text': argumentText }, false, 30000);
  }

  async findFiles(server: OpenCodeServer, directory: string, query: string): Promise<string[]> {
    const found = JSON.parse(await this.send(server, 'GET', withQuery('/api/fs/find',
      { 'location[directory]': directory, 'query': query, 'type': 'file', 'limit': '30' }))) as DataOf<FolderEntry[]>;
    return found.data.map((entry) => entry.path);
  }

  async listDirectory(server: OpenCodeServer, path: string | undefined): Promise<OpenCodeDirectoryListing> {
    const query: Query = {};
    if (path !== undefined) {
      query['path'] = path;
    }
    const page = JSON.parse(await this.send(server, 'GET', withQuery('/api/fs/list', query))) as FolderPage;
    const base = path ?? page.location.directory;
    const folders = page.data.filter((entry) => entry.type === 'directory').map((entry) => {
      const name = entry.path.replace(/\/+$/, '');
      return name.startsWith('/') ? name : `${base.replace(/\/+$/, '')}/${name.split('/').pop() ?? name}`;
    });
    return new OpenCodeDirectoryListing(base, folders);
  }

  /** One retry layer. Only reads and repeatable writes are sent again, and only when no answer came. */
  private async send(server: OpenCodeServer, method: string, path: string, body?: Record<string, Object>,
    repeatable: boolean = method === 'GET', timeout: number = 20000): Promise<string> {
    for (let attempt = 0; ; attempt++) {
      try {
        return await this.sendOnce(server, method, path, body, timeout);
      } catch (error) {
        const failure = error as OpenCodeClientError;
        const transient = failure.statusCode === undefined || failure.statusCode >= 502;
        if (!repeatable || !transient || attempt >= RETRY_DELAYS.length) {
          throw failure;
        }
        await new Promise<void>((resolve) => {
          setTimeout(resolve, RETRY_DELAYS[attempt]);
        });
      }
    }
  }

  private async sendOnce(server: OpenCodeServer, method: string, path: string, body: Record<string, Object> | undefined,
    timeout: number): Promise<string> {
    const request = http.createHttp();
    const headers = requestHeaders(server);
    if (body !== undefined) {
      headers['Content-Type'] = 'application/json';
    }
    try {
      const response = await request.request(endpoint(server, path), {
        method: http.RequestMethod.GET,
        customMethod: method,
        header: headers,
        extraData: body === undefined ? undefined : JSON.stringify(body),
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 10000,
        readTimeout: timeout,
        maxRedirects: 0
      });
      const status = response.responseCode as number;
      if (status === 401) {
        throw new OpenCodeClientError('The server rejected these credentials.', 401);
      }
      if (status < 200 || status >= 300) {
        throw new OpenCodeClientError(LiveClient.reason(response.result as string, status), status);
      }
      return response.result as string;
    } catch (error) {
      const failure = error as Object;
      if (failure instanceof OpenCodeClientError) {
        throw failure as OpenCodeClientError;
      }
      throw new OpenCodeClientError('Couldn’t reach the OpenCode server');
    } finally {
      request.destroy();
    }
  }

  private static reason(text: string, status: number): string {
    try {
      const body = JSON.parse(text) as FailureBody;
      const message = body.data?.message ?? body.message;
      if (typeof message === 'string' && message !== '') {
        return message;
      }
    } catch (error) {
      // Not JSON: the status says enough.
    }
    return `The server returned HTTP ${status}.`;
  }
}
