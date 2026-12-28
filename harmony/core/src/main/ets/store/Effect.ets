// The effects a reducer returns, after TCA's `Effect`.

export type Send<A> = (action: A) => void;

/** Handed to a running effect. ArkTS has no structured cancellation, so work checks or subscribes. */
export class EffectContext {
  private cancelled: boolean = false;
  private handlers: (() => void)[] = [];

  get isCancelled(): boolean {
    return this.cancelled;
  }

  /** Runs `handler` on cancel, or now if already cancelled: abort the request here. */
  onCancel(handler: () => void): void {
    if (this.cancelled) {
      handler();
    } else {
      this.handlers.push(handler);
    }
  }

  cancel(): void {
    if (this.cancelled) {
      return;
    }
    this.cancelled = true;
    this.handlers.forEach((handler) => handler());
    this.handlers = [];
  }
}

export type Work<A> = (send: Send<A>, context: EffectContext) => Promise<void>;

export enum OperationKind {
  Send,
  Run,
  Cancel
}

export class Operation<A> {
  kind: OperationKind;
  action: A | undefined = undefined;
  work: Work<A> | undefined = undefined;
  id: string | undefined = undefined;
  cancelInFlight: boolean = false;

  constructor(kind: OperationKind) {
    this.kind = kind;
  }
}

export class Effect<A> {
  readonly operations: Operation<A>[];

  private constructor(operations: Operation<A>[]) {
    this.operations = operations;
  }

  static none<A>(): Effect<A> {
    return new Effect<A>([]);
  }

  static send<A>(action: A): Effect<A> {
    const operation = new Operation<A>(OperationKind.Send);
    operation.action = action;
    return new Effect<A>([operation]);
  }

  static run<A>(work: Work<A>): Effect<A> {
    const operation = new Operation<A>(OperationKind.Run);
    operation.work = work;
    return new Effect<A>([operation]);
  }

  /** Cancels running effects with this id, and any nested under `id/`. */
  static cancel<A>(id: string): Effect<A> {
    const operation = new Operation<A>(OperationKind.Cancel);
    operation.id = id;
    return new Effect<A>([operation]);
  }

  static merge<A>(effects: Effect<A>[]): Effect<A> {
    const operations: Operation<A>[] = [];
    effects.forEach((effect) => effect.operations.forEach((operation) => operations.push(operation)));
    return new Effect<A>(operations);
  }

  cancellable(id: string, cancelInFlight: boolean = false): Effect<A> {
    return new Effect<A>(this.operations.map((operation) => {
      if (operation.kind !== OperationKind.Run) {
        return operation;
      }
      const copy = new Operation<A>(OperationKind.Run);
      copy.work = operation.work;
      copy.id = id;
      copy.cancelInFlight = cancelInFlight;
      return copy;
    }));
  }

  /**
   * A child's effect as its parent sees it: actions wrapped by `embed`, ids nested under `scope`,
   * so cancelling `scope` cancels all of them.
   */
  scoped<B>(scope: string, embed: (action: A) => B): Effect<B> {
    const operations: Operation<B>[] = this.operations.map((operation) => {
      const mapped = new Operation<B>(operation.kind);
      mapped.cancelInFlight = operation.cancelInFlight;
      mapped.id = operation.id === undefined ? undefined : `${scope}/${operation.id}`;
      if (operation.kind === OperationKind.Run && operation.id === undefined) {
        mapped.id = scope;
      }
      if (operation.action !== undefined) {
        mapped.action = embed(operation.action);
      }
      const work = operation.work;
      if (work !== undefined) {
        mapped.work = (send: Send<B>, context: EffectContext): Promise<void> => {
          return work((action: A) => send(embed(action)), context);
        };
      }
      return mapped;
    });
    return new Effect<B>(operations);
  }
}
