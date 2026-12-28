// TCA's exhaustive `TestStore`. Every state change and every action an effect sends must be asserted.
import { EffectRunner, Reducer } from './Store';
import { describe, snapshot } from './Snapshot';

const WAIT_STEPS = 200;

function nextTurn(): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(resolve, 1);
  });
}

export class TestStore<S, A> {
  /** The state the reducer really changes. */
  readonly state: S;
  /** A second copy that only the test changes, so no `copy()` is needed per state type. */
  private expected: S;
  private reducer: Reducer<S, A>;
  private runner: EffectRunner<A>;
  private received: A[] = [];
  private failure: Error | undefined = undefined;

  constructor(makeState: () => S, reducer: Reducer<S, A>) {
    this.state = makeState();
    this.expected = makeState();
    this.reducer = reducer;
    this.runner = new EffectRunner<A>(
      (action: A) => {
        this.received.push(action);
      },
      (error: Error) => {
        this.failure = error;
      });
  }

  /** `change` makes the expected state match what the action should do; omit it for no change. */
  send(action: A, change?: (state: S) => void): void {
    if (this.received.length > 0) {
      throw new Error(`Receive this before sending again: ${describe(this.received[0] as Object)}`);
    }
    this.step(action, change);
  }

  /** The next action an effect sends, which `matches` must accept. */
  async receive(matches: (action: A) => boolean, change?: (state: S) => void): Promise<void> {
    for (let i = 0; i < WAIT_STEPS && this.received.length === 0; i++) {
      this.throwIfFailed();
      await nextTurn();
    }
    if (this.received.length === 0) {
      throw new Error('Expected an action from an effect, but none arrived');
    }
    const action = this.received.shift() as A;
    if (!matches(action)) {
      throw new Error(`Received an unexpected action: ${describe(action as Object)}`);
    }
    this.step(action, change);
  }

  /** Fails on anything left over: an unasserted action or an effect still running. */
  async finish(): Promise<void> {
    // At least one turn, so a reply that is already on its way arrives and is caught.
    let turns = 0;
    do {
      await nextTurn();
      turns += 1;
    } while (turns < 20 && this.runner.activeCount > 0);
    this.throwIfFailed();
    if (this.received.length > 0) {
      throw new Error(`Unhandled action: ${describe(this.received[0] as Object)}`);
    }
    if (this.runner.activeCount > 0) {
      throw new Error(`${this.runner.activeCount} effect(s) still running`);
    }
  }

  private step(action: A, change: ((state: S) => void) | undefined): void {
    this.throwIfFailed();
    const effect = this.reducer.reduce(this.state, action);
    if (change !== undefined) {
      change(this.expected);
    }
    const actual = snapshot(this.state);
    const wanted = snapshot(this.expected);
    if (actual !== wanted) {
      throw new Error(`State after ${describe(action as Object)}\n expected ${wanted}\n actual   ${actual}`);
    }
    this.runner.perform(effect);
  }

  private throwIfFailed(): void {
    if (this.failure !== undefined) {
      throw this.failure;
    }
  }
}
