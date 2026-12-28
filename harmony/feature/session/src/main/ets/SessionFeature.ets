// One session, or the draft of a new one. After `ios/OpenCode/Session/SessionFeature*.swift`: REST is
// authoritative, live events fill in until the next read, and what this phone sent stays on screen
// until the server shows it.
import { Attachment } from 'composer';
import { Effect, Reducer, Send, ServerID, t } from 'core';
import { MessageAttachment } from 'media';
import {
  AppClient,
  FormInfo,
  InboxItem,
  MessageInfo,
  ModelRef,
  OpenCodeClientError,
  OpenCodeServer,
  PermissionInfo,
  PromptFile,
  ServerEvent,
  SessionInfo
} from 'server';
import { LiveMessage, TranscriptModel } from 'transcript';

const FLUSH_MS = 60;
/** Stands for a compaction until the server names it. */
const COMPACTING = 'compacting';

/** What a failed message needs to go again. */
class Outgoing {
  text: string = '';
  files: PromptFile[] = [];
}

@ObservedV2
export class SessionState {
  readonly server: OpenCodeServer;
  /** `undefined` for a draft: its first send makes the session. */
  @Trace info: SessionInfo | undefined;
  /** Where a draft starts. */
  @Trace directory: string;
  @Trace projectName: string;
  messages: LiveMessage[] = [];
  transcript: TranscriptModel = new TranscriptModel();
  liveID: string = '';
  olderCursor: string | undefined = undefined;
  loadingOlder: boolean = false;
  flushing: boolean = false;
  outbox: Map<string, Outgoing> = new Map<string, Outgoing>();
  /** On their way when the person left, so how they fared was never heard. */
  stranded: string[] = [];
  @Trace loaded: boolean;
  @Trace loadError: string = '';
  @Trace working: boolean = false;
  @Trace stopping: boolean = false;
  @Trace draft: string = '';
  @Trace attachments: Attachment[] = [];
  @Trace model: ModelRef | undefined;
  @Trace permissions: PermissionInfo[] = [];
  @Trace forms: FormInfo[] = [];
  @Trace replying: boolean = false;
  @Trace requestError: string = '';

  constructor(server: OpenCodeServer, info: SessionInfo | undefined, directory: string, projectName: string) {
    this.server = server;
    this.info = info;
    this.directory = info?.location?.directory ?? directory;
    this.projectName = projectName;
    this.model = info?.model;
    this.loaded = info === undefined;
  }

  get title(): string {
    const title = (this.info?.title ?? '').trim();
    return title === '' || title.toLowerCase() === 'new session' ? t('New Session') : title;
  }

  /** The project's name to show; the server's home folder has none of its own. */
  get place(): string {
    return this.projectName === 'Home' ? t('Home') : this.projectName;
  }

  get canSend(): boolean {
    return this.draft.trim() !== '' || this.attachments.length > 0;
  }

  get hasRequest(): boolean {
    return this.permissions.length > 0 || this.forms.length > 0;
  }

  /** Back on screen after another session: what was in flight stopped answering. */
  resume(): void {
    this.flushing = false;
    this.loadingOlder = false;
    this.replying = false;
    this.stopping = false;
    this.requestError = '';
    this.stranded = this.messages.filter((message) => message.delivery === 'sending').map((message) => message.id);
    this.show();
  }

  show(): void {
    this.transcript.show(this.messages, this.working ? this.liveID : '', this.showsWorking);
  }

  /** While it runs and nothing on screen is moving: words arriving or a tool's own spinner say it already. */
  private get showsWorking(): boolean {
    if (!this.working || this.hasRequest || this.messages.some((message) => message.isCompacting)) {
      return false;
    }
    const last = this.messages.length > 0 ? this.messages[this.messages.length - 1] : undefined;
    if (last === undefined || last.id !== this.liveID || last.parts.length === 0) {
      return true;
    }
    const part = last.parts[last.parts.length - 1];
    return part.tool !== undefined ? part.tool.status === 'completed' || part.tool.status === 'error' : part.text === '';
  }
}

export abstract class SessionAction {
}

export class Opened extends SessionAction {
}

export class Loaded extends SessionAction {
  readonly messages: MessageInfo[];
  readonly next: string | undefined;
  readonly working: boolean;
  readonly inbox: InboxItem[];

  constructor(messages: MessageInfo[], next: string | undefined, working: boolean, inbox: InboxItem[]) {
    super();
    this.messages = messages;
    this.next = next;
    this.working = working;
    this.inbox = inbox;
  }
}

export class LoadFailed extends SessionAction {
  readonly message: string;

  constructor(message: string) {
    super();
    this.message = message;
  }
}

export class RequestsLoaded extends SessionAction {
  readonly permissions: PermissionInfo[];
  readonly forms: FormInfo[];

  constructor(permissions: PermissionInfo[], forms: FormInfo[]) {
    super();
    this.permissions = permissions;
    this.forms = forms;
  }
}

export class EventArrived extends SessionAction {
  readonly event: ServerEvent;

  constructor(event: ServerEvent) {
    super();
    this.event = event;
  }
}

export class Flushed extends SessionAction {
}

export class DraftChanged extends SessionAction {
  readonly text: string;

  constructor(text: string) {
    super();
    this.text = text;
  }
}

export class AttachmentAdded extends SessionAction {
  readonly attachment: Attachment;

  constructor(attachment: Attachment) {
    super();
    this.attachment = attachment;
  }
}

export class AttachmentRemoved extends SessionAction {
  readonly id: string;

  constructor(id: string) {
    super();
    this.id = id;
  }
}

export class SendTapped extends SessionAction {
}

export class RetrySendTapped extends SessionAction {
  readonly id: string;

  constructor(id: string) {
    super();
    this.id = id;
  }
}

export class Sent extends SessionAction {
  readonly id: string;
  readonly error: string;
  /** It will be listed under this ID; a command's own words are listed under another. */
  readonly isListed: boolean;

  constructor(id: string, error: string, isListed: boolean = false) {
    super();
    this.id = id;
    this.error = error;
    this.isListed = isListed;
  }
}

export class StopTapped extends SessionAction {
}

export class StopFailed extends SessionAction {
}

/** Shown from the tap: a server far away takes seconds to say it began. */
export class CompactAsked extends SessionAction {
}

export class CompactFailed extends SessionAction {
}

export class OlderWanted extends SessionAction {
}

export class OlderLoaded extends SessionAction {
  readonly messages: MessageInfo[];
  readonly next: string | undefined;

  constructor(messages: MessageInfo[], next: string | undefined) {
    super();
    this.messages = messages;
    this.next = next;
  }
}

export class ModelPicked extends SessionAction {
  readonly model: ModelRef;

  constructor(model: ModelRef) {
    super();
    this.model = model;
  }
}

/** `once`, `always` or `reject`. */
export class PermissionAnswered extends SessionAction {
  readonly decision: string;
  readonly message: string;

  constructor(decision: string, message: string = '') {
    super();
    this.decision = decision;
    this.message = message;
  }
}

export class FormAnswered extends SessionAction {
  readonly answer: Record<string, Object>;

  constructor(answer: Record<string, Object>) {
    super();
    this.answer = answer;
  }
}

export class FormDismissed extends SessionAction {
}

export class RequestSettled extends SessionAction {
  readonly id: string;
  readonly error: string;

  constructor(id: string, error: string) {
    super();
    this.id = id;
    this.error = error;
  }
}

/** A folder or project chosen for a draft. */
export class ProjectChosen extends SessionAction {
  readonly directory: string;
  readonly name: string;

  constructor(directory: string, name: string) {
    super();
    this.directory = directory;
    this.name = name;
  }
}

/** Delegate: the draft's first send made this session. */
export class Created extends SessionAction {
  readonly info: SessionInfo;

  constructor(info: SessionInfo) {
    super();
    this.info = info;
  }
}

function messageOf(error: Object): string {
  return (error as Error).message;
}

function wait(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(resolve, ms);
  });
}

export class SessionFeature implements Reducer<SessionState, SessionAction> {
  private client: AppClient;

  constructor(client: AppClient) {
    this.client = client;
  }

  reduce(state: SessionState, action: SessionAction): Effect<SessionAction> {
    if (action instanceof Opened) {
      return this.load(state);
    } else if (action instanceof Loaded) {
      this.merge(state, action as Loaded);
    } else if (action instanceof LoadFailed) {
      state.loadError = (action as LoadFailed).message;
    } else if (action instanceof RequestsLoaded) {
      const requests = action as RequestsLoaded;
      state.permissions = requests.permissions;
      state.forms = requests.forms;
      state.show();
    } else if (action instanceof EventArrived) {
      return this.heard(state, (action as EventArrived).event);
    } else if (action instanceof Flushed) {
      state.flushing = false;
      state.show();
    } else if (action instanceof DraftChanged) {
      state.draft = (action as DraftChanged).text;
    } else if (action instanceof AttachmentAdded) {
      state.attachments = state.attachments.concat([(action as AttachmentAdded).attachment]);
    } else if (action instanceof AttachmentRemoved) {
      const id = (action as AttachmentRemoved).id;
      state.attachments = state.attachments.filter((attachment) => attachment.id !== id);
    } else if (action instanceof SendTapped) {
      return this.send(state);
    } else if (action instanceof RetrySendTapped) {
      return this.deliver(state, (action as RetrySendTapped).id);
    } else if (action instanceof Sent) {
      const sent = action as Sent;
      const message = state.messages.find((candidate) => candidate.id === sent.id);
      if (message !== undefined) {
        message.delivery = sent.error === '' ? '' : 'failed';
        message.waiting = sent.isListed;
      }
      if (sent.error === '') {
        state.outbox.delete(sent.id);
      } else {
        state.working = false;
      }
      state.show();
    } else if (action instanceof StopTapped) {
      return this.stop(state);
    } else if (action instanceof StopFailed) {
      state.stopping = false;
    } else if (action instanceof CompactAsked) {
      if (!state.working) {
        state.working = true;
        this.compacting(state, COMPACTING);
      }
    } else if (action instanceof CompactFailed) {
      if (state.messages.some((message) => message.id === COMPACTING)) {
        state.messages = state.messages.filter((message) => message.id !== COMPACTING);
        state.working = false;
        state.show();
      }
    } else if (action instanceof OlderWanted) {
      return this.loadOlder(state);
    } else if (action instanceof OlderLoaded) {
      const older = action as OlderLoaded;
      state.loadingOlder = false;
      state.olderCursor = older.next;
      const known = new Set<string>(state.messages.map((message) => message.id));
      state.messages = older.messages.slice().reverse().filter((info) => !known.has(info.id))
        .map((info) => LiveMessage.from(info)).concat(state.messages);
      state.show();
    } else if (action instanceof ModelPicked) {
      return this.pickModel(state, (action as ModelPicked).model);
    } else if (action instanceof PermissionAnswered) {
      return this.answerPermission(state, action as PermissionAnswered);
    } else if (action instanceof FormAnswered) {
      return this.answerForm(state, (action as FormAnswered).answer);
    } else if (action instanceof FormDismissed) {
      return this.answerForm(state, undefined);
    } else if (action instanceof RequestSettled) {
      const settled = action as RequestSettled;
      state.replying = false;
      state.requestError = settled.error;
      if (settled.error === '') {
        state.permissions = state.permissions.filter((request) => request.id !== settled.id);
        state.forms = state.forms.filter((form) => form.id !== settled.id);
        state.show();
      }
    } else if (action instanceof ProjectChosen) {
      if (state.info === undefined) {
        state.directory = (action as ProjectChosen).directory;
        state.projectName = (action as ProjectChosen).name;
      }
    } else if (action instanceof Created) {
      state.info = (action as Created).info;
    }
    return Effect.none<SessionAction>();
  }

  // Reading.

  private load(state: SessionState): Effect<SessionAction> {
    const info = state.info;
    if (info === undefined) {
      return Effect.none<SessionAction>();
    }
    state.loadError = '';
    const server = state.server;
    const client = this.client;
    const messages = Effect.run<SessionAction>(async (send: Send<SessionAction>) => {
      try {
        const active = client.activeSessions(server);
        // Without it, waiting messages only show once they're reached.
        const inbox = client.inbox(server, info.id).catch((): InboxItem[] => []);
        const page = await client.messages(server, info.id);
        send(new Loaded(page.messages, page.next, (await active).includes(info.id), await inbox));
      } catch (error) {
        send(new LoadFailed(messageOf(error as Object)));
      }
    }).cancellable('load', true);
    return Effect.merge<SessionAction>([messages, this.loadRequests(state)]);
  }

  /** Requests are scoped to a folder; a subagent's belong to the session that started it. */
  private loadRequests(state: SessionState): Effect<SessionAction> {
    const info = state.info;
    if (info === undefined) {
      return Effect.none<SessionAction>();
    }
    const server = state.server;
    const client = this.client;
    const directory = state.directory;
    return Effect.run<SessionAction>(async (send: Send<SessionAction>) => {
      try {
        const permissions = client.permissions(server, directory);
        const forms = await client.forms(server, directory);
        const asked = await permissions;
        const family = new Map<string, boolean>();
        family.set(info.id, true);
        const others = asked.map((request) => request.sessionID).concat(forms.map((form) => form.sessionID));
        for (const id of others) {
          if (!family.has(id)) {
            family.set(id, false);
            family.set(id, (await client.session(server, id)).parentID === info.id);
          }
        }
        send(new RequestsLoaded(asked.filter((request) => family.get(request.sessionID) === true),
          forms.filter((form) => family.get(form.sessionID) === true)));
      } catch (error) {
        // The transcript's own read reports a server that can't be reached.
      }
    }).cancellable('requests', true);
  }

  private loadOlder(state: SessionState): Effect<SessionAction> {
    const info = state.info;
    const cursor = state.olderCursor;
    if (info === undefined || cursor === undefined || state.loadingOlder) {
      return Effect.none<SessionAction>();
    }
    state.loadingOlder = true;
    const server = state.server;
    const client = this.client;
    return Effect.run<SessionAction>(async (send: Send<SessionAction>) => {
      try {
        const page = await client.messages(server, info.id, cursor);
        send(new OlderLoaded(page.messages, page.next));
      } catch (error) {
        send(new OlderLoaded([], cursor));
      }
    }).cancellable('older', true);
  }

  private merge(state: SessionState, loaded: Loaded): void {
    const previous = new Map<string, LiveMessage>();
    state.messages.forEach((message) => previous.set(message.id, message));
    const newest = loaded.messages.slice().reverse().map((info) => {
      const message = LiveMessage.from(info);
      const live = previous.get(info.id);
      // Events can be ahead of this read: keep the longer telling of a reply still running.
      if (loaded.working && live !== undefined && info.id === state.liveID && live.parts.length >= message.parts.length) {
        const length = (parts: LiveMessage): number => parts.parts.reduce((sum, part) => sum + part.text.length, 0);
        return length(live) > length(message) ? live : message;
      }
      return message;
    });
    const ids = new Set<string>(newest.map((message) => message.id));
    // Pages above this one stay; what this phone sent and the server hasn't listed stays last.
    const first = newest.length > 0 ? state.messages.findIndex((message) => message.id === newest[0].id) : -1;
    const older = first > 0 ? state.messages.slice(0, first) : [];
    const waiting = loaded.inbox.filter((item) => item.type === 'user' && !ids.has(item.id));
    // A message just accepted may be in neither read.
    const pending = state.messages.filter((message) => !ids.has(message.id) && (message.delivery !== '' ||
      message.waiting && (loaded.working || waiting.some((item) => item.id === message.id))));
    waiting.filter((item) => !pending.some((message) => message.id === item.id)).forEach((item) => {
      const message = LiveMessage.from({ id: item.id, type: 'user', text: item.payload?.text, files: item.payload?.files });
      message.waiting = true;
      pending.push(message);
    });
    const compacts = newest.some((message) => message.isCompacting);
    const running = state.messages.filter((message) => loaded.working && !ids.has(message.id) &&
      (message.id === state.liveID || message.isCompacting && !compacts));
    pending.filter((message) => message.delivery === 'sending' && state.stranded.includes(message.id))
      .forEach((message) => {
        message.delivery = 'failed';
      });
    state.stranded = [];
    state.messages = older.concat(newest).concat(pending).concat(running);
    if (older.length === 0) {
      state.olderCursor = loaded.next;
    }
    state.working = loaded.working || pending.some((message) => message.delivery === 'sending');
    if (!state.working) {
      state.stopping = false;
      state.liveID = '';
    }
    state.loaded = true;
    state.loadError = '';
    state.show();
  }

  // Live.

  private compacting(state: SessionState, id: string): void {
    state.messages = state.messages.filter((message) => message.id !== COMPACTING && message.id !== id)
      .concat([LiveMessage.compacting(id)]);
    state.show();
  }

  private heard(state: SessionState, event: ServerEvent): Effect<SessionAction> {
    const type = event.type;
    if (type === 'permission.asked' || type === 'permission.replied' || type.startsWith('form.')) {
      return this.loadRequests(state);
    }
    if (state.info === undefined || event.sessionID !== state.info.id) {
      return Effect.none<SessionAction>();
    }
    if (type === 'session.execution.started' || type === 'session.step.started') {
      if (!state.working) {
        state.working = true;
        state.show();
      }
      return Effect.none<SessionAction>();
    }
    if (type === 'session.execution.succeeded' || type === 'session.execution.failed' ||
      type === 'session.execution.interrupted') {
      // A steer interrupts one step only to start the next.
      if (event.reason === 'superseded') {
        return Effect.none<SessionAction>();
      }
      state.working = false;
      state.stopping = false;
      return this.load(state);
    }
    const id = event.messageID;
    if (id !== undefined && (type.startsWith('session.text.') || type.startsWith('session.tool.'))) {
      let message = state.messages.find((candidate) => candidate.id === id);
      if (message === undefined) {
        message = new LiveMessage(id, 'assistant');
        state.messages = state.messages.concat([message]);
      }
      state.liveID = id;
      state.working = true;
      return message.apply(event) ? this.flushSoon(state) : Effect.none<SessionAction>();
    }
    if (type === 'session.compaction.delta') {
      return Effect.none<SessionAction>();
    }
    if (type === 'session.compaction.started') {
      state.working = true;
      this.compacting(state, event.inputID ?? COMPACTING);
      return this.load(state);
    }
    if (type === 'session.compaction.ended' || type === 'session.compaction.failed') {
      const running = state.messages.find((message) => message.isCompacting);
      if (running !== undefined) {
        running.status = type === 'session.compaction.ended' ? 'completed' : 'failed';
        running.summary = event.text ?? '';
        state.show();
      }
      return this.load(state);
    }
    if (type === 'session.step.ended' || type.startsWith('session.inbox.') ||
      type === 'session.synthetic' || type.startsWith('session.revert.') || type === 'session.message.content.updated') {
      return this.load(state);
    }
    return Effect.none<SessionAction>();
  }

  /** Words arrive many times a second; rows are rebuilt at most every 60 ms. */
  private flushSoon(state: SessionState): Effect<SessionAction> {
    if (state.flushing) {
      return Effect.none<SessionAction>();
    }
    state.flushing = true;
    return Effect.run<SessionAction>(async (send: Send<SessionAction>) => {
      await wait(FLUSH_MS);
      send(new Flushed());
    });
  }

  // Sending.

  private send(state: SessionState): Effect<SessionAction> {
    if (!state.canSend) {
      return Effect.none<SessionAction>();
    }
    const outgoing = new Outgoing();
    outgoing.text = state.draft.trim();
    outgoing.files = state.attachments.map((attachment): PromptFile => {
      return { uri: attachment.uri, name: attachment.name };
    });
    const message = new LiveMessage(ServerID.message(), 'user');
    message.text = outgoing.text;
    message.files = state.attachments.map((attachment, index) =>
    MessageAttachment.fromUri(`${message.id}:${index}`, attachment.name, attachment.uri));
    state.outbox.set(message.id, outgoing);
    state.messages = state.messages.concat([message]);
    state.draft = '';
    state.attachments = [];
    return this.deliver(state, message.id);
  }

  private deliver(state: SessionState, id: string): Effect<SessionAction> {
    const outgoing = state.outbox.get(id);
    const message = state.messages.find((candidate) => candidate.id === id);
    if (outgoing === undefined || message === undefined) {
      return Effect.none<SessionAction>();
    }
    message.delivery = 'sending';
    const steers = state.working;
    state.working = true;
    state.show();
    const server = state.server;
    const client = this.client;
    const existing = state.info;
    const directory = state.directory;
    const model = state.model;
    const newID = ServerID.session();
    return Effect.run<SessionAction>(async (send: Send<SessionAction>) => {
      try {
        let info = existing;
        if (info === undefined) {
          info = await client.createSession(server, newID, directory);
          if (model !== undefined) {
            await client.setModel(server, info.id, model);
          }
          send(new Created(info));
        }
        const command = /^\/([\w:.-]+)(?:\s+([\s\S]*))?$/.exec(outgoing.text);
        if (command !== null && outgoing.files.length === 0 &&
          (await client.commands(server, directory)).some((known) => known.name === command[1])) {
          await client.runCommand(server, info.id, command[1], command[2] ?? '');
          send(new Sent(id, ''));
        } else {
          await client.sendPrompt(server, info.id, id, outgoing.text, outgoing.files, steers ? 'steer' : undefined);
          send(new Sent(id, '', true));
        }
      } catch (error) {
        send(new Sent(id, messageOf(error as Object)));
      }
    });
  }

  private stop(state: SessionState): Effect<SessionAction> {
    const info = state.info;
    if (info === undefined || !state.working || state.stopping) {
      return Effect.none<SessionAction>();
    }
    state.stopping = true;
    const server = state.server;
    const client = this.client;
    return Effect.run<SessionAction>(async (send: Send<SessionAction>) => {
      try {
        await client.interrupt(server, info.id);
      } catch (error) {
        send(new StopFailed());
      }
    });
  }

  private pickModel(state: SessionState, model: ModelRef): Effect<SessionAction> {
    state.model = model;
    const info = state.info;
    if (info === undefined) {
      return Effect.none<SessionAction>();
    }
    const server = state.server;
    const client = this.client;
    return Effect.run<SessionAction>(async () => {
      try {
        await client.setModel(server, info.id, model);
      } catch (error) {
        // The next read shows the model the session really has.
      }
    }).cancellable('model', true);
  }

  // Answering.

  private answerPermission(state: SessionState, answered: PermissionAnswered): Effect<SessionAction> {
    if (state.permissions.length === 0 || state.replying) {
      return Effect.none<SessionAction>();
    }
    const request = state.permissions[0];
    const server = state.server;
    const client = this.client;
    return this.settle(state, request.id, () =>
    client.replyPermission(server, request, answered.decision, answered.message));
  }

  private answerForm(state: SessionState, answer: Record<string, Object> | undefined): Effect<SessionAction> {
    if (state.forms.length === 0 || state.replying) {
      return Effect.none<SessionAction>();
    }
    const form = state.forms[0];
    const server = state.server;
    const client = this.client;
    return this.settle(state, form.id, () =>
    answer === undefined ? client.cancelForm(server, form) : client.replyForm(server, form, answer));
  }

  private settle(state: SessionState, id: string, reply: () => Promise<void>): Effect<SessionAction> {
    state.replying = true;
    state.requestError = '';
    return Effect.run<SessionAction>(async (send: Send<SessionAction>) => {
      try {
        await reply();
        send(new RequestSettled(id, ''));
      } catch (error) {
        const failure = error as OpenCodeClientError;
        // Gone means someone else answered it.
        send(new RequestSettled(id, failure.statusCode === 404 ? '' : failure.message));
      }
    });
  }
}
