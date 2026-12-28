/*
 * OHOS port of flutter_secure_storage.
 *
 * Values are stored in the system Asset Store (encrypted at rest, app-scoped).
 * Existing installs used plain-text preferences because the old RSA/AES path
 * failed on this device; read() migrates each legacy value on first access,
 * and write() removes the plain-text copy after the asset write succeeds.
 * If the Asset Store is unavailable, the implementation falls back to the old
 * preferences path so sign-in never becomes impossible because of a migration.
 */
import { preferences } from '@kit.ArkData';
import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';

interface KeyPrefixInterface {
  get getKeyPrefix(): string;
  set setKeyPrefix(value: string);
}

const TAG: string = 'SecureStorage::FlutterSecureStorage';
const ASSET_NOT_FOUND: number = 24000002;
const ASSET_DUPLICATED: number = 24000003;

export default class FlutterSecureStorage implements KeyPrefixInterface {
  private context: Context | null = null;
  protected ELEMENT_PREFERENCES_KEY_PREFIX: string = '';
  public options: Map<String, Object> = new Map();
  private SHARED_PREFERENCES_NAME: string = 'FlutterSecureStorage';
  private ASSET_INDEX_KEY: string = '__hermes_secure_asset_keys_v1';
  private dataPreferences: preferences.Preferences | null = null;
  private encoder: util.TextEncoder = new util.TextEncoder();
  private decoder: util.TextDecoder = new util.TextDecoder();

  constructor(context: Context, options: Map<String, Object>) {
    this.context = context;
    this.options = options;
    this.setKeyPrefix = 'VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIHNlY3VyZSBzdG9yYWdlCg';
  }

  public async write(key: string, value: string): Promise<void> {
    const prefs = this.ensureInitialized();
    if (!prefs) {
      throw new Error('secure storage unavailable');
    }
    // AssetStore's ALIAS tag is capped at 256 bytes. Some routing keys are
    // longer than that; they are not credentials, so keep them in the app's
    // private preferences instead of letting AssetStore throw a FATAL on
    // every read/delete.
    if (this.isAliasTooLong(key)) {
      await prefs.put(key, value);
      await prefs.flush();
      return;
    }
    // AssetStore has a per-entry limit. Large cold-start snapshots (especially
    // cold_start_index_v1) are routing data, not credentials; keep them in the
    // app-private preferences file instead of producing a FATAL AssetTag error
    // and retrying the same oversized value on every launch.
    if (this.isAssetValueTooLarge(value)) {
      await prefs.put(key, value);
      await prefs.flush();
      return;
    }
    // Preferred path: system asset store. Keep the legacy value if the store
    // is missing so an OS/device without it still has a working login.
    try {
      await this.putAsset(key, value);
    } catch (e) {
      console.error(TAG, 'asset write failed; using legacy preferences: ' + JSON.stringify(e));
      await prefs.put(key, value);
      await prefs.flush();
      return;
    }
    try {
      await prefs.delete(key);
      await prefs.flush();
      await this.addIndexKey(prefs, key);
    } catch (e) {
      // The asset is already durable; a stale plain-text copy is still safe
      // to read on the next launch, so do not turn this into a write failure.
      console.error(TAG, 'asset written but legacy cleanup failed: ' + JSON.stringify(e));
    }
  }

  public async read(key: string): Promise<string> {
    const prefs = this.ensureInitialized();
    if (!prefs) return '';
    if (this.isAliasTooLong(key)) {
      const legacy = prefs.getSync(key, '') as string;
      return typeof legacy === 'string' ? legacy : '';
    }
    const fromAsset = await this.getAsset(key);
    if (fromAsset !== null) {
      // A legacy plain-text copy can survive a previous failed cleanup. Once
      // the asset is readable, the duplicate must go.
      await this.removeLegacyCopy(prefs, key);
      return fromAsset;
    }
    const legacy = prefs.getSync(key, '') as string;
    if (typeof legacy !== 'string' || legacy.length === 0) {
      return '';
    }
    // First access after upgrade: migrate plain text to the asset store.
    // Oversized routing snapshots stay in preferences; retrying them against
    // AssetStore only produces the FATAL AssetTag error on every launch.
    if (!this.isAssetValueTooLarge(legacy)) {
      try {
        await this.putAsset(key, legacy);
        await prefs.delete(key);
        await prefs.flush();
        await this.addIndexKey(prefs, key);
      } catch (e) {
        // Keep the legacy value readable; a later launch can retry migration.
        console.error(TAG, 'legacy value could not be migrated: ' + JSON.stringify(e));
      }
    }
    return legacy;
  }

  public async readAll(): Promise<Map<string, string>> {
    const all: Map<string, string> = new Map();
    const prefs = this.ensureInitialized();
    if (!prefs) return all;
    const aliases = this.knownAliases(prefs);
    for (const alias of aliases) {
      const value = await this.read(alias);
      if (value.length > 0) {
        all.set(alias, value);
      }
    }
    return all;
  }

  /// One-shot migration for every legacy plain-text key. Called when the
  /// plugin attaches; failures leave the old value readable for a later retry.
  public async migrateLegacy(): Promise<void> {
    const prefs = this.ensureInitialized();
    if (!prefs) return;
    for (const alias of this.knownAliases(prefs)) {
      if (this.isAliasTooLong(alias)) continue;
      const legacy = prefs.getSync(alias, '') as string;
      if (typeof legacy !== 'string' || legacy.length === 0) continue;
      if (this.isAssetValueTooLarge(legacy)) continue;
      try {
        if (await this.getAsset(alias) === null) {
          await this.putAsset(alias, legacy);
        }
        await this.removeLegacyCopy(prefs, alias);
        await this.addIndexKey(prefs, alias);
      } catch (e) {
        console.error(TAG, 'legacy sweep failed for one key: ' + JSON.stringify(e));
      }
    }
  }

  public containsKey(key: string): boolean {
    const prefs = this.ensureInitialized();
    if (!prefs) return false;
    if (this.isAliasTooLong(key)) return prefs.hasSync(key);
    if (this.hasAsset(key)) return true;
    return prefs.hasSync(key);
  }

  public async delete(key: string): Promise<void> {
    const prefs = this.ensureInitialized();
    if (!prefs) return;
    if (!this.isAliasTooLong(key)) {
      await this.removeAsset(key);
    }
    await prefs.delete(key);
    await prefs.flush();
    await this.removeIndexKey(prefs, key);
  }

  public async deleteAll(): Promise<void> {
    const prefs = this.ensureInitialized();
    if (!prefs) return;
    const aliases = this.knownAliases(prefs);
    for (const alias of aliases) {
      await this.removeAsset(alias);
    }
    await prefs.clear();
    await prefs.flush();
  }

  public getResetOnError(): boolean {
    return this.options.has('resetOnError') && !!this.options.get('resetOnError');
  }

  get getKeyPrefix(): string {
    return this.ELEMENT_PREFERENCES_KEY_PREFIX;
  }

  set setKeyPrefix(key: string) {
    this.ELEMENT_PREFERENCES_KEY_PREFIX = key;
  }

  private toBytes(value: string): Uint8Array {
    return this.encoder.encodeInto(value);
  }

  /// AssetStore rejects oversized entries with AssetTag(0x30000001). 1 KiB is
  /// safely below the platform limit and keeps the large routing snapshots out
  /// of the encrypted store; their contents are not credentials.
  private isAssetValueTooLarge(value: string): boolean {
    return this.toBytes(value).length > 1024;
  }

  /// AssetStore rejects ALIAS values longer than 256 bytes (AssetTag limit).
  /// Long routing keys are not credentials; they stay in preferences.
  private isAliasTooLong(alias: string): boolean {
    return this.toBytes(alias).length > 256;
  }

  private fromBytes(value: Uint8Array): string {
    return this.decoder.decodeToString(value);
  }

  private errorCode(error: Object): number {
    return (error as BusinessError).code;
  }

  private async putAsset(alias: string, value: string): Promise<void> {
    const attrs: asset.AssetMap = new Map();
    attrs.set(asset.Tag.SECRET, this.toBytes(value));
    attrs.set(asset.Tag.ALIAS, this.toBytes(alias));
    attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    attrs.set(asset.Tag.AUTH_TYPE, asset.AuthType.NONE);
    attrs.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    try {
      await asset.add(attrs);
    } catch (e) {
      if (this.errorCode(e) !== ASSET_DUPLICATED) {
        throw new Error('asset add failed: ' + JSON.stringify(e));
      }
      // Older implementations may ignore CONFLICT_RESOLUTION on add.
      const query: asset.AssetMap = new Map();
      query.set(asset.Tag.ALIAS, this.toBytes(alias));
      const update: asset.AssetMap = new Map();
      update.set(asset.Tag.SECRET, this.toBytes(value));
      await asset.update(query, update);
    }
  }

  private async getAsset(alias: string): Promise<string | null> {
    try {
      const query: asset.AssetMap = new Map();
      query.set(asset.Tag.ALIAS, this.toBytes(alias));
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const rows: Array<asset.AssetMap> = await asset.query(query);
      if (rows.length === 0) return null;
      const secret = rows[0].get(asset.Tag.SECRET);
      if (secret instanceof Uint8Array) {
        return this.fromBytes(secret);
      }
      return null;
    } catch (e) {
      if (this.errorCode(e) !== ASSET_NOT_FOUND) {
        console.error(TAG, 'asset read failed: ' + JSON.stringify(e));
      }
      return null;
    }
  }

  private hasAsset(alias: string): boolean {
    try {
      const query: asset.AssetMap = new Map();
      query.set(asset.Tag.ALIAS, this.toBytes(alias));
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ATTRIBUTES);
      return asset.querySync(query).length > 0;
    } catch (e) {
      if (this.errorCode(e) !== ASSET_NOT_FOUND) {
        console.error(TAG, 'asset contains check failed: ' + JSON.stringify(e));
      }
      return false;
    }
  }

  private async removeAsset(alias: string): Promise<void> {
    if (this.isAliasTooLong(alias)) return;
    try {
      const query: asset.AssetMap = new Map();
      query.set(asset.Tag.ALIAS, this.toBytes(alias));
      await asset.remove(query);
    } catch (e) {
      if (this.errorCode(e) !== ASSET_NOT_FOUND) {
        console.error(TAG, 'asset delete failed: ' + JSON.stringify(e));
      }
    }
  }

  private readIndex(prefs: preferences.Preferences): string[] {
    try {
      const raw = prefs.getSync(this.ASSET_INDEX_KEY, '') as string;
      if (typeof raw !== 'string' || raw.length === 0) return [];
      const parsed = JSON.parse(raw) as string[];
      if (!(parsed instanceof Array)) return [];
      return parsed.filter((item: string) => typeof item === 'string' && item.length > 0);
    } catch (e) {
      console.error(TAG, 'asset index parse failed: ' + JSON.stringify(e));
      return [];
    }
  }

  private async saveIndex(prefs: preferences.Preferences, keys: string[]): Promise<void> {
    await prefs.put(this.ASSET_INDEX_KEY, JSON.stringify(keys));
    await prefs.flush();
  }

  private async removeLegacyCopy(prefs: preferences.Preferences, key: string): Promise<void> {
    try {
      if (prefs.hasSync(key)) {
        await prefs.delete(key);
        await prefs.flush();
      }
    } catch (e) {
      console.error(TAG, 'legacy cleanup failed: ' + JSON.stringify(e));
    }
  }

  private async addIndexKey(prefs: preferences.Preferences, key: string): Promise<void> {
    const keys = this.readIndex(prefs);
    if (keys.indexOf(key) < 0) {
      keys.push(key);
      await this.saveIndex(prefs, keys);
    }
  }

  private async removeIndexKey(prefs: preferences.Preferences, key: string): Promise<void> {
    const keys = this.readIndex(prefs);
    const next = keys.filter((item: string) => item !== key);
    if (next.length !== keys.length) {
      await this.saveIndex(prefs, next);
    }
  }

  private knownAliases(prefs: preferences.Preferences): string[] {
    const seen: Set<string> = new Set();
    for (const key of this.readIndex(prefs)) {
      if (key !== this.ASSET_INDEX_KEY) seen.add(key);
    }
    const raw = prefs.getAllSync();
    for (const key of Object.keys(raw as Record<string, Object>)) {
      if (key !== this.ASSET_INDEX_KEY) seen.add(key);
    }
    return Array.from(seen);
  }

  private ensureInitialized(): preferences.Preferences | null {
    this.ensureOptions();
    if (!this.dataPreferences) {
      try {
        this.dataPreferences = preferences.getPreferencesSync(this.context as Context,
          { name: this.SHARED_PREFERENCES_NAME });
      } catch (e) {
        console.error(TAG, 'preferences initialization failure: ' + JSON.stringify(e));
      }
    }
    return this.dataPreferences;
  }

  protected ensureOptions(): void {
    const name = this.options.get('sharedPreferencesName') as string;
    if (name) {
      this.SHARED_PREFERENCES_NAME = name;
    }
    const prefix = this.options.get('preferencesKeyPrefix') as string;
    if (prefix) {
      this.setKeyPrefix = prefix;
    }
  }
}
