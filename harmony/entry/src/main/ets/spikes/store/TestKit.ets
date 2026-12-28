// A stand-in for hypium while its registry can't be reached. Spike 5 in docs/port-plan.md.
import { AppLog, language, snapshot } from 'core';

export class TestCase {
  readonly name: string;
  readonly body: () => Promise<void>;

  constructor(name: string, body: () => Promise<void>) {
    this.name = name;
    this.body = body;
  }
}

export class Suite {
  readonly cases: TestCase[] = [];

  it(name: string, body: () => Promise<void>): void {
    this.cases.push(new TestCase(name, body));
  }
}

export function assertEqual(actual: Object | undefined, expected: Object | undefined): void {
  if (snapshot(actual) !== snapshot(expected)) {
    throw new Error(`expected ${snapshot(expected)}, got ${snapshot(actual)}`);
  }
}

/** Fails unless `body` throws an error whose message contains `part`. */
export async function assertFails(body: () => Promise<void>, part: string): Promise<void> {
  try {
    await body();
  } catch (error) {
    const message = (error as Error).message;
    if (!message.includes(part)) {
      throw new Error(`failed for another reason: ${message}`);
    }
    return;
  }
  throw new Error(`expected a failure containing “${part}”`);
}

/** Runs every case, reporting each line as it goes. */
export async function runSuite(suite: Suite, report: (line: string) => void): Promise<void> {
  // The cases expect English, whatever the phone speaks.
  const wasChinese = language.isChinese;
  language.isChinese = false;
  let failed = 0;
  const log = (line: string): void => {
    AppLog.info('spike', line);
    report(line);
  };
  for (const test of suite.cases) {
    try {
      await test.body();
      log(`PASS ${test.name}`);
    } catch (error) {
      failed += 1;
      log(`FAIL ${test.name}: ${(error as Error).message}`);
    }
  }
  language.isChinese = wasChinese;
  log(`TESTS passed=${suite.cases.length - failed} failed=${failed}`);
}
