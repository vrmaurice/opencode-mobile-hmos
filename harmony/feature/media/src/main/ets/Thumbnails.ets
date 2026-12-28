// Small pictures of attachments, decoded off the UI thread and kept while they're likely to be seen again.
import { common } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { pdfService } from '@kit.PDFKit';
import { filePreview } from '@kit.PreviewKit';
import { MessageAttachment } from './MessageAttachment';

const KEPT = 40;
/** The shorter side, in pixels: a 220 vp tile on a dense screen. */
const SIDE = 720;

export class Thumbnails {
  private static loaded: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();

  static cached(attachment: MessageAttachment): image.PixelMap | undefined {
    return Thumbnails.loaded.get(attachment.key);
  }

  /** `undefined` when it can't be drawn. */
  static async load(attachment: MessageAttachment, context: common.UIAbilityContext): Promise<image.PixelMap | undefined> {
    const known = Thumbnails.cached(attachment);
    if (known !== undefined) {
      return known;
    }
    try {
      const pixels = attachment.isImage ? await Thumbnails.picture(attachment) :
        attachment.isPdf && attachment.data !== '' ? Thumbnails.firstPage(attachment, context) : undefined;
      if (pixels !== undefined) {
        Thumbnails.loaded.set(attachment.key, pixels);
        if (Thumbnails.loaded.size > KEPT) {
          // Dropped, not released: a row may still be drawing it.
          Thumbnails.loaded.delete(Array.from(Thumbnails.loaded.keys())[0]);
        }
      }
      return pixels;
    } catch (error) {
      return undefined;
    }
  }

  private static async picture(attachment: MessageAttachment): Promise<image.PixelMap> {
    const source = image.createImageSource(attachment.decoded().buffer as ArrayBuffer);
    try {
      const size = (await source.getImageInfo()).size;
      const scale = Math.min(1, SIDE / Math.min(size.width, size.height));
      return await source.createPixelMap({
        desiredSize: { width: Math.round(size.width * scale), height: Math.round(size.height * scale) }
      });
    } finally {
      await source.release();
    }
  }

  private static firstPage(attachment: MessageAttachment, context: common.UIAbilityContext): image.PixelMap | undefined {
    const document = new pdfService.PdfDocument();
    if (document.loadDocument(AttachmentFiles.write(attachment, context)) !== pdfService.ParseResult.PARSE_SUCCESS) {
      return undefined;
    }
    try {
      return document.getPage(0).getPagePixelMap();
    } finally {
      document.releaseDocument();
    }
  }
}

export class AttachmentFiles {
  /** Shows it in the system's own preview window. */
  static async preview(attachment: MessageAttachment, context: common.UIAbilityContext): Promise<void> {
    await filePreview.openPreview(context, {
      title: attachment.name,
      uri: fileUri.getUriFromPath(AttachmentFiles.write(attachment, context)),
      mimeType: attachment.isText ? 'text/plain' : attachment.mime
    });
  }

  /** One file per attachment in the cache folder, which the system may empty. */
  static write(attachment: MessageAttachment, context: common.UIAbilityContext): string {
    const folder = `${context.cacheDir}/attachments/${attachment.id.replace(/[^\w-]/g, '_')}`;
    const path = `${folder}/${attachment.name.replace(/[\/\\\u0000]/g, '_')}`;
    if (!fileIo.accessSync(path)) {
      fileIo.mkdirSync(folder, true);
      const file = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY);
      try {
        fileIo.writeSync(file.fd, attachment.decoded().buffer as ArrayBuffer);
      } finally {
        fileIo.closeSync(file);
      }
    }
    return path;
  }
}
