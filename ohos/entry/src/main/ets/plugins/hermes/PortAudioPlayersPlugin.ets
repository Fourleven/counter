/*
 * PortAudioPlayersPlugin —— audioplayers 6.x 的鸿蒙实现（内嵌播放，交给系统 AVPlayer）
 *
 * Dart 侧协议（audioplayers_platform_interface 7.1.1）：
 *   方法通道 'xyz.luan/audioplayers'，参数是一个 Map，至少含 playerId；
 *   事件通道 'xyz.luan/audioplayers/events/<playerId>'，事件是 Map{event, value}
 *   只认五种事件名：audio.onDuration / audio.onComplete / audio.onSeekComplete /
 *   audio.onPrepared / audio.onLog —— 发别的名字会在 Dart 侧抛 UnimplementedError。
 *   全局通道 'xyz.luan/audioplayers.global' + 事件 'xyz.luan/audioplayers.global/events'。
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec,
  EventChannel,
  EventSink
} from '@ohos/flutter_ohos';
import { media } from '@kit.MediaKit';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hlog, herr } from './Hlog';
import { BasePlugin, HermesHost } from './HermesNativePlugins';

const METHOD_CHANNEL: string = 'xyz.luan/audioplayers';
const EVENT_PREFIX: string = 'xyz.luan/audioplayers/events/';
const GLOBAL_CHANNEL: string = 'xyz.luan/audioplayers.global';
const GLOBAL_EVENT: string = 'xyz.luan/audioplayers.global/events';

class OnePlayer {
  id: string;
  player: media.AVPlayer | null = null;
  sink: EventSink | null = null;
  lastPosition: number = 0;
  duration: number = 0;
  volume: number = 1.0;
  speed: number = 1.0;
  source: string = '';
  fd: number = -1;

  constructor(id: string) {
    this.id = id;
  }

  private emit(name: string, value: Object | null): void {
    const sink = this.sink;
    if (sink == null) {
      return;
    }
    const payload: Map<string, Object> = new Map<string, Object>();
    payload.set('event', name);
    if (value != null) {
      payload.set('value', value);
    }
    try {
      sink.success(payload);
    } catch (e) {
      herr('audio emit failed: ' + JSON.stringify(e));
    }
  }

  private emitPrepared(): void {
    this.emit('audio.onPrepared', true);
  }

  private emitDuration(): void {
    this.emit('audio.onDuration', this.duration);
  }

  async ensure(): Promise<media.AVPlayer> {
    if (this.player != null) {
      return this.player;
    }
    const player = await media.createAVPlayer();
    player.on('stateChange', (state: string) => {
      hlog('audio[' + this.id + '] state=' + state);
      if (state === 'initialized') {
        player.prepare();
      } else if (state === 'completed') {
        this.emit('audio.onComplete', null);
      } else if (state === 'prepared') {
        try {
          player.setVolume(this.volume);
          player.setSpeed(this.speed);
        } catch (e) {
          // 设置音量/倍速失败不影响播放
        }
        this.emitPrepared();
        this.emitDuration();
      }
    });
    player.on('durationUpdate', (d: number) => {
      this.duration = d;
      this.emitDuration();
    });
    player.on('timeUpdate', (t: number) => {
      this.lastPosition = t;
    });
    player.on('seekDone', (_t: number) => {
      this.emit('audio.onSeekComplete', null);
    });
    player.on('error', (e: Object) => {
      herr('audio player error: ' + JSON.stringify(e));
      this.emit('audio.onLog', 'error');
    });
    this.player = player;
    return player;
  }

  async setSource(url: string, isLocal: boolean): Promise<void> {
    const player = await this.ensure();
    await this.stopInternal();
    this.source = url;
    let real = url;
    if (real.startsWith('file://')) {
      real = real.substring('file://'.length);
    }
    const local = isLocal || !(real.startsWith('http://') || real.startsWith('https://'));
    if (local) {
      // 沙盒绝对路径用 fd 播放最稳；拿不到 fd 再退回 url。
      try {
        this.closeFd();
        this.fd = fs.openSync(real, fs.OpenMode.READ_ONLY).fd;
        player.fdSrc = { fd: this.fd, offset: 0, length: 0 };
        return;
      } catch (e) {
        herr('audio open fd failed: ' + JSON.stringify(e));
        this.closeFd();
      }
      player.url = 'file://' + real;
    } else {
      player.url = real;
    }
  }

  async setBytes(bytes: Uint8Array, mime: string): Promise<void> {
    // 字节流只能先落盘再播；放在应用缓存目录里。
    const ctx = HermesHost.abilityContext;
    const base = ctx == null ? '' : ctx.cacheDir;
    const path = base + '/audioplayers/' + this.id + '-bytes.bin';
    try {
      fs.mkdirSync(base + '/audioplayers');
    } catch (e) {
      // 已存在
    }
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    fs.writeSync(file.fd, bytes.buffer as ArrayBuffer);
    fs.closeSync(file);
    await this.setSource(path, true);
  }

  async play(): Promise<void> {
    const player = this.player;
    if (player == null) {
      return;
    }
    try {
      player.play();
    } catch (e) {
      herr('audio play failed: ' + JSON.stringify(e));
    }
  }

  async pause(): Promise<void> {
    const player = this.player;
    if (player == null) {
      return;
    }
    try {
      player.pause();
    } catch (e) {
      herr('audio pause failed: ' + JSON.stringify(e));
    }
  }

  async stopInternal(): Promise<void> {
    const player = this.player;
    if (player == null) {
      return;
    }
    try {
      player.stop();
    } catch (e) {
      // 未在播放时 stop 会抛，忽略
    }
  }

  async seek(ms: number): Promise<void> {
    const player = this.player;
    if (player == null) {
      return;
    }
    try {
      player.seek(ms, media.SeekMode.SEEK_PREV_SYNC);
    } catch (e) {
      herr('audio seek failed: ' + JSON.stringify(e));
    }
  }

  async setVolume(v: number): Promise<void> {
    this.volume = v;
    const player = this.player;
    if (player != null) {
      try {
        player.setVolume(v);
      } catch (e) {
        // 未准备时设置音量会抛，等 prepared 再应用
      }
    }
  }

  async setSpeed(s: number): Promise<void> {
    this.speed = s;
    const player = this.player;
    if (player != null) {
      try {
        player.setSpeed(s);
      } catch (e) {
        // 同上
      }
    }
  }

  private closeFd(): void {
    if (this.fd >= 0) {
      try {
        fs.closeSync(this.fd);
      } catch (e) {
        // 忽略
      }
      this.fd = -1;
    }
  }

  async release(): Promise<void> {
    const player = this.player;
    this.player = null;
    if (player != null) {
      try {
        await player.release();
      } catch (e) {
        herr('audio release failed: ' + JSON.stringify(e));
      }
    }
    this.closeFd();
  }
}

export class PortAudioPlayersPlugin extends BasePlugin {
  private players: Map<string, OnePlayer> = new Map<string, OnePlayer>();
  private eventChannels: Map<string, EventChannel> = new Map<string, EventChannel>();
  private messenger: BinaryMessenger | null = null;
  private globalEvents: EventSink | null = null;

  channelName(): string {
    return METHOD_CHANNEL;
  }

  className(): string {
    return 'PortAudioPlayersPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.appContext = binding.getApplicationContext();
    const messenger: BinaryMessenger = binding.getBinaryMessenger();
    this.messenger = messenger;
    this.channel = new MethodChannel(messenger, METHOD_CHANNEL, StandardMethodCodec.INSTANCE);
    this.channel.setMethodCallHandler(this);

    const global = new MethodChannel(messenger, GLOBAL_CHANNEL, StandardMethodCodec.INSTANCE);
    global.setMethodCallHandler(new GlobalHandler());
    const globalEvent = new EventChannel(messenger, GLOBAL_EVENT, StandardMethodCodec.INSTANCE);
    globalEvent.setStreamHandler(new GlobalStreamHandler((sink: EventSink | null) => {
      this.globalEvents = sink;
    }));
    hlog(this.className() + ' attached');
  }

  private playerOf(id: string): OnePlayer {
    let p = this.players.get(id);
    if (p == null) {
      p = new OnePlayer(id);
      this.players.set(id, p);
    }
    return p;
  }

  private attachSink(id: string, sink: EventSink): void {
    const p = this.playerOf(id);
    p.sink = sink;
  }

  private ensureEventChannel(id: string): void {
    if (this.eventChannels.has(id) || this.messenger == null) {
      return;
    }
    const ch = new EventChannel(this.messenger, EVENT_PREFIX + id, StandardMethodCodec.INSTANCE);
    ch.setStreamHandler(new PlayerStreamHandler((sink: EventSink | null) => {
      if (sink == null) {
        const p = this.players.get(id);
        if (p != null) {
          p.sink = null;
        }
      } else {
        this.attachSink(id, sink);
      }
    }));
    this.eventChannels.set(id, ch);
  }

  handle(call: MethodCall, result: MethodResult): void {
    const id: string = call.argument('playerId') as string;
    if (id == null || id.length === 0) {
      result.error('no_player', 'playerId required', null);
      return;
    }
    const p = this.playerOf(id);
    switch (call.method) {
      case 'create':
        this.ensureEventChannel(id);
        result.success(null);
        break;
      case 'dispose':
        this.ensureEventChannel(id);
        p.release().then(() => {
          this.players.delete(id);
          this.eventChannels.delete(id);
          result.success(null);
        }).catch((e: Object) => {
          herr('audio dispose: ' + JSON.stringify(e));
          result.success(null);
        });
        break;
      case 'setSourceUrl':
        p.setSource(call.argument('url') as string, call.argument('isLocal') as boolean)
          .then(() => result.success(null))
          .catch((e: Object) => result.error('source_failed', String(e), null));
        break;
      case 'setSourceBytes': {
        const bytes = call.argument('bytes') as Uint8Array;
        const mime = call.argument('mimeType') as string;
        p.setBytes(bytes, mime)
          .then(() => result.success(null))
          .catch((e: Object) => result.error('source_failed', String(e), null));
        break;
      }
      case 'resume':
        p.play().then(() => result.success(null));
        break;
      case 'pause':
        p.pause().then(() => result.success(null));
        break;
      case 'stop':
        p.stopInternal().then(() => result.success(null));
        break;
      case 'release':
        p.release().then(() => result.success(null));
        break;
      case 'seek': {
        const pos = call.argument('position') as number;
        p.seek(pos == null ? 0 : pos).then(() => result.success(null));
        break;
      }
      case 'setVolume': {
        const v = call.argument('volume') as number;
        p.setVolume(v == null ? 1.0 : v).then(() => result.success(null));
        break;
      }
      case 'setPlaybackRate': {
        const r = call.argument('playbackRate') as number;
        p.setSpeed(r == null ? 1.0 : r).then(() => result.success(null));
        break;
      }
      case 'getCurrentPosition':
        result.success(p.lastPosition);
        break;
      case 'getDuration':
        result.success(p.duration);
        break;
      case 'setReleaseMode':
      case 'setPlayerMode':
      case 'setBalance':
      case 'setAudioContext':
      case 'emitLog':
      case 'emitError':
      default:
        // 这些在鸿蒙上没有对应概念，按成功返回，不让 Dart 侧报错。
        result.success(null);
        break;
    }
  }
}

class PlayerStreamHandler {
  private cb: (sink: EventSink | null) => void;

  constructor(cb: (sink: EventSink | null) => void) {
    this.cb = cb;
  }

  onListen(args: Object, sink: EventSink): void {
    this.cb(sink);
  }

  onCancel(args: Object): void {
    this.cb(null);
  }
}

class GlobalHandler implements MethodCallHandler {
  onMethodCall(call: MethodCall, result: MethodResult): void {
    // init / setGlobalAudioContext / emitGlobalLog / emitGlobalError 一律当成功
    result.success(null);
  }
}

class GlobalStreamHandler {
  private cb: (sink: EventSink | null) => void;

  constructor(cb: (sink: EventSink | null) => void) {
    this.cb = cb;
  }

  onListen(args: Object, sink: EventSink): void {
    this.cb(sink);
  }

  onCancel(args: Object): void {
    this.cb(null);
  }
}
