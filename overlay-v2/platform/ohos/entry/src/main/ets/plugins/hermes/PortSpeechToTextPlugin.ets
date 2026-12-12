/*
 * PortSpeechToTextPlugin —— speech_to_text 的鸿蒙实现（系统语音识别，HMS SpeechRecognizer）
 *
 * Dart 侧协议（speech_to_text_platform_interface 2.4.0）：
 *   通道 'plugin.csdcorp.com/speech_to_text'
 *   方法：has_permission / initialize / listen / stop / cancel
 *   回调（原生 → Dart）：'textRecognition'（参数是 JSON 字符串）/
 *                        'notifyStatus'（字符串）/ 'notifyError'（字符串）/ 'soundLevelChange'（数字）
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec
} from '@ohos/flutter_ohos';
import { speechRecognizer } from '@kit.CoreSpeechKit';
import { abilityAccessCtrl, Permissions, common } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hlog, herr } from './Hlog';
import { BasePlugin, HermesHost } from './HermesNativePlugins';

const STT_CHANNEL: string = 'plugin.csdcorp.com/speech_to_text';

export class PortSpeechToTextPlugin extends BasePlugin {
  private engine: speechRecognizer.SpeechRecognitionEngine | null = null;
  private listening: boolean = false;
  private language: string = 'zh-CN';
  private sessionId: string = '';
  private capturer: audio.AudioCapturer | null = null;
  private pumping: boolean = false;
  private written: number = 0;
  private meterTick: number = 0;
  private firstReadLogged: boolean = false;

  channelName(): string {
    return STT_CHANNEL;
  }

  className(): string {
    return 'PortSpeechToTextPlugin';
  }

  private notify(method: string, payload: Object | null): void {
    const ch = this.channel;
    if (ch == null) {
      return;
    }
    try {
      ch.invokeMethod(method, payload);
    } catch (e) {
      herr('stt notify failed: ' + JSON.stringify(e));
    }
  }

  private async ensureEngine(): Promise<speechRecognizer.SpeechRecognitionEngine | null> {
    if (this.engine != null) {
      return this.engine;
    }
    try {
      const engineExtra: Record<string, Object> = {};
      const engine = await speechRecognizer.createEngine({
        language: this.language,
        online: 1,
        extraParams: engineExtra
      });
      engine.setListener({
        onStart: (_sessionId: string, _eventMessage: string) => {
          this.notify('notifyStatus', 'listening');
        },
        onEvent: (_sessionId: string, _eventCode: number, _eventMessage: string) => {
          // 事件通知，按状态报给 Dart 即可
        },
        onResult: (_sessionId: string, result: speechRecognizer.SpeechRecognitionResult) => {
          const text: string = result == null ? '' : (result.result as string);
          const isFinal: boolean = result != null && result.isFinal === true;
          // 注意：speech_to_text 7.x 的 Dart 侧按 SpeechRecognitionResult.fromJson
          // 解析，必要字段是 alternates（数组）与 resultType（0=partial 1=intermediate
          // 2=final）。只发 recognizedWords/finalResult 会被解析成空结果并抛异常，
          // 表现为「录到了音但一个字都不出现」。
          const words: Record<string, Object> = {
            'recognizedWords': text == null ? '' : text,
            'confidence': 0.9
          };
          const payload: string = JSON.stringify({
            'alternates': [words],
            'resultType': isFinal ? 2 : 1
          });
          hlog('stt result len=' + (text == null ? 0 : text.length) + ' final=' + isFinal);
          this.notify('textRecognition', payload);
          if (isFinal) {
            this.listening = false;
          }
        },
        onComplete: (_sessionId: string, _eventMessage: string) => {
          this.listening = false;
          this.notify('notifyStatus', 'done');
        },
        onError: (_sessionId: string, errorCode: number, errorMessage: string) => {
          this.listening = false;
          this.notify('notifyError', 'error_' + errorCode + ': ' + errorMessage);
        }
      });
      this.engine = engine;
      hlog('stt engine ready');
      return engine;
    } catch (e) {
      herr('stt createEngine failed: ' + JSON.stringify(e));
      return null;
    }
  }

  private async ensureMic(): Promise<boolean> {
    const ctx: common.UIAbilityContext | null = HermesHost.abilityContext;
    if (ctx == null) {
      return false;
    }
    try {
      const at = abilityAccessCtrl.createAtManager();
      const perms: Permissions[] = ['ohos.permission.MICROPHONE'];
      const res = await at.requestPermissionsFromUser(ctx, perms);
      return res.authResults.length > 0 && res.authResults[0] === 0;
    } catch (e) {
      herr('stt mic permission failed: ' + JSON.stringify(e));
      return false;
    }
  }

  /// HMS 的语音识别只吃「写进来的音频」，不会自己开麦克风；
  /// 把这一小段 PCM 的响度报给 Dart（speech_to_text 的 soundLevelChange），
  /// 用来驱动语音输入时的波形。之前从不发这个事件 → 波形永远是直线。
  private meterChunk(chunk: Uint8Array): void {
    this.meterTick++;
    if (this.meterTick % 2 != 0) {
      return;
    }
    let sum: number = 0;
    let n: number = 0;
    for (let i: number = 0; i + 1 < chunk.length; i += 2) {
      let v: number = chunk[i] | (chunk[i + 1] << 8);
      if (v > 32767) {
        v = v - 65536;
      }
      sum += v * v;
      n++;
    }
    if (n === 0) {
      return;
    }
    const rms: number = Math.sqrt(sum / n);
    // Escala logarítmica: la amplitud lineal de voz normal queda en 1-5 % y
    // el medidor se veía casi plano. dBFS -55..-15 se mapea a 0..1.
    const dbfs: number = 20 * Math.log10(Math.max(rms, 1e-6) / 32768);
    let level: number = (dbfs + 55) / 40;
    if (level < 0) {
      level = 0;
    }
    if (level > 1) {
      level = 1;
    }
    if (this.meterTick % 50 === 0) {
      hlog('stt level=' + level.toFixed(2));
    }
    this.notify('soundLevelChange', level as Object);
  }

  /// 所以这里用 AudioCapturer 采 16k/单声道/16bit PCM，640 字节一包喂进去。
  private async startMic(engine: speechRecognizer.SpeechRecognitionEngine): Promise<void> {
    if (this.pumping) {
      hlog('stt startMic skipped (already pumping)');
      return;
    }
    hlog('stt startMic begin');
    try {
      const streamInfo: audio.AudioStreamInfo = {
        samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
        channels: audio.AudioChannel.CHANNEL_1,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
        encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
      };
      const capturerInfo: audio.AudioCapturerInfo = {
        // VOICE_RECOGNITION: el motor de reconocimiento también abre el
        // micrófono; con MIC esta segunda captura se quedaba bloqueada.
        source: audio.SourceType.SOURCE_TYPE_VOICE_RECOGNITION,
        capturerFlags: 0
      };
      const capturer = await audio.createAudioCapturer({
        streamInfo: streamInfo,
        capturerInfo: capturerInfo
      });
      this.capturer = capturer;
      await capturer.start();
      this.pumping = true;
      hlog('stt capturer started');
      const loop = async (): Promise<void> => {
        while (this.pumping && this.capturer != null) {
          try {
            const buf: ArrayBuffer = await capturer.read(1280, true);
            if (!this.firstReadLogged) {
              this.firstReadLogged = true;
              hlog('stt first read bytes=' + (buf == null ? -1 : buf.byteLength));
            }
            if (buf != null && buf.byteLength > 0 && this.listening) {
                const chunk = new Uint8Array(buf);
              this.meterChunk(chunk);
              this.written += chunk.length;
              if (this.written % 32000 < 1280) {
                hlog('stt fed ' + this.written + 'B');
              }
              try {
                engine.writeAudio(this.sessionId, chunk);
              } catch (e) {
                herr('stt writeAudio failed: ' + JSON.stringify(e));
              }
            }
          } catch (e) {
            // 6800301 = 这一轮没读到数据（读超时），不是坏，接着读下一轮。
            const code: number = (e as BusinessError).code;
            if (code === 6800301) {
              continue;
            }
            herr('stt mic read failed: ' + JSON.stringify(e));
            this.pumping = false;
            this.capturer = null;
            break;
          }
        }
      };
      loop();
    } catch (e) {
      herr('stt mic start failed: ' + JSON.stringify(e));
    }
  }

  private stopMic(): void {
    this.pumping = false;
    const capturer = this.capturer;
    this.capturer = null;
    if (capturer != null) {
      capturer.stop().then(() => capturer.release()).catch((e: Object) => {
        herr('stt mic stop failed: ' + JSON.stringify(e));
      });
    }
  }

  handle(call: MethodCall, result: MethodResult): void {
    if (call.method != 'listen' || !this.listening) {
      hlog('stt.' + call.method);
    }
    switch (call.method) {
      case 'has_permission':
        this.ensureMic().then((ok: boolean) => result.success(ok));
        break;
      case 'initialize':
        result.success(true);
        break;
      case 'locales':
        result.success(['zh-CN', 'en-US']);
        break;
      case 'listen': {
        const locale = call.argument('localeId') as string;
        if (locale != null && locale.length > 0) {
          this.language = locale.replace('_', '-');
        }
        this.ensureMic().then((ok: boolean) => {
          if (!ok) {
            result.success(false);
            return;
          }
          this.ensureEngine().then((engine: speechRecognizer.SpeechRecognitionEngine | null) => {
            if (engine == null) {
              result.success(false);
              return;
            }
            try {
              const audioInfo: speechRecognizer.AudioInfo = {
                audioType: 'pcm',
                sampleRate: 16000,
                soundChannel: 1,
                sampleBit: 16
              };
              const extra: Record<string, Object> = {};
              // 1 = el motor consume el audio que le escribimos (writeAudio);
              // con 0 el motor abre el micrófono él mismo y nuestra captura
              // solo alcanza a leer el primer paquete → sin datos de nivel.
              extra['recognitionMode'] = 1 as Object;
              this.sessionId = 'hermes' + Date.now();
              this.written = 0;
              const params: speechRecognizer.StartParams = {
                sessionId: this.sessionId,
                audioInfo: audioInfo,
                extraParams: extra
              };
              this.listening = true;
              engine.startListening(params);
              this.startMic(engine);
              result.success(true);
            } catch (e) {
              herr('stt startListening failed: ' + JSON.stringify(e));
              result.success(false);
            }
          });
        });
        break;
      }
      case 'stop': {
        this.stopMic();
        const engine = this.engine;
        if (engine != null && this.listening) {
          try {
            engine.finish(this.sessionId);
          } catch (e) {
            herr('stt finish failed: ' + JSON.stringify(e));
          }
        }
        this.listening = false;
        result.success(null);
        break;
      }
      case 'cancel': {
        this.stopMic();
        const engine = this.engine;
        if (engine != null) {
          try {
            engine.cancel(this.sessionId);
          } catch (e) {
            herr('stt cancel failed: ' + JSON.stringify(e));
          }
        }
        this.listening = false;
        result.success(null);
        break;
      }
      default:
        result.success(null);
        break;
    }
  }
}
