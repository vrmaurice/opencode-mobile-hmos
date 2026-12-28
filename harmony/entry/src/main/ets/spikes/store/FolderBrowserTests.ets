// Ports of the folder browser tests in iOS `NewSessionDraftTests` and `SubstratePolishTests`, under
// their Swift names, followed by checks on the store itself.
import { TestStore } from 'core';
import {
  OpenCodeClient,
  OpenCodeClientError,
  OpenCodeDirectoryListing,
  OpenCodeProject,
  OpenCodeServer,
  sanitizedDetail,
  ServerPath
} from 'server';
import {
  AncestorTapped,
  FolderAppeared,
  FolderBrowserAction,
  FolderBrowserFeature,
  FolderBrowserState,
  Listed,
  Listing,
  ListFailed,
  RetryTapped,
  Route,
  RoutesChanged,
  Selected,
  SelectTapped
} from 'session';
import {
  browser,
  browserAction,
  DraftAction,
  draftFeature,
  DraftState,
  PickerClosed,
  PickerDismissed,
  ProjectButtonTapped,
  ProjectPicked
} from './ProjectDraft';
import { assertEqual, assertFails, Suite } from './TestKit';

const server = new OpenCodeServer('http://localhost:9');
const projects: OpenCodeProject[] = [1, 2, 3, 4, 5, 6, 7].map((n) =>
  new OpenCodeProject(`p${n}`, `project-${n}`, `/srv/code/project-${n}`));
const start = new Route();

type Lister = (path: string | undefined) => Promise<OpenCodeDirectoryListing>;

/** Records reads. Unscripted, it rejects, like an unimplemented TCA dependency. */
class FakeClient implements OpenCodeClient {
  readonly reads: (string | undefined)[] = [];
  private lister: Lister;

  constructor(lister?: Lister) {
    this.lister = lister ?? (() => Promise.reject<OpenCodeDirectoryListing>(new OpenCodeClientError('Unexpected read')));
  }

  listDirectory(_server: OpenCodeServer, path: string | undefined): Promise<OpenCodeDirectoryListing> {
    this.reads.push(path);
    return this.lister(path);
  }
}

/** A read that answers only when the test says so. */
class Held {
  answer: () => void = () => {
  };

  lister(): Lister {
    return () => new Promise<OpenCodeDirectoryListing>((resolve) => {
      this.answer = () => resolve(listing('/srv', []));
    });
  }
}

function listing(directory: string, folders: string[]): OpenCodeDirectoryListing {
  return new OpenCodeDirectoryListing(directory, folders);
}

function isListed(action: DraftAction): boolean {
  return browserAction(action) instanceof Listed || browserAction(action) instanceof ListFailed;
}

function openDraft(): DraftState {
  const state = new DraftState(server, projects);
  state.openProjectPicker();
  return state;
}

function browserStore(client: OpenCodeClient): TestStore<FolderBrowserState, FolderBrowserAction> {
  return new TestStore<FolderBrowserState, FolderBrowserAction>(
    () => new FolderBrowserState(server), new FolderBrowserFeature(client));
}

export function folderBrowserSuite(): Suite {
  const suite = new Suite();

  suite.it('sanitizedDetailDropsRawTransportAndHTTPMessages', async () => {
    const raw: (string | undefined)[] = [undefined, '   ', 'The server returned HTTP 500.',
      'The operation couldn’t be completed. (NSURLErrorDomain error -1005.)', 'The operation couldn\'t be completed.',
      'NSCocoaErrorDomain error 256', 'kCFErrorDomainCFNetwork error -1009', 'OpenCodeClientError(message: boom)',
      'NSError code 42', 'Couldn’t connect to the server'];
    raw.forEach((message) => assertEqual(sanitizedDetail(message), undefined));
    assertEqual(sanitizedDetail('  Offline  '), 'Offline');
    assertEqual(sanitizedDetail('The folder is gone'), 'The folder is gone');
  });

  suite.it('folderBrowserSanitizesRawClientErrors', async () => {
    const route = new Route('/srv/code');
    const store = browserStore(new FakeClient(() =>
      Promise.reject<OpenCodeDirectoryListing>(new OpenCodeClientError('The server returned HTTP 500.', 500))));
    store.send(new FolderAppeared(route), (s) => s.listings.set(Route.key(route), Listing.loading()));
    await store.receive((a) => a instanceof ListFailed, (s) => s.listings.set(Route.key(route), Listing.failed('')));
    await store.finish();
  });

  suite.it('theTitleMenuClimbsToAnyFolderAbove', async () => {
    const code = new Route('/srv/code');
    const initial = (): FolderBrowserState => {
      const state = new FolderBrowserState(server, [start, code, new Route('/srv/code/lantern')]);
      state.listings.set(Route.key(start), Listing.loaded(listing('/srv', ['/srv/code'])));
      return state;
    };
    const client = new FakeClient((path) => Promise.resolve(listing(path ?? '/', ['/srv'])));
    const store = new TestStore<FolderBrowserState, FolderBrowserAction>(initial, new FolderBrowserFeature(client));
    // A folder already on the stack pops back to it.
    store.send(new AncestorTapped('/srv/code'), (s) => {
      s.routes = [start, code];
    });
    store.send(new AncestorTapped('/srv'), (s) => {
      s.routes = [start];
    });
    // One above where browsing began starts again from there, and loads it.
    const root = new Route('/');
    store.send(new AncestorTapped('/'), (s) => {
      s.routes = [root];
      s.listings.set(Route.key(root), Listing.loading());
    });
    await store.receive((a) => a instanceof Listed,
      (s) => s.listings.set(Route.key(root), Listing.loaded(listing('/', ['/srv']))));
    await store.finish();
    assertEqual(FolderBrowserFeature.ancestors('/Users/sam/code'), ['/', '/Users', '/Users/sam']);
    assertEqual(FolderBrowserFeature.ancestors('/'), []);
    assertEqual(FolderBrowserFeature.ancestors('C:\\Users\\sam\\code'), ['C:\\', 'C:\\Users', 'C:\\Users\\sam']);
    assertEqual(FolderBrowserFeature.ancestors('C:\\'), []);
    assertEqual(FolderBrowserFeature.ancestors('\\\\nas\\share\\code'), ['\\\\nas\\share']);
    assertEqual(ServerPath.lastComponent('C:\\Users\\sam'), 'sam');
    assertEqual(ServerPath.lastComponent('C:\\'), 'C:\\');
  });

  suite.it('browsingReadsOnlyTheFoldersOpened', async () => {
    const client = new FakeClient((path) => Promise.resolve(path === undefined ?
      listing('/srv', ['/srv/code', '/srv/notes']) : listing(path, ['/srv/code/lantern'])));
    const store = new TestStore<DraftState, DraftAction>(openDraft, draftFeature(client));
    // Opening the sheet reads nothing.
    assertEqual(client.reads, []);
    store.send(browser(new FolderAppeared(start)),
      (s) => s.folderBrowser!.listings.set(Route.key(start), Listing.loading()));
    await store.receive(isListed, (s) => s.folderBrowser!.listings.set(Route.key(start),
      Listing.loaded(listing('/srv', ['/srv/code', '/srv/notes']))));
    const code = new Route('/srv/code');
    store.send(browser(new FolderAppeared(code)),
      (s) => s.folderBrowser!.listings.set(Route.key(code), Listing.loading()));
    await store.receive(isListed, (s) => s.folderBrowser!.listings.set(Route.key(code),
      Listing.loaded(listing('/srv/code', ['/srv/code/lantern']))));
    // Coming back up shows what it showed.
    store.send(browser(new FolderAppeared(start)));
    await store.finish();
    assertEqual(client.reads, [undefined, '/srv/code']);
  });

  suite.it('aFolderThatFailsToListOffersTryAgain', async () => {
    let attempts = 0;
    const client = new FakeClient(() => {
      attempts += 1;
      return attempts === 1 ?
        Promise.reject<OpenCodeDirectoryListing>(
          new OpenCodeClientError('The server couldn’t list this folder', 500)) :
        Promise.resolve(listing('/srv', []));
    });
    const store = new TestStore<DraftState, DraftAction>(openDraft, draftFeature(client));
    store.send(browser(new FolderAppeared(start)),
      (s) => s.folderBrowser!.listings.set(Route.key(start), Listing.loading()));
    await store.receive(isListed, (s) => s.folderBrowser!.listings.set(Route.key(start),
      Listing.failed('The server couldn’t list this folder')));
    // An unlisted folder can't be chosen, and appearing again doesn't retry on its own.
    store.send(browser(new SelectTapped(start)));
    store.send(browser(new FolderAppeared(start)));
    assertEqual(attempts, 1);
    store.send(browser(new RetryTapped(start)),
      (s) => s.folderBrowser!.listings.set(Route.key(start), Listing.loading()));
    await store.receive(isListed, (s) => s.folderBrowser!.listings.set(Route.key(start),
      Listing.loaded(listing('/srv', []))));
    await store.finish();
    assertEqual(store.state.draftProject, projects[0]);
  });

  suite.it('choosingAFolderMakesItTheDraftsProjectWithoutCreatingASession', async () => {
    const lantern = new Route('/srv/code/lantern');
    const initial = (): DraftState => {
      const state = openDraft();
      state.draft = 'Fix the build';
      state.folderBrowser!.routes = [start, lantern];
      state.folderBrowser!.listings.set(Route.key(lantern), Listing.loaded(listing('/srv/code/lantern', [])));
      return state;
    };
    const store = new TestStore<DraftState, DraftAction>(initial, draftFeature(new FakeClient()));
    const folder = new OpenCodeProject('folder:/srv/code/lantern', 'lantern', '/srv/code/lantern');
    store.send(browser(new SelectTapped(lantern)));
    await store.receive((a) => browserAction(a) instanceof Selected);
    await store.receive((a) => a instanceof ProjectPicked, (s) => {
      s.draftProject = folder;
      s.pickerOpen = false;
    });
    store.send(new PickerDismissed(), (s) => {
      s.folderBrowser = undefined;
    });
    await store.finish();
    assertEqual(store.state.draft, 'Fix the build');
  });

  suite.it('aFolderThatIsAKnownProjectChoosesThatProject', async () => {
    assertEqual(OpenCodeProject.folder('/srv/code/project-3', projects), projects[2]);
    assertEqual(OpenCodeProject.folder('/', projects).name, '/');
  });

  // The store itself. iOS gets these from TCA.

  suite.it('retryingCancelsTheReadInFlight', async () => {
    const held = new Held();
    const store = browserStore(new FakeClient(held.lister()));
    store.send(new FolderAppeared(start), (s) => s.listings.set(Route.key(start), Listing.loading()));
    const first = held.answer;
    store.send(new RetryTapped(start));
    // Only the second read may land.
    first();
    held.answer();
    await store.receive((a) => a instanceof Listed,
      (s) => s.listings.set(Route.key(start), Listing.loaded(listing('/srv', []))));
    await store.finish();
  });

  suite.it('closingTheSheetCancelsTheReadInFlight', async () => {
    const held = new Held();
    const store = new TestStore<DraftState, DraftAction>(
      () => new DraftState(server, projects), draftFeature(new FakeClient(held.lister())));
    store.send(new ProjectButtonTapped(), (s) => s.openProjectPicker());
    store.send(browser(new FolderAppeared(start)),
      (s) => s.folderBrowser!.listings.set(Route.key(start), Listing.loading()));
    store.send(new PickerClosed(), (s) => {
      s.pickerOpen = false;
    });
    store.send(new PickerDismissed(), (s) => {
      s.folderBrowser = undefined;
    });
    held.answer();
    await store.finish();
  });

  // Without these two, a snapshot that saw no fields would pass every test above.

  suite.it('theTestStoreNoticesAnUnexpectedChange', async () => {
    const store = browserStore(new FakeClient());
    await assertFails(async () => store.send(new RoutesChanged([start])), 'State after');
  });

  suite.it('theTestStoreNoticesAnExpectedChangeThatDidNotHappen', async () => {
    const store = browserStore(new FakeClient());
    await assertFails(async () => store.send(new RoutesChanged([]), (s) => {
      s.routes = [start];
    }), 'State after');
  });

  suite.it('theTestStoreNoticesAWrongValueInAMap', async () => {
    const store = browserStore(new FakeClient(new Held().lister()));
    await assertFails(async () => store.send(new FolderAppeared(start),
      (s) => s.listings.set(Route.key(start), Listing.failed(''))), 'State after');
  });

  suite.it('theTestStoreNoticesAWrongValueInsideTheSheet', async () => {
    const store = new TestStore<DraftState, DraftAction>(openDraft, draftFeature(new FakeClient(new Held().lister())));
    await assertFails(async () => store.send(browser(new FolderAppeared(start))), 'State after');
  });

  suite.it('theTestStoreNoticesAnActionNobodyReceived', async () => {
    const store = browserStore(new FakeClient(() => Promise.resolve(listing('/srv', []))));
    store.send(new FolderAppeared(start), (s) => s.listings.set(Route.key(start), Listing.loading()));
    await assertFails(async () => store.finish(), 'Unhandled action');
  });

  return suite;
}
