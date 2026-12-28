/*
 * PortTtsPlugin —— flutter_tts 的鸿蒙实现（系统 TTS，HMS CoreSpeechKit）
 *
 * Dart 侧通道 'flutter_tts'，方法：speak / stop / pause / setLanguage / setSpeechRate /
 * setVolume / setPitch / awaitSpeakCompletion / getLanguages / getVoices /
 * isLanguageAvailable / synthesizeToFile …
 * 播报状态回调给 Dart 的名字固定为 'speak.onStart' / 'speak.onComplete' / 'speak.onError'。
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec
} from '@ohos/flutter_ohos';
import { textToSpeech } from '@kit.CoreSpeechKit';
import { hlog, herr } from './Hlog';
import { BasePlugin } from './HermesNativePlugins';

const TTS_CHANNEL: string = 'flutter_tts';

export class PortTtsPlugin extends BasePlugin {
  private engine: textToSpeech.TextToSpeechEngine | null = null;
  private creating: Promise<textToSpeech.TextToSpeechEngine | null> | null = null;
  private rate: number = 1.0;
  private volume: number = 1.0;
  private pitch: number = 1.0;
  private language: string = 'zh-CN';
  // 「试听」这类调用要等播完才返回（flutter_tts 的 awaitSpeakCompletion）。
  // 之前 speak 立刻回 success，App 认为已播完就马上 stop，声音被掐掉。
  private awaitCompletion: boolean = false;
  // 鸿蒙引擎的「播完」回调来得比真实播放早（实测 1 秒左右就报完，
  // 长句其实还在播）。App 一收到就 stop + 跳下一段，听感就是「只念一部分」。
  // 这里按字数估一个真实时长，两者都满足才真正回「播完」。
  private speakStartMs: number = 0;
  private estimateMs: number = 0;
  private finishTimer: number = -1;
  private pending: MethodResult | null = null;
  private started: boolean = false;

  private settlePending(error: string | null): void {
    const p = this.pending;
    this.pending = null;
    if (p == null) {
      return;
    }
    if (error == null) {
      p.success(null);
    } else {
      p.error('speak_failed', error, null);
    }
  }

  channelName(): string {
    return TTS_CHANNEL;
  }

  className(): string {
    return 'PortTtsPlugin';
  }

  private async ensureEngine(): Promise<textToSpeech.TextToSpeechEngine | null> {
    if (this.engine != null) {
      return this.engine;
    }
    if (this.creating != null) {
      return this.creating;
    }
    this.creating = textToSpeech.createEngine({
      language: this.language,
      person: 0,
      online: 1
    }).then((engine: textToSpeech.TextToSpeechEngine) => {
      this.engine = engine;
      engine.setListener({
        onStart: (_sessionId: string) => {
          hlog('tts onStart');
          this.started = true;
          this.notify('speak.onStart', null);
        },
        onComplete: (_sessionId: string) => {
          const elapsed = this.speakStartMs == 0 ? 0 : Date.now() - this.speakStartMs;
          const remain = this.estimateMs - elapsed;
          hlog('tts onComplete elapsed=' + elapsed + 'ms remain=' + remain + 'ms');
          if (remain > 200) {
            if (this.finishTimer >= 0) {
              clearTimeout(this.finishTimer);
            }
            this.finishTimer = setTimeout(() => {
              this.finishTimer = -1;
              hlog('tts delayedComplete');
              this.notify('speak.onComplete', null);
              this.settlePending(null);
            }, remain);
            return;
          }
          this.notify('speak.onComplete', null);
          this.settlePending(null);
        },
        onStop: (_sessionId: string) => {
          hlog('tts onStop');
          this.settlePending(null);
        },
        onError: (_sessionId: string, _code: number, msg: string) => {
          hlog('tts onError ' + msg);
          this.notify('speak.onError', msg);
          this.settlePending(msg);
        },
        onData: (_sessionId: string, _data: ArrayBuffer) => {
          // 不需要音频数据
        }
      });
      hlog('tts engine ready');
      return engine;
    }).catch((e: Object) => {
      herr('tts createEngine failed: ' + JSON.stringify(e));
      return null;
    });
    return this.creating;
  }

  private notify(method: string, payload: Object | null): void {
    const ch = this.channel;
    if (ch == null) {
      return;
    }
    try {
      ch.invokeMethod(method, payload);
    } catch (e) {
      herr('tts notify failed: ' + JSON.stringify(e));
    }
  }

  handle(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'speak': {
        let text = '';
        const raw: ESObject = call.args as ESObject;
        if (typeof raw === 'string') {
          text = raw as string;
        } else {
          const t = call.argument('text') as string;
          if (t != null) {
            text = t;
          }
        }
        this.ensureEngine().then((engine: textToSpeech.TextToSpeechEngine | null) => {
          if (engine == null) {
            result.error('tts_unavailable', 'tts engine unavailable', null);
            return;
          }
          try {
            const extra: Record<string, Object> = {};
            extra['speed'] = this.rate as Object;
            extra['volume'] = this.volume as Object;
            extra['pitch'] = this.pitch as Object;
            extra['languageContext'] = this.language as Object;
            const params: textToSpeech.SpeakParams = {
              requestId: 'hermes' + Date.now(),
              extraParams: extra
            };
            this.started = false;
            this.speakStartMs = Date.now();
            // 中文正常语速约 4 字/秒，按字数估个下限时长（最短 0.6 秒）。
            const est = Math.floor(text.length * 250);
            this.estimateMs = Math.min(45000, Math.max(600, est));
            engine.speak(text, params);
            if (this.awaitCompletion) {
              // 挂起这次调用，等 onComplete / onStop / onError 再回。
              this.pending = result;
            } else {
              result.success(null);
            }
          } catch (e) {
            herr('tts speak failed: ' + JSON.stringify(e));
            result.error('speak_failed', String(e), null);
          }
        });
        break;
      }
      case 'stop':
      case 'pause': {
        if (this.finishTimer >= 0) {
          clearTimeout(this.finishTimer);
          this.finishTimer = -1;
        }
        this.speakStartMs = 0;
        const engine = this.engine;
        if (engine != null) {
          try {
            engine.stop();
          } catch (e) {
            herr('tts stop failed: ' + JSON.stringify(e));
          }
          this.notify('speak.onComplete', null);
          this.settlePending(null);
        }
        result.success(null);
        break;
      }
      case 'awaitSpeakCompletion': {
        this.awaitCompletion = (call.args as boolean) == true;
        result.success(1);
        break;
      }
      case 'setLanguage': {
        const lang = call.args as string;
        if (lang != null && lang.length > 0) {
          this.language = lang;
          // 换语言要重建引擎
          const engine = this.engine;
          this.engine = null;
          this.creating = null;
          if (engine != null) {
            try {
              engine.shutdown();
            } catch (e) {
              // 忽略
            }
          }
        }
        result.success(null);
        break;
      }
      case 'setSpeechRate': {
        const v = call.args as number;
        // flutter_tts 的 0.5 是正常语速，映射到系统 1.0
        this.rate = v == null ? 1.0 : Math.max(0.1, Math.min(3.0, v * 2));
        result.success(null);
        break;
      }
      case 'setVolume': {
        const v = call.args as number;
        this.volume = v == null ? 1.0 : Math.max(0.0, Math.min(1.0, v));
        result.success(null);
        break;
      }
      case 'setPitch': {
        const v = call.args as number;
        this.pitch = v == null ? 1.0 : Math.max(0.5, Math.min(2.0, v));
        result.success(null);
        break;
      }
      case 'getLanguages':
        result.success([this.language, 'en-US']);
        break;
      case 'getEngines':
        // App 用这个列表判断「设备语音」是否可用：返回空会让它以为这台机器
        // 没有系统语音合成，于是设置里只剩可下载的音色。
        result.success(['harmonyos.tts']);
        break;
      case 'getDefaultEngine':
        result.success('harmonyos.tts');
        break;
      case 'getVoices':
        result.success([]);
        break;
      case 'isLanguageAvailable':
        result.success(true);
        break;
      default:
        // awaitSpeakCompletion / setSharedInstance / setEngine 等在鸿蒙上无对应概念
        result.success(null);
        break;
    }
  }
}
