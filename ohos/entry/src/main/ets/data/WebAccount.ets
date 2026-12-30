/** Port of data/account/WebAccountRepository.kt — display metadata only. */
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { Context } from '@kit.AbilityKit';

export class WebAccount {
  userId: string;
  nickname: string;
  avatar: string;

  constructor(userId: string, nickname: string, avatar: string) {
    this.userId = userId;
    this.nickname = nickname;
    this.avatar = avatar;
  }
}

export class XhsWebSession {
  static readonly HOME: string = 'https://www.xiaohongshu.com/explore';

  static isTrusted(url: string): boolean {
    if (url === null || url === undefined) {
      return false;
    }
    const match = url.match(/^https:\/\/([^/?#]+)/i);
    if (match === null) {
      return false;
    }
    const host = match[1].toLowerCase();
    return host === 'xiaohongshu.com' || host === 'www.xiaohongshu.com' ||
      host === 'rednote.com' || host === 'www.rednote.com';
  }

  static desktopUserAgent(defaultUa: string): string {
    return defaultUa.replace(/\([^)]*\)/, '(X11; Linux x86_64)')
      .replace(' Version/4.0', '').replace(' Mobile', '');
  }
}

type AccountListener = (account: WebAccount | null) => void;

export class WebAccountRepository {
  private file: string = '';
  private account: WebAccount | null = null;
  private pendingWrite: Promise<void> = Promise.resolve();
  private savedJson: string = '';
  private listeners: AccountListener[] = [];

  async init(context: Context): Promise<void> {
    this.file = context.filesDir + '/web-account.json';
    try {
      const stat = fileIo.statSync(this.file);
      const f = fileIo.openSync(this.file, fileIo.OpenMode.READ_ONLY);
      const buf = new ArrayBuffer(stat.size);
      fileIo.readSync(f.fd, buf);
      fileIo.closeSync(f.fd);
      this.account = WebAccountRepository.parse(util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buf)));
    } catch (e) {
      this.account = null;
    }
  }

  get(): WebAccount | null {
    return this.account;
  }

  onChange(listener: AccountListener): void {
    this.listeners.push(listener);
  }

  /** Input from xhs_account.js; invalid payloads clear the stored account. */
  async update(raw: string): Promise<void> {
    this.account = WebAccountRepository.parse(raw);
    const json: string = this.account === null ? '{}' : JSON.stringify(this.account);
    // 页面加载和轮询可能同时返回，按更新顺序写入同一个文件。
    const write: Promise<void> = this.pendingWrite.then((): Promise<void> => this.persist(json));
    this.pendingWrite = write;
    for (const listener of this.listeners) {
      listener(this.account);
    }
    await write;
  }

  private async persist(json: string): Promise<void> {
    if (json === this.savedJson) {
      return;
    }
    this.savedJson = '';
    try {
      const file: fileIo.File = await fileIo.open(this.file,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        await fileIo.write(file.fd, json);
      } finally {
        await fileIo.close(file);
      }
      this.savedJson = json;
    } catch (e) {
    }
  }

  private static parse(raw: string): WebAccount | null {
    try {
      const obj = JSON.parse(raw) as Record<string, Object>;
      const id = String(obj['userId'] ?? '');
      if (!/^[a-fA-F0-9]{24}$/.test(id)) {
        return null;
      }
      const avatar = String(obj['avatar'] ?? '');
      if (avatar.length > 0 && !avatar.startsWith('https://')) {
        return new WebAccount(id, String(obj['nickname'] ?? '').substring(0, 200), '');
      }
      return new WebAccount(id, String(obj['nickname'] ?? '').substring(0, 200), avatar);
    } catch (e) {
      return null;
    }
  }
}
