/*
 * PortPlusPlugins —— 两个第三方插件在鸿蒙上的原生实现
 *
 * 1) package_info_plus   通道 dev.fluttercommunity.plus/package_info
 *    方法 getAll → 应用名/包名/版本/版本号。鸿蒙侧用 bundleManager 直接读。
 *
 * 2) app_links            通道 com.llfbandit.app_links/messages + /events
 *    方法 getInitialLink / getLatestLink；事件通道推后续进来的 uri。
 *    uri 从 EntryAbility 的 want 里取（冷启动 onCreate、热启动 onNewWant）。
 *
 * 设计约束与 HermesNativePlugins 一致：只新增文件、失败走 result.error。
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
import { bundleManager } from '@kit.AbilityKit';
import { hlog, herr } from './Hlog';

/// 深链的中转：EntryAbility 把 want.uri 放进这里，插件取走后清空。
export class LinkHost {
  private static pending: string = '';
  private static latest: string = '';
  private static sink: EventSink | null = null;

  static push(uri: string): void {
    if (uri == null || uri.length == 0) return;
    LinkHost.pending = uri;
    LinkHost.latest = uri;
    if (LinkHost.sink != null) {
      LinkHost.sink.success(uri);
    }
    hlog('deeplink received len=' + uri.length);
  }

  static takePending(): string {
    const value = LinkHost.pending;
    LinkHost.pending = '';
    return value;
  }

  static getLatest(): string {
    return LinkHost.latest;
  }

  static attachSink(sink: EventSink | null): void {
    LinkHost.sink = sink;
  }
}

/// package_info_plus 的默认通道。
export class PortPackageInfoPlugin implements FlutterPlugin, MethodCallHandler {
  private channel: MethodChannel | null = null;

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new MethodChannel(binding.getBinaryMessenger(),
      'dev.fluttercommunity.plus/package_info', StandardMethodCodec.INSTANCE);
    this.channel.setMethodCallHandler(this);
    hlog('PortPackageInfoPlugin attached');
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    if (this.channel != null) {
      this.channel.setMethodCallHandler(null);
      this.channel = null;
    }
  }

  getUniqueClassName(): string {
    return 'PortPackageInfoPlugin';
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    hlog('package_info.' + call.method);
    if (call.method != 'getAll') {
      result.notImplemented();
      return;
    }
    try {
      // GET_BUNDLE_INFO_DEFAULT omits ApplicationInfo; appInfo is only
      // populated when WITH_APPLICATION is requested. Reading appInfo.label
      // under DEFAULT is what made PackageInfo.fromPlatform() fail.
      const info = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const m: Map<string, Object> = new Map<string, Object>();
      const appInfo = info.appInfo;
      m.set('appName', appInfo != null && appInfo.label != null ? appInfo.label : '');
      m.set('packageName', info.name == null ? '' : info.name);
      m.set('version', info.versionName == null ? '' : info.versionName);
      m.set('buildNumber', String(info.versionCode));
      m.set('buildSignature', '');
      result.success(m);
    } catch (e) {
      herr('package_info getAll failed: ' + JSON.stringify(e));
      result.error('package_info_failed', String(e), null);
    }
  }
}

/// app_links 的默认通道 + 事件通道。
export class PortAppLinksPlugin implements FlutterPlugin, MethodCallHandler, StreamHandler {
  private method: MethodChannel | null = null;
  private events: EventChannel | null = null;

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    const messenger: BinaryMessenger = binding.getBinaryMessenger();
    this.method = new MethodChannel(messenger, 'com.llfbandit.app_links/messages',
      StandardMethodCodec.INSTANCE);
    this.method.setMethodCallHandler(this);
    this.events = new EventChannel(messenger, 'com.llfbandit.app_links/events',
      StandardMethodCodec.INSTANCE);
    this.events.setStreamHandler(this);
    hlog('PortAppLinksPlugin attached');
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    if (this.method != null) {
      this.method.setMethodCallHandler(null);
      this.method = null;
    }
    if (this.events != null) {
      this.events.setStreamHandler(null);
      this.events = null;
    }
    LinkHost.attachSink(null);
  }

  getUniqueClassName(): string {
    return 'PortAppLinksPlugin';
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    hlog('app_links.' + call.method);
    switch (call.method) {
      case 'getInitialLink':
        result.success(LinkHost.takePending());
        break;
      case 'getLatestLink':
        result.success(LinkHost.getLatest());
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  onListen(args: Any, events: EventSink): void {
    LinkHost.attachSink(events);
  }

  onCancel(args: Any): void {
    LinkHost.attachSink(null);
  }
}
