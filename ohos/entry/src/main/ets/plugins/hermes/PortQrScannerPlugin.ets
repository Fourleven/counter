/*
 * PortQrScannerPlugin —— qr_code_scanner_plus 的鸿蒙实现
 *
 * Dart 侧（qr_code_scanner_plus 2.2.0）要求一个平台视图：
 *   viewType = "net.touchcapture.qr.flutterqrplus/qrview"
 *   创建后自建通道 "net.touchcapture.qr.flutterqrplus/qrview_<id>"，并调 startScan。
 * 没有这个视图就抛 "Trying to use the default qrview implementation for TargetPlatform.ohos"。
 *
 * 这里走的是「内嵌取景」：平台视图里放一个 XComponent 当相机表面，
 * 用 Scan Kit 的 customScan 把预览流画进去、在同一个表面里识别条码，
 * 扫到以后把 onRecognizeQR 推回 Dart 的通道，Dart 侧当作一次正常扫码结果。
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec,
  StandardMessageCodec
} from '@ohos/flutter_ohos';
import PlatformView from '@ohos/flutter_ohos/src/main/ets/plugin/platform/PlatformView';
import PlatformViewFactory from '@ohos/flutter_ohos/src/main/ets/plugin/platform/PlatformViewFactory';
import { Params } from '@ohos/flutter_ohos/src/main/ets/plugin/platform/PlatformView';
import { common } from '@kit.AbilityKit';
import { scanBarcode, customScan } from '@kit.ScanKit';
import { abilityAccessCtrl, Permissions } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hlog, herr } from './Hlog';
import { BasePlugin, HermesHost } from './HermesNativePlugins';

export const QR_VIEW_TYPE: string = 'net.touchcapture.qr.flutterqrplus/qrview';
const QR_CHANNEL_PREFIX: string = 'net.touchcapture.qr.flutterqrplus/qrview_';

@Component
struct QrScanView {
  params: Params = { direction: Direction.Ltr, platformView: null! };
  private controller: XComponentController = new XComponentController();

  build() {
    Stack() {
      XComponent({
        id: 'qr_surface',
        type: XComponentType.SURFACE,
        controller: this.controller
      })
        .width('100%')
        .height('100%')
        .onLoad(() => {
          const host = this.params.platformView as QrPlatformView;
          host.startPreview(this.controller.getXComponentSurfaceId());
        })
        .onAreaChange((_old: Area, now: Area) => {
          const host = this.params.platformView as QrPlatformView;
          host.updateSize(Number(now.width), Number(now.height));
        })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#000000')
  }
}

@Builder
function QrEmbeddedBuilder(params: Params) {
  QrScanView({ params: params })
}

class QrPlatformView extends PlatformView implements MethodCallHandler {
  private channel: MethodChannel;
  private ctx: common.UIAbilityContext | null;
  private viewId: number;
  private scanning: boolean = false;
  private started: boolean = false;
  private surfaceId: string = '';
  private viewWidth: number = 0;
  private viewHeight: number = 0;

  constructor(ctx: common.UIAbilityContext | null, viewId: number, messenger: BinaryMessenger) {
    super();
    this.ctx = ctx;
    this.viewId = viewId;
    this.channel = new MethodChannel(messenger, QR_CHANNEL_PREFIX + viewId, StandardMethodCodec.INSTANCE);
    this.channel.setMethodCallHandler(this);
    hlog('qr view created id=' + viewId);
  }

  getType(): string {
    return 'qrview';
  }

  getView(): WrappedBuilder<[Params]> {
    return new WrappedBuilder(QrEmbeddedBuilder);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    try {
      switch (call.method) {
        case 'startScan':
          // 界面里 XComponent 一就绪就会自动开扫；这里只做兜底启动
          this.beginScan();
          result.success(null);
          break;
        case 'getCameraInfo':
          // CameraFacing.back = 0
          result.success(0);
          break;
        case 'flipCamera':
          result.success(0);
          break;
        case 'getFlashInfo':
          try {
            result.success(customScan.getFlashLightStatus());
          } catch (e) {
            herr('qr flash status failed: ' + JSON.stringify(e));
            result.success(false);
          }
          break;
        case 'toggleFlash':
          try {
            let on: boolean = false;
            try {
              on = customScan.getFlashLightStatus();
            } catch (e) {
              on = false;
            }
            if (on) {
              customScan.closeFlashLight();
            } else {
              customScan.openFlashLight();
            }
            const now: boolean = customScan.getFlashLightStatus();
            hlog('qr flash -> ' + now);
            result.success(now);
          } catch (e) {
            herr('qr flash toggle failed: ' + JSON.stringify(e));
            result.error('flash_failed', String(e), null);
          }
          break;
        case 'stopCamera':
        case 'pauseCamera':
          this.stopScan();
          result.success(null);
          break;
        case 'resumeCamera':
          this.beginScan();
          result.success(null);
          break;
        case 'setDimensions':
        case 'changeScanArea':
        case 'invertScan':
          result.success(null);
          break;
        default:
          hlog('qr unhandled ' + call.method);
          result.success(null);
          break;
      }
    } catch (e) {
      herr('qr ' + call.method + ' failed: ' + JSON.stringify(e));
      result.error('qr_error', String(e), null);
    }
  }

  private ensureCameraPermission(): Promise<boolean> {
    const ctx = this.ctx ?? HermesHost.abilityContext;
    if (ctx == null) {
      return Promise.resolve(false);
    }
    try {
      const at = abilityAccessCtrl.createAtManager();
      const perms: Permissions[] = ['ohos.permission.CAMERA'];
      return at.requestPermissionsFromUser(ctx, perms).then((r) => {
        const granted = r.authResults.length > 0 && r.authResults[0] === 0;
        hlog('qr camera permission granted=' + granted);
        return granted;
      }).catch((e: Object) => {
        herr('qr permission request failed: ' + JSON.stringify(e));
        return false;
      });
    } catch (e) {
      herr('qr permission api failed: ' + JSON.stringify(e));
      return Promise.resolve(false);
    }
  }

  /// XComponent 表面就绪后由界面回调进来：真正开始内嵌预览 + 扫码
  startPreview(surfaceId: string): void {
    if (surfaceId == null || surfaceId.length === 0 || this.started) {
      return;
    }
    this.surfaceId = surfaceId;
    this.ensureCameraPermission().then((ok: boolean) => {
      if (!ok) {
        herr('qr camera denied');
        return;
      }
      this.beginScan();
    });
  }

  private beginScan(): void {
    if (this.started || this.surfaceId.length === 0) {
      return;
    }
    const width: number = this.viewWidth > 0 ? this.viewWidth : 360;
    const height: number = this.viewHeight > 0 ? this.viewHeight : 640;
    try {
      customScan.init();
      const control: customScan.ViewControl = {
        width: width,
        height: height,
        surfaceId: this.surfaceId
      };
      this.started = true;
      customScan.start(control, (err: BusinessError, data: Array<scanBarcode.ScanResult>) => {
        if (err != null && err.code !== 0) {
          herr('qr customScan error code=' + err.code + ' msg=' + err.message);
          this.started = false;
          return;
        }
        if (data == null || data.length === 0) {
          return;
        }
        const value: string = data[0].originalValue ?? '';
        hlog('qr scanned len=' + value.length);
        this.deliver(value);
      });
      hlog('qr customScan started ' + width + 'x' + height);
    } catch (e) {
      herr('qr beginScan failed: ' + JSON.stringify(e));
      this.started = false;
    }
  }

  private deliver(value: string): void {
    const payload: Map<string, Object> = new Map<string, Object>();
    payload.set('code', value);
    payload.set('type', 'QR_CODE');
    try {
      this.channel.invokeMethod('onRecognizeQR', payload);
    } catch (e) {
      herr('qr deliver failed: ' + JSON.stringify(e));
    }
  }

  /// 界面尺寸变化时同步给扫码组件（相机按这个比例挑分辨率）
  updateSize(width: number, height: number): void {
    if (width <= 0 || height <= 0) {
      return;
    }
    this.viewWidth = width;
    this.viewHeight = height;
  }

  private stopScan(): void {
    if (!this.started) {
      return;
    }
    this.started = false;
    try {
      customScan.stop().then(() => customScan.release()).catch((e: Object) => {
        herr('qr stop failed: ' + JSON.stringify(e));
      });
    } catch (e) {
      herr('qr stop threw: ' + JSON.stringify(e));
    }
  }

  dispose(): void {
    this.stopScan();
    try {
      this.channel.setMethodCallHandler(null);
    } catch (e) {
      // 释放通道失败不影响退出
    }
  }
}

class QrViewFactory extends PlatformViewFactory {
  private ctx: common.UIAbilityContext | null;
  private messenger: BinaryMessenger;

  constructor(ctx: common.UIAbilityContext | null, messenger: BinaryMessenger) {
    super(StandardMessageCodec.INSTANCE);
    this.ctx = ctx;
    this.messenger = messenger;
  }

  create(context: common.Context, viewId: number, args: Object): PlatformView {
    return new QrPlatformView(this.ctx, viewId, this.messenger);
  }
}

export class PortQrScannerPlugin extends BasePlugin {
  channelName(): string {
    return 'hermes/qr_scanner';
  }

  className(): string {
    return 'PortQrScannerPlugin';
  }

  handle(call: MethodCall, result: MethodResult): void {
    result.notImplemented();
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.appContext = binding.getApplicationContext();
    const messenger: BinaryMessenger = binding.getBinaryMessenger();
    try {
      binding
        .getPlatformViewRegistry()
        .registerViewFactory(QR_VIEW_TYPE, new QrViewFactory(HermesHost.abilityContext, messenger));
      hlog(this.className() + ' attached, qr view registered');
    } catch (e) {
      herr('register qr view failed: ' + JSON.stringify(e));
    }
  }
}
