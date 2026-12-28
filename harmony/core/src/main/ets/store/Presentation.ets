// TCA's `@Presents` and `.ifLet`: an optional child feature, such as a sheet.
import { Effect } from './Effect';
import { Reducer } from './Store';

export abstract class PresentationAction<C> {
}

export class Presented<C> extends PresentationAction<C> {
  readonly action: C;

  constructor(action: C) {
    super();
    this.action = action;
  }
}

export class Dismiss<C> extends PresentationAction<C> {
}

export interface Presentation<S, A, CS, CA> {
  /** Names the child's effects, so dismissing it cancels them. */
  id: string;
  get: (state: S) => CS | undefined;
  dismiss: (state: S) => void;
  extract: (action: A) => PresentationAction<CA> | undefined;
  embed: (action: PresentationAction<CA>) => A;
  child: Reducer<CS, CA>;
  parent: Reducer<S, A>;
}

class IfLetReducer<S, A, CS, CA> implements Reducer<S, A> {
  private presentation: Presentation<S, A, CS, CA>;

  constructor(presentation: Presentation<S, A, CS, CA>) {
    this.presentation = presentation;
  }

  reduce(state: S, action: A): Effect<A> {
    const spec = this.presentation;
    const presented = spec.extract(action);
    const before = spec.get(state);
    const effects: Effect<A>[] = [];
    // The child sees its action first, while its state is certainly there.
    if (presented instanceof Presented && before !== undefined) {
      const child = spec.child.reduce(before, (presented as Presented<CA>).action);
      effects.push(child.scoped<A>(spec.id, (inner: CA) => spec.embed(new Presented<CA>(inner))));
    }
    const parent = spec.parent.reduce(state, action);
    if (presented instanceof Dismiss) {
      spec.dismiss(state);
    }
    // Gone or replaced: nothing it started may arrive later.
    if (before !== undefined && spec.get(state) !== before) {
      effects.push(Effect.cancel<A>(spec.id));
    }
    effects.push(parent);
    return Effect.merge<A>(effects);
  }
}

export function ifLet<S, A, CS, CA>(presentation: Presentation<S, A, CS, CA>): Reducer<S, A> {
  return new IfLetReducer<S, A, CS, CA>(presentation);
}
