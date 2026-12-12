import { hilog } from '@kit.PerformanceAnalysisKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';

/// 移植层统一日志出口。
/// 两条腿一起走：系统 hilog（tag HermesPort）+ 应用沙盒文件 files/port.log。
/// 设备上 hilog 偶尔被隐私策略过滤，文件那条一定能读到：
///   hdc shell cat /data/app/el2/100/base/<bundle>/files/port.log
let logPath: string = '';

export function initFileLog(context: common.Context): void {
  try {
    logPath = context.filesDir + '/port.log';
    flog('--- session start ---');
  } catch (e) {
    logPath = '';
  }
}

export function flog(message: string): void {
  // El almacenamiento seguro escribe miles de líneas por minuto y ahoga el
  // resto del registro (las escrituras se pierden). Se descartan.
  if (message.startsWith('fss ')) {
    return;
  }
  try {
    const t = new Date();
    const stamp = `${t.getHours()}:${t.getMinutes()}:${t.getSeconds()}`;
    if (logPath.length > 0) {
      const file = fs.openSync(logPath,
        fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.APPEND);
      fs.writeSync(file.fd, `${stamp} ${message}\n`);
      fs.closeSync(file);
    }
  } catch (e) {
    // 文件日志本身失败不再抛，避免干扰业务
  }
  hilog.info(0x0000, 'HermesPort', '%{public}s', message);
}

export function hlog(message: string): void {
  flog(message);
}

export function herr(message: string): void {
  hilog.error(0x0000, 'HermesPort', '%{public}s', message);
  flog('ERR ' + message);
}
