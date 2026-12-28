// Port of `ios/OpenCode/Server/ServerPath.swift`: a folder path on the server's disk, POSIX or
// Windows (`C:\Users\kit`, `\\host\share`).

class WindowsPath {
  /** `C:\`, or `\\host\share`. */
  root: string;
  components: string[];

  constructor(root: string, components: string[]) {
    this.root = root;
    this.components = components;
  }

  get path(): string {
    if (this.components.length === 0) {
      return this.root;
    }
    const base = this.root.endsWith('\\') ? this.root : `${this.root}\\`;
    return base + this.components.join('\\');
  }
}

function windows(path: string): WindowsPath {
  const parts = path.split(/[\\/]/).filter((part) => part !== '');
  let root: string;
  if (path.startsWith('\\\\')) {
    const share = parts.splice(0, 2);
    root = `\\\\${share.join('\\')}`;
  } else {
    root = `${parts.shift() ?? ''}\\`;
  }
  const components: string[] = [];
  parts.forEach((part) => {
    if (part === '..') {
      components.pop();
    } else if (part !== '.') {
      components.push(part);
    }
  });
  return new WindowsPath(root, components);
}

function posixComponents(path: string): string[] {
  return path.split('/').filter((part) => part !== '');
}

export class ServerPath {
  static isWindows(path: string): boolean {
    return /^[A-Za-z]:([\\/]|$)/.test(path) || path.startsWith('\\\\');
  }

  /** The folder holding `path`; `undefined` at a root. */
  static parent(path: string): string | undefined {
    if (ServerPath.isWindows(path)) {
      const parsed = windows(path);
      if (parsed.components.length === 0) {
        return undefined;
      }
      return new WindowsPath(parsed.root, parsed.components.slice(0, parsed.components.length - 1)).path;
    }
    const parts = posixComponents(path);
    if (parts.length === 0) {
      return undefined;
    }
    const joined = parts.slice(0, parts.length - 1).join('/');
    if (path.startsWith('/')) {
      return `/${joined}`;
    }
    return joined === '' ? undefined : joined;
  }

  /** The last component, or the whole path at a root. */
  static lastComponent(path: string): string {
    const parts = ServerPath.isWindows(path) ? windows(path).components : posixComponents(path);
    return parts.length === 0 ? path : parts[parts.length - 1];
  }

  static isUserHomeFolder(path: string): boolean {
    if (path === '~' || path === '/root' || path === '/var/root') {
      return true;
    }
    const parts = path.split(/[\\/]/).filter((part) => part !== '');
    const offset = ServerPath.isWindows(path) ? 1 : 0;
    if (parts.length !== offset + 2) {
      return false;
    }
    const container = parts[offset].toLowerCase();
    return container === 'users' || container === 'home';
  }
}
