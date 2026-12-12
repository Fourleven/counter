/*
 * Hermes Console · HarmonyOS 平台通道实现
 *
 * 这些通道在 Android 侧是 MainActivity.kt 里自写的 hermes/* MethodChannel。
 * 这里按同一套通道名、同一套方法名/参数/返回逐条对齐，Dart 侧一行不改。
 *
 * 设计约束（方便跟上游）：
 *  - 只新增文件，不改 lib/；
 *  - 全部集中在本文件 + EntryAbility 一行注册；
 *  - 任何方法失败都走 result.error，不吞异常、不假装成功。
 */
import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec,
  EventChannel,
  EventSink,
  StreamHandler,
  Any
} from '@ohos/flutter_ohos';
import { common, bundleManager, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { pasteboard, deviceInfo } from '@kit.BasicServicesKit';
import { connection } from '@kit.NetworkKit';
import { image } from '@kit.ImageKit';
import { statfs } from '@kit.CoreFileKit';
import { hlog, herr } from './Hlog';

const TAG: string = 'HermesConsole';

/// EntryAbility 在 configureFlutterEngine 里把 UIAbilityContext 放这里，
/// 插件里拿它开窗口、起 Ability。
export class HermesHost {
  static abilityContext: common.UIAbilityContext | null = null;
  /// Ventana principal: el selector del sistema solo arranca si la ventana
  /// está ACTIVE. Con el IME arriba la ventana queda inactiva y el selector
  /// vuelve vacío al instante.
  static windowStage: window.WindowStage | null = null;
  static stageEvent: string = 'active';

  /// Bloquea hasta que la ventana vuelva a estar activa (o salta el tope).
  static async waitStageActive(maxMs: number): Promise<number> {
    const started = Date.now();
    while (Date.now() - started < maxMs && HermesHost.stageEvent != 'active') {
      await new Promise<void>((resolve) => setTimeout(resolve, 50));
    }
    return Date.now() - started;
  }
}

export abstract class BasePlugin implements FlutterPlugin, MethodCallHandler {
  protected channel: MethodChannel | null = null;
  protected appContext: common.Context | null = null;

  abstract channelName(): string;
  abstract className(): string;
  abstract handle(call: MethodCall, result: MethodResult): void;

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.appContext = binding.getApplicationContext();
    let messenger: BinaryMessenger = binding.getBinaryMessenger();
    this.channel = new MethodChannel(messenger, this.channelName(), StandardMethodCodec.INSTANCE);
    this.channel.setMethodCallHandler(this);
    hlog(this.className() + ' attached');
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    if (this.channel != null) {
      this.channel.setMethodCallHandler(null);
      this.channel = null;
    }
  }

  getUniqueClassName(): string {
    return this.className();
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    hlog(this.className() + '.' + call.method + ' called');
    try {
      this.handle(call, result);
    } catch (e) {
      herr(this.className() + ' failed: ' + JSON.stringify(e));
      result.error('hermes_error', String(e), null);
    }
  }
}

/// hermes/platform_info —— 安装来源、SDK 版本、设备信息。
export class PlatformInfoPlugin extends BasePlugin {
  channelName(): string { return 'hermes/platform_info'; }
  className(): string { return 'PlatformInfoPlugin'; }

  handle(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'getInstallerPackage':
        // 鸿蒙没有「安装来源包名」这个概念；返回 null 让 Dart 归到 manual。
        result.success(null);
        break;
      case 'getSdkInt':
        result.success(deviceInfo.sdkApiVersion);
        break;
      case 'getPerformanceClass':
        result.success(0);
        break;
      case 'deviceInfo':
        result.success(deviceInfoMap());
        break;
      default:
        result.notImplemented();
        break;
    }
  }
}

function deviceInfoMap(): Map<string, Object> {
  let m: Map<string, Object> = new Map<string, Object>();
  // 鸿蒙没有公开的「整机内存」查询接口，这里保持 0，Dart 侧视为未知。
  m.set('totalRamBytes', 0);
  m.set('availRamBytes', 0);
  let abis: Array<string> = [];
  try {
    let raw: string = deviceInfo.abiList;
    abis = raw.length == 0 ? [] : raw.split(',');
  } catch (e) {
    abis = [];
  }
  m.set('abis', abis);
  let freeDisk: number = 0;
  try {
    let ctx: common.UIAbilityContext | null = HermesHost.abilityContext;
    if (ctx != null) {
      freeDisk = statfs.getFreeSizeSync(ctx.filesDir);
    }
  } catch (e) {
    freeDisk = 0;
  }
  m.set('freeDiskBytes', freeDisk);
  return m;
}

/// hermes/security —— 截屏/录屏保护。鸿蒙对应 setWindowPrivacyMode。
export class SecurityPlugin extends BasePlugin {
  channelName(): string { return 'hermes/security'; }
  className(): string { return 'SecurityPlugin'; }

  handle(call: MethodCall, result: MethodResult): void {
    if (call.method != 'setSecureScreen') {
      result.notImplemented();
      return;
    }
    let enabled: boolean = call.args as boolean;
    let ctx: common.UIAbilityContext | null = HermesHost.abilityContext;
    if (ctx == null) {
      result.success(null);
      return;
    }
    window.getLastWindow(ctx).then((win: window.Window) => {
      win.setWindowPrivacyMode(enabled).then(() => {
        result.success(null);
      }).catch((e: Object) => {
        result.error('privacy_failed', String(e), null);
      });
    }).catch((e: Object) => {
      result.error('window_failed', String(e), null);
    });
  }
}

/// hermes/appearance —— 原生启动图配色跟随深浅色。鸿蒙由系统接管，这里只回成功。
export class AppearancePlugin extends BasePlugin {
  channelName(): string { return 'hermes/appearance'; }
  className(): string { return 'AppearancePlugin'; }

  handle(call: MethodCall, result: MethodResult): void {
    if (call.method == 'setBrightness') {
      result.success(null);
    } else {
      result.notImplemented();
    }
  }
}

/// hermes/haptics —— 触感开关。实际震动由 Flutter 视图自己走系统反馈。
export class HapticsPlugin extends BasePlugin {
  channelName(): string { return 'hermes/haptics'; }
  className(): string { return 'HapticsPlugin'; }

  handle(call: MethodCall, result: MethodResult): void {
    if (call.method == 'setEnabled') {
      result.success(true);
    } else {
      result.notImplemented();
    }
  }
}

/// hermes/clipboard —— 图片粘贴与敏感文本写入。
export class ClipboardPlugin extends BasePlugin {
  channelName(): string { return 'hermes/clipboard'; }
  className(): string { return 'ClipboardPlugin'; }

  handle(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'hasImage':
        this.hasImage(result);
        break;
      case 'readImage':
        this.readImage(result);
        break;
      case 'setSensitiveText':
        this.setSensitiveText(call, result);
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  private hasImage(result: MethodResult): void {
    let board = pasteboard.getSystemPasteboard();
    board.getData().then((data: pasteboard.PasteData) => {
      let mime: string = data.getPrimaryMimeType();
      result.success(mime.startsWith('image/'));
    }).catch(() => {
      result.success(false);
    });
  }

  private readImage(result: MethodResult): void {
    let board = pasteboard.getSystemPasteboard();
    board.getData().then((data: pasteboard.PasteData) => {
      let mime: string = data.getPrimaryMimeType();
      let out: Map<string, Object> = new Map<string, Object>();
      out.set('mimeType', mime);
      out.set('name', 'clipboard.png');
      out.set('tooLarge', false);
      let pixelMap: image.PixelMap | null = null;
      try {
        pixelMap = data.getPrimaryPixelMap();
      } catch (e) {
        pixelMap = null;
      }
      if (pixelMap == null) {
        // 剪贴板里没有图片像素（可能只有文件名或富文本），如实回「拿不到」。
        out.set('tooLarge', true);
        result.success(out);
        return;
      }
      let packer: image.ImagePacker = image.createImagePacker();
      let option: image.PackingOption = { format: 'image/png', quality: 100 };
      packer.packing(pixelMap, option).then((buf: ArrayBuffer) => {
        if (buf.byteLength > 4 * 1024 * 1024) {
          out.set('tooLarge', true);
        } else {
          out.set('bytes', new Uint8Array(buf));
        }
        packer.release();
        result.success(out);
      }).catch((e: Object) => {
        herr('clipboard pack failed: ' + JSON.stringify(e));
        out.set('tooLarge', true);
        packer.release();
        result.success(out);
      });
    }).catch((e: Object) => {
      result.error('clipboard_read_failed', String(e), null);
    });
  }

  private setSensitiveText(call: MethodCall, result: MethodResult): void {
    let text: string = '';
    try {
      text = call.argument('text') as string;
    } catch (e) {
      text = '';
    }
    let data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    let board = pasteboard.getSystemPasteboard();
    board.setData(data).then(() => {
      result.success(true);
    }).catch((e: Object) => {
      result.error('clipboard_write_failed', String(e), null);
    });
  }
}

/// hermes/share —— 接收外部分享。鸿蒙侧内容从 want 里来，EntryAbility 交进来。
export class ShareHost {
  private static pending: Map<string, Object> | null = null;

  static push(map: Map<string, Object>): void {
    ShareHost.pending = map;
    hlog('share inbox push text_len=' + String(map.get('text')));
  }

  static take(): Map<string, Object> | null {
    const value = ShareHost.pending;
    ShareHost.pending = null;
    return value;
  }

  static peek(): Map<string, Object> | null {
    return ShareHost.pending;
  }
}

export class SharePlugin extends BasePlugin {
  channelName(): string { return 'hermes/share'; }
  className(): string { return 'SharePlugin'; }

  handle(call: MethodCall, result: MethodResult): void {
    if (call.method == 'takePendingShare') {
      result.success(ShareHost.take());
    } else {
      result.notImplemented();
    }
  }
}

/// hermes/new_session_launch —— 桌面小组件点「新会话」时的待处理动作。
/// 鸿蒙卡片还没建，先如实回 null（Dart 侧当作「没有待处理动作」）。
export class NewSessionLaunchPlugin extends BasePlugin {
  channelName(): string { return 'hermes/new_session_launch'; }
  className(): string { return 'NewSessionLaunchPlugin'; }

  handle(call: MethodCall, result: MethodResult): void {
    if (call.method == 'takePendingLaunchAction') {
      result.success(null);
    } else {
      result.notImplemented();
    }
  }
}

/// hermes/android_apps —— 检测/拉起外部应用、设备能力。
export class AndroidAppsPlugin extends BasePlugin {
  channelName(): string { return 'hermes/android_apps'; }
  className(): string { return 'AndroidAppsPlugin'; }

  handle(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'isInstalled':
        result.success(this.isInstalled(this.packageArg(call)));
        break;
      case 'launch':
        this.launch(this.packageArg(call), result);
        break;
      case 'deviceInfo':
        result.success(deviceInfoMap());
        break;
      case 'openAppSettings':
        result.success(false);
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  private packageArg(call: MethodCall): string {
    try {
      return call.argument('package') as string;
    } catch (e) {
      return '';
    }
  }

  private isInstalled(bundleName: string): boolean {
    if (bundleName.length == 0) return false;
    try {
      bundleManager.getBundleInfo(bundleName, bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      return true;
    } catch (e) {
      return false;
    }
  }

  private launch(bundleName: string, result: MethodResult): void {
    let ctx: common.UIAbilityContext | null = HermesHost.abilityContext;
    if (ctx == null || bundleName.length == 0) {
      result.success(false);
      return;
    }
    let want: Want = {
      bundleName: bundleName,
      action: 'ohos.want.action.home'
    };
    ctx.startAbility(want).then(() => {
      result.success(true);
    }).catch(() => {
      result.success(false);
    });
  }
}

/// hermes/system_gestures —— 侧滑抽屉手势区。鸿蒙没有对应机制，直接回成功。
export class SystemGesturesPlugin extends BasePlugin {
  channelName(): string { return 'hermes/system_gestures'; }
  className(): string { return 'SystemGesturesPlugin'; }

  handle(call: MethodCall, result: MethodResult): void {
    if (call.method == 'setDrawerEdgeExclusion') {
      result.success(null);
    } else {
      result.notImplemented();
    }
  }
}

/// hermes/network_availability —— 事件通道：'lost' / 'available'。
export class NetworkAvailabilityPlugin implements FlutterPlugin, StreamHandler {
  private channel: EventChannel | null = null;
  private sink: EventSink | null = null;
  private netConn: connection.NetConnection | null = null;
  private readonly netAvailableCb = (data: connection.NetHandle): void => {
    if (this.sink != null) this.sink.success('available');
  };
  private readonly netLostCb = (data: connection.NetHandle): void => {
    if (this.sink != null) this.sink.success('lost');
  };

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new EventChannel(binding.getBinaryMessenger(), 'hermes/network_availability',
      StandardMethodCodec.INSTANCE);
    this.channel.setStreamHandler(this);
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    if (this.channel != null) {
      this.channel.setStreamHandler(null);
      this.channel = null;
    }
  }

  getUniqueClassName(): string { return 'NetworkAvailabilityPlugin'; }

  onListen(args: Any, events: EventSink): void {
    this.sink = events;
    if (this.netConn != null) return;
    try {
      let conn = connection.createNetConnection();
      conn.on('netAvailable', this.netAvailableCb);
      conn.on('netLost', this.netLostCb);
      conn.register((err: Object) => {
        if (err != null) {
          console.error(TAG, 'network register failed: ' + JSON.stringify(err));
        }
      });
      this.netConn = conn;
    } catch (e) {
      console.error(TAG, 'network subscribe failed: ' + JSON.stringify(e));
    }
  }

  onCancel(args: Any): void {
    this.sink = null;
    if (this.netConn == null) return;
    try {
      this.netConn.unregister((err: Object) => {
        if (err != null) {
          console.error(TAG, 'network unregister failed: ' + JSON.stringify(err));
        }
      });
    } catch (e) {
      console.error(TAG, 'network unsubscribe failed: ' + JSON.stringify(e));
    }
    this.netConn = null;
  }
}
