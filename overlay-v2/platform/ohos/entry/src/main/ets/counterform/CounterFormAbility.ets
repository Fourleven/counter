/*
 * Counter 桌面卡片的 FormExtensionAbility（卡片提供方）。
 *
 * 表单（form_config）：
 *  - CounterNow         2×2「状态」
 *  - CounterList        2×4「状态（宽版）」
 *  - CounterComboSmall  2×2「状态 · 创建」
 *  - CounterComboWide   2×4「状态 · 创建（宽版）」
 *  - CounterCreateSmall 2×2「创建」
 *
 * 数据：读 <dataDir>/counter_widget_{snapshot,tasks,cron}.json（App 进程写下的快照）。
 * 刷新：App 的 home_widget.updateWidget → PortHomeWidgetPlugin 读 <dataDir>/counter_widget_forms.json
 *       逐张 formProvider.updateForm；系统周期（updateDuration=1，30 分钟）也会调 onUpdateForm。
 *
 * 注意 dataDir：FormExtensionAbility 的 context.filesDir 是 .../haps/entry/files，
 * 而 Flutter 插件拿的 application context 的 filesDir 是 .../com.fourleven.counter/files。
 * 两边必须用同一个目录，所以这里统一取 getApplicationContext().filesDir。
 */
import { FormExtensionAbility, formBindingData, formProvider, formInfo } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  CounterFormEntry,
  cronFilePath,
  heroCardData,
  readFormEntries,
  readTextOrEmpty,
  snapshotFilePath,
  tasksFilePath,
  writeFormEntries
} from './CounterFormModel';
import { initFileLog, hlog, herr } from '../plugins/hermes/Hlog';

const TAG: string = 'CounterForm';

export default class CounterFormAbility extends FormExtensionAbility {
  private dataDir(): string {
    try {
      const appCtx = this.context.getApplicationContext();
      if (appCtx != null && appCtx.filesDir != null && appCtx.filesDir.length > 0) {
        return appCtx.filesDir;
      }
    } catch (e) {
      // 用模块目录兜底
    }
    return this.context.filesDir;
  }

  /// batch16/batch17 把 formId 清单写在了模块目录（haps/entry/files），搬过来一次。
  private migrateRegistry(): void {
    try {
      const target = this.dataDir();
      const moduleDir = this.context.filesDir;
      if (target === moduleDir) return;
      if (readFormEntries(target).length > 0) return;
      const old = readFormEntries(moduleDir);
      if (old.length > 0) {
        writeFormEntries(target, old);
        hlog(TAG + ' migrated ' + old.length + ' form(s)');
      }
    } catch (e) {
      herr(TAG + ' migrate failed: ' + JSON.stringify(e));
    }
  }

  private readText(path: string): string {
    try {
      return readTextOrEmpty(path);
    } catch (e) {
      return '';
    }
  }

  private buildData(name: string, nowMs: number): Record<string, string> {
    if (name === 'CounterCreateSmall') return {};
    const dir = this.dataDir();
    return heroCardData(
      this.readText(snapshotFilePath(dir)),
      this.readText(tasksFilePath(dir)),
      this.readText(cronFilePath(dir)),
      nowMs
    );
  }

  private rememberForm(formId: string, name: string): void {
    if (formId.length === 0) return;
    const dir = this.dataDir();
    const entries: Array<CounterFormEntry> = readFormEntries(dir);
    for (let i = 0; i < entries.length; i++) {
      if (entries[i].id === formId) {
        entries[i].name = name;
        writeFormEntries(dir, entries);
        return;
      }
    }
    const entry: CounterFormEntry = { id: formId, name: name };
    entries.push(entry);
    writeFormEntries(dir, entries);
  }

  private forgetForm(formId: string): void {
    const dir = this.dataDir();
    const entries: Array<CounterFormEntry> = readFormEntries(dir);
    const kept: Array<CounterFormEntry> = [];
    for (let i = 0; i < entries.length; i++) {
      if (entries[i].id !== formId) kept.push(entries[i]);
    }
    writeFormEntries(dir, kept);
  }

  private formName(formId: string): string {
    const entries: Array<CounterFormEntry> = readFormEntries(this.dataDir());
    for (let i = 0; i < entries.length; i++) {
      if (entries[i].id === formId) return entries[i].name;
    }
    return 'CounterNow';
  }

  onAddForm(want: Want): formBindingData.FormBindingData {
    try {
      initFileLog(this.context);
    } catch (e) {
      // 卡片进程的文件日志初始化失败不影响卡片本身
    }
    this.migrateRegistry();
    let formId: string = '';
    let name: string = '';
    try {
      const params = want.parameters;
      if (params != null) {
        formId = params[formInfo.FormParam.IDENTITY_KEY] as string;
        name = params[formInfo.FormParam.NAME_KEY] as string;
      }
    } catch (e) {
      herr(TAG + ' onAddForm read want failed: ' + JSON.stringify(e));
    }
    if (name == null || name.length === 0) name = 'CounterNow';
    this.rememberForm(formId, name);
    hlog(TAG + ' onAddForm id=' + formId + ' name=' + name + ' dir=' + this.dataDir());
    const data = this.buildData(name, Date.now());
    return formBindingData.createFormBindingData(data);
  }

  onUpdateForm(formId: string): void {
    this.migrateRegistry();
    const name = this.formName(formId);
    const data = this.buildData(name, Date.now());
    try {
      formProvider.updateForm(formId, formBindingData.createFormBindingData(data))
        .then(() => {
          hlog(TAG + ' onUpdateForm ok id=' + formId + ' name=' + name);
        })
        .catch((err: BusinessError) => {
          herr(TAG + ' onUpdateForm failed id=' + formId + ' ' + JSON.stringify(err));
        });
    } catch (e) {
      herr(TAG + ' onUpdateForm throw: ' + JSON.stringify(e));
    }
  }

  onRemoveForm(formId: string): void {
    this.forgetForm(formId);
    hlog(TAG + ' onRemoveForm id=' + formId);
  }
}
