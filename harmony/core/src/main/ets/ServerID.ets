// Port of `ios/OpenCode/Core/ServerID.swift`: IDs in the server's own shape, so ones made here sort
// among the server's and a repeated request finds what it already made.
import { cryptoFramework } from '@kit.CryptoArchitectureKit';

const ALPHABET = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
const RANDOM_LENGTH = 14;

export class ServerID {
  private static lastMilliseconds: number = 0;
  private static counter: number = 0;

  /** 12 hex characters of milliseconds × 0x1000 plus a counter; inverted when `descending`. */
  static timePart(milliseconds: number, counter: number, descending: boolean): string {
    const current = BigInt(milliseconds) * BigInt(0x1000) + BigInt(counter);
    const mask = BigInt('0xffffffffffff');
    const value = (descending ? mask - (current & mask) : current) & mask;
    return value.toString(16).padStart(12, '0');
  }

  static next(prefix: string, descending: boolean = false): string {
    const now = Date.now();
    if (now !== ServerID.lastMilliseconds) {
      ServerID.lastMilliseconds = now;
      ServerID.counter = 0;
    }
    ServerID.counter += 1;
    const bytes = cryptoFramework.createRandom().generateRandomSync(RANDOM_LENGTH).data;
    let random = '';
    bytes.forEach((byte: number) => {
      random += ALPHABET.charAt(byte % 62);
    });
    return prefix + ServerID.timePart(now, ServerID.counter, descending) + random;
  }

  static message(): string {
    return ServerID.next('msg_');
  }

  /** Sessions sort newest first. */
  static session(): string {
    return ServerID.next('ses_', true);
  }
}
