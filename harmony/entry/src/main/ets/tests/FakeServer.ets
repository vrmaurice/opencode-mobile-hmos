// A server in memory: it answers what a test set up and records what the app asked for.
import {
  AppClient,
  CommandInfo,
  FormInfo,
  InboxItem,
  MessageInfo,
  MessagePageInfo,
  ModelInfo,
  ModelRef,
  OpenCodeClientError,
  OpenCodeDirectoryListing,
  OpenCodeServer,
  PairingLink,
  PermissionInfo,
  ProjectInfo,
  PromptFile,
  SessionInfo,
  SessionPageInfo
} from 'server';

export class FakeServer implements AppClient {
  /** Every request, as `verb detail`. */
  readonly calls: string[] = [];
  list: SessionInfo[] = [];
  archivedList: SessionInfo[] = [];
  /** Newest first, by session. */
  readonly history: Map<string, MessageInfo[]> = new Map<string, MessageInfo[]>();
  readonly others: Map<string, SessionInfo> = new Map<string, SessionInfo>();
  active: string[] = [];
  waiting: InboxItem[] = [];
  asked: PermissionInfo[] = [];
  /** Requests whose next call fails with this. */
  readonly failures: Map<string, OpenCodeClientError> = new Map<string, OpenCodeClientError>();
  /** Reads of messages wait for this when set. */
  gate: Promise<void> | undefined = undefined;

  private async record(name: string, detail: string = ''): Promise<void> {
    this.calls.push(detail === '' ? name : `${name} ${detail}`);
    const failure = this.failures.get(name);
    if (failure !== undefined) {
      this.failures.delete(name);
      throw failure;
    }
  }

  async redeem(link: PairingLink): Promise<OpenCodeServer> {
    await this.record('redeem');
    return new OpenCodeServer(link.origin, 'opencode', 'token-1', link.name ?? 'Lab');
  }

  async hostname(_server: OpenCodeServer): Promise<string> {
    await this.record('hostname');
    return 'olive-box.local';
  }

  async projects(_server: OpenCodeServer): Promise<ProjectInfo[]> {
    return [{ id: 'p1', canonical: '/code/one', name: 'one' }];
  }

  async sessions(_server: OpenCodeServer, search: string, archived: boolean): Promise<SessionPageInfo> {
    await this.record('sessions', search);
    return { sessions: archived ? this.archivedList : this.list, next: undefined };
  }

  async session(_server: OpenCodeServer, sessionID: string): Promise<SessionInfo> {
    return this.others.get(sessionID) ?? { id: sessionID };
  }

  async activeSessions(_server: OpenCodeServer): Promise<string[]> {
    return this.active;
  }

  async messages(_server: OpenCodeServer, sessionID: string): Promise<MessagePageInfo> {
    await this.record('messages', sessionID);
    if (this.gate !== undefined) {
      await this.gate;
    }
    return { messages: this.history.get(sessionID) ?? [], next: undefined };
  }

  async inbox(): Promise<InboxItem[]> {
    return this.waiting;
  }

  async createSession(_server: OpenCodeServer, id: string, directory: string): Promise<SessionInfo> {
    await this.record('create', directory);
    return { id: id, title: '', location: { directory: directory } };
  }

  async sendPrompt(_server: OpenCodeServer, _sessionID: string, messageID: string, text: string, files: PromptFile[],
    delivery: string | undefined): Promise<void> {
    await this.record('prompt', `${messageID}|${text}|${files.length}|${delivery ?? ''}`);
  }

  async interrupt(_server: OpenCodeServer, sessionID: string): Promise<void> {
    await this.record('interrupt', sessionID);
  }

  async rename(_server: OpenCodeServer, sessionID: string, title: string): Promise<void> {
    await this.record('rename', `${sessionID} ${title}`);
  }

  async setArchived(_server: OpenCodeServer, sessionID: string, archived: boolean): Promise<void> {
    await this.record('archive', `${sessionID} ${archived}`);
  }

  async deleteSession(_server: OpenCodeServer, sessionID: string): Promise<void> {
    await this.record('delete', sessionID);
  }

  async compact(_server: OpenCodeServer, sessionID: string): Promise<void> {
    await this.record('compact', sessionID);
  }

  async fork(_server: OpenCodeServer, sessionID: string): Promise<SessionInfo> {
    await this.record('fork', sessionID);
    return { id: `${sessionID}-fork` };
  }

  async markViewed(_server: OpenCodeServer, sessionID: string, idle: number): Promise<void> {
    await this.record('viewed', `${sessionID} ${idle}`);
  }

  async models(_server: OpenCodeServer, directory: string): Promise<ModelInfo[]> {
    await this.record('models', directory);
    return [];
  }

  async defaultModel(_server: OpenCodeServer, _directory: string): Promise<ModelInfo | undefined> {
    return undefined;
  }

  async setModel(_server: OpenCodeServer, sessionID: string, model: ModelRef): Promise<void> {
    await this.record('model', `${sessionID} ${model.id}`);
  }

  async permissions(_server: OpenCodeServer, _directory: string): Promise<PermissionInfo[]> {
    return this.asked;
  }

  async forms(_server: OpenCodeServer, _directory: string): Promise<FormInfo[]> {
    return [];
  }

  async replyPermission(_server: OpenCodeServer, request: PermissionInfo, decision: string): Promise<void> {
    await this.record('decide', `${request.id} ${decision}`);
  }

  async replyForm(_server: OpenCodeServer, form: FormInfo): Promise<void> {
    await this.record('answer', form.id);
  }

  async cancelForm(_server: OpenCodeServer, form: FormInfo): Promise<void> {
    await this.record('dismiss', form.id);
  }

  async commands(_server: OpenCodeServer, _directory: string): Promise<CommandInfo[]> {
    return [{ name: 'review' }];
  }

  async runCommand(_server: OpenCodeServer, _sessionID: string, command: string, argumentText: string): Promise<void> {
    await this.record('command', `${command} ${argumentText}`);
  }

  async findFiles(): Promise<string[]> {
    return [];
  }

  async listDirectory(_server: OpenCodeServer, path: string | undefined): Promise<OpenCodeDirectoryListing> {
    return new OpenCodeDirectoryListing(path ?? '/', []);
  }
}
