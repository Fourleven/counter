
import { FlutterAbility, FlutterEngine } from '@ohos/flutter_ohos';
import { Want, AbilityConstant, abilityAccessCtrl, Permissions } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant';
import FlutterSecureStorageOhosPlugin from '../plugins/secure_storage/FlutterSecureStorageOhosPlugin';
import {
  HermesHost,
  PlatformInfoPlugin,
  SecurityPlugin,
  AppearancePlugin,
  HapticsPlugin,
  ClipboardPlugin,
  SharePlugin,
  AndroidAppsPlugin,
  SystemGesturesPlugin,
  NetworkAvailabilityPlugin,
  WebViewProxyPlugin
} from '../plugins/hermes/HermesNativePlugins';
import { PortImagePickerPlugin, PortFilePickerPlugin } from '../plugins/hermes/PortMediaPlugins';
import { PortNotificationPlugin } from '../plugins/hermes/PortNotificationPlugin';
import { PortForegroundTaskPlugin } from '../plugins/hermes/PortForegroundTaskPlugin';
import { PortSharePlugin } from '../plugins/hermes/PortSharePlugin';
import { PortSaveToDevicePlugin } from '../plugins/hermes/PortSaveToDevicePlugin';
import { PortGalPlugin } from '../plugins/hermes/PortGalPlugin';
import { PortDocumentPreviewPlugin } from '../plugins/hermes/PortDocumentPreviewPlugin';
import { PortQrScannerPlugin } from '../plugins/hermes/PortQrScannerPlugin';
import { PortAudioPlayersPlugin } from '../plugins/hermes/PortAudioPlayersPlugin';
import { PortRecordPlugin } from '../plugins/hermes/PortRecordPlugin';
import { PortTtsPlugin } from '../plugins/hermes/PortTtsPlugin';
import { PortSpeechToTextPlugin } from '../plugins/hermes/PortSpeechToTextPlugin';
import { PortTurnKeepAlivePlugin, PortDurableSecretsPlugin } from '../plugins/hermes/PortTurnKeepAlivePlugin';
import { PortConnectionKeepAlivePlugin } from '../plugins/hermes/PortConnectionKeepAlivePlugin';
import { PortLogPlugin } from '../plugins/hermes/PortLogPlugin';
import { LinkHost, PortPackageInfoPlugin, PortAppLinksPlugin } from '../plugins/hermes/PortPlusPlugins';
import { PortHomeWidgetPlugin } from '../plugins/hermes/PortHomeWidgetPlugin';
import { ShareHost, NewSessionLaunchPlugin } from '../plugins/hermes/HermesNativePlugins';
import { fileIo as fs } from '@kit.CoreFileKit';
import { initFileLog, hlog, herr } from '../plugins/hermes/Hlog';

export default class EntryAbility extends FlutterAbility {
  /// 冷启动：把 want 里的 uri 记下来，等 Dart 侧 getInitialLink 来取。
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    if (want != null && want.uri != null) {
      LinkHost.push(want.uri);
    }
    super.onCreate(want, launchParam);
    this.consumeShareWant(want);
    this.consumeNotificationWant(want);
    this.consumeWidgetWant(want);
    this.ensureStartupPermissions();
  }

  /// 记录主窗口的 ACTIVE/INACTIVE 状态：输入法弹起时窗口会变 inactive，
  /// 那一刻去拉系统选择器会被即时弹回；插件侧据此等窗口活跃再拉起。
  onWindowStageCreate(windowStage: window.WindowStage): void {
    HermesHost.windowStage = windowStage;
    try {
      const win = windowStage.getMainWindowSync();
      win.on('windowEvent', (ev: window.WindowEventType) => {
        if (ev === window.WindowEventType.WINDOW_ACTIVE) {
          HermesHost.stageEvent = 'active';
        } else if (ev === window.WindowEventType.WINDOW_INACTIVE) {
          HermesHost.stageEvent = 'inactive';
        } else {
          HermesHost.stageEvent = 'ev' + ev;
        }
        hlog('window event=' + HermesHost.stageEvent);
      });
    } catch (e) {
      herr('window event hook failed: ' + JSON.stringify(e));
    }
    super.onWindowStageCreate(windowStage);
  }

  /// 启动时把不用审批的运行期权限一次要掉（剪贴板、相机、麦克风）；
  /// READ_WRITE_DOWNLOAD_DIRECTORY 只有 2in1/平板能批，手机上是 -1，单独试一下记日志。
  /// 鸿蒙 12 起，读剪贴板（粘贴）要 ohos.permission.READ_PASTEBOARD；
  /// 没有它「复制/全选」能用、「粘贴」静默失败。启动时申请一次。
  /// 之后（弹窗都答完）再向系统要 Download 下的 App 文件夹。
  private ensureStartupPermissions(): void {
    const at = abilityAccessCtrl.createAtManager();
    const perms: Permissions[] = [
      'ohos.permission.READ_PASTEBOARD',
      'ohos.permission.CAMERA',
      'ohos.permission.MICROPHONE',
    ];
    let first: Promise<void>;
    try {
      first = at.requestPermissionsFromUser(this.context, perms)
        .then((res) => {
          hlog('startup perm results=' + JSON.stringify(res.authResults));
        })
        .catch((e: Object) => {
          herr('startup perm failed: ' + JSON.stringify(e));
        });
    } catch (e) {
      herr('startup perm throw: ' + JSON.stringify(e));
      first = Promise.resolve();
    }
    const afterDir: Promise<void> = first.then(() => {
      try {
        const dirPerms: Permissions[] = ['ohos.permission.READ_WRITE_DOWNLOAD_DIRECTORY'];
        return at.requestPermissionsFromUser(this.context, dirPerms)
          .then((res) => {
            hlog('download dir perm results=' + JSON.stringify(res.authResults));
          })
          .catch((e: Object) => {
            herr('download dir perm failed: ' + JSON.stringify(e));
          });
      } catch (e) {
        herr('download dir perm throw: ' + JSON.stringify(e));
        return Promise.resolve();
      }
    });
    afterDir.then(() => this.ensureAppFolderSoon(),
      () => this.ensureAppFolderSoon());
  }

  /// 等窗口活跃后向系统要一次 Download 下 App 文件夹（DOWNLOAD 模式
  /// picker 首次会弹一次确认，之后按缓存的文件夹 URI 复用）。
  private ensureAppFolderSoon(): void {
    HermesHost.waitStageActive(8000).then(() => {
      PortSaveToDevicePlugin.ensureAppFolder(this.context)
        .then(() => {
          hlog('app folder uri ready');
        })
        .catch((e: Object) => {
          herr('app folder not granted: ' + JSON.stringify(e));
        });
    });
  }

  /// 热启动（App 已在后台）：点链接进来走这里。
  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    if (want != null && want.uri != null) {
      LinkHost.push(want.uri);
    }
    super.onNewWant(want, launchParam);
    this.consumeShareWant(want);
    this.consumeNotificationWant(want);
    this.consumeWidgetWant(want);
  }

  /// 桌面卡片（postCardAction router）带来的参数 → Dart 侧 NewSessionLaunchAction。
  private consumeWidgetWant(want: Want): void {
    if (want == null || want.parameters == null) return;
    const params = want.parameters;
    const kind = params['counter_widget_kind'] as string;
    if (kind == null) return;
    let sid: string = '';
    const rawSid = params['counter_widget_sid'] as string;
    if (rawSid != null) sid = rawSid;
    let target: string = 'composer';
    const rawTarget = params['counter_widget_target'] as string;
    if (rawTarget != null) target = rawTarget;
    NewSessionLaunchPlugin.deliverWidgetTap(kind, sid, target);
  }

  /// A tapped local notification starts EntryAbility with the payload that
  /// PortNotificationPlugin put in its WantAgent. Hand it back to the plugin
  /// so flutter_local_notifications can fire onDidReceiveNotificationResponse.
  private consumeNotificationWant(want: Want): void {
    if (want == null || want.parameters == null) return;
    const params = want.parameters;
    const payload = params['hermes_notification_payload'] as string;
    if (payload == null) return;
    let id: number = 1;
    try {
      const raw = params['hermes_notification_id'] as number;
      if (raw != null) id = Number(raw);
    } catch (e) {
      id = 1;
    }
    PortNotificationPlugin.handleTap(payload, id);
  }

  /// 别的应用「分享到」本应用：把文本与文件收进收件箱，交给 Dart 侧
  /// （hermes/share 的 takePendingShare）。文件复制到 App 私有缓存，
  /// Dart 不需要额外存储权限。
  private consumeShareWant(want: Want): void {
    if (want == null) return;
    const action: string = want.action == null ? '' : want.action;
    if (action != 'ohos.want.action.sendData' && action != 'ohos.want.action.sendMultipleData') {
      return;
    }
    const params = want.parameters;
    let text: string = '';
    if (params != null) {
      const rawText = params['ability.params.content'] as string;
      if (rawText != null) {
        text = rawText;
      }
      if (text.length == 0) {
        const alt = params['ohos.extra.param.key.content'] as string;
        if (alt != null) text = alt;
      }
    }
    const uris: Array<string> = [];
    if (params != null) {
      const stream = params['ability.params.stream'] as Object;
      if (stream != null) {
        if (stream instanceof Array) {
          const list = stream as Array<string>;
          for (let i = 0; i < list.length; i++) uris.push(list[i]);
        } else {
          uris.push(stream as string);
        }
      }
    }
    if (want.uri != null && want.uri.length > 0 && uris.indexOf(want.uri) < 0) {
      uris.push(want.uri);
    }
    if (text.length == 0 && uris.length == 0) return;

    const attachments: Array<Map<string, Object>> = [];
    for (let i = 0; i < uris.length && attachments.length < 10; i++) {
      const draft = this.copyIntoSandbox(uris[i]);
      if (draft != null) attachments.push(draft);
    }
    const map: Map<string, Object> = new Map<string, Object>();
    map.set('id', 'share_' + Date.now() + '_' + Math.floor(Math.random() * 100000));
    map.set('text', text);
    map.set('attachments', attachments);
    map.set('rejected_attachments', 0);
    ShareHost.push(map);
  }

  private copyIntoSandbox(uri: string): Map<string, Object> | null {
    if (uri == null || uri.length == 0) return null;
    try {
      const dest = this.context.cacheDir + '/share_in';
      if (!fs.accessSync(dest)) {
        fs.mkdirSync(dest);
      }
      const slash = uri.lastIndexOf('/');
      let name = slash >= 0 ? uri.substring(slash + 1) : uri;
      if (name.length == 0) name = 'shared_' + Date.now();
      const target = dest + '/' + name;
      fs.copyFileSync(uri, target);
      const size = fs.statSync(target).size;
      const mime = this.mimeFor(name);
      const out: Map<string, Object> = new Map<string, Object>();
      out.set('type', mime.startsWith('image/') ? 'image' : 'document');
      out.set('name', name);
      out.set('mime_type', mime);
      out.set('size_bytes', size);
      out.set('local_path', target);
      return out;
    } catch (e) {
      herr('share file copy failed: ' + JSON.stringify(e));
      return null;
    }
  }

  private mimeFor(name: string): string {
    const lower = name.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.heic')) return 'image/heic';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    return 'application/octet-stream';
  }

  configureFlutterEngine(flutterEngine: FlutterEngine) {
    initFileLog(this.context);
    hlog('configureFlutterEngine enter');
    super.configureFlutterEngine(flutterEngine)
    GeneratedPluginRegistrant.registerWith(flutterEngine)
    // ---- Hermes 移植层（只动这一段，方便跟上游）----
    // flutter_secure_storage: pub.dev 上的 flutter_secure_storage_ohos 1.0.0
    // 钉死 Dart <3.0.0，装不进这个 SDK；但它的原生实现就是同一条
    // 'plugins.it_nomads.com/flutter_secure_storage' 通道，直接挂进来。
    HermesHost.abilityContext = this.context;
    flutterEngine.getPlugins()?.add(new FlutterSecureStorageOhosPlugin());
    // Android 侧 MainActivity.kt 里自写的 hermes/* 通道：同通道名、同方法名，
    // 用鸿蒙能力顶上去（Dart 侧一行不改）。
    flutterEngine.getPlugins()?.add(new PlatformInfoPlugin());
    flutterEngine.getPlugins()?.add(new SecurityPlugin());
    flutterEngine.getPlugins()?.add(new AppearancePlugin());
    flutterEngine.getPlugins()?.add(new HapticsPlugin());
    flutterEngine.getPlugins()?.add(new ClipboardPlugin());
    flutterEngine.getPlugins()?.add(new SharePlugin());
    flutterEngine.getPlugins()?.add(new AndroidAppsPlugin());
    flutterEngine.getPlugins()?.add(new SystemGesturesPlugin());
    flutterEngine.getPlugins()?.add(new NetworkAvailabilityPlugin());
    flutterEngine.getPlugins()?.add(new WebViewProxyPlugin());
    flutterEngine.getPlugins()?.add(new PortImagePickerPlugin());
    flutterEngine.getPlugins()?.add(new PortFilePickerPlugin());
    flutterEngine.getPlugins()?.add(new PortNotificationPlugin());
    flutterEngine.getPlugins()?.add(new PortForegroundTaskPlugin());
    flutterEngine.getPlugins()?.add(new PortSharePlugin());
    flutterEngine.getPlugins()?.add(new PortSaveToDevicePlugin());
    flutterEngine.getPlugins()?.add(new PortGalPlugin());
    flutterEngine.getPlugins()?.add(new PortDocumentPreviewPlugin());
    flutterEngine.getPlugins()?.add(new PortQrScannerPlugin());
    flutterEngine.getPlugins()?.add(new PortAudioPlayersPlugin());
    flutterEngine.getPlugins()?.add(new PortRecordPlugin());
    flutterEngine.getPlugins()?.add(new PortTtsPlugin());
    flutterEngine.getPlugins()?.add(new PortSpeechToTextPlugin());
    flutterEngine.getPlugins()?.add(new PortTurnKeepAlivePlugin());
    flutterEngine.getPlugins()?.add(new PortConnectionKeepAlivePlugin());
    flutterEngine.getPlugins()?.add(new PortDurableSecretsPlugin());
    flutterEngine.getPlugins()?.add(new PortLogPlugin());
    // 第三方插件的默认通道：package_info_plus / app_links（深链）
    flutterEngine.getPlugins()?.add(new PortPackageInfoPlugin());
    flutterEngine.getPlugins()?.add(new PortAppLinksPlugin());
    flutterEngine.getPlugins()?.add(new PortHomeWidgetPlugin());
    flutterEngine.getPlugins()?.add(new NewSessionLaunchPlugin());
    // ---- Hermes 移植层结束 ----
  }
}
