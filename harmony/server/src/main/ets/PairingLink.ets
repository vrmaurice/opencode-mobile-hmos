// Port of the decoding half of `ios/OpenCode/Server/OpenCodePairingLink.swift`. Never log a link:
// it carries the single-use code.
import { util } from '@kit.ArkTS';
import { HostPolicy } from './HostPolicy';
import { ParsedUrl } from './Url';

const TRACKING: string[] = ['ref', 's', 'si', 'fbclid', 'gclid', 'igsh'];
const MAX_NAME = 64;

interface Payload {
  code?: string;
  urls?: string[];
  name?: string;
}

class QueryItem {
  name: string;
  value: string;

  constructor(name: string, value: string) {
    this.name = name;
    this.value = value;
  }
}

function queryItems(query: string): QueryItem[] | undefined {
  try {
    return query.split('&').filter((part) => part !== '').map((part) => {
      const equals = part.indexOf('=');
      return equals < 0 ? new QueryItem(decodeURIComponent(part), '') :
        new QueryItem(decodeURIComponent(part.substring(0, equals)), decodeURIComponent(part.substring(equals + 1)));
    });
  } catch (error) {
    return undefined;
  }
}

/** Base64url, as the server mints codes. */
function isCode(code: string): boolean {
  return /^[A-Za-z0-9_-]+$/.test(code);
}

/** HTTP(S), a host, and nothing else beyond `/`. */
function normalizedOrigin(address: string): string | undefined {
  const url = ParsedUrl.parse(address);
  if (url === undefined || (url.scheme !== 'http' && url.scheme !== 'https') || url.host === '' ||
    url.userInfo !== undefined || url.query !== undefined || url.fragment !== undefined ||
    (url.path !== '' && url.path !== '/')) {
    return undefined;
  }
  const host = url.host.includes(':') ? `[${url.host}]` : url.host;
  return `${url.scheme}://${host}${url.port === undefined ? '' : `:${url.port}`}`;
}

function unique(values: string[]): string[] {
  return values.filter((value, index) => values.indexOf(value) === index);
}

export class PairingLink {
  /** The first listed address: scheme, host and port only. */
  readonly origin: string;
  readonly code: string;
  readonly alternateOrigins: string[];
  readonly name: string | undefined;

  constructor(origin: string, code: string, alternateOrigins: string[] = [], name?: string) {
    this.origin = origin;
    this.code = code;
    this.alternateOrigins = alternateOrigins;
    this.name = name;
  }

  /** Every address to redeem at; loopback is left out when another address is listed. */
  get redeemOrigins(): string[] {
    const all = unique([this.origin].concat(this.alternateOrigins));
    const reachable = all.filter((origin) => !HostPolicy.isLoopback(ParsedUrl.parse(origin)?.host ?? ''));
    return reachable.length === 0 ? all : reachable;
  }

  static decode(text: string): PairingLink | undefined {
    const trimmed = text.trim();
    if (trimmed.startsWith('{')) {
      return PairingLink.decodePayload(trimmed);
    }
    return PairingLink.decodeDeepLink(trimmed) ?? PairingLink.decodePairPage(trimmed) ??
    PairingLink.decodeLink(trimmed);
  }

  static isPairPage(text: string): boolean {
    const url = ParsedUrl.parse(text.trim());
    return url !== undefined && url.scheme === 'https' && url.host.toLowerCase() === 'opencode.ai' &&
      (url.path === '/pair' || url.path === '/pair/');
  }

  static isPairingScheme(text: string): boolean {
    const url = ParsedUrl.parse(text.trim());
    return url !== undefined && (url.scheme === 'opencode' || url.scheme === 'opencode-ios') &&
      (url.host.toLowerCase() === 'pair' || url.host.toLowerCase() === 'connect');
  }

  /** A pairing link even if malformed, so the app can say so rather than open it elsewhere. */
  static isPairingEndpoint(text: string): boolean {
    const url = ParsedUrl.parse(text.trim());
    const route = url !== undefined && (url.scheme === 'http' || url.scheme === 'https') && url.host !== '' &&
    url.path.split('/').filter((part) => part !== '').slice(0, 2).join('/') === 'auth/connect';
    return PairingLink.isPairingScheme(text) || route || PairingLink.isPairPage(text);
  }

  /** `https://opencode.ai/pair#<base64url JSON>`: in the fragment, so it never reaches a server. */
  private static decodePairPage(text: string): PairingLink | undefined {
    const url = ParsedUrl.parse(text);
    if (!PairingLink.isPairPage(text) || url === undefined || url.userInfo !== undefined || url.port !== undefined ||
      url.query !== undefined || !url.fragment || !/^[A-Za-z0-9_=-]+$/.test(url.fragment)) {
      return undefined;
    }
    let base64 = url.fragment.replace(/-/g, '+').replace(/_/g, '/').replace(/=+$/, '');
    while (base64.length % 4 !== 0) {
      base64 += '=';
    }
    try {
      const bytes = new util.Base64Helper().decodeSync(base64);
      return PairingLink.decodePayload(util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(bytes));
    } catch (error) {
      return undefined;
    }
  }

  /** One malformed address rejects the whole code. */
  private static decodePayload(text: string): PairingLink | undefined {
    try {
      const payload = JSON.parse(text) as Payload;
      const code = payload.code;
      const urls = payload.urls;
      if (typeof code !== 'string' || !isCode(code) || !Array.isArray(urls) ||
        !urls.every((url) => typeof url === 'string')) {
        return undefined;
      }
      return PairingLink.validated(code, urls, typeof payload.name === 'string' ? payload.name : undefined);
    } catch (error) {
      return undefined;
    }
  }

  private static decodeDeepLink(text: string): PairingLink | undefined {
    const url = ParsedUrl.parse(text);
    if (!PairingLink.isPairingScheme(text) || url === undefined || url.userInfo !== undefined ||
      url.port !== undefined || url.fragment !== undefined || !url.query) {
      return undefined;
    }
    const items = queryItems(url.query);
    const parts = url.path.split('/');
    if (items === undefined || items.length === 0 || parts.length > 2) {
      return undefined;
    }
    const pathCode = parts.length === 2 && parts[1] !== '' ? parts[1] : undefined;
    let queryCode: string | undefined = undefined;
    let name: string | undefined = undefined;
    let urls: string[] = [];
    for (const item of items) {
      const key = item.name.toLowerCase();
      if (key === 'code' && queryCode === undefined && item.value !== '') {
        queryCode = item.value;
      } else if (key === 'url' && item.value !== '') {
        urls.push(item.value);
      } else if (key === 'urls' && item.value.trim() !== '') {
        const value = item.value.trim();
        if (value.startsWith('[')) {
          try {
            urls = urls.concat(JSON.parse(value) as string[]);
          } catch (error) {
            return undefined;
          }
        } else {
          urls.push(value);
        }
      } else if (key === 'name' && name === undefined) {
        name = item.value;
      } else {
        // Credential-bearing or unknown parameters.
        return undefined;
      }
    }
    if (pathCode !== undefined && queryCode !== undefined && pathCode !== queryCode) {
      return undefined;
    }
    const code = queryCode ?? pathCode;
    return code !== undefined && isCode(code) ? PairingLink.validated(code, urls, name) : undefined;
  }

  private static decodeLink(text: string): PairingLink | undefined {
    const url = ParsedUrl.parse(text);
    if (url === undefined) {
      return undefined;
    }
    const parts = url.path.replace(/\/+$/, '').split('/');
    if (parts.length !== 4 || parts[1] !== 'auth' || parts[2] !== 'connect' || !isCode(parts[3])) {
      return undefined;
    }
    const items = url.query === undefined ? [] : queryItems(url.query);
    if (items === undefined || !items.every((item) => item.name.toLowerCase().startsWith('utm_') ||
      TRACKING.includes(item.name.toLowerCase()))) {
      return undefined;
    }
    const authority = text.substring(0, text.indexOf('/', text.indexOf('://') + 3));
    const origin = normalizedOrigin(authority);
    return origin === undefined ? undefined : new PairingLink(origin, parts[3]);
  }

  private static validated(code: string, rawUrls: string[], name?: string): PairingLink | undefined {
    const origins: string[] = [];
    for (const address of rawUrls) {
      const origin = normalizedOrigin(address);
      if (origin === undefined) {
        return undefined;
      }
      origins.push(origin);
    }
    if (origins.length === 0) {
      return undefined;
    }
    const listed = unique(origins);
    return new PairingLink(listed[0], code, listed.slice(1), PairingLink.sanitizeName(name));
  }

  /** Strips control and bidirectional formatting characters, collapses space and caps the length. */
  static sanitizeName(raw: string | undefined): string | undefined {
    const cleaned = (raw ?? '')
      .replace(/[\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]/g, '')
      .replace(/\s+/g, ' ')
      .replace(/[\u0000-\u001F\u007F-\u009F]/g, '')
      .trim()
      .substring(0, MAX_NAME)
      .trim();
    return cleaned === '' ? undefined : cleaned;
  }
}
