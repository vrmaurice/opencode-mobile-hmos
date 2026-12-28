// A photo or file that went with a message, as the server lists it or as this phone sent it.
import { t } from 'core';
import { util } from '@kit.ArkTS';
import { MessageFile } from 'server';

const SNIPPET_LINES = 4;
/** Base64 characters enough for a snippet: a multiple of four. */
const SNIPPET_SOURCE = 800;

export class MessageAttachment {
  /** Stable while its message is, so a loaded picture is found again. */
  readonly id: string;
  readonly name: string;
  readonly mime: string;
  /** Base64; empty when the server kept only a reference. */
  readonly data: string;
  /** The first lines of a text file. */
  readonly snippet: string;

  constructor(id: string, name: string, mime: string, data: string) {
    this.id = id;
    this.name = name;
    this.mime = mime.toLowerCase();
    this.data = data;
    this.snippet = this.isText ? MessageAttachment.firstLines(data) : '';
  }

  static from(id: string, file: MessageFile): MessageAttachment {
    if (file.data === undefined && file.uri?.startsWith('data:')) {
      return MessageAttachment.fromUri(id, file.name ?? t('File'), file.uri);
    }
    return new MessageAttachment(id, file.name ?? t('File'), file.mime ?? '', file.data ?? '');
  }

  /** From a `data:` URI; anything else keeps only its name. */
  static fromUri(id: string, name: string, uri: string): MessageAttachment {
    const comma = uri.indexOf(',');
    const head = uri.substring(0, Math.max(0, comma));
    if (!head.startsWith('data:') || !head.endsWith(';base64')) {
      return new MessageAttachment(id, name, '', '');
    }
    return new MessageAttachment(id, name, head.substring(5).split(';')[0], uri.substring(comma + 1));
  }

  get isImage(): boolean {
    return this.mime.startsWith('image/') && this.data !== '';
  }

  get isPdf(): boolean {
    return this.mime === 'application/pdf';
  }

  get isText(): boolean {
    return this.mime.startsWith('text/') || this.mime === 'application/json';
  }

  /** Rows with equal keys draw the same; the data itself is too long to compare. */
  get key(): string {
    return `${this.id} ${this.name} ${this.mime} ${this.data.length}`;
  }

  get bytes(): number {
    return Math.floor(this.data.length * 3 / 4) - (this.data.endsWith('==') ? 2 : this.data.endsWith('=') ? 1 : 0);
  }

  /** “PDF · 1.2 MB”, “TS · 840 bytes”. */
  get summary(): string {
    const dot = this.name.lastIndexOf('.');
    const extension = dot > 0 && this.name.length - dot <= 6 ? this.name.substring(dot + 1).toUpperCase() : '';
    const kind = this.isPdf ? 'PDF' : extension !== '' ? extension : this.isText ? t('Text') : t('File');
    if (this.data === '') {
      return kind;
    }
    const size = this.bytes < 1024 ? t('{0} bytes', this.bytes) : this.bytes < 1024 * 1024 ?
      `${Math.round(this.bytes / 1024)} KB` : `${(this.bytes / 1024 / 1024).toFixed(1)} MB`;
    return `${kind} · ${size}`;
  }

  get uri(): string {
    return `data:${this.mime};base64,${this.data}`;
  }

  decoded(): Uint8Array {
    return new util.Base64Helper().decodeSync(this.data);
  }

  private static firstLines(data: string): string {
    try {
      const bytes = new util.Base64Helper().decodeSync(data.substring(0, SNIPPET_SOURCE));
      // A cut can split the last character.
      const text = util.TextDecoder.create('utf-8', { fatal: false }).decodeToString(bytes).replace(/\uFFFD+$/, '');
      return text.split('\n').filter((line) => line.trim() !== '').slice(0, SNIPPET_LINES).join('\n');
    } catch (error) {
      return '';
    }
  }
}
