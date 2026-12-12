/*
 * PortSaveToDevicePlugin —— hermes/save_to_device 的鸿蒙实现
 *
 * Android 侧用 SAF 的「保存到…」文档选择器 + 分块写入。鸿蒙这里用
 * DocumentViewPicker.save 取目标，再按分块写同一个文件。
 *
 * 方法（与 HermesSaveToDeviceHandler.kt 对齐）：
 *   pick {name} -> uri|null
 *   begin {uri} -> writer
 *   write {writer, bytes} -> 累计字节
 *   finish {writer} -> 字节
 *   abort {writer}
 *   copy {path|source, uri} -> 字节
 *   cancelPick
 *   view {uri}
 *   share {uri}
 *   delete {uri}
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec
} from '@ohos/flutter_ohos';
import { common, Want, wantConstant } from '@kit.AbilityKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { picker } from '@kit.CoreFileKit';
import systemShare from '@hms.collaboration.systemShare';
import { hlog, herr } from './Hlog';
import { BasePlugin, HermesHost } from './HermesNativePlugins';
import { guessMime } from './OpenLocalFile';

interface PortWriter {
  id: number;
  uri: string;
  file: fs.File;
  bytes: number;
}

export class PortSaveToDevicePlugin extends BasePlugin {
  private writers: Map<number, PortWriter> = new Map<number, PortWriter>();
  private nextWriter: number = 1;

  channelName(): string {
    return 'hermes/save_to_device';
  }

  className(): string {
    return 'PortSaveToDevicePlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.appContext = binding.getApplicationContext();
    const messenger: BinaryMessenger = binding.getBinaryMessenger();
    this.channel = new MethodChannel(messenger, this.channelName(), StandardMethodCodec.INSTANCE);
    this.channel.setMethodCallHandler(this);
    hlog(this.className() + ' attached');
  }

  handle(call: MethodCall, result: MethodResult): void {
    hlog('save_to_device.' + call.method);
    try {
      switch (call.method) {
        case 'pick':
          this.pick(call, result);
          break;
        case 'begin':
          this.begin(call, result);
          break;
        case 'write':
          this.write(call, result);
          break;
        case 'finish':
          this.finish(call, result);
          break;
        case 'abort':
          this.abort(call, result);
          break;
        case 'copy':
          this.copy(call, result);
          break;
        case 'cancelPick':
          result.success(null);
          break;
        case 'view':
          this.view(call, result);
          break;
        case 'share':
          this.share(call, result);
          break;
        case 'delete':
          this.removeFile(call, result);
          break;
        default:
          herr('unhandled save_to_device method ' + call.method);
          result.notImplemented();
          break;
      }
    } catch (e) {
      herr('save_to_device ' + call.method + ' failed: ' + JSON.stringify(e));
      result.error('failed', String(e), null);
    }
  }

  private ctx(): common.UIAbilityContext | null {
    return HermesHost.abilityContext;
  }

  private pathOf(uri: string): string {
    if (uri == null || uri.length === 0) {
      return '';
    }
    if (uri.startsWith('file://')) {
      return new fileUri.FileUri(uri).path;
    }
    return uri;
  }

  private pick(call: MethodCall, result: MethodResult): void {
    const name: string = call.argument('name') as string;
    const ctx = this.ctx();
    if (ctx == null) {
      result.error('no_context', 'no ability context', null);
      return;
    }
    const options = new picker.DocumentSaveOptions();
    options.newFileNames = [name == null || name.length === 0 ? 'hermes.txt' : name];
    const doc = new picker.DocumentViewPicker(ctx);
    doc.save(options)
      .then((uris: Array<string>) => {
        if (uris == null || uris.length === 0) {
          hlog('save picker cancelled');
          result.success(null);
          return;
        }
        hlog('save picker uri=' + uris[0]);
        result.success(uris[0]);
      })
      .catch((e: Object) => {
        herr('save picker failed: ' + JSON.stringify(e));
        result.error('picker_failed', String(e), null);
      });
  }

  private begin(call: MethodCall, result: MethodResult): void {
    const uri: string = call.argument('uri') as string;
    if (uri == null || uri.length === 0) {
      result.error('bad_uri', 'empty uri', null);
      return;
    }
    // Keep the DocumentViewPicker URI. The write permission is bound to this
    // URI, not to a bare /storage/... path: resolving it with FileUri.path
    // loses the grant and open/copy fail with an "unexpected" HarmonyOS error.
    const file = fs.openSync(uri, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    const id = this.nextWriter++;
    this.writers.set(id, { id: id, uri: uri, file: file, bytes: 0 });
    hlog('begin writer=' + id + ' uri=' + uri);
    result.success(id);
  }

  private write(call: MethodCall, result: MethodResult): void {
    const id: number = call.argument('writer') as number;
    const bytes = call.argument('bytes') as Uint8Array;
    const w = this.writers.get(id);
    if (w == null) {
      result.error('no_writer', 'writer ' + id + ' not found', null);
      return;
    }
    if (bytes != null) {
      const written = fs.writeSync(w.file.fd, bytes.buffer as ArrayBuffer);
      w.bytes += written;
    }
    result.success(w.bytes);
  }

  private finish(call: MethodCall, result: MethodResult): void {
    const id: number = call.argument('writer') as number;
    const w = this.writers.get(id);
    if (w == null) {
      result.error('no_writer', 'writer ' + id + ' not found', null);
      return;
    }
    this.writers.delete(id);
    try {
      fs.closeSync(w.file);
      hlog('finish writer=' + id + ' bytes=' + w.bytes);
      result.success(w.bytes);
    } catch (e) {
      herr('finish close failed: ' + JSON.stringify(e));
      this.unlink(w.uri);
      result.error('close_failed', String(e), null);
    }
  }

  private abort(call: MethodCall, result: MethodResult): void {
    const id: number = call.argument('writer') as number;
    const w = this.writers.get(id);
    if (w != null) {
      this.writers.delete(id);
      try {
        fs.closeSync(w.file);
      } catch (e) {
        // 已经关了就算了
      }
      this.unlink(w.uri);
    }
    result.success(null);
  }

  private copy(call: MethodCall, result: MethodResult): void {
    const sourcePath: string = call.argument('path') as string;
    const sourceUri: string = call.argument('source') as string;
    const targetUri: string = call.argument('uri') as string;
    // Source is either an app-sandbox path or a URI granted by a previous
    // picker; both are accepted by fs.openSync. The target must stay a URI:
    // converting it to FileUri.path loses the write grant.
    const src = sourcePath != null && sourcePath.length > 0 ? sourcePath : sourceUri;
    if (src == null || src.length === 0 || targetUri == null || targetUri.length === 0) {
      result.error('bad_args', 'source/target empty', null);
      return;
    }
    let srcFile: fs.File | null = null;
    let dstFile: fs.File | null = null;
    try {
      srcFile = fs.openSync(src, fs.OpenMode.READ_ONLY);
      dstFile = fs.openSync(targetUri, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      // Copy through the two descriptors. fs.copyFileSync on a document URI
      // is not portable across HarmonyOS versions; read/write is the same
      // path the block-based save uses and keeps the URI grant alive.
      const buffer = new ArrayBuffer(256 * 1024);
      let read = 0;
      let written = 0;
      while ((read = fs.readSync(srcFile.fd, buffer)) > 0) {
        fs.writeSync(dstFile.fd, buffer.slice(0, read));
        written += read;
      }
      hlog('copy bytes=' + written);
      result.success(written);
    } catch (e) {
      herr('copy failed: ' + JSON.stringify(e));
      this.unlink(targetUri);
      result.error('copy_failed', String(e), null);
    } finally {
      if (srcFile != null) {
        try { fs.closeSync(srcFile); } catch (e) { /* already closed */ }
      }
      if (dstFile != null) {
        try { fs.closeSync(dstFile); } catch (e) { /* already closed */ }
      }
    }
  }

  private view(call: MethodCall, result: MethodResult): void {
    const uri: string = call.argument('uri') as string;
    const ctx = this.ctx();
    if (ctx == null) {
      result.error('no_context', 'no ability context', null);
      return;
    }
    const guessed = guessMime(uri);
    const want: Want = {
      action: 'ohos.want.action.viewData',
      uri: uri,
      flags: wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION
    };
    if (guessed.length > 0) {
      want.type = guessed;
    }
    ctx.startAbility(want)
      .then(() => result.success(null))
      .catch((e: Object) => {
        herr('view failed: ' + JSON.stringify(e));
        result.error('view_failed', String(e), null);
      });
  }

  private share(call: MethodCall, result: MethodResult): void {
    const uri: string = call.argument('uri') as string;
    const ctx = this.ctx();
    if (ctx == null) {
      result.error('no_context', 'no ability context', null);
      return;
    }
    const record: systemShare.SharedRecord = { utd: 'general.file', uri: uri };
    const data = new systemShare.SharedData(record);
    const controller = new systemShare.ShareController(data);
    controller.show(ctx, {
      selectionMode: systemShare.SelectionMode.SINGLE,
      previewMode: systemShare.SharePreviewMode.DETAIL
    })
      .then(() => result.success(null))
      .catch((e: Object) => {
        herr('document share failed: ' + JSON.stringify(e));
        result.error('share_failed', String(e), null);
      });
  }

  private removeFile(call: MethodCall, result: MethodResult): void {
    const uri: string = call.argument('uri') as string;
    this.unlink(uri);
    result.success(null);
  }

  private unlink(uri: string): void {
    try {
      // Keep the picker URI first: it carries the grant. Bare paths are only
      // a fallback for app-sandbox files.
      if (fs.accessSync(uri)) {
        fs.unlinkSync(uri);
        hlog('deleted uri');
        return;
      }
    } catch (e) {
      try {
        const path = this.pathOf(uri);
        if (path.length > 0 && fs.accessSync(path)) {
          fs.unlinkSync(path);
          hlog('deleted ' + path);
        }
      } catch (e2) {
        herr('unlink failed: ' + JSON.stringify(e2));
      }
    }
  }
}
