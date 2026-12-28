/*
 * Counter · HarmonyOS media/file picker implementation
 *
 * 接的是两个第三方插件的**默认 MethodChannel 协议**：
 *   image_picker  -> 'plugins.flutter.io/image_picker'
 *   file_picker   -> 'miguelruivo.flutter.plugins.filepicker'
 * Dart 侧一行不改。选中的 URI 先拷进 App 缓存目录，再回真实文件路径。
 */
import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec
} from '@ohos/flutter_ohos';
import { common } from '@kit.AbilityKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { picker } from '@kit.CoreFileKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hlog, herr } from './Hlog';
import { HermesHost } from './HermesNativePlugins';

const TAG = 'HermesMedia';

function baseName(uri: string): string {
  const idx = uri.lastIndexOf('/');
  return idx >= 0 ? uri.substring(idx + 1) : `file-${Date.now()}`;
}

function copyToCache(context: common.Context, uri: string): string {
  const dir = context.cacheDir;
  const name = baseName(uri);
  const dest = `${dir}/${name}`;
  try {
    fs.copyFileSync(uri, dest);
    return dest;
  } catch (e) {
    // 有些 uri 需要先 open 再 copy
    const src = fs.openSync(uri, fs.OpenMode.READ_ONLY);
    const dst = fs.openSync(dest, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    fs.copyFileSync(src.fd, dst.fd);
    fs.closeSync(src);
    fs.closeSync(dst);
    return dest;
  }
}

/// image_picker 的默认通道。
export class PortImagePickerPlugin implements FlutterPlugin, MethodCallHandler {
  private channel: MethodChannel | null = null;
  private hermesChannel: MethodChannel | null = null;
  private context: common.UIAbilityContext | null = null;

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.context = HermesHost.abilityContext;
    this.channel = new MethodChannel(binding.getBinaryMessenger(),
      'plugins.flutter.io/image_picker', StandardMethodCodec.INSTANCE);
    this.channel.setMethodCallHandler(this);
    // Canal propio: la app lo usa en HarmonyOS para no depender del canal de
    // image_picker (que en este motor no siempre llega).
    this.hermesChannel = new MethodChannel(binding.getBinaryMessenger(),
      'hermes/pick_image', StandardMethodCodec.INSTANCE);
    this.hermesChannel.setMethodCallHandler(this);
    hlog('PortImagePicker attached');
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    if (this.channel != null) {
      this.channel.setMethodCallHandler(null);
      this.channel = null;
    }
  }

  getUniqueClassName(): string { return 'PortImagePickerPlugin'; }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    hlog('image_picker.' + call.method);
    switch (call.method) {
      case 'pick':
        this.pickAny(call, result);
        break;
      case 'pickImage':
        this.pickImage(call, result);
        break;
      case 'pickMultiImage':
        this.pickMulti(call, result);
        break;
      case 'pickVideo':
        this.pickVideo(call, result);
        break;
      case 'retrieve':
        // 老接口：上面已直接返回路径，这里回空表示无需再取。
        result.success(null);
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  private async pickImage(call: MethodCall, result: MethodResult): Promise<void> {
    let fromCamera = false;
    let rawSource: string = '?';
    try {
      rawSource = String(call.argument('source'));
      fromCamera = (call.argument('source') as number) == 0;
    } catch (e) {
      fromCamera = false;
    }
    hlog('pickImage source=' + rawSource + ' camera=' + fromCamera);
    try {
      if (fromCamera) {
        const ctx = this.context;
        if (ctx == null) { result.error('no_context', 'no ability context', null); return; }
        const cw = await HermesHost.waitStageActive(1500);
        hlog('pick camera waitActive=' + cw + ' stage=' + HermesHost.stageEvent);
        const res = await cameraPicker.pick(ctx, [cameraPicker.PickerMediaType.PHOTO],
          { cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK, saveUri: '' });
        hlog('cameraPicker code=' + res.resultCode + ' uri=' + (res.resultUri ? 'yes' : 'no'));
        if (res.resultCode != 0 || !res.resultUri) { result.success(null); return; }
        result.success(copyToCache(ctx, res.resultUri));
        return;
      }
      const w = await HermesHost.waitStageActive(1500);
      hlog('pick gallery waitActive=' + w + ' stage=' + HermesHost.stageEvent);
      const p = new photoAccessHelper.PhotoViewPicker();
      const sel = await p.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: 1
      });
      hlog('photoPicker count=' + sel.photoUris.length);
      if (sel.photoUris.length == 0) { result.success(null); return; }
      result.success(copyToCache(this.context as common.Context, sel.photoUris[0]));
    } catch (e) {
      herr('pickImage failed: ' + JSON.stringify(e));
      result.error('picker_failed', String(e), null);
    }
  }

  /// Canal propio (hermes/pick_image): cámara o galería, devuelve rutas.
  private async pickAny(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      const source = call.argument('source') as string;
      const limit = call.argument('limit') as number;
      const out: Array<string> = [];
      if (source === 'camera') {
        const ctx = this.context;
        if (ctx == null) {
          result.error('no_context', 'no ability context', null);
          return;
        }
        const cw = await HermesHost.waitStageActive(1500);
        hlog('pick camera waitActive=' + cw + ' stage=' + HermesHost.stageEvent);
        const res = await cameraPicker.pick(ctx, [cameraPicker.PickerMediaType.PHOTO],
          { cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK, saveUri: '' });
        hlog('hermes pick camera code=' + res.resultCode + ' uri=' + (res.resultUri ? 'yes' : 'no'));
        if (res.resultCode == 0 && res.resultUri) {
          out.push(copyToCache(ctx, res.resultUri));
        }
        result.success(out);
        return;
      }
      const max = (limit != null && limit > 0) ? limit : 1;
      const ctx = this.context;
      if (ctx == null) {
        result.error('no_context', 'no ability context', null);
        return;
      }
      const w = await HermesHost.waitStageActive(1500);
      hlog('pick gallery waitActive=' + w + ' stage=' + HermesHost.stageEvent);
      const p = new photoAccessHelper.PhotoViewPicker();
      const sel = await p.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: max
      });
      hlog('hermes pick photos=' + sel.photoUris.length);
      for (const uri of sel.photoUris) {
        out.push(copyToCache(ctx, uri));
      }
      result.success(out);
    } catch (e) {
      herr('hermes pick failed: ' + JSON.stringify(e));
      result.error('pick_failed', String(e), null);
    }
  }

  private async pickMulti(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      let limit = 9;
      try {
        const l = call.argument('limit') as number;
        if (typeof l === 'number' && l > 0) limit = l;
      } catch (e) { /* 保持默认 */ }
      const ctxm = this.context;
      if (ctxm == null) { result.error('no_context', 'no ability context', null); return; }
      const wm = await HermesHost.waitStageActive(1500);
      hlog('pick multi waitActive=' + wm + ' stage=' + HermesHost.stageEvent);
      const p = new photoAccessHelper.PhotoViewPicker();
      const sel = await p.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: limit
      });
      hlog('photoPicker multi count=' + sel.photoUris.length);
      const out: Array<string> = [];
      for (const uri of sel.photoUris) {
        out.push(copyToCache(ctxm, uri));
      }
      result.success(out);
    } catch (e) {
      herr('pickMultiImage failed: ' + JSON.stringify(e));
      result.error('picker_failed', String(e), null);
    }
  }

  private async pickVideo(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      const p = new photoAccessHelper.PhotoViewPicker();
      const sel = await p.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.VIDEO_TYPE,
        maxSelectNumber: 1
      });
      hlog('photoPicker count=' + sel.photoUris.length);
      if (sel.photoUris.length == 0) { result.success(null); return; }
      result.success(copyToCache(this.context as common.Context, sel.photoUris[0]));
    } catch (e) {
      herr('pickVideo failed: ' + JSON.stringify(e));
      result.error('picker_failed', String(e), null);
    }
  }
}

/// file_picker 的默认通道。
export class PortFilePickerPlugin implements FlutterPlugin, MethodCallHandler {
  private channel: MethodChannel | null = null;
  private context: common.UIAbilityContext | null = null;

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.context = HermesHost.abilityContext;
    this.channel = new MethodChannel(binding.getBinaryMessenger(),
      'miguelruivo.flutter.plugins.filepicker', StandardMethodCodec.INSTANCE);
    this.channel.setMethodCallHandler(this);
    hlog('PortFilePicker attached');
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    if (this.channel != null) {
      this.channel.setMethodCallHandler(null);
      this.channel = null;
    }
  }

  getUniqueClassName(): string { return 'PortFilePickerPlugin'; }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    hlog('file_picker.' + call.method);
    switch (call.method) {
      case 'any':
      case 'media':
      case 'image':
      case 'video':
      case 'audio':
      case 'custom':
        this.pickFiles(call, result);
        break;
      case 'dir':
        this.pickDir(result);
        break;
      case 'save':
        this.saveFile(call, result);
        break;
      case 'clear':
        result.success(true);
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  private suffixes(call: MethodCall, kind: string): Array<string> {
    const out: Array<string> = [];
    try {
      const ext = call.argument('allowedExtensions') as Array<string>;
      if (ext != null) {
        for (const e of ext) out.push('.' + e);
      }
    } catch (e) { /* 无扩展名限制 */ }
    if (out.length == 0) {
      if (kind == 'image') out.push('.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp');
      else if (kind == 'video') out.push('.mp4', '.mkv', '.mov', '.webm');
      else if (kind == 'audio') out.push('.mp3', '.wav', '.m4a', '.ogg', '.flac');
      else out.push('.*');
    }
    return out;
  }

  private async pickFiles(call: MethodCall, result: MethodResult): Promise<void> {
    const w = await HermesHost.waitStageActive(1500);
    hlog('pick files waitActive=' + w + ' stage=' + HermesHost.stageEvent);
    try {
      const ctx = this.context;
      if (ctx == null) { result.error('no_context', 'no ability context', null); return; }
      let multiple = false;
      try {
        multiple = (call.argument('allowMultipleSelection') as boolean) == true;
      } catch (e) { multiple = false; }
      const doc = new picker.DocumentViewPicker(ctx);
      const opts: picker.DocumentSelectOptions = {
        maxSelectNumber: multiple ? 20 : 1,
        fileSuffixFilters: this.suffixes(call, call.method)
      };
      const uris = await doc.select(opts);
      hlog('documentPicker count=' + uris.length);
      if (uris.length == 0) { result.success(null); return; }
      const files: Array<Map<string, Object>> = [];
      for (const uri of uris) {
        const path = copyToCache(ctx, uri);
        const stat = fs.statSync(path);
        const m: Map<string, Object> = new Map<string, Object>();
        m.set('path', path);
        m.set('name', baseName(uri));
        m.set('size', stat.size);
        files.push(m);
      }
      // file_picker 的 Dart 侧要的是 List<Map>，不是包裹对象
      result.success(files);
    } catch (e) {
      herr('file pick failed: ' + JSON.stringify(e));
      result.error('picker_failed', String(e), null);
    }
  }

  private async pickDir(result: MethodResult): Promise<void> {
    try {
      const ctx = this.context;
      if (ctx == null) { result.error('no_context', 'no ability context', null); return; }
      const doc = new picker.DocumentViewPicker(ctx);
      const uris = await doc.select({ maxSelectNumber: 1, selectMode: picker.DocumentSelectMode.FOLDER });
      result.success(uris.length > 0 ? uris[0] : null);
    } catch (e) {
      herr('file dir failed: ' + JSON.stringify(e));
      result.error('picker_failed', String(e), null);
    }
  }

  private async saveFile(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      const ctx = this.context;
      if (ctx == null) { result.error('no_context', 'no ability context', null); return; }
      let name = 'file';
      try {
        const n = call.argument('fileName') as string;
        if (n) name = n;
      } catch (e) { /* 默认名 */ }
      const doc = new picker.DocumentViewPicker(ctx);
      const uris = await doc.save({ newFileNames: [name] });
      result.success(uris.length > 0 ? uris[0] : null);
    } catch (e) {
      herr('file save failed: ' + JSON.stringify(e));
      result.error('picker_failed', String(e), null);
    }
  }
}
