// Which hosts may be reached over plain HTTP, after the ATS rules in `ios/OpenCode/Info.plist`.
// HarmonyOS does not enforce this, so every request checks it.
import { ParsedUrl } from './Url';

const PRIVATE_SUFFIXES: string[] = ['.local', '.ts.net', '.netbird.cloud', '.netbird.selfhosted', '.home.arpa',
  '.internal'];

function ipv4(host: string): number[] | undefined {
  const parts = host.split('.');
  if (parts.length !== 4 || !parts.every((part) => /^[0-9]{1,3}$/.test(part) && Number(part) <= 255)) {
    return undefined;
  }
  return parts.map((part) => Number(part));
}

export class HostPolicy {
  static isLoopback(host: string): boolean {
    const name = host.toLowerCase();
    const address = ipv4(name);
    return name === 'localhost' || name === '::1' || (address !== undefined && address[0] === 127);
  }

  static allowsCleartext(host: string): boolean {
    const name = host.toLowerCase();
    if (HostPolicy.isLoopback(name)) {
      return true;
    }
    const address = ipv4(name);
    if (address !== undefined) {
      const first = address[0];
      const second = address[1];
      return first === 10 || (first === 172 && second >= 16 && second <= 31) || (first === 192 && second === 168) ||
        (first === 169 && second === 254) || (first === 100 && second >= 64 && second <= 127);
    }
    if (name.includes(':')) {
      // IPv6 unique-local (fc00::/7) and link-local (fe80::/10).
      return /^f[cd][0-9a-f]{2}:/.test(name) || /^fe[89ab][0-9a-f]:/.test(name);
    }
    // A name with no dot only resolves on the local network.
    return !name.includes('.') || PRIVATE_SUFFIXES.some((suffix) => name.endsWith(suffix));
  }

  /** HTTPS anywhere; HTTP only to a private host. */
  static permits(url: string): boolean {
    const parsed = ParsedUrl.parse(url);
    if (parsed === undefined || parsed.host === '') {
      return false;
    }
    return parsed.scheme === 'https' || (parsed.scheme === 'http' && HostPolicy.allowsCleartext(parsed.host));
  }
}
