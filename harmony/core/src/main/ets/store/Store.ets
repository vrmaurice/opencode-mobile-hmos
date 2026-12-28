import { Effect, EffectContext, Operation, OperationKind } from './Effect';

/** Changes `state` in place, as TCA does with `inout`, so ArkUI observes exactly what changed. */
export interface Reducer<S, A> {
  reduce(state: S, action: A): Effect<A>;
}

class RunningEffect {
  id: string | undefined;
  context: EffectContext = new EffectContext();

  constructor(id: string | undefined) {
    this.id = id;
  }
}

export class EffectRunner<A> {
  private running: RunningEffect[] = [];
  private deliver: (action: A) => void;
  private fail: (error: Error) => void;

  constructor(deliver: (action: A) => void, fail: (error: Error) => void) {
    this.deliver = deliver;
    this.fail = fail;
  }

  get activeCount(): number {
    return this.running.length;
  }

  perform(effect: Effect<A>): void {
    effect.operations.forEach((operation) => this.start(operation));
  }

  cancel(id: string): void {
    const matches = (effect: RunningEffect): boolean =>
      effect.id !== undefined && (effect.id === id || effect.id.startsWith(`${id}/`));
    const cancelled = this.running.filter((effect) => matches(effect));
    this.running = this.running.filter((effect) => !matches(effect));
    cancelled.forEach((effect) => effect.context.cancel());
  }

  private start(operation: Operation<A>): void {
    if (operation.kind === OperationKind.Cancel && operation.id !== undefined) {
      this.cancel(operation.id);
      return;
    }
    if (operation.kind === OperationKind.Send && operation.action !== undefined) {
      this.deliver(operation.action);
      return;
    }
    const work = operation.work;
    if (work === undefined) {
      return;
    }
    if (operation.cancelInFlight && operation.id !== undefined) {
      this.cancel(operation.id);
    }
    const effect = new RunningEffect(operation.id);
    this.running.push(effect);
    const done = (): void => {
      this.running = this.running.filter((other) => other !== effect);
    };
    work((action: A) => {
      // A cancelled effect can't change state, whatever its work does next.
      if (!effect.context.isCancelled) {
        this.deliver(action);
      }
    }, effect.context).then(done, (error: Error) => {
      done();
      if (!effect.context.isCancelled) {
        this.fail(error);
      }
    });
  }
}

export class Store<S, A> {
  readonly state: S;
  private reducer: Reducer<S, A>;
  private runner: EffectRunner<A>;
  private queue: A[] = [];
  private reducing: boolean = false;

  constructor(state: S, reducer: Reducer<S, A>, onError: (error: Error) => void) {
    this.state = state;
    this.reducer = reducer;
    this.runner = new EffectRunner<A>((action: A) => this.send(action), onError);
  }

  /** Actions sent while another is reducing wait their turn. */
  send(action: A): void {
    this.queue.push(action);
    if (this.reducing) {
      return;
    }
    this.reducing = true;
    try {
      while (this.queue.length > 0) {
        const next = this.queue.shift() as A;
        this.runner.perform(this.reducer.reduce(this.state, next));
      }
    } finally {
      // A throwing reducer must not leave every later action queued for good.
      this.reducing = false;
    }
  }
}
