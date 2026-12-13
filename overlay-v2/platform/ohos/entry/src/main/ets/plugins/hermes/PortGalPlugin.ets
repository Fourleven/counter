/*
 * PortGalPlugin —— gal 的鸿蒙原生实现（存图片/视频到相册）
 *
 * 通道：gal
 * 方法：putImage {path, album} / putVideo {path, album} / open / hasAccess / requestAccess
 *
 * 存相册不走 READ_IMAGEVIDEO（那是 system_basic，第三方申请会被安装器拒），
 * 改走系统相册的「保存确认」接口 showAssetsCreationDialog：
 * 用户点同意后拿到一个永久可写的目标 uri，再把沙盒里的文件写进去。
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec
} from '@ohos/flutter_ohos';
import { common, Want } from '@kit.AbilityKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { hlog, herr } from './Hlog';
import { BasePlugin, HermesHost } from './HermesNativePlugins';

export class PortGalPlugin extends BasePlugin {
  channelName(): string {
    return 'gal';
  }

  className(): string {
    return 'PortGalPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.appContext = binding.getApplicationContext();
    const messenger: BinaryMessenger = binding.getBinaryMessenger();
    this.channel = new MethodChannel(messenger, this.channelName(), StandardMethodCodec.INSTANCE);
    this.channel.setMethodCallHandler(this);
    hlog(this.className() + ' attached');
  }

  handle(call: MethodCall, result: MethodResult): void {
    hlog('gal.' + call.method);
    try {
      switch (call.method) {
        case 'putImage':
          this.save(call, result, true);
          break;
        case 'putVideo':
          this.save(call, result, false);
          break;
        case 'hasAccess':
        case 'requestAccess':
          result.success(true);
          break;
        case 'open':
          this.openGallery(result);
          break;
        default:
          herr('unhandled gal method ' + call.method);
          result.success(null);
          break;
      }
    } catch (e) {
      herr('gal ' + call.method + ' failed: ' + JSON.stringify(e));
      result.error('gal_failed', String(e), null);
    }
  }

  private ctx(): common.UIAbilityContext | null {
    return HermesHost.abilityContext;
  }

  private save(call: MethodCall, result: MethodResult, isImage: boolean): void {
    const path: string = call.argument('path') as string;
    const ctx = this.ctx();
    if (ctx == null) {
      result.error('no_context', 'no ability context', null);
      return;
    }
    if (path == null || path.length === 0) {
      result.error('bad_path', 'empty path', null);
      return;
    }
    const dot = path.lastIndexOf('.');
    const ext = dot >= 0 ? path.substring(dot + 1) : (isImage ? 'jpg' : 'mp4');
    const slash = path.lastIndexOf('/');
    const title = dot > slash ? path.substring(slash + 1, dot) : 'hermes';

    const helper = photoAccessHelper.getPhotoAccessHelper(ctx);
    const config: photoAccessHelper.PhotoCreationConfig = {
      title: title,
      fileNameExtension: ext,
      photoType: isImage ? photoAccessHelper.PhotoType.IMAGE : photoAccessHelper.PhotoType.VIDEO,
      subtype: isImage ? photoAccessHelper.PhotoSubtype.DEFAULT : photoAccessHelper.PhotoSubtype.DEFAULT
    };
    const srcUri = fileUri.getUriFromPath(path);
    helper.showAssetsCreationDialog([srcUri], [config])
      .then((uris: Array<string>) => {
        if (uris == null || uris.length === 0) {
          hlog('gal save rejected by user');
          result.error('cancelled', 'user rejected', null);
          return;
        }
        const target = fs.openSync(uris[0], fs.OpenMode.WRITE_ONLY);
        try {
          fs.copyFileSync(path, target.fd);
        } finally {
          fs.closeSync(target);
        }
        hlog('gal saved ' + path + ' -> ' + uris[0]);
        result.success(null);
      })
      .catch((e: Object) => {
        herr('gal dialog failed: ' + JSON.stringify(e));
        result.error('save_failed', String(e), null);
      });
  }

  private openGallery(result: MethodResult): void {
    const ctx = this.ctx();
    if (ctx == null) {
      result.success(null);
      return;
    }
    const want: Want = {
      bundleName: 'com.huawei.hmos.photos',
      abilityName: 'com.huawei.hmos.photos.MainAbility'
    };
    ctx.startAbility(want)
      .then(() => result.success(null))
      .catch((e: Object) => {
        herr('open gallery failed: ' + JSON.stringify(e));
        result.error('open_failed', String(e), null);
      });
  }
}
