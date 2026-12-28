// A stand-in for the few parts of iOS `SessionFeature` that drive the folder browser, so its parent
// tests can be ported: the Project sheet, the chosen project and the browser's delegate.
import { Effect, ifLet, Presentation, PresentationAction, Presented, Reducer } from 'core';
import { OpenCodeClient, OpenCodeProject, OpenCodeServer } from 'server';
import { FolderBrowserAction, FolderBrowserFeature, FolderBrowserState, Selected } from 'session';

@ObservedV2
export class DraftState {
  readonly server: OpenCodeServer;
  readonly projects: OpenCodeProject[];
  @Trace draft: string = '';
  @Trace draftProject: OpenCodeProject;
  @Trace pickerOpen: boolean = false;
  @Trace folderBrowser: FolderBrowserState | undefined = undefined;

  constructor(server: OpenCodeServer, projects: OpenCodeProject[]) {
    this.server = server;
    this.projects = projects;
    this.draftProject = projects[0];
  }

  /** The Project sheet, from the top: no folder pushed. */
  openProjectPicker(): void {
    this.pickerOpen = true;
    this.folderBrowser = new FolderBrowserState(this.server);
  }
}

export abstract class DraftAction {
}

export class ProjectButtonTapped extends DraftAction {
}

/** The sheet's binding going false. */
export class PickerClosed extends DraftAction {
}

/** The sheet has finished sliding away. */
export class PickerDismissed extends DraftAction {
}

export class ProjectPicked extends DraftAction {
  readonly project: OpenCodeProject;

  constructor(project: OpenCodeProject) {
    super();
    this.project = project;
  }
}

export class Browser extends DraftAction {
  readonly presentation: PresentationAction<FolderBrowserAction>;

  constructor(presentation: PresentationAction<FolderBrowserAction>) {
    super();
    this.presentation = presentation;
  }
}

/** An action sent by the browser. */
export function browser(action: FolderBrowserAction): Browser {
  return new Browser(new Presented<FolderBrowserAction>(action));
}

/** The browser action inside a draft action, if it is one. */
export function browserAction(action: DraftAction): FolderBrowserAction | undefined {
  if (action instanceof Browser) {
    const presentation = (action as Browser).presentation;
    if (presentation instanceof Presented) {
      return (presentation as Presented<FolderBrowserAction>).action;
    }
  }
  return undefined;
}

class DraftCore implements Reducer<DraftState, DraftAction> {
  reduce(state: DraftState, action: DraftAction): Effect<DraftAction> {
    const child = browserAction(action);
    if (action instanceof ProjectButtonTapped) {
      state.openProjectPicker();
    } else if (action instanceof PickerClosed) {
      state.pickerOpen = false;
    } else if (action instanceof PickerDismissed) {
      // Cleared once the sheet has gone, so its stack never changes while it slides away.
      if (!state.pickerOpen) {
        state.folderBrowser = undefined;
      }
    } else if (action instanceof ProjectPicked) {
      state.draftProject = (action as ProjectPicked).project;
      state.pickerOpen = false;
    } else if (child instanceof Selected) {
      const folder = OpenCodeProject.folder((child as Selected).directory, state.projects);
      return Effect.send<DraftAction>(new ProjectPicked(folder));
    }
    return Effect.none<DraftAction>();
  }
}

export function draftFeature(client: OpenCodeClient): Reducer<DraftState, DraftAction> {
  const presentation: Presentation<DraftState, DraftAction, FolderBrowserState, FolderBrowserAction> = {
    id: 'folderBrowser',
    get: (state: DraftState) => state.folderBrowser,
    dismiss: (state: DraftState) => {
      state.folderBrowser = undefined;
    },
    extract: (action: DraftAction) => action instanceof Browser ? (action as Browser).presentation : undefined,
    embed: (inner: PresentationAction<FolderBrowserAction>) => new Browser(inner),
    child: new FolderBrowserFeature(client),
    parent: new DraftCore()
  };
  return ifLet<DraftState, DraftAction, FolderBrowserState, FolderBrowserAction>(presentation);
}
