/** A `scheme://authority/path?query#fragment` URL, split without normalising anything. */
export class ParsedUrl {
  scheme: string = '';
  userInfo: string | undefined = undefined;
  /** Without IPv6 brackets. */
  host: string = '';
  port: number | undefined = undefined;
  path: string = '';
  query: string | undefined = undefined;
  fragment: string | undefined = undefined;

  static parse(text: string): ParsedUrl | undefined {
    const match = /^([A-Za-z][A-Za-z0-9+.-]*):\/\/([^\/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$/.exec(text);
    if (match === null || /\s/.test(text)) {
      return undefined;
    }
    const url = new ParsedUrl();
    url.scheme = match[1].toLowerCase();
    let authority = match[2];
    const at = authority.lastIndexOf('@');
    if (at >= 0) {
      url.userInfo = authority.substring(0, at);
      authority = authority.substring(at + 1);
    }
    const hostPort = /^(\[[^\]]*\]|[^:\[\]]*)(?::([0-9]*))?$/.exec(authority);
    if (hostPort === null) {
      return undefined;
    }
    url.host = hostPort[1].startsWith('[') ? hostPort[1].substring(1, hostPort[1].length - 1) : hostPort[1];
    if (hostPort[2]) {
      const port = Number(hostPort[2]);
      if (port < 1 || port > 65535) {
        return undefined;
      }
      url.port = port;
    }
    url.path = match[3];
    url.query = match[4] ? match[4].substring(1) : undefined;
    url.fragment = match[5] ? match[5].substring(1) : undefined;
    return url;
  }
}
