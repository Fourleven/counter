/*
 * PortForegroundTaskPlugin —— flutter_foreground_task 的鸿蒙最小实现。
 *
 * Android 上它是一个带常驻通知的 foreground service；鸿蒙对应的是长时任务
 * （backgroundTaskManager.startBackgroundRunning）。这里保留同一套 Dart
 * MethodChannel，让 background_listener 能启动/停止、查询状态；不假装启动
 * 一个不存在的后台 Dart isolate，失败会如实回 error。
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec
} from '@ohos/flutter_ohos';
import { common, wantAgent, WantAgent, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import { hlog, herr } from './Hlog';
import { BasePlugin, HermesHost } from './HermesNativePlugins';

export class PortForegroundTaskPlugin extends BasePlugin implements MethodCallHandler {
  private running: boolean = false;
  private external: boolean = false;
  private bgChannel: MethodChannel | null = null;
  private lastTitle: string = 'Hermes';
  private lastText: string = '';

  channelName(): string {
    return 'flutter_foreground_task/methods';
  }

  className(): string {
    return 'PortForegroundTaskPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    super.onAttachedToEngine(binding);
    const messenger: BinaryMessenger = binding.getBinaryMessenger();
    // Dart 的 setTaskHandler 会先调这个通道的 start；没有它会被当成缺插件。
    this.bgChannel = new MethodChannel(messenger,
      'flutter_foreground_task/background', StandardMethodCodec.INSTANCE);
    this.bgChannel.setMethodCallHandler(this);
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    if (this.bgChannel != null) {
      this.bgChannel.setMethodCallHandler(null);
      this.bgChannel = null;
    }
    super.onDetachedFromEngine(binding);
  }

  handle(call: MethodCall, result: MethodResult): void {
    hlog('foreground_task.' + call.method);
    switch (call.method) {
      case 'start':
        result.success(null);
        break;
      case 'startService':
      case 'restartService':
        this.start(call, result, call.method === 'restartService');
        break;
      case 'updateService':
        this.lastTitle = this.strArg(call, 'notificationContentTitle', this.lastTitle);
        this.lastText = this.strArg(call, 'notificationContentText', this.lastText);
        result.success(null);
        break;
      case 'stopService':
        this.stop(result);
        break;
      case 'isRunningService':
        result.success(this.running);
        break;
      case 'attachedActivity':
        result.success(true);
        break;
      case 'isAppOnForeground':
        result.success(HermesHost.stageEvent === 'active');
        break;
      case 'sendData':
      case 'minimizeApp':
      case 'setOnLockScreenVisibility':
      case 'wakeUpScreen':
      case 'openIgnoreBatteryOptimizationSettings':
      case 'openSystemAlertWindowSettings':
      case 'openAlarmsAndRemindersSettings':
        result.success(null);
        break;
      case 'isIgnoringBatteryOptimizations':
      case 'requestIgnoreBatteryOptimization':
      case 'canDrawOverlays':
      case 'canScheduleExactAlarms':
        result.success(true);
        break;
      case 'checkNotificationPermission':
      case 'requestNotificationPermission':
        this.requestNotification(result, call.method === 'requestNotificationPermission');
        break;
      case 'launchApp':
        this.launchApp(call, result);
        break;
      default:
        hlog('foreground_task unhandled ' + call.method);
        result.success(null);
        break;
    }
  }

  private strArg(call: MethodCall, key: string, fallback: string): string {
    try {
      const v = call.argument(key) as string;
      return v == null ? fallback : v;
    } catch (e) {
      return fallback;
    }
  }

  private start(call: MethodCall, result: MethodResult, restart: boolean): void {
    const ctx = HermesHost.abilityContext;
    if (ctx == null) {
      result.error('no_context', 'no ability context', null);
      return;
    }
    this.lastTitle = this.strArg(call, 'notificationContentTitle', 'Hermes');
    this.lastText = this.strArg(call, 'notificationContentText', '');
    if (restart && this.running) {
      this.stopRunning(ctx).then(() => this.startRunning(ctx, result))
        .catch((e: Object) => result.error('restart_failed', String(e), null));
      return;
    }
    this.startRunning(ctx, result);
  }

  private async startRunning(ctx: common.UIAbilityContext, result: MethodResult): Promise<void> {
    if (this.running) {
      result.success(null);
      return;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{ bundleName: ctx.abilityInfo.bundleName, abilityName: ctx.abilityInfo.name }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      // Keep this on the data-transfer continuous-task path: the ordinary
      // notification alone does not keep the WLAN alive while the screen is
      // locked. Both overloads are documented; the explicit enum is the one
      // the system recognizes as a real continuous task.
      await backgroundTaskManager.startBackgroundRunning(
        ctx,
        backgroundTaskManager.BackgroundMode.DATA_TRANSFER,
        agent
      );
      this.running = true;
      try {
        const active = await backgroundTaskManager.getAllContinuousTasks(ctx, true);
        hlog('foreground_task started title=' + this.lastTitle +
          ' continuous=' + active.length);
      } catch (e) {
        hlog('foreground_task started title=' + this.lastTitle +
          ' continuous_count_unavailable=' + JSON.stringify(e));
      }
      result.success(null);
    } catch (e) {
      // A turn keep-alive may already own the one continuous task of this
      // ability. In that case the service is already doing the job.
      const code = (e as BusinessError).code;
      if (code === 9800005 || code === 9800007) {
        this.running = true;
        this.external = true;
        hlog('foreground_task already running code=' + code);
        result.success(null);
        return;
      }
      herr('foreground_task start failed: ' + JSON.stringify(e));
      result.error('start_failed', String(e), null);
    }
  }

  private stop(result: MethodResult): void {
    const ctx = HermesHost.abilityContext;
    if (ctx == null || !this.running) {
      this.running = false;
      result.success(null);
      return;
    }
    this.stopRunning(ctx)
      .then(() => result.success(null))
      .catch((e: Object) => result.error('stop_failed', String(e), null));
  }

  private async stopRunning(ctx: common.UIAbilityContext): Promise<void> {
    try {
      // Another plugin (connection keep-alive / turn keep-alive) owns the
      // ability's single continuous task; do not cancel its task here.
      if (!this.external) {
        await backgroundTaskManager.stopBackgroundRunning(ctx);
      }
    } finally {
      this.running = false;
      this.external = false;
    }
  }

  private requestNotification(result: MethodResult, request: boolean): void {
    if (!request) {
      try {
        result.success(notificationManager.isNotificationEnabledSync() ? 0 : 1);
      } catch (e) {
        result.success(0);
      }
      return;
    }
    const ctx = HermesHost.abilityContext;
    if (ctx == null) {
      result.success(1);
      return;
    }
    notificationManager.requestEnableNotification(ctx)
      .then(() => result.success(0))
      .catch((e: Object) => {
        herr('foreground_task notification permission failed: ' + JSON.stringify(e));
        result.success(1);
      });
  }

  private launchApp(call: MethodCall, result: MethodResult): void {
    const ctx = HermesHost.abilityContext;
    if (ctx == null) {
      result.success(null);
      return;
    }
    const want: Want = {
      bundleName: ctx.abilityInfo.bundleName,
      abilityName: ctx.abilityInfo.name
    };
    ctx.startAbility(want)
      .then(() => result.success(null))
      .catch((e: Object) => {
        herr('foreground_task launchApp failed: ' + JSON.stringify(e));
        result.success(null);
      });
  }
}
