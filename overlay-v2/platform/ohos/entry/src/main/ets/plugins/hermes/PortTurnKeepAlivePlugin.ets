/*
 * hermes/turn_keepalive —— 回复进行中让 App 留在后台。
 *
 * Android 侧是一个前台服务（ForegroundService）；鸿蒙侧对应的是
 * 「长时任务」（continuous task）。Dart 侧协议（turn_keepalive_controller.dart）：
 *   start({title, text, capMs}) -> bool
 *   stop() -> void
 *   回调 'ended'（参数 {reason}）表示长时任务自己结束了。
 *
 * 拿不到 context、或系统拒绝（无 KEEP_BACKGROUND_RUNNING / 额度用尽）时
 * 一律回 false —— Dart 侧把它当「没保住」，不会崩，也不会假装保住了。
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodResult
} from '@ohos/flutter_ohos';
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { hlog, herr } from './Hlog';
import { BasePlugin, HermesHost } from './HermesNativePlugins';

export class PortTurnKeepAlivePlugin extends BasePlugin {
  private running: boolean = false;
  private capTimer: number = -1;

  channelName(): string {
    return 'hermes/turn_keepalive';
  }

  className(): string {
    return 'PortTurnKeepAlivePlugin';
  }

  private notifyEnded(reason: string): void {
    const ch = this.channel;
    if (ch == null) {
      return;
    }
    try {
      const payload: Record<string, string> = { 'reason': reason };
      ch.invokeMethod('ended', payload);
      hlog('turn_keepalive ended reason=' + reason);
    } catch (e) {
      herr('turn_keepalive notify ended failed: ' + JSON.stringify(e));
    }
  }

  private async stopTask(reason: string): Promise<void> {
    if (this.capTimer >= 0) {
      clearTimeout(this.capTimer);
      this.capTimer = -1;
    }
    const ctx = HermesHost.abilityContext;
    if (ctx != null && this.running) {
      try {
        await backgroundTaskManager.stopBackgroundRunning(ctx);
      } catch (e) {
        herr('turn_keepalive stopBackgroundRunning failed: ' + JSON.stringify(e));
      }
    }
    this.running = false;
    this.notifyEnded(reason);
  }

  handle(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'start': {
        const ctx: common.UIAbilityContext | null = HermesHost.abilityContext;
        if (ctx == null) {
          result.success(false);
          break;
        }
        const title = call.argument('title') as string;
        const text = call.argument('text') as string;
        const capMs = call.argument('capMs') as number;
        this.startTask(ctx, title, text, capMs).then((ok: boolean) => {
          result.success(ok);
        }).catch((e: Object) => {
          herr('turn_keepalive start failed: ' + JSON.stringify(e));
          result.success(false);
        });
        break;
      }
      case 'stop': {
        this.stopTask('stopped').then(() => {
          result.success(null);
        }).catch((e: Object) => {
          herr('turn_keepalive stop failed: ' + JSON.stringify(e));
          result.success(null);
        });
        break;
      }
      default:
        result.success(null);
        break;
    }
  }

  private async startTask(
    ctx: common.UIAbilityContext,
    title: string,
    text: string,
    capMs: number
  ): Promise<boolean> {
    if (this.running) {
      // 已经在跑：续上额度即可。
      if (this.capTimer >= 0) {
        clearTimeout(this.capTimer);
        this.capTimer = -1;
      }
      this.armCapTimer(capMs);
      return true;
    }
    const info: wantAgent.WantAgentInfo = {
      wants: [
        {
          bundleName: ctx.abilityInfo.bundleName,
          abilityName: ctx.abilityInfo.name
        }
      ],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    const agent: WantAgent = await wantAgent.getWantAgent(info);
    await backgroundTaskManager.startBackgroundRunning(ctx, ['dataTransfer'], agent);
    this.running = true;
    hlog('turn_keepalive started title=' + (title == null ? '' : title) +
      ' text=' + (text == null ? '' : text));
    this.armCapTimer(capMs);
    return true;
  }

  private armCapTimer(capMs: number): void {
    if (capMs == null || capMs <= 0) {
      return;
    }
    this.capTimer = setTimeout(() => {
      this.capTimer = -1;
      this.stopTask('cap').catch((e: Object) => {
        herr('turn_keepalive cap stop failed: ' + JSON.stringify(e));
      });
    }, capMs);
  }
}

/*
 * hermes/durable_secrets —— Android 上是「把 secure storage 刷到磁盘 + 枚举键名」。
 * 鸿蒙这边 secure storage 是本地 preferences，写入即落地：
 *   - flush 恒为 true（没有「写完还在内存」的窗口）；
 *   - listKeys 走不了旧安卓那份 Keystore 迁移，回空列表（迁移对鸿蒙无意义）。
 */
export class PortDurableSecretsPlugin extends BasePlugin {
  channelName(): string {
    return 'hermes/durable_secrets';
  }

  className(): string {
    return 'PortDurableSecretsPlugin';
  }

  handle(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'listKeys': {
        const keys: string[] = [];
        result.success(keys);
        break;
      }
      case 'flush': {
        result.success(true);
        break;
      }
      default:
        result.success(null);
        break;
    }
  }
}
