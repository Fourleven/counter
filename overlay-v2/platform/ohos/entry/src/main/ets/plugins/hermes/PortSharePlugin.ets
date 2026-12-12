/*
 * PortSharePlugin —— share_plus 的鸿蒙原生实现
 *
 * 通道：dev.fluttercommunity.plus/share（插件默认 MethodChannel）
 * Dart 侧 SharePlatform 默认就用 MethodChannelShare，不需要打补丁。
 *
 * 方法：share(text, subject) / shareUri(uri) / shareFiles(paths, mimeTypes, text)
 * 落地：系统分享面板 systemShare（@hms.collaboration.systemShare）
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec
} from '@ohos/flutter_ohos';
import { common } from '@kit.AbilityKit';
import { fileUri } from '@kit.CoreFileKit';
import systemShare from '@hms.collaboration.systemShare';
import { hlog, herr } from './Hlog';
import { BasePlugin, HermesHost } from './HermesNativePlugins';

export class PortSharePlugin extends BasePlugin {
  channelName(): string {
    return 'dev.fluttercommunity.plus/share';
  }

  className(): string {
    return 'PortSharePlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.appContext = binding.getApplicationContext();
    const messenger: BinaryMessenger = binding.getBinaryMessenger();
    this.channel = new MethodChannel(messenger, this.channelName(), StandardMethodCodec.INSTANCE);
    this.channel.setMethodCallHandler(this);
    hlog(this.className() + ' attached');
  }

  handle(call: MethodCall, result: MethodResult): void {
    hlog('share.' + call.method);
    try {
      switch (call.method) {
        case 'share':
          this.shareText(call, result);
          break;
        case 'shareUri':
          this.shareUri(call, result);
          break;
        case 'shareFiles':
          this.shareFiles(call, result);
          break;
        default:
          herr('unhandled share method ' + call.method);
          result.success('dev.fluttercommunity.plus/share/unavailable');
          break;
      }
    } catch (e) {
      herr('share ' + call.method + ' failed: ' + JSON.stringify(e));
      result.error('share_failed', String(e), null);
    }
  }

  private ctx(): common.UIAbilityContext | null {
    return HermesHost.abilityContext;
  }

  private shareText(call: MethodCall, result: MethodResult): void {
    const text: string = call.argument('text') as string;
    const subject: string = call.argument('subject') as string;
    const record: systemShare.SharedRecord = {
      utd: 'general.plain-text',
      content: text == null ? '' : text,
      title: subject == null ? '' : subject
    };
    this.showShare(record, result);
  }

  private shareUri(call: MethodCall, result: MethodResult): void {
    const uri: string = call.argument('uri') as string;
    const record: systemShare.SharedRecord = {
      utd: 'general.hyperlink',
      content: uri == null ? '' : uri
    };
    this.showShare(record, result);
  }

  private shareFiles(call: MethodCall, result: MethodResult): void {
    const paths = call.argument('paths') as Array<string>;
    const mimeTypes = call.argument('mimeTypes') as Array<string>;
    const text = call.argument('text') as string;
    if (paths == null || paths.length === 0) {
      result.error('no_files', 'paths empty', null);
      return;
    }
    const records: Array<systemShare.SharedRecord> = [];
    for (let i = 0; i < paths.length; i++) {
      const mime: string = (mimeTypes != null && i < mimeTypes.length) ? mimeTypes[i] : 'application/octet-stream';
      records.push({
        utd: this.utdForMime(mime),
        uri: fileUri.getUriFromPath(paths[i]),
        title: this.baseName(paths[i])
      });
    }
    if (text != null && text.length > 0) {
      records.push({ utd: 'general.plain-text', content: text });
    }
    const data = new systemShare.SharedData(records[0]);
    for (let i = 1; i < records.length; i++) {
      data.addRecord(records[i]);
    }
    this.showData(data, records.length > 1, result);
  }

  private showShare(record: systemShare.SharedRecord, result: MethodResult): void {
    const data = new systemShare.SharedData(record);
    this.showData(data, false, result);
  }

  private showData(data: systemShare.SharedData, batch: boolean, result: MethodResult): void {
    const ctx = this.ctx();
    if (ctx == null) {
      result.error('no_context', 'no ability context', null);
      return;
    }
    const controller = new systemShare.ShareController(data);
    const options: systemShare.ShareControllerOptions = {
      selectionMode: batch ? systemShare.SelectionMode.BATCH : systemShare.SelectionMode.SINGLE,
      previewMode: systemShare.SharePreviewMode.DETAIL
    };
    controller.show(ctx, options)
      .then(() => {
        hlog('share panel shown');
        result.success('dev.fluttercommunity.plus/share/success');
      })
      .catch((e: Object) => {
        herr('share show failed: ' + JSON.stringify(e));
        // 用户取消不是错误，交给 Dart 侧按 unavailable 处理
        result.success('dev.fluttercommunity.plus/share/dismissed');
      });
  }

  private utdForMime(mime: string): string {
    if (mime.startsWith('image/')) {
      return 'general.image';
    }
    if (mime.startsWith('video/')) {
      return 'general.video';
    }
    if (mime.startsWith('audio/')) {
      return 'general.audio';
    }
    if (mime.startsWith('text/')) {
      return 'general.plain-text';
    }
    return 'general.file';
  }

  private baseName(path: string): string {
    const slash = path.lastIndexOf('/');
    return slash >= 0 ? path.substring(slash + 1) : path;
  }
}
