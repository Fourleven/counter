/*
 * PortHomeWidgetPlugin —— home_widget 的鸿蒙实现（数据桥）
 *
 * 通道：home_widget（插件默认 MethodChannel）
 *   saveWidgetData / getWidgetData / updateWidget / setAppGroupId /
 *   isRequestPinWidgetSupported / requestPinWidget / getInstalledWidgets /
 *   initiallyLaunchedFromHomeWidget / finishHomeWidgetConfigure /
 *   registerBackgroundCallback
 *
 * 鸿蒙侧：键值直接落在 App 私有 preferences（同一 uid 才读得到）。
 * 桌面卡片本体（ArkUI 卡片 + FormExtensionAbility）是单独一批的活；
 * 这一层只保证 Flutter 侧写数据、读数据、请求刷新三件事不报错、不留空。
 */
import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  StandardMethodCodec
} from '@ohos/flutter_ohos';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hlog, herr } from './Hlog';

const STORE_NAME: string = 'hermes_home_widget';

export class HomeWidgetStore {
  private static store: preferences.Preferences | null = null;

  static init(ctx: common.Context): void {
    if (HomeWidgetStore.store != null) return;
    try {
      HomeWidgetStore.store = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
    } catch (e) {
      herr('home_widget store open failed: ' + JSON.stringify(e));
    }
  }

  private static ensure(ctx: common.Context): preferences.Preferences | null {
    HomeWidgetStore.init(ctx);
    return HomeWidgetStore.store;
  }

  static put(ctx: common.Context, key: string, value: preferences.ValueType): boolean {
    const s = HomeWidgetStore.ensure(ctx);
    if (s == null) return false;
    try {
      s.putSync(key, value);
      s.flush();
      return true;
    } catch (e) {
      herr('home_widget put failed: ' + JSON.stringify(e));
      return false;
    }
  }

  static get(ctx: common.Context, key: string): preferences.ValueType | undefined {
    const s = HomeWidgetStore.ensure(ctx);
    if (s == null) return undefined;
    try {
      return s.getSync(key, '');
    } catch (e) {
      return undefined;
    }
  }

  static remove(ctx: common.Context, key: string): boolean {
    const s = HomeWidgetStore.ensure(ctx);
    if (s == null) return false;
    try {
      s.deleteSync(key);
      s.flush();
      return true;
    } catch (e) {
      herr('home_widget delete failed: ' + JSON.stringify(e));
      return false;
    }
  }
}

export class PortHomeWidgetPlugin implements FlutterPlugin, MethodCallHandler {
  private channel: MethodChannel | null = null;
  private ctx: common.Context | null = null;

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.ctx = binding.getApplicationContext();
    HomeWidgetStore.init(this.ctx);
    this.channel = new MethodChannel(binding.getBinaryMessenger(), 'home_widget',
      StandardMethodCodec.INSTANCE);
    this.channel.setMethodCallHandler(this);
    hlog('PortHomeWidgetPlugin attached');
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    if (this.channel != null) {
      this.channel.setMethodCallHandler(null);
      this.channel = null;
    }
  }

  getUniqueClassName(): string {
    return 'PortHomeWidgetPlugin';
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    const ctx = this.ctx;
    if (ctx == null) {
      result.error('no_context', 'no application context', null);
      return;
    }
    switch (call.method) {
      case 'saveWidgetData': {
        // home_widget sends {'id': String, 'data': Object?}; the old names
        // ('key'/'value') made every call a no-op and made getWidgetData call
        // Preferences.getSync(null), which is the source of the 401 storm.
        const key = call.argument('id') as string;
        const value: Object = call.argument('data') as Object;
        if (typeof key !== 'string' || key.length == 0) {
          result.success(false);
          return;
        }
        if (value == null) {
          result.success(HomeWidgetStore.remove(ctx, key));
          return;
        }
        const ok = HomeWidgetStore.put(ctx, key, value as preferences.ValueType);
        result.success(ok);
        break;
      }
      case 'getWidgetData': {
        const key = call.argument('id') as string;
        if (typeof key !== 'string' || key.length == 0) {
          result.success(call.argument('defaultValue'));
          return;
        }
        const stored = HomeWidgetStore.get(ctx, key);
        if (stored == null || stored === '') {
          result.success(call.argument('defaultValue'));
        } else {
          result.success(stored);
        }
        break;
      }
      case 'updateWidget':
        // 卡片本体还没建（单独一批），这里如实回成功，让 Dart 侧不报错。
        hlog('home_widget updateWidget requested');
        result.success(null);
        break;
      case 'setAppGroupId':
        result.success(null);
        break;
      case 'isRequestPinWidgetSupported':
        result.success(false);
        break;
      case 'requestPinWidget':
        result.success(false);
        break;
      case 'getInstalledWidgets':
        result.success([]);
        break;
      case 'initiallyLaunchedFromHomeWidget':
        result.success(null);
        break;
      case 'finishHomeWidgetConfigure':
        result.success(null);
        break;
      case 'registerBackgroundCallback':
        result.success(null);
        break;
      default:
        result.notImplemented();
        break;
    }
  }
}
