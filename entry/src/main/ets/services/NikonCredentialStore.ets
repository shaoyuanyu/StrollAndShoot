/**
 * 尼康云创「保存密码」用的本地凭据存储。
 *
 * 只保存用户显式勾选后的账号与密码，且整段 JSON 都放进 Asset Store 的
 * Tag.SECRET：加解密与访问控制由关键资产存储服务在安全环境中完成
 * （AES256-GCM，密钥在通用密钥库），不写进 Preferences，也不手搓加密。
 *
 * 别名是固定的业务标识；账号和密码都不出现在 alias / data label 里。
 * 未勾选保存的用户不会调用 save()，登录成功后会调用 clear() 清掉旧记录。
 */
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';

const DOMAIN: number = 0x0000;
const TAG: string = 'NikonCredentialStore';
const ALIAS: string = 'nikon_cloud_saved_login';
const NOT_FOUND: number = 24000002;

export interface NikonSavedCredential {
  username: string;
  password: string;
}

/** JSON 载荷用类而不是无类型字面量，避免 ArkTS 的 untyped object 检查。 */
class CredentialPayload {
  username: string;
  password: string;

  constructor(username: string, password: string) {
    this.username = username;
    this.password = password;
  }
}

export class NikonCredentialStore {
  private static readonly instance: NikonCredentialStore = new NikonCredentialStore();

  static getInstance(): NikonCredentialStore {
    return NikonCredentialStore.instance;
  }

  /** 读取已保存的账号密码；没有记录、记录损坏或服务不可用时返回 null。 */
  async load(): Promise<NikonSavedCredential | null> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.encode(ALIAS));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const result = await asset.query(query);
      if (result.length === 0) return null;
      const stored = result[0].get(asset.Tag.SECRET);
      if (stored === undefined) return null;
      const secret = stored as Uint8Array;
      if (secret.length === 0) return null;
      const text = util.TextDecoder.create('utf-8').decodeToString(secret);
      const payload = JSON.parse(text) as CredentialPayload;
      if (payload.username === '' || payload.password === '') return null;
      return { username: payload.username, password: payload.password };
    } catch (e) {
      const err = e as BusinessError;
      if (err.code !== NOT_FOUND) {
        this.warn(`load failed: ${err.code} ${err.message}`);
      }
      return null;
    }
  }

  /** 用户勾选保存且登录成功后调用；同别名记录会被覆盖。 */
  async save(username: string, password: string): Promise<boolean> {
    if (username === '' || password === '') return false;
    const attrs: asset.AssetMap = new Map();
    attrs.set(asset.Tag.SECRET, this.encode(JSON.stringify(new CredentialPayload(username, password))));
    attrs.set(asset.Tag.ALIAS, this.encode(ALIAS));
    // 首次解锁后可读；不需要额外的锁屏密码绑定，模拟器上也能验收。
    attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    attrs.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    try {
      await asset.add(attrs);
      return true;
    } catch (e) {
      const err = e as BusinessError;
      this.warn(`save failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 用户取消勾选或登录成功但未勾选保存时调用。 */
  async clear(): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.encode(ALIAS));
    try {
      await asset.remove(query);
    } catch (e) {
      const err = e as BusinessError;
      if (err.code !== NOT_FOUND) {
        this.warn(`clear failed: ${err.code} ${err.message}`);
      }
    }
  }

  private encode(text: string): Uint8Array {
    return new util.TextEncoder().encodeInto(text);
  }

  private warn(message: string): void {
    hilog.warn(DOMAIN, TAG, '%{public}s', message);
  }
}
