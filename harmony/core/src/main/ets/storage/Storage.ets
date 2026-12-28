// Plain settings in Preferences; passwords and tokens only in Asset Store, encrypted by the system.
import { asset } from '@kit.AssetStoreKit';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { AppLog } from '../AppLog';

export interface KeyValueStore {
  read(key: string): string | undefined;
  write(key: string, value: string | undefined): void;
}

export class PreferencesStore implements KeyValueStore {
  private store: preferences.Preferences;

  constructor(context: common.Context, name: string) {
    this.store = preferences.getPreferencesSync(context, { name: name });
  }

  read(key: string): string | undefined {
    const value = this.store.getSync(key, '') as string;
    return value === '' ? undefined : value;
  }

  write(key: string, value: string | undefined): void {
    if (value === undefined) {
      this.store.deleteSync(key);
    } else {
      this.store.putSync(key, value);
    }
    this.store.flush().catch(() => AppLog.error('app', `Couldn’t save ${key}`));
  }
}

export class SecretStore implements KeyValueStore {
  read(key: string): string | undefined {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, SecretStore.bytes(key));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const found = asset.querySync(query);
      const secret = found.length > 0 ? found[0].get(asset.Tag.SECRET) as Uint8Array : undefined;
      return secret === undefined ? undefined : util.TextDecoder.create('utf-8').decodeToString(secret);
    } catch (error) {
      return undefined;
    }
  }

  write(key: string, value: string | undefined): void {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, SecretStore.bytes(key));
    try {
      asset.removeSync(query);
    } catch (error) {
      // Nothing was stored under it.
    }
    if (value === undefined) {
      return;
    }
    query.set(asset.Tag.SECRET, SecretStore.bytes(value));
    query.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    query.set(asset.Tag.SYNC_TYPE, asset.SyncType.THIS_DEVICE);
    try {
      asset.addSync(query);
    } catch (error) {
      AppLog.error('app', `Couldn’t save a secret: ${(error as Error).message}`);
    }
  }

  private static bytes(text: string): Uint8Array {
    return new util.TextEncoder().encodeInto(text);
  }
}

/** For tests: nothing is kept. */
export class MemoryStore implements KeyValueStore {
  readonly values: Map<string, string> = new Map<string, string>();

  read(key: string): string | undefined {
    return this.values.get(key);
  }

  write(key: string, value: string | undefined): void {
    if (value === undefined) {
      this.values.delete(key);
    } else {
      this.values.set(key, value);
    }
  }
}
