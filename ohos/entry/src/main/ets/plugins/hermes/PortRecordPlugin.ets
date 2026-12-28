/*
 * PortRecordPlugin —— record 6.x 的鸿蒙实现（系统 AVRecorder 录音）
 *
 * Dart 侧协议（record_platform_interface 1.6.0）：
 *   通道 'com.llfbandit.record/messages'，参数是 Map 且含 recorderId；
 *   方法：create / hasPermission / isPaused / isRecording / pause / resume /
 *        start(path, config) / stop(返回输出路径) / cancel / dispose / getAmplitude /
 *        isEncoderSupported。
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec
} from '@ohos/flutter_ohos';
import { media } from '@kit.MediaKit';
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { abilityAccessCtrl, Permissions, common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hlog, herr } from './Hlog';
import { BasePlugin, HermesHost } from './HermesNativePlugins';

const RECORD_CHANNEL: string = 'com.llfbandit.record/messages';

class OneRecorder {
  id: string;
  rec: media.AVRecorder | null = null;
  fd: number = -1;
  path: string = '';
  recording: boolean = false;
  paused: boolean = false;
  private cap: audio.AudioCapturer | null = null;
  private metering: boolean = false;
  private meterBroken: boolean = false;
  currentDb: number = -160;
  maxDb: number = -160;

  constructor(id: string) {
    this.id = id;
  }

  async start(path: string): Promise<void> {
    await this.stop();
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    this.fd = file.fd;
    this.path = path;
    const rec = await media.createAVRecorder();
    this.rec = rec;
    rec.on('error', (e: Object) => {
      herr('recorder error: ' + JSON.stringify(e));
    });
    const cfg: media.AVRecorderConfig = {
      audioSourceType: media.AudioSourceType.AUDIO_SOURCE_TYPE_MIC,
      profile: {
        audioBitrate: 96000,
        audioChannels: 1,
        audioCodec: media.CodecMimeType.AUDIO_AAC,
        audioSampleRate: 48000,
        fileFormat: media.ContainerFormatType.CFT_MPEG_4A
      },
      url: 'fd://' + this.fd
    };
    await rec.prepare(cfg);
    await rec.start();
    this.recording = true;
    this.paused = false;
    hlog('record start ' + path);
    this.startMeter();
  }

  /// 电平表：另开一路轻量采集（16k/单声道/16bit）算 RMS，换算成 dBFS。
  /// Dart 侧 record 的 onAmplitudeChanged 靠 getAmplitude 取 {current,max}，
  /// 之前硬写 0 导致波形永远是直线、VAD 也判不出人声。
  startMeter(): void {
    if (this.cap != null || this.meterBroken) {
      return;
    }
    const streamInfo: audio.AudioStreamInfo = {
      samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
      channels: audio.AudioChannel.CHANNEL_1,
      sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
      encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
    };
    const capturerInfo: audio.AudioCapturerInfo = {
      source: audio.SourceType.SOURCE_TYPE_MIC,
      capturerFlags: 0
    };
    audio.createAudioCapturer({ streamInfo: streamInfo, capturerInfo: capturerInfo })
      .then((cap: audio.AudioCapturer) => {
        this.cap = cap;
        cap.start().then(() => {
          this.metering = true;
          this.readLoop();
        }).catch((e: Object) => {
          this.meterBroken = true;
          herr('meter start failed: ' + JSON.stringify(e));
        });
      })
      .catch((e: Object) => {
        this.meterBroken = true;
        herr('meter create failed: ' + JSON.stringify(e));
      });
  }

  private readLoop(): void {
    const run = async (): Promise<void> => {
      while (this.metering && this.cap != null) {
        try {
          const buf: ArrayBuffer = await this.cap!.read(1280, true);
          if (buf != null && buf.byteLength >= 2) {
            const b = new Uint8Array(buf);
            let sum: number = 0;
            let n: number = 0;
            for (let i: number = 0; i + 1 < b.length; i += 2) {
              let v: number = b[i] | (b[i + 1] << 8);
              if (v > 32767) {
                v = v - 65536;
              }
              sum += v * v;
              n++;
            }
            if (n > 0) {
              const rms: number = Math.sqrt(sum / n);
              const db: number = rms <= 0 ? -160 : 20 * Math.log10(rms / 32768);
              this.currentDb = db < -160 ? -160 : db;
              if (this.currentDb > this.maxDb) {
                this.maxDb = this.currentDb;
              }
            }
          }
        } catch (e) {
          const code: number = (e as BusinessError).code;
          if (code === 6800301) {
            continue;
          }
          herr('meter read failed: ' + JSON.stringify(e));
          break;
        }
      }
    };
    run();
  }

  stopMeter(): void {
    this.metering = false;
    const cap = this.cap;
    this.cap = null;
    if (cap != null) {
      cap.stop().then(() => cap.release()).catch((e: Object) => {
        herr('meter stop failed: ' + JSON.stringify(e));
      });
    }
  }

  async stop(): Promise<string> {
    const rec = this.rec;
    const path = this.path;
    if (rec != null) {
      try {
        if (this.recording && !this.paused) {
          await rec.stop();
        }
      } catch (e) {
        herr('record stop: ' + JSON.stringify(e));
      }
      try {
        await rec.release();
      } catch (e) {
        // 忽略
      }
      this.rec = null;
    }
    this.stopMeter();
    if (this.fd >= 0) {
      try {
        fs.closeSync(this.fd);
      } catch (e) {
        // 忽略
      }
      this.fd = -1;
    }
    this.recording = false;
    this.paused = false;
    return path;
  }

  async pause(): Promise<void> {
    if (this.rec != null && this.recording && !this.paused) {
      try {
        await this.rec.pause();
        this.paused = true;
        this.stopMeter();
      } catch (e) {
        herr('record pause: ' + JSON.stringify(e));
      }
    }
  }

  async resume(): Promise<void> {
    if (this.rec != null && this.recording && this.paused) {
      try {
        await this.rec.resume();
        this.paused = false;
        this.startMeter();
      } catch (e) {
        herr('record resume: ' + JSON.stringify(e));
      }
    }
  }
}

export class PortRecordPlugin extends BasePlugin {
  private recorders: Map<string, OneRecorder> = new Map<string, OneRecorder>();

  channelName(): string {
    return RECORD_CHANNEL;
  }

  className(): string {
    return 'PortRecordPlugin';
  }

  private of(id: string): OneRecorder {
    let r = this.recorders.get(id);
    if (r == null) {
      r = new OneRecorder(id);
      this.recorders.set(id, r);
    }
    return r;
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
      herr('mic permission failed: ' + JSON.stringify(e));
      return false;
    }
  }

  handle(call: MethodCall, result: MethodResult): void {
    hlog('record.' + call.method);
    const id: string = call.argument('recorderId') as string;
    const key: string = id == null ? 'default' : id;
    const r = this.of(key);
    switch (call.method) {
      case 'create':
        result.success(null);
        break;
      case 'hasPermission':
        this.ensureMic().then((ok: boolean) => result.success(ok));
        break;
      case 'start': {
        const path: string = call.argument('path') as string;
        this.ensureMic().then((ok: boolean) => {
          if (!ok) {
            result.error('permission', 'microphone denied', null);
            return;
          }
          r.start(path)
            .then(() => result.success(null))
            .catch((e: Object) => {
            herr('record start failed: ' + JSON.stringify(e));
            result.error('start_failed', String(e), null);
          });
        });
        break;
      }
      case 'stop':
        r.stop().then((p: string) => result.success(p));
        break;
      case 'cancel':
        r.stop().then(() => result.success(null));
        break;
      case 'dispose':
        r.stop().then(() => {
          this.recorders.delete(key);
          result.success(null);
        });
        break;
      case 'pause':
        r.pause().then(() => result.success(null));
        break;
      case 'resume':
        r.resume().then(() => result.success(null));
        break;
      case 'isPaused':
        result.success(r.paused);
        break;
      case 'isRecording':
        result.success(r.recording);
        break;
      case 'getAmplitude': {
        const out: Map<string, number> = new Map();
        out.set('current', r.currentDb);
        out.set('max', r.maxDb);
        result.success(out);
        break;
      }
      case 'isEncoderSupported':
        result.success(true);
        break;
      default:
        result.success(null);
        break;
    }
  }
}
