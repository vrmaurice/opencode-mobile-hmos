// The part of `ios/OpenCode/Server` the folder browser needs.
import { ServerPath } from './ServerPath';

export class OpenCodeServer {
  readonly url: string;
  readonly username: string;
  readonly password: string;
  readonly name: string | undefined;

  constructor(url: string, username: string = '', password: string = '', name?: string) {
    this.url = url;
    this.username = username;
    this.password = password;
    this.name = name;
  }
}

/** One folder on the server and the folders directly inside it, as absolute paths. */
export class OpenCodeDirectoryListing {
  readonly directory: string;
  readonly folders: string[];

  constructor(directory: string, folders: string[]) {
    this.directory = directory;
    this.folders = folders;
  }
}

export class OpenCodeProject {
  readonly id: string;
  readonly name: string;
  readonly directory: string;

  constructor(id: string, name: string, directory: string) {
    this.id = id;
    this.name = name;
    this.directory = directory;
  }

  /** A folder chosen on the server: the known project there, or one named by the folder. */
  static folder(directory: string, among: OpenCodeProject[]): OpenCodeProject {
    const known = among.find((project) => project.directory === directory);
    if (known !== undefined) {
      return known;
    }
    const name = ServerPath.isUserHomeFolder(directory) ? 'Home' : ServerPath.lastComponent(directory);
    return new OpenCodeProject(`folder:${directory}`, name, directory);
  }
}

export class OpenCodeClientError extends Error {
  readonly statusCode: number | undefined;

  constructor(message: string, statusCode?: number) {
    super(message);
    this.statusCode = statusCode;
  }
}

export interface OpenCodeClient {
  /** `GET /api/fs/list`; `undefined` is the server's default folder. Rejects with `OpenCodeClientError`. */
  listDirectory(server: OpenCodeServer, path: string | undefined): Promise<OpenCodeDirectoryListing>;
}

/** An error message fit to show, or `undefined` for raw transport and HTTP text. */
export function sanitizedDetail(message: string | undefined): string | undefined {
  const trimmed = message?.trim();
  if (trimmed === undefined || trimmed === '' || trimmed.startsWith('Couldn’t') ||
    trimmed.startsWith('The server returned HTTP ') || trimmed.toLowerCase().includes('the operation couldn') ||
    trimmed.includes('ErrorDomain') || trimmed.includes('kCFErrorDomain') ||
    trimmed.includes('OpenCodeClientError') || trimmed.includes('NSError')) {
    return undefined;
  }
  return trimmed;
}
