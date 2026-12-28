// The system's own pickers, so the app needs no photo or file permission.
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { camera, cameraPicker } from '@kit.CameraKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { ServerID } from 'core';
import { Attachment } from './Attachment';

const LONGEST_SIDE = 1568;
const JPEG_QUALITY = 80;
const MAX_FILE = 5 * 1024 * 1024;

export class AttachmentPicker {
  static async photos(): Promise<Attachment[]> {
    const options = new photoAccessHelper.PhotoSelectOptions();
    options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
    options.maxSelectNumber = 5;
    const picked = await new photoAccessHelper.PhotoViewPicker().select(options);
    const found: Attachment[] = [];
    for (const uri of picked.photoUris) {
      found.push(await AttachmentPicker.photo(uri));
    }
    return found;
  }

  static async camera(context: common.UIAbilityContext): Promise<Attachment[]> {
    const taken = await cameraPicker.pick(context, [cameraPicker.PickerMediaType.PHOTO],
      { cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK });
    return taken.resultCode === 0 && taken.resultUri !== '' ? [await AttachmentPicker.photo(taken.resultUri)] : [];
  }

  static async files(context: common.UIAbilityContext): Promise<Attachment[]> {
    const uris = await new picker.DocumentViewPicker(context).select({ maxSelectNumber: 5 });
    const found: Attachment[] = [];
    for (const uri of uris) {
      const name = new fileUri.FileUri(uri).name;
      if (/\.(png|jpe?g|webp|gif|heic|heif)$/i.test(name)) {
        found.push(await AttachmentPicker.photo(uri));
        continue;
      }
      const bytes = AttachmentPicker.read(uri);
      const type = /\.pdf$/i.test(name) ? 'application/pdf' : 'text/plain';
      found.push(new Attachment(ServerID.next('att_'), name,
        `data:${type};base64,${new util.Base64Helper().encodeToStringSync(bytes)}`, false));
    }
    return found;
  }

  /** Re-encoded small, which also drops the photo's location and other metadata. */
  private static async photo(uri: string): Promise<Attachment> {
    const file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
    const source = image.createImageSource(file.fd);
    try {
      const size = source.getImageInfoSync(0).size;
      const scale = Math.min(1, LONGEST_SIDE / Math.max(size.width, size.height));
      const pixels = await source.createPixelMap({
        desiredSize: { width: Math.round(size.width * scale), height: Math.round(size.height * scale) }
      });
      const packed = await image.createImagePacker().packToData(pixels, { format: 'image/jpeg', quality: JPEG_QUALITY });
      await pixels.release();
      return new Attachment(ServerID.next('att_'), 'Photo.jpg',
        `data:image/jpeg;base64,${new util.Base64Helper().encodeToStringSync(new Uint8Array(packed))}`, true);
    } finally {
      await source.release();
      fileIo.closeSync(file);
    }
  }

  private static read(uri: string): Uint8Array {
    const file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
    try {
      const size = fileIo.statSync(file.fd).size;
      if (size > MAX_FILE) {
        throw new Error('Choose a file smaller than 5 MB');
      }
      const buffer = new ArrayBuffer(size);
      fileIo.readSync(file.fd, buffer);
      return new Uint8Array(buffer);
    } finally {
      fileIo.closeSync(file);
    }
  }
}
