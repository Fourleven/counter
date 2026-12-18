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
import { formBindingData, formProvider } from '@kit.FormKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  CounterFormEntry,
  cronFilePath,
  heroCardData,
  readFormEntries,
  readTextOrEmpty,
  snapshotFilePath,
  tasksFilePath,
  writeFormEntries,
  writeText
} from '../../counterform/CounterFormModel';
import { HermesHost } from './HermesNativePlugins';
import { hlog, herr } from './Hlog';

const STORE_NAME: string = 'hermes_home_widget';
const ATOMIC_SNAPSHOT_KEY: string = 'hermes_widget_atomic_snapshot_v1';
const TASKS_SNAPSHOT_KEY: string = 'hermes_widget_tasks_v1';
const CRON_SNAPSHOT_KEY: string = 'hermes_widget_cron_v1';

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
  private pushTimer: number = -1;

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

  /// formId 清单在卡片进程（FormExtensionAbility）写；batch18 之前它写在模块目录
  /// （haps/entry/files），现在改到 application 目录。这里顺手搬一次。
  private formEntries(ctx: common.Context): Array<CounterFormEntry> {
    let entries = readFormEntries(ctx.filesDir);
    if (entries.length > 0) return entries;
    try {
      const abilityCtx = HermesHost.abilityContext;
      if (abilityCtx != null && abilityCtx.filesDir !== ctx.filesDir) {
        const old = readFormEntries(abilityCtx.filesDir);
        if (old.length > 0) {
          writeFormEntries(ctx.filesDir, old);
          entries = old;
        }
      }
    } catch (e) {
      herr('home_widget migrate form list failed: ' + JSON.stringify(e));
    }
    return entries;
  }

  /// 把最新快照推给桌面上已添加的每一张卡片（formId 清单由卡片进程维护）。
  private pushForms(ctx: common.Context): void {
    try {
      const entries = this.formEntries(ctx);
      if (entries.length === 0) return;
      const atomic = readTextOrEmpty(snapshotFilePath(ctx.filesDir));
      const tasks = readTextOrEmpty(tasksFilePath(ctx.filesDir));
      const cron = readTextOrEmpty(cronFilePath(ctx.filesDir));
      const now = Date.now();
      for (let i = 0; i < entries.length; i++) {
        const e = entries[i];
        const data: Record<string, string> =
          e.name === 'CounterCreateSmall' ? {} : heroCardData(atomic, tasks, cron, now);
        try {
          formProvider.updateForm(e.id, formBindingData.createFormBindingData(data))
            .catch((err: BusinessError) => {
              herr('home_widget updateForm failed: ' + JSON.stringify(err));
            });
        } catch (e2) {
          herr('home_widget updateForm throw: ' + JSON.stringify(e2));
        }
      }
      hlog('home_widget pushed ' + entries.length + ' form(s)');
    } catch (err) {
      herr('home_widget pushForms failed: ' + JSON.stringify(err));
    }
  }

  /// Dart 写完快照后一次会连来好几个 updateWidget（每个 Android provider
  /// 各一次），合并成 120ms 后的一次推送，推的还是最新那份快照。
  private schedulePush(ctx: common.Context): void {
    if (this.pushTimer >= 0) {
      clearTimeout(this.pushTimer);
      this.pushTimer = -1;
    }
    this.pushTimer = setTimeout(() => {
      this.pushTimer = -1;
      this.pushForms(ctx);
    }, 120);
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
          const removed = HomeWidgetStore.remove(ctx, key);
          // 清空快照时把卡片进程读的 JSON 文件也清掉，不然卡片还读得到旧内容。
          if (key == ATOMIC_SNAPSHOT_KEY) {
            writeText(snapshotFilePath(ctx.filesDir), '');
            this.schedulePush(ctx);
          } else if (key == TASKS_SNAPSHOT_KEY) {
            writeText(tasksFilePath(ctx.filesDir), '');
            this.schedulePush(ctx);
          } else if (key == CRON_SNAPSHOT_KEY) {
            writeText(cronFilePath(ctx.filesDir), '');
            this.schedulePush(ctx);
          }
          result.success(removed);
          return;
        }
        const ok = HomeWidgetStore.put(ctx, key, value as preferences.ValueType);
        if (ok && typeof value === 'string') {
          // 卡片进程读不到本进程的 preferences 缓存，另落一份 JSON 文件给它。
          if (key == ATOMIC_SNAPSHOT_KEY) {
            writeText(snapshotFilePath(ctx.filesDir), value as string);
          } else if (key == TASKS_SNAPSHOT_KEY) {
            writeText(tasksFilePath(ctx.filesDir), value as string);
          } else if (key == CRON_SNAPSHOT_KEY) {
            writeText(cronFilePath(ctx.filesDir), value as string);
          }
        }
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
        // Dart 写完快照就来这一步：把最新快照推给桌面上每张卡片。
        hlog('home_widget updateWidget requested');
        this.schedulePush(ctx);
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
