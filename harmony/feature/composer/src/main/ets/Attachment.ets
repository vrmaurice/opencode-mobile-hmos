export class Attachment {
  readonly id: string;
  readonly name: string;
  /** A `data:` URI, ready to send. */
  readonly uri: string;
  readonly isImage: boolean;

  constructor(id: string, name: string, uri: string, isImage: boolean) {
    this.id = id;
    this.name = name;
    this.uri = uri;
    this.isImage = isImage;
  }
}
