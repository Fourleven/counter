/*
 * PortNotificationPlugin —— flutter_local_notifications 的鸿蒙原生实现
 *
 * 通道：dexterous.com/flutter/local_notifications（插件默认 MethodChannel）
 * Dart 侧：我们把 ohos 归到 android 分支，所以收到的参数是 Android 那套编码。
 *
 * 已实现：initialize / show / cancel / cancelAll / pendingNotificationRequests /
 *        getNotificationAppLaunchDetails / requestNotificationsPermission /
 *        areNotificationsEnabled / createNotificationChannel 等
 * 未实现：zonedSchedule（定时）→ 返回 unsupported，不假装成功
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec
} from '@ohos/flutter_ohos';
import { bundleManager, common, wantAgent } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import reminderAgentManager from '@ohos.reminderAgentManager';
import { hlog, herr } from './Hlog';
import { BasePlugin, HermesHost } from './HermesNativePlugins';

const NOTIFICATION_ID_BASE: number = 100000;
// 包名跟着 AppScope/app.json5 走，别写死：换包名时这里不用再改。
function selfBundle(): string {
  try {
    return bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).name;
  } catch (e) {
    return '';
  }
}

interface PortChannel {
  id: string;
  name: string;
  description: string;
  importance: number;
}

export class PortNotificationPlugin extends BasePlugin {
  private enabledRequested: boolean = false;
  private channels: PortChannel[] = [];
  private slotsAdded: boolean = false;
  /// EntryAbility hands a tapped notification here. A pending payload is also
  /// returned by getNotificationAppLaunchDetails for a cold launch.
  static pendingPayload: string = '';
  static pendingId: number = 1;
  static pending: boolean = false;
  static active: PortNotificationPlugin | null = null;
  private static reminderIds: Map<number, number> = new Map<number, number>();

  static handleTap(payload: string, id: number): void {
    PortNotificationPlugin.pendingPayload = payload == null ? '' : payload;
    PortNotificationPlugin.pendingId = id;
    PortNotificationPlugin.pending = true;
    const plugin = PortNotificationPlugin.active;
    if (plugin != null) {
      plugin.emitTap(PortNotificationPlugin.pendingPayload, id);
    }
  }

  private emitTap(payload: string, id: number): void {
    if (this.channel == null) {
      return;
    }
    const args: Map<string, Object> = new Map<string, Object>();
    args.set('notificationId', id as Object);
    args.set('actionId', '');
    args.set('input', '');
    args.set('payload', payload);
    // NotificationResponseType.selectedNotification == 0
    args.set('notificationResponseType', 0 as Object);
    try {
      this.channel.invokeMethod('didReceiveNotificationResponse', args);
      hlog('notification tap emitted id=' + id);
    } catch (e) {
      herr('notification tap emit failed: ' + JSON.stringify(e));
    }
  }

  channelName(): string {
    return 'dexterous.com/flutter/local_notifications';
  }

  className(): string {
    return 'PortNotificationPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.appContext = binding.getApplicationContext();
    const messenger: BinaryMessenger = binding.getBinaryMessenger();
    this.channel = new MethodChannel(messenger, this.channelName(), StandardMethodCodec.INSTANCE);
    this.channel.setMethodCallHandler(this);
    PortNotificationPlugin.active = this;
    hlog(this.className() + ' attached');
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    if (PortNotificationPlugin.active === this) {
      PortNotificationPlugin.active = null;
    }
    super.onDetachedFromEngine(binding);
  }

  handle(call: MethodCall, result: MethodResult): void {
    hlog('local_notifications.' + call.method);
    try {
      switch (call.method) {
        case 'initialize':
        case 'requestNotificationsPermission':
          this.requestEnable();
          result.success(true);
          break;
        case 'show':
          this.show(call, result);
          break;
        case 'cancel':
          this.cancelOne(call, result);
          break;
        case 'cancelAll':
          notificationManager.cancelAll()
            .then(() => result.success(null))
            .catch((e: Object) => result.success(null));
          break;
        case 'pendingNotificationRequests':
          result.success([]);
          break;
        case 'getNotificationAppLaunchDetails': {
          const payload = PortNotificationPlugin.pendingPayload;
          const id = PortNotificationPlugin.pendingId;
          const launched = PortNotificationPlugin.pending;
          PortNotificationPlugin.pendingPayload = '';
          PortNotificationPlugin.pending = false;
          const response: Map<string, Object> = new Map<string, Object>();
          response.set('notificationId', id as Object);
          response.set('actionId', '');
          response.set('input', '');
          response.set('payload', payload);
          response.set('notificationResponseType', 0 as Object);
          const details: Map<string, Object> = new Map<string, Object>();
          details.set('notificationLaunchedApp', launched as Object);
          if (launched) {
            details.set('notificationResponse', response);
          }
          result.success(details);
          break;
        }
        case 'areNotificationsEnabled':
          this.areEnabled(result);
          break;
        case 'createNotificationChannel':
          this.createChannel(call, result);
          break;
        case 'getNotificationChannels':
          this.listChannels(result);
          break;
        case 'deleteNotificationChannel':
        case 'deleteNotificationChannelGroup':
        case 'startForegroundService':
        case 'stopForegroundService':
          result.success(true);
          break;
        case 'periodicallyShow':
        case 'periodicallyShowWithDuration':
          this.scheduleReminder(call, result, true);
          break;
        case 'requestExactAlarmsPermission':
        case 'requestFullScreenIntentPermission':
        case 'canScheduleExactNotifications':
          result.success(true);
          break;
        case 'zonedSchedule':
          this.scheduleReminder(call, result, false);
          break;
        default:
          hlog('unhandled notification method ' + call.method);
          result.success(null);
          break;
      }
    } catch (e) {
      herr('notification ' + call.method + ' failed: ' + JSON.stringify(e));
      result.error('notification_failed', String(e), null);
    }
  }

  private createChannel(call: MethodCall, result: MethodResult): void {
    try {
      const id: string = call.argument('id') as string;
      const name: string = call.argument('name') as string;
      const description: string = call.argument('description') as string;
      const importance: number = call.argument('importance') as number;
      if (id != null && id.length > 0) {
        const existing = this.channels.findIndex((c: PortChannel) => c.id === id);
        const ch: PortChannel = {
          id: id,
          name: name == null ? id : name,
          description: description == null ? '' : description,
          importance: importance == null ? 4 : importance
        };
        if (existing >= 0) {
          this.channels[existing] = ch;
        } else {
          this.channels.push(ch);
        }
      }
      this.ensureSlot();
      hlog('createChannel id=' + id + ' total=' + this.channels.length);
    } catch (e) {
      herr('createNotificationChannel failed: ' + JSON.stringify(e));
    }
    result.success(null);
  }

  private ensureSlot(): void {
    if (this.slotsAdded) {
      return;
    }
    this.slotsAdded = true;
    notificationManager.addSlot(notificationManager.SlotType.SOCIAL_COMMUNICATION)
      .then(() => hlog('slot added SOCIAL_COMMUNICATION'))
      .catch((e: Object) => herr('addSlot failed: ' + JSON.stringify(e)));
  }

  private listChannels(result: MethodResult): void {
    const out: Array<Map<string, Object>> = [];
    for (const c of this.channels) {
      const m: Map<string, Object> = new Map<string, Object>();
      m.set('id', c.id);
      m.set('name', c.name);
      m.set('description', c.description);
      m.set('groupId', '');
      m.set('showBadge', true);
      m.set('importance', c.importance as Object);
      // Dart 侧会直接读这些字段构造对象：少一个就抛异常 → 整张列表作废
      m.set('playSound', true);
      m.set('enableLights', false);
      m.set('enableVibration', true);
      m.set('ledColor', 0);
      m.set('audioAttributesUsage', 0);
      out.push(m);
    }
    hlog('listChannels count=' + out.length);
    result.success(out);
  }

  private ctx(): common.UIAbilityContext | null {
    return HermesHost.abilityContext;
  }

  private requestEnable(): void {
    const ctx = this.ctx();
    if (ctx == null || this.enabledRequested) {
      return;
    }
    this.enabledRequested = true;
    notificationManager.requestEnableNotification(ctx)
      .then(() => hlog('requestEnableNotification ok'))
      .catch((e: Object) => herr('requestEnableNotification failed: ' + JSON.stringify(e)));
  }

  private areEnabled(result: MethodResult): void {
    const ctx = this.ctx();
    if (ctx == null) {
      result.success(true);
      return;
    }
    try {
      result.success(notificationManager.isNotificationEnabledSync());
    } catch (e) {
      herr('isNotificationEnabled failed: ' + JSON.stringify(e));
      result.success(true);
    }
  }

  private show(call: MethodCall, result: MethodResult): void {
    let id: number = 0;
    let title: string = '';
    let body: string = '';
    let payload: string = '';
    try {
      id = call.argument('id') as number;
      title = (call.argument('title') as string) === null ? '' : call.argument('title') as string;
      body = (call.argument('body') as string) === null ? '' : call.argument('body') as string;
      payload = (call.argument('payload') as string) === null ? '' : call.argument('payload') as string;
    } catch (e) {
      herr('show args parse failed: ' + JSON.stringify(e));
    }
    if (id === 0 && call.argument('id') == null) {
      id = 1;
    }
    const notifId = NOTIFICATION_ID_BASE + (Math.abs(Math.floor(id)) % 100000);
    this.publish(notifId, title, body, payload)
      .then(() => result.success(null))
      .catch((e: Object) => {
        herr('show failed: ' + JSON.stringify(e));
        result.error('show_failed', String(e), null);
      });
  }

  private async publish(notifId: number, title: string, body: string, payload: string): Promise<void> {
    const ctx = this.ctx();
    if (ctx == null) {
      throw new Error('no ability context');
    }
    this.requestEnable();
    const request: notificationManager.NotificationRequest = {
      id: notifId,
      notificationSlotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
      tapDismissed: true,
      showDeliveryTime: true,
      deliveryTime: Math.floor(Date.now() / 1000) * 1000,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: title.length > 0 ? title : 'Hermes',
          text: body,
          additionalText: ''
        }
      }
    };
    const agent = await this.buildWantAgent(payload, notifId);
    if (agent != null) {
      request.wantAgent = agent;
    }
    await notificationManager.publish(request);
    hlog('published id=' + notifId + ' title_len=' + title.length + ' body_len=' + body.length);
  }

  private async buildWantAgent(payload: string, notifId: number): Promise<object | null> {
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: selfBundle(),
            abilityName: 'EntryAbility',
            parameters: {
              'hermes_notification_payload': payload,
              'hermes_notification_id': notifId
            }
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: notifId % 100000,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      return await wantAgent.getWantAgent(info);
    } catch (e) {
      herr('wantAgent failed: ' + JSON.stringify(e));
      return null;
    }
  }

  private scheduleReminder(call: MethodCall, result: MethodResult, repeating: boolean): void {
    try {
      const id: number = this.argumentNumber(call, 'id', 1);
      const title: string = this.argumentString(call, 'title', '');
      const body: string = this.argumentString(call, 'body', '');
      const payload: string = this.argumentString(call, 'payload', '');
      const whenRaw: string = this.argumentString(call, 'scheduledDateTime', '');
      let when: Date = whenRaw.length > 0 ? new Date(whenRaw) : new Date(Date.now() + 60000);
      if (isNaN(when.getTime())) {
        when = new Date(Date.now() + 60000);
      }
      const bundle: string = selfBundle();
      const wantParams: Record<string, Object> = {};
      wantParams['payload'] = payload;
      const want: reminderAgentManager.WantAgent = {
        pkgName: bundle,
        abilityName: 'EntryAbility',
        parameters: wantParams
      };
      let request: reminderAgentManager.ReminderRequest;
      if (repeating) {
        const alarm: reminderAgentManager.ReminderRequestAlarm = {
          reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_ALARM,
          hour: when.getHours(),
          minute: when.getMinutes(),
          title: title,
          content: body,
          expiredContent: body,
          notificationId: id,
          slotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
          wantAgent: want
        };
        const repeat: string = this.argumentString(call, 'repeatInterval', 'daily').toLowerCase();
        if (repeat.indexOf('week') >= 0) {
          // Monday..Sunday; the current weekday is the safest default when the
          // Dart side only sends a generic weekly interval.
          alarm.daysOfWeek = [when.getDay() === 0 ? 7 : when.getDay()];
        }
        request = alarm;
      } else {
        const dateTime: reminderAgentManager.LocalDateTime = {
          year: when.getFullYear(),
          month: when.getMonth() + 1,
          day: when.getDate(),
          hour: when.getHours(),
          minute: when.getMinutes(),
          second: when.getSeconds()
        };
        const calendar: reminderAgentManager.ReminderRequestCalendar = {
          reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_CALENDAR,
          dateTime: dateTime,
          title: title,
          content: body,
          expiredContent: body,
          notificationId: id,
          slotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
          wantAgent: want
        };
        request = calendar;
      }
      reminderAgentManager.publishReminder(request).then((reminderId: number) => {
        PortNotificationPlugin.reminderIds.set(id, reminderId);
        hlog('reminder scheduled id=' + id + ' reminder=' + reminderId);
        result.success(true);
      }).catch((e: Object) => {
        herr('publishReminder failed: ' + JSON.stringify(e));
        result.error('reminder_failed', String(e), null);
      });
    } catch (e) {
      herr('scheduleReminder failed: ' + JSON.stringify(e));
      result.error('reminder_failed', String(e), null);
    }
  }

  private argumentString(call: MethodCall, key: string, fallback: string): string {
    try {
      const value: Object = call.argument(key) as Object;
      return value == null ? fallback : String(value);
    } catch (e) {
      return fallback;
    }
  }

  private argumentNumber(call: MethodCall, key: string, fallback: number): number {
    try {
      const value = call.argument(key) as number;
      return value == null ? fallback : value;
    } catch (e) {
      return fallback;
    }
  }

  private cancelOne(call: MethodCall, result: MethodResult): void {
    try {
      hlog('cancel id=' + String(call.argument('id')));
    } catch (e) {
    }
    let id: number = 0;
    try {
      const raw: number = call.argument('id') as number;
      if (raw != null) {
        id = raw;
      }
    } catch (e) {
      id = 0;
    }
    const notifId = NOTIFICATION_ID_BASE + (Math.abs(Math.floor(id)) % 100000);
    const reminderId = PortNotificationPlugin.reminderIds.get(id);
    if (reminderId != null) {
      PortNotificationPlugin.reminderIds.delete(id);
      reminderAgentManager.cancelReminder(reminderId).catch((e: Object) => {
        herr('cancelReminder failed: ' + JSON.stringify(e));
      });
    }
    notificationManager.cancel(notifId)
      .then(() => result.success(null))
      .catch((e: Object) => result.success(null));
  }
}
