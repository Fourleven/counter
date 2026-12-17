/*
 * hermes/connection_keepalive —— 只要当前有连接，就让 App 在后台不被挂起。
 *
 * 鸿蒙手机端可用的唯一长时任务是 DATA_TRANSFER。系统要求：
 *   - module.json5 声明 dataTransfer + KEEP_BACKGROUND_RUNNING（已有）；
 *   - 返回的 notificationId 必须用「实况窗（系统实况）」通知持续更新进度，
 *     首次更新超过 10 分钟会被系统取消；
 *   - 用户删掉通知会取消任务，不能立刻重新申请。
 *
 * 这个插件只负责申请/续进度/停止，不伪造「传输业务」：Dart 侧只在有活动连接时
 * 启动，并把真实连接心跳/收发状态当进度更新（最多 4 分钟一次），断开就停。
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodResult
} from '@ohos/flutter_ohos';
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hlog, herr } from './Hlog';
import { BasePlugin, HermesHost } from './HermesNativePlugins';

export class PortConnectionKeepAlivePlugin extends BasePlugin {
  private running: boolean = false;
  private cancelSubscribed: boolean = false;
  private notificationId: number = -1;
  private continuousTaskId: number = -1;
  private title: string = 'Counter';
  private text: string = '';
  private progress: number = 1;

  channelName(): string {
    return 'hermes/connection_keepalive';
  }

  className(): string {
    return 'PortConnectionKeepAlivePlugin';
  }

  handle(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'start': {
        const title = call.argument('title') as string;
        const text = call.argument('text') as string;
        this.title = title == null || title.length === 0 ? 'Counter' : title;
        this.text = text == null ? '' : text;
        this.startTask().then((ok: boolean) => {
          result.success(ok);
        }).catch((e: Object) => {
          herr('connection_keepalive start failed: ' + JSON.stringify(e));
          result.error('start_failed', String(e), null);
        });
        break;
      }
      case 'update': {
        const title = call.argument('title') as string;
        const text = call.argument('text') as string;
        const progress = call.argument('progress') as number;
        if (title != null && title.length > 0) this.title = title;
        if (text != null) this.text = text;
        if (progress != null) this.progress = progress;
        this.publishProgress().then(() => {
          result.success(this.running);
        }).catch((e: Object) => {
          herr('connection_keepalive update failed: ' + JSON.stringify(e));
          result.success(this.running);
        });
        break;
      }
      case 'stop': {
        this.stopTask('stopped').then(() => {
          result.success(null);
        }).catch((e: Object) => {
          herr('connection_keepalive stop failed: ' + JSON.stringify(e));
          result.success(null);
        });
        break;
      }
      case 'isRunning': {
        result.success(this.running);
        break;
      }
      default:
        result.success(null);
        break;
    }
  }

  private notifyEnded(reason: string): void {
    const ch = this.channel;
    if (ch == null) return;
    try {
      ch.invokeMethod('ended', { 'reason': reason });
    } catch (e) {
      herr('connection_keepalive notify ended failed: ' + JSON.stringify(e));
    }
  }

  private async startTask(): Promise<boolean> {
    if (this.running) {
      await this.publishProgress();
      return true;
    }
    const ctx = HermesHost.abilityContext;
    if (ctx == null) {
      hlog('connection_keepalive no context');
      return false;
    }
    const info: wantAgent.WantAgentInfo = {
      wants: [{
        bundleName: ctx.abilityInfo.bundleName,
        abilityName: ctx.abilityInfo.name
      }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    const agent: WantAgent = await wantAgent.getWantAgent(info);
    try {
      this.subscribeCancel();
      try {
        const activeTasks = await backgroundTaskManager.getAllContinuousTasks(ctx, true);
        if (activeTasks.length > 0) {
          const existing = activeTasks[0];
          this.notificationId = existing.notificationId;
          this.continuousTaskId = existing.continuousTaskId;
          this.running = true;
          await this.publishProgress();
          hlog('connection_keepalive adopted existing task=' + this.continuousTaskId +
            ' notification=' + this.notificationId);
          return true;
        }
      } catch (queryErr) {
        // getAllContinuousTasks is API 20+; older phones just start normally.
        hlog('connection_keepalive query tasks unavailable: ' + JSON.stringify(queryErr));
      }
      const res = await backgroundTaskManager.startBackgroundRunning(
        ctx,
        ['dataTransfer'],
        agent
      );
      this.notificationId = res.notificationId;
      this.continuousTaskId = res.continuousTaskId == null ? -1 : res.continuousTaskId;
      this.running = true;
      this.progress = 1;
      await this.publishProgress();
      hlog('connection_keepalive started notification=' + this.notificationId +
        ' task=' + this.continuousTaskId);
      this.subscribeCancel();
      return true;
    } catch (e) {
      const err = e as BusinessError;
      herr('connection_keepalive startBackgroundRunning failed code=' +
        err.code + ' msg=' + err.message);
      // 另一个插件（后台监听/回复保活）已经持有本 ability 的长时任务。
      if (err.code === 9800005 || err.code === 9800007) {
        this.running = false;
        return false;
      }
      throw new Error(err.message == null ? 'startBackgroundRunning failed' : err.message);
    }
  }

  private subscribeCancel(): void {
    if (this.cancelSubscribed) return;
    this.cancelSubscribed = true;
    try {
      backgroundTaskManager.on('continuousTaskCancel', (info: backgroundTaskManager.ContinuousTaskCancelInfo) => {
        const reason = String(info.reason);
        hlog('connection_keepalive canceled reason=' + reason + ' id=' + info.id);
        this.running = false;
        this.notifyEnded('cancel:' + reason);
      });
    } catch (e) {
      // API < 15 没有这个订阅；靠 Dart 侧的下一次 start/stop。
      this.cancelSubscribed = false;
      hlog('connection_keepalive cancel hook unavailable');
    }
  }

  private async publishProgress(): Promise<void> {
    if (!this.running || this.notificationId < 0) return;
    const template: notificationManager.NotificationTemplate = {
      name: 'downloadTemplate',
      data: {
        'title': this.title,
        'fileName': this.text.length > 0 ? this.text : '连接保持中',
        'progressValue': this.progress
      }
    };
    const request: notificationManager.NotificationRequest = {
      id: this.notificationId,
      notificationSlotType: notificationManager.SlotType.LIVE_VIEW,
      content: {
        notificationContentType:
          notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW,
        systemLiveView: {
          typeCode: 8,
          title: this.title,
          text: this.text
        }
      },
      template: template
    };
    await notificationManager.publish(request);
  }

  private async stopTask(reason: string): Promise<void> {
    const ctx = HermesHost.abilityContext;
    if (ctx != null && this.running) {
      try {
        await backgroundTaskManager.stopBackgroundRunning(ctx);
      } catch (e) {
        herr('connection_keepalive stopBackgroundRunning failed: ' + JSON.stringify(e));
      }
    }
    this.running = false;
    this.notificationId = -1;
    this.notifyEnded(reason);
  }
}
