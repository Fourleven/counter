/*
 * hermes/log —— 诊断用途：Dart 侧把一行字写进 App 自己的 port.log。
 *
 * 只用于排查（hilog 拿不到时的替代出口）。方法：
 *   log({msg}) -> null
 */
import { MethodCall, MethodResult } from '@ohos/flutter_ohos';
import { hlog } from './Hlog';
import { BasePlugin } from './HermesNativePlugins';

export class PortLogPlugin extends BasePlugin {
  channelName(): string {
    return 'hermes/log';
  }

  className(): string {
    return 'PortLogPlugin';
  }

  handle(call: MethodCall, result: MethodResult): void {
    if (call.method == 'log') {
      const msg = call.argument('msg') as string;
      if (msg != null) {
        hlog('[dart] ' + msg);
      }
      result.success(null);
      return;
    }
    result.success(null);
  }
}
