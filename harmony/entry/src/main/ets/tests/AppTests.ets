// The app's own logic over a fake server: sessions, home, saved servers and transcript rows.
import { language, MemoryStore, Store, t, translations } from 'core';
import { MessageAttachment } from 'media';
import {
  ArchiveTapped,
  CompactTapped,
  Connection,
  HomeAction,
  HomeFeature,
  HomeState,
  InSession,
  NewSessionTapped,
  PinToggled,
  SessionChosen,
  Started,
  StreamHeard
} from 'drawer';
import { MessageFailure, OpenCodeClientError, OpenCodeServer, ServerEvent, SessionInfo } from 'server';
import {
  CompactAsked,
  DraftChanged,
  EventArrived,
  Opened,
  PermissionAnswered,
  ProjectChosen,
  RetrySendTapped,
  SendTapped,
  SessionAction,
  SessionFeature,
  SessionState
} from 'session';
import { ConnectionCancelled, ConnectTapped, Restored, ServerChosen, ServersAction, ServersFeature, ServersState } from 'settings';
import { LiveMessage, TranscriptModel } from 'transcript';
import { assertEqual, Suite } from '../spikes/store/TestKit';
import { FakeServer } from './FakeServer';

const server = new OpenCodeServer('http://localhost:9');

/** Waits for effects, up to half a second. */
async function until(done: () => boolean, what: string): Promise<void> {
  for (let i = 0; i < 100; i++) {
    if (done()) {
      return;
    }
    await pause(5);
  }
  throw new Error(`never happened: ${what}`);
}

function pause(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(resolve, ms);
  });
}

function info(id: string): SessionInfo {
  return { id: id, title: id, projectID: 'p1', location: { directory: '/code/one' } };
}

class SessionUnderTest {
  readonly fake: FakeServer = new FakeServer();
  readonly state: SessionState;
  readonly store: Store<SessionState, SessionAction>;

  constructor(existing: boolean = true) {
    this.state = new SessionState(server, existing ? info('s1') : undefined, '/code/one', 'one');
    this.store = new Store<SessionState, SessionAction>(this.state, new SessionFeature(this.fake), () => {
    });
  }

  send(text: string): void {
    this.store.send(new DraftChanged(text));
    this.store.send(new SendTapped());
  }

  hear(type: string, messageID?: string, delta?: string): void {
    this.store.send(new EventArrived(new ServerEvent(type, 's1', messageID, 0, delta)));
  }

  prompts(): string[] {
    return this.fake.calls.filter((call) => call.startsWith('prompt'));
  }
}

class HomeUnderTest {
  readonly fake: FakeServer = new FakeServer();
  readonly state: HomeState = new HomeState(server);
  readonly settings: MemoryStore = new MemoryStore();
  readonly store: Store<HomeState, HomeAction>;

  constructor() {
    this.fake.list = [info('s1'), info('s2')];
    this.store = new Store<HomeState, HomeAction>(this.state,
      new HomeFeature(this.fake, this.settings, () => () => {
      }), () => {
      });
  }

  async connect(): Promise<void> {
    this.store.send(new Started());
    this.store.send(new StreamHeard(new ServerEvent('server.connected')));
    await until(() => this.state.loaded && this.state.session !== undefined, 'home loads');
  }
}

export function appSuite(): Suite {
  const suite = new Suite();

  suite.it('sendingShowsTheMessageAtOnceAndClearsTheDraft', async () => {
    const test = new SessionUnderTest();
    test.send('  Hello  ');
    assertEqual([test.state.draft, test.state.messages[0].text, test.state.messages[0].delivery],
      ['', 'Hello', 'sending']);
    await until(() => test.state.messages[0].delivery === '', 'it is delivered');
    assertEqual(test.prompts(), [`prompt ${test.state.messages[0].id}|Hello|0|`]);
  });

  suite.it('aFailedSendGoesAgainWithTheSameID', async () => {
    const test = new SessionUnderTest();
    test.fake.failures.set('prompt', new OpenCodeClientError('Offline'));
    test.send('Hello');
    await until(() => test.state.messages[0].delivery === 'failed', 'the send fails');
    assertEqual(test.state.working, false);
    test.store.send(new RetrySendTapped(test.state.messages[0].id));
    await until(() => test.state.messages[0].delivery === '', 'the retry arrives');
    // The server admits an ID once, so the same one can't make two messages.
    assertEqual(test.prompts()[0], test.prompts()[1]);
  });

  suite.it('theFirstSendCreatesTheSessionInTheDraftsFolder', async () => {
    const test = new SessionUnderTest(false);
    test.send('Hello');
    await until(() => test.prompts().length === 1, 'the prompt is sent');
    assertEqual(test.fake.calls[0], 'create /code/one');
    assertEqual(test.state.info?.id?.startsWith('ses_'), true);
  });

  suite.it('sendingWhileWorkingSteers', async () => {
    const test = new SessionUnderTest();
    test.hear('session.execution.started');
    test.send('Also this');
    await until(() => test.prompts().length === 1, 'the prompt is sent');
    assertEqual(test.prompts()[0].endsWith('|steer'), true);
  });

  suite.it('aKnownSlashCommandRunsAndOtherSlashesAreText', async () => {
    const test = new SessionUnderTest();
    test.send('/review the diff');
    await until(() => test.fake.calls.includes('command review the diff'), 'the command runs');
    test.send('/tmp is full');
    await until(() => test.prompts().length === 1, 'the text is sent');
  });

  suite.it('streamedWordsBecomeTheReply', async () => {
    const test = new SessionUnderTest();
    test.hear('session.text.started', 'm1');
    test.hear('session.text.delta', 'm1', 'Hello ');
    test.hear('session.text.delta', 'm1', 'there');
    await until(() => test.state.transcript.row('m1:0:0')?.block?.text?.text === 'Hello there', 'the row shows it');
    assertEqual(test.state.working, true);
  });

  suite.it('aReadBehindTheStreamKeepsTheLongerReply', async () => {
    const test = new SessionUnderTest();
    test.hear('session.text.delta', 'm1', 'Hello there');
    test.fake.active = ['s1'];
    test.fake.history.set('s1', [{ id: 'm1', type: 'assistant', content: [{ type: 'text', text: 'Hello' }] }]);
    test.store.send(new Opened());
    await until(() => test.state.loaded, 'the read lands');
    assertEqual(test.state.messages[0].parts[0].text, 'Hello there');
  });

  suite.it('whatThisPhoneSentStaysUntilTheServerListsIt', async () => {
    const test = new SessionUnderTest();
    test.fake.failures.set('prompt', new OpenCodeClientError('Offline'));
    test.send('Hello');
    await until(() => test.state.messages[0].delivery === 'failed', 'the send fails');
    test.fake.history.set('s1', [{ id: 'm0', type: 'user', text: 'Before' }]);
    test.store.send(new Opened());
    await until(() => test.state.loaded, 'the read lands');
    assertEqual(test.state.messages.map((message) => message.text), ['Before', 'Hello']);
  });

  suite.it('aMessageSentMidRunStaysUntilTheAgentReachesIt', async () => {
    const test = new SessionUnderTest();
    test.fake.active = ['s1'];
    test.fake.history.set('s1', [{ id: 'm0', type: 'user', text: 'Before' }]);
    test.hear('session.execution.started');
    test.send('Also this');
    const id = test.state.messages[0].id;
    await until(() => test.state.messages[0].waiting, 'the server has it');
    test.fake.waiting = [{ id: id, type: 'user', payload: { text: 'Also this' } },
      { id: 'mOther', type: 'user', payload: { text: 'From the computer' } }];
    test.store.send(new Opened());
    await until(() => test.state.messages.length === 3, 'the read lands');
    assertEqual(test.state.messages.map((message) => message.text), ['Before', 'Also this', 'From the computer']);
    test.fake.waiting = [];
    test.fake.active = [];
    test.fake.history.set('s1', [{ id: id, type: 'user', text: 'Also this' }, { id: 'm0', type: 'user', text: 'Before' }]);
    test.store.send(new Opened());
    await until(() => test.state.messages.length === 2, 'the agent reached it');
    assertEqual(test.state.messages[1].waiting, false);
  });

  suite.it('aSubagentsPermissionShowsAndAStrangersDoesNot', async () => {
    const test = new SessionUnderTest();
    test.fake.asked = [{ id: 'p1', sessionID: 'child', action: 'shell', resources: ['ls'] },
      { id: 'p2', sessionID: 'other', action: 'shell', resources: ['rm'] }];
    test.fake.others.set('child', { id: 'child', parentID: 's1' });
    test.store.send(new Opened());
    await until(() => test.state.permissions.length > 0, 'the request shows');
    assertEqual(test.state.permissions.map((request) => request.id), ['p1']);
  });

  suite.it('aRequestAnsweredElsewhereGoesAwayAndAFailureStays', async () => {
    const test = new SessionUnderTest();
    test.state.permissions = [{ id: 'p1', sessionID: 's1', action: 'shell', resources: ['ls'] }];
    test.fake.failures.set('decide', new OpenCodeClientError('Offline'));
    test.store.send(new PermissionAnswered('once'));
    await until(() => test.state.requestError === 'Offline', 'the failure shows');
    assertEqual(test.state.permissions.length, 1);
    test.fake.failures.set('decide', new OpenCodeClientError('Gone', 404));
    test.store.send(new PermissionAnswered('once'));
    await until(() => test.state.permissions.length === 0, 'the request goes');
    assertEqual(test.state.requestError, '');
  });

  suite.it('connectingOpensTheNewestSession', async () => {
    const test = new HomeUnderTest();
    await test.connect();
    assertEqual(test.state.connection, Connection.Connected);
    assertEqual(test.state.session?.info?.id, 's1');
  });

  suite.it('switchingSessionsDropsTheLastOnesReplies', async () => {
    const test = new HomeUnderTest();
    test.fake.history.set('s1', [{ id: 'm1', type: 'user', text: 'From one' }]);
    let release: () => void = () => {
    };
    test.fake.gate = new Promise<void>((resolve) => {
      release = resolve;
    });
    await test.connect();
    test.store.send(new SessionChosen(info('s2')));
    release();
    await until(() => test.state.session?.loaded === true, 'the second session loads');
    await pause(20);
    assertEqual(test.state.session?.info?.id, 's2');
    assertEqual(test.state.session?.messages.length, 0);
  });

  suite.it('archivingTheOpenSessionOpensTheNext', async () => {
    const test = new HomeUnderTest();
    await test.connect();
    test.store.send(new ArchiveTapped('s1', true));
    assertEqual(test.state.session?.info?.id, 's2');
    await until(() => test.fake.calls.includes('archive s1 true'), 'the server is told');
  });

  suite.it('aRefusedArchiveSaysSoAndTheSessionComesBack', async () => {
    const test = new HomeUnderTest();
    await test.connect();
    test.fake.failures.set('archive', new OpenCodeClientError('Update OpenCode'));
    test.store.send(new ArchiveTapped('s1', true));
    await until(() => test.state.error === 'Update OpenCode', 'the refusal shows');
    await until(() => test.state.sessions.some((session) => session.id === 's1'), 'the session comes back');
  });

  suite.it('aRunThatEndsOnScreenIsRead', async () => {
    const test = new HomeUnderTest();
    await test.connect();
    const finished = info('s1');
    finished.time = { idle: 7, viewed: 3 };
    test.fake.list = [finished, info('s2')];
    test.store.send(new StreamHeard(new ServerEvent('session.execution.succeeded', 's1')));
    await until(() => test.fake.calls.includes('viewed s1 7'), 'the server is told');
  });

  suite.it('modelsAreTheOnesOfTheOpenFolder', async () => {
    const test = new HomeUnderTest();
    await test.connect();
    await until(() => test.fake.calls.includes('models /code/one'), 'the first folder is asked');
    test.store.send(new NewSessionTapped());
    test.store.send(new InSession(new ProjectChosen('/code/two', 'two')));
    await until(() => test.fake.calls.includes('models /code/two'), 'the new folder is asked');
  });

  suite.it('pinsAreKept', async () => {
    const test = new HomeUnderTest();
    await test.connect();
    test.store.send(new PinToggled('s2'));
    assertEqual(test.state.pinnedSessions.map((session) => session.id), ['s2']);
    assertEqual(test.settings.read('pinned:http://localhost:9'), '["s2"]');
  });

  suite.it('aPairedServersTokenIsKeptOnlyAsASecret', async () => {
    const settings = new MemoryStore();
    const secrets = new MemoryStore();
    const state = new ServersState();
    const store = new Store<ServersState, ServersAction>(state,
      new ServersFeature(new FakeServer(), settings, secrets), () => {
      });
    store.send(new ConnectTapped('http://192.168.1.5:4096/auth/connect/abc'));
    await until(() => state.current !== undefined, 'it pairs');
    assertEqual(secrets.read('http://192.168.1.5:4096'), 'token-1');
    assertEqual(Array.from(settings.values.values()).some((value) => value.includes('token-1')), false);
    // The next launch finds it again.
    const next = new ServersState();
    new Store<ServersState, ServersAction>(next, new ServersFeature(new FakeServer(), settings, secrets), () => {
    }).send(new Restored());
    assertEqual([next.current?.name, next.current?.password], ['Lab', 'token-1']);
  });

  suite.it('aCancelledConnectionStaysCancelledUntilAServerIsChosen', async () => {
    const url = 'https://abc.opentunnel.xyz';
    const settings = new MemoryStore();
    const secrets = new MemoryStore();
    settings.write('servers', `[{"url":"${url}","username":"opencode"}]`);
    settings.write('currentServer', url);
    secrets.write(url, 'token-1');
    const launched = (state: ServersState): Store<ServersState, ServersAction> => {
      const store = new Store<ServersState, ServersAction>(state,
        new ServersFeature(new FakeServer(), settings, secrets), () => {
        });
      store.send(new Restored());
      return store;
    };
    const first = new ServersState();
    launched(first).send(new ConnectionCancelled());
    // Its name still arrives, and must not bring the connection back.
    await until(() => first.servers[0].name === 'Olive Box', 'it is named');
    assertEqual(first.current, undefined);
    const next = new ServersState();
    const store = launched(next);
    assertEqual([next.current?.url, next.servers.length], [undefined, 1]);
    store.send(new ServerChosen(url));
    assertEqual(next.current?.password, 'token-1');
    assertEqual(settings.read('currentServer'), url);
  });

  suite.it('aServerIsCalledWhatTheComputerIsCalled', async () => {
    const settings = new MemoryStore();
    settings.write('servers', '[{"url":"https://abc.opentunnel.xyz","username":"opencode"}]');
    settings.write('currentServer', 'https://abc.opentunnel.xyz');
    const state = new ServersState();
    new Store<ServersState, ServersAction>(state, new ServersFeature(new FakeServer(), settings, new MemoryStore()),
      () => {
      }).send(new Restored());
    assertEqual(ServersFeature.label(state.servers[0]), 'OpenCode Server');
    await until(() => state.current?.name === 'Olive Box', 'it is named');
    assertEqual(settings.read('servers')?.includes('Olive Box'), true);
    assertEqual(['192.168.1.5', 'ip-10-0-0-5', 'localhost', ''].map((name) => ServersFeature.displayName(name)),
      [undefined, undefined, undefined, undefined]);
  });

  suite.it('typedAddressesGetTheRightScheme', async () => {
    assertEqual(ServersFeature.address('192.168.1.5:4096'), 'http://192.168.1.5:4096');
    assertEqual(ServersFeature.address('box.example.com'), 'https://box.example.com');
    assertEqual(ServersFeature.address('http://box.local:4096/'), 'http://box.local:4096');
    assertEqual(ServersFeature.address('not an address'), undefined);
    assertEqual(ServersFeature.address('ftp://box'), undefined);
  });

  suite.it('rowsKeepTheirIdentityWhileAReplyGrows', async () => {
    const model = new TranscriptModel();
    const reply = LiveMessage.from({ id: 'm1', type: 'assistant', content: [{ type: 'text', text: 'One.\n\nTw' }] });
    model.show([reply], 'm1', false);
    const first = model.row('m1:0:0');
    reply.parts[0].text = 'One.\n\nTwo.\n\nThree.';
    model.show([reply], 'm1', false);
    assertEqual(model.rowIDs(), ['m1:0:0', 'm1:0:1', 'm1:0:2']);
    assertEqual(model.row('m1:0:0') === first, true);
    assertEqual(model.row('m1:0:1')?.block?.text?.text, 'Two.');
  });

  suite.it('chineseKeepsEveryBlank', async () => {
    const blanks = (words: string): string => (words.match(/\{\d\}/g) ?? []).sort().join('');
    const words = translations();
    assertEqual(Object.keys(words).filter((english) => words[english] === '' ||
      blanks(words[english]) !== blanks(english)), []);
  });

  suite.it('wordsFollowTheLanguage', async () => {
    assertEqual([t('Used {0} tools', 3), t('The server returned HTTP 502.')],
      ['Used 3 tools', 'The server returned HTTP 502.']);
    language.follow('zh-Hans-CN');
    const chinese = [t('Used {0} tools', 3), t('The server returned HTTP 502.'), t('Not translated'), t('Remove {0}', 'a {1}')];
    language.follow('en-US');
    assertEqual(chinese, ['已使用 3 个工具', '服务器返回了 HTTP 502。', 'Not translated', '移除 a {1}']);
    assertEqual(t('Cancel'), 'Cancel');
  });

  suite.it('onlyRowsThatJoinTheEndArrive', async () => {
    const message = (id: string): LiveMessage => LiveMessage.from({ id: id, type: 'user', text: id });
    const model = new TranscriptModel();
    model.show([message('m2')], '', false);
    assertEqual(model.row('m2')?.takeArrival(), false);
    model.show([message('m2'), message('m3')], '', true);
    assertEqual([model.row('m3')?.takeArrival(), model.row('working')?.takeArrival()], [true, true]);
    // Scrolled away and back, it is just there.
    assertEqual(model.row('m3')?.takeArrival(), false);
    // An older page, above.
    model.show([message('m1'), message('m2'), message('m3')], '', true);
    assertEqual(model.row('m1')?.takeArrival(), false);
  });

  suite.it('aFailedRunSaysSoOnce', async () => {
    const model = new TranscriptModel();
    const failed: MessageFailure = { type: 'provider.quota', message: 'Limit reached: {"error":1}' };
    const run = (id: string): LiveMessage[] => [
      LiveMessage.from({ id: `${id}u`, type: 'user', text: 'Go' }),
      LiveMessage.from({ id: `${id}a`, type: 'assistant', content: [], error: failed }),
      LiveMessage.from({ id: `${id}i`, type: 'idle', outcome: 'failed', error: failed })
    ];
    model.show(run('1').concat(run('2')), '', false);
    assertEqual(model.rowIDs(), ['1u', '1a:failure', '2u', '2a:failure']);
    assertEqual(model.row('1a:failure')?.text, 'Limit reached');
  });

  suite.it('aRunThatFailsBeforeAnyReplySaysSo', async () => {
    const model = new TranscriptModel();
    model.show([LiveMessage.from({ id: 'i', type: 'idle', outcome: 'failed', error: { message: 'No model' } })], '',
      false);
    assertEqual(model.rowIDs(), ['i:failure']);
  });

  suite.it('aStoppedReplyIsNotAFailure', async () => {
    const model = new TranscriptModel();
    model.show([
      LiveMessage.from({
        id: 'a', type: 'assistant', content: [{ type: 'text', text: 'One' }],
        error: { type: 'aborted', message: 'Step interrupted' }
      }),
      LiveMessage.from({ id: 'i', type: 'idle', outcome: 'interrupted' })
    ], '', false);
    assertEqual(model.rowIDs(), ['a:0:0', 'a:stopped']);
    assertEqual(model.row('a:stopped')?.text, 'Interrupted');
  });

  suite.it('aStoppedOrDeniedToolIsNotAFailure', async () => {
    const stopped = (type: string): boolean | undefined => LiveMessage.from({
      id: 'a', type: 'assistant', content: [{
        type: 'tool', id: 't', name: 'edit', state: { status: 'error', error: { type: type, message: 'No' } }
      }]
    }).parts[0].tool?.stopped;
    assertEqual([stopped('aborted'), stopped('permission.rejected'), stopped('tool.execution')], [true, true, false]);
  });

  suite.it('aCompactionShowsFromTheTapToTheSummary', async () => {
    const test = new SessionUnderTest();
    test.store.send(new CompactAsked());
    // Its own row says it, so no Working row beneath.
    assertEqual(test.state.transcript.rowIDs(), ['compacting']);
    test.fake.active = ['s1'];
    test.fake.history.set('s1', [{ id: 'c1', type: 'compaction', status: 'running' }]);
    test.hear('session.compaction.started');
    await until(() => test.state.loaded, 'the read lands');
    assertEqual(test.state.transcript.rowIDs(), ['compacting']);
    test.fake.active = [];
    test.fake.history.set('s1', [{ id: 'c1', type: 'compaction', status: 'completed', summary: '## Goal' }]);
    test.hear('session.compaction.ended');
    await until(() => test.state.transcript.row('c1')?.summary === '## Goal', 'the summary shows');
    assertEqual([test.state.transcript.row('c1')?.status, test.state.working], ['completed', false]);
  });

  suite.it('aRefusedCompactionGoesAway', async () => {
    const test = new HomeUnderTest();
    await test.connect();
    await until(() => test.state.session?.loaded === true, 'the session loads');
    test.fake.failures.set('compact', new OpenCodeClientError('Offline'));
    test.store.send(new CompactTapped());
    assertEqual(test.state.session?.transcript.rowIDs(), ['compacting']);
    await until(() => test.state.error === 'Offline', 'the failure shows');
    assertEqual([test.state.session?.transcript.count, test.state.session?.working], [0, false]);
  });

  suite.it('aSessionLeftOpensAgainAtOnceAndHeardWhatItMissed', async () => {
    const test = new HomeUnderTest();
    test.fake.history.set('s1', [{ id: 'm1', type: 'user', text: 'From one' }]);
    await test.connect();
    await until(() => test.state.session?.loaded === true, 'the first session loads');
    const first = test.state.session;
    test.store.send(new InSession(new DraftChanged('Half a thought')));
    test.store.send(new SessionChosen(info('s2')));
    test.store.send(new StreamHeard(new ServerEvent('session.text.delta', 's1', 'm2', 0, 'Meanwhile')));
    // The server never answers again: what shows is what was kept.
    test.fake.gate = new Promise<void>(() => {
    });
    test.store.send(new SessionChosen(info('s1')));
    assertEqual([test.state.session === first, test.state.session?.draft, test.state.session?.loaded],
      [true, 'Half a thought', true]);
    assertEqual(test.state.session?.transcript.rowIDs(), ['m1', 'm2:0:0']);
  });

  suite.it('aMessageLeftOnItsWayAsksToGoAgainUnlessItArrived', async () => {
    const test = new SessionUnderTest();
    test.state.messages = ['m1', 'm2'].map((id) => {
      const message = new LiveMessage(id, 'user');
      message.delivery = 'sending';
      return message;
    });
    test.state.resume();
    test.fake.history.set('s1', [{ id: 'm1', type: 'user', text: 'Arrived' }]);
    test.store.send(new Opened());
    await until(() => test.state.loaded, 'the read lands');
    assertEqual(test.state.messages.map((message) => message.delivery), ['', 'failed']);
    assertEqual(test.state.working, false);
  });

  suite.it('attachmentsKnowWhatTheyAre', async () => {
    const photo = MessageAttachment.fromUri('a', 'Photo.jpg', 'data:image/jpeg;base64,AAAA');
    // The server lists what this phone sent under the same key, so the picture stays put.
    const listed = MessageAttachment.from('a', { name: 'Photo.jpg', mime: 'image/jpeg', data: 'AAAA' });
    assertEqual([photo.isImage, photo.key === listed.key], [true, true]);
    const code = MessageAttachment.from('b', { name: 'a.ts', mime: 'text/plain', data: 'Y29uc3QgYSA9IDE7CgpsZXQgYjsK' });
    assertEqual([code.isImage ? 'image' : code.summary, code.snippet], ['TS · 21 bytes', 'const a = 1;\nlet b;']);
    const gone = MessageAttachment.from('c', { name: 'Report.pdf', mime: 'application/pdf' });
    assertEqual([gone.summary, gone.isPdf ? 'pdf' : ''], ['PDF', 'pdf']);
  });

  suite.it('neighbouringToolsShareOneRow', async () => {
    const model = new TranscriptModel();
    const call = (id: string): LiveMessage => LiveMessage.from({
      id: id, type: 'assistant', content: [{ type: 'tool', id: `${id}-c`, name: 'read', state: { status: 'completed' } }]
    });
    model.show([call('m1'), call('m2')], '', false);
    assertEqual(model.rowIDs(), ['m1:m1-c']);
    assertEqual(model.row('m1:m1-c')?.tools.length, 2);
  });

  return suite;
}
