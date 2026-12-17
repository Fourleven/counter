/*
 * Counter 桌面卡片的数据模型与文案装配。
 *
 * 输入：App 写下的 home_widget 快照（hermes_widget_atomic_snapshot_v1 的 JSON）。
 * 输出：两张卡片各自要的绑定数据（纯字符串，FormBindingData 可直接用）。
 *
 * 约定：
 *  - 卡片进程不去读 App 的 preferences（跨进程缓存看不到新值），
 *    改读 App 进程写下的同一份 JSON 文件：<filesDir>/counter_widget_snapshot.json。
 *  - 卡片 id 清单由 FormExtensionAbility 写：<filesDir>/counter_widget_forms.json。
 *  - 文案用 App 已有词：待你处理 / 请求批准 / 有问题要问 / 工作中 / 暂无动态 /
 *    全部空闲 / 离线 / 暂无任务 / 进行中。
 */
import { fileIo as fs } from '@kit.CoreFileKit';

export const SNAPSHOT_FILE: string = 'counter_widget_snapshot.json';
export const FORMS_FILE: string = 'counter_widget_forms.json';

/// 快照超过这个时间没更新就当离线（与 Dart 侧的 staleAfter 一致）。
const STALE_MS: number = 15 * 60 * 1000;

export interface CounterFormEntry {
  id: string;
  name: string;
}

interface CounterWidgetActive {
  sessionId: string;
  title: string;
  state: string;
  phase: string;
  hasNeed: boolean;
  question: boolean;
  needText: string;
}

interface CounterWidgetSnapshot {
  configured: boolean;
  connection: string;
  agentState: string;
  instanceLabel: string;
  sessionTitle: string;
  sessionId: string;
  toolName: string;
  updatedAt: number;
  active: Array<CounterWidgetActive>;
}

export function snapshotFilePath(filesDir: string): string {
  return filesDir + '/' + SNAPSHOT_FILE;
}

export function formsFilePath(filesDir: string): string {
  return filesDir + '/' + FORMS_FILE;
}

export function readTextOrEmpty(path: string): string {
  try {
    if (!fs.accessSync(path)) return '';
    return fs.readTextSync(path);
  } catch (e) {
    return '';
  }
}

export function writeText(path: string, text: string): boolean {
  try {
    const file = fs.openSync(path,
      fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    fs.writeSync(file.fd, text);
    fs.closeSync(file);
    return true;
  } catch (e) {
    return false;
  }
}

function fieldString(obj: Record<string, Object>, key: string, fallback: string): string {
  const v = obj[key];
  if (typeof v === 'string') return v as string;
  return fallback;
}

function fieldNumber(obj: Record<string, Object>, key: string, fallback: number): number {
  const v = obj[key];
  if (typeof v === 'number') return v as number;
  return fallback;
}

export function parseCounterSnapshot(text: string): CounterWidgetSnapshot | null {
  if (text.length === 0) return null;
  try {
    const root = JSON.parse(text) as Record<string, Object>;
    const active: Array<CounterWidgetActive> = [];
    const rawActive = root['active'];
    if (rawActive instanceof Array) {
      const list = rawActive as Array<Object>;
      for (let i = 0; i < list.length && active.length < 6; i++) {
        const item = list[i] as Record<string, Object>;
        const entry: CounterWidgetActive = {
          sessionId: fieldString(item, 'sid', ''),
          title: fieldString(item, 'title', ''),
          state: fieldString(item, 'state', 'thinking'),
          phase: fieldString(item, 'phase', ''),
          hasNeed: false,
          question: false,
          needText: ''
        };
        const need = item['need'];
        if (need != null && typeof need === 'object') {
          const n = need as Record<string, Object>;
          entry.hasNeed = true;
          entry.question = n['question'] === true;
          entry.needText = fieldString(n, 'text', '');
        }
        active.push(entry);
      }
    }
    const snap: CounterWidgetSnapshot = {
      configured: root['configured'] === true,
      connection: fieldString(root, 'connection_state', 'disconnected'),
      agentState: fieldString(root, 'agent_state', 'idle'),
      instanceLabel: fieldString(root, 'instance_label', ''),
      sessionTitle: fieldString(root, 'session_title', ''),
      sessionId: fieldString(root, 'session_id', ''),
      toolName: fieldString(root, 'tool_name', ''),
      updatedAt: fieldNumber(root, 'updated_at_ms', 0),
      active: active
    };
    return snap;
  } catch (e) {
    return null;
  }
}

function stateWord(state: string): string {
  if (state === 'thinking') return '思考中';
  if (state === 'streaming') return '正在回复';
  if (state === 'toolExecution') return '工作中';
  if (state === 'waitingApproval') return '待你处理';
  return '进行中';
}

function activityWord(a: CounterWidgetActive): string {
  if (a.phase.length > 0) return a.phase;
  return stateWord(a.state);
}

function safeTitle(a: CounterWidgetActive): string {
  return a.title.length > 0 ? a.title : '未命名会话';
}

function isActiveState(state: string): boolean {
  return state === 'thinking' || state === 'streaming' ||
    state === 'toolExecution' || state === 'waitingApproval';
}

function isFresh(snap: CounterWidgetSnapshot, nowMs: number): boolean {
  if (snap.updatedAt <= 0) return false;
  if (nowMs <= 0) return true;
  return nowMs - snap.updatedAt <= STALE_MS;
}

function firstNeed(snap: CounterWidgetSnapshot): CounterWidgetActive | null {
  for (let i = 0; i < snap.active.length; i++) {
    const a = snap.active[i];
    if (a.hasNeed || a.state === 'waitingApproval') return a;
  }
  return null;
}

/// 2×2「当前」。
export function nowCardData(text: string, nowMs: number): Record<string, string> {
  const out: Record<string, string> = {};
  out['mode'] = 'offline';
  out['big'] = '离线';
  out['sub'] = '点开 Counter';
  out['label'] = '';
  out['sid'] = '';

  const snap = parseCounterSnapshot(text);
  if (snap == null) return out;
  out['label'] = snap.instanceLabel;

  if (!snap.configured || snap.connection !== 'connected' || !isFresh(snap, nowMs)) {
    return out;
  }

  const need = firstNeed(snap);
  if (need != null) {
    const verb = need.question ? '有问题要问' : '请求批准';
    out['mode'] = 'need';
    out['big'] = '待你处理';
    out['sub'] = verb + ' · ' + safeTitle(need);
    out['sid'] = need.sessionId;
    return out;
  }
  if (snap.agentState === 'waitingApproval') {
    out['mode'] = 'need';
    out['big'] = '待你处理';
    out['sub'] = snap.sessionTitle.length > 0 ? '等你处理 · ' + snap.sessionTitle : '等你处理';
    out['sid'] = snap.sessionId;
    return out;
  }

  if (snap.active.length > 0) {
    const a = snap.active[0];
    out['mode'] = 'working';
    out['big'] = '工作中';
    out['sub'] = safeTitle(a) + ' · ' + activityWord(a);
    out['sid'] = a.sessionId;
    return out;
  }
  if (isActiveState(snap.agentState)) {
    out['mode'] = 'working';
    out['big'] = '工作中';
    let word = stateWord(snap.agentState);
    if (snap.agentState === 'toolExecution' && snap.toolName.length > 0) word = snap.toolName;
    out['sub'] = snap.sessionTitle.length > 0 ? snap.sessionTitle + ' · ' + word : word;
    out['sid'] = snap.sessionId;
    return out;
  }

  out['mode'] = 'idle';
  out['big'] = '暂无动态';
  out['sub'] = '全部空闲';
  return out;
}

/// 2×4「进行中」：最多三行，待你处理排第一。
export function listCardData(text: string, nowMs: number): Record<string, string> {
  const out: Record<string, string> = {};
  out['count'] = '';
  out['empty'] = '1';
  out['emptyBig'] = '暂无任务';
  out['emptySub'] = '点开 Counter';
  out['label'] = '';
  for (let i = 1; i <= 3; i++) {
    out['t' + i] = '';
    out['s' + i] = '';
    out['a' + i] = '0';
  }

  const snap = parseCounterSnapshot(text);
  if (snap == null) return out;
  out['label'] = snap.instanceLabel;

  if (!snap.configured || snap.connection !== 'connected' || !isFresh(snap, nowMs)) {
    out['emptyBig'] = '离线';
    return out;
  }

  const ordered: Array<CounterWidgetActive> = [];
  const need = firstNeed(snap);
  if (need != null) ordered.push(need);
  for (let i = 0; i < snap.active.length && ordered.length < 3; i++) {
    const a = snap.active[i];
    if (need != null && a === need) continue;
    ordered.push(a);
  }

  if (ordered.length === 0) {
    out['emptySub'] = snap.sessionTitle.length > 0 ? '最近 · ' + snap.sessionTitle : '点开 Counter';
    return out;
  }

  out['empty'] = '0';
  out['count'] = ordered.length + ' 个进行中';
  for (let i = 0; i < ordered.length && i < 3; i++) {
    const a = ordered[i];
    const idx = i + 1;
    out['t' + idx] = safeTitle(a);
    if (a.hasNeed || a.state === 'waitingApproval') {
      out['s' + idx] = '待你处理';
      out['a' + idx] = '1';
    } else {
      out['s' + idx] = activityWord(a) === stateWord(a.state)
        ? stateWord(a.state)
        : stateWord(a.state) + ' · ' + activityWord(a);
    }
  }
  return out;
}

export function readFormEntries(filesDir: string): Array<CounterFormEntry> {
  const text = readTextOrEmpty(formsFilePath(filesDir));
  const out: Array<CounterFormEntry> = [];
  if (text.length === 0) return out;
  try {
    const raw = JSON.parse(text) as Array<Object>;
    for (let i = 0; i < raw.length; i++) {
      const item = raw[i] as Record<string, Object>;
      const id = fieldString(item, 'id', '');
      if (id.length === 0) continue;
      const entry: CounterFormEntry = { id: id, name: fieldString(item, 'name', 'CounterNow') };
      out.push(entry);
    }
  } catch (e) {
    return out;
  }
  return out;
}

export function writeFormEntries(filesDir: string, entries: Array<CounterFormEntry>): void {
  const rows: Array<Record<string, string>> = [];
  for (let i = 0; i < entries.length; i++) {
    const row: Record<string, string> = {};
    row['id'] = entries[i].id;
    row['name'] = entries[i].name;
    rows.push(row);
  }
  writeText(formsFilePath(filesDir), JSON.stringify(rows));
}


// ==== 第二批：看板 / 定时 快照（上游 Dart 早就在写） ====

export const TASKS_FILE: string = 'counter_widget_tasks.json';
export const CRON_FILE: string = 'counter_widget_cron.json';

export function tasksFilePath(filesDir: string): string {
  return filesDir + '/' + TASKS_FILE;
}

export function cronFilePath(filesDir: string): string {
  return filesDir + '/' + CRON_FILE;
}

interface CounterTasksSnapshot {
  running: number;
  attention: number;
  pending: number;
}

interface CounterCronSummary {
  nextAtMs: number;
  nextName: string;
  failed: number;
}

function parseTasksSnapshot(text: string): CounterTasksSnapshot | null {
  if (text.length === 0) return null;
  try {
    const root = JSON.parse(text) as Record<string, Object>;
    const snap: CounterTasksSnapshot = {
      running: fieldNumber(root, 'running', 0),
      attention: fieldNumber(root, 'attention', 0),
      pending: fieldNumber(root, 'pending', 0)
    };
    return snap;
  } catch (e) {
    return null;
  }
}

function parseCronSnapshot(text: string): CounterCronSummary | null {
  if (text.length === 0) return null;
  try {
    const root = JSON.parse(text) as Record<string, Object>;
    let nextAtMs = 0;
    let nextName = '';
    let failed = 0;
    const rawJobs = root['jobs'];
    if (rawJobs instanceof Array) {
      const jobs = rawJobs as Array<Object>;
      for (let i = 0; i < jobs.length; i++) {
        const job = jobs[i] as Record<string, Object>;
        if (fieldString(job, 'last', '') === 'failed') failed++;
        if (nextAtMs === 0) {
          const next = fieldNumber(job, 'next_ms', 0);
          if (next > 0) {
            nextAtMs = next;
            nextName = fieldString(job, 'name', '');
          }
        }
      }
    }
    const out: CounterCronSummary = { nextAtMs: nextAtMs, nextName: nextName, failed: failed };
    return out;
  } catch (e) {
    return null;
  }
}

function pad2(n: number): string {
  return n < 10 ? '0' + n : '' + n;
}

function clockText(ms: number): string {
  const d = new Date(ms);
  return pad2(d.getHours()) + ':' + pad2(d.getMinutes());
}

function tasksWide(t: CounterTasksSnapshot | null): string {
  if (t == null) return '看板 · 暂无';
  if (t.attention > 0) return '看板 ' + t.attention + ' 待你处理';
  if (t.running > 0) return '看板 ' + t.running + ' 进行中';
  if (t.pending > 0) return '看板 ' + t.pending + ' 排队';
  return '看板 · 暂无';
}

function tasksCompact(t: CounterTasksSnapshot | null): string {
  if (t == null) return '看板 —';
  let n = 0;
  if (t.attention > 0) n = t.attention;
  else if (t.running > 0) n = t.running;
  else n = t.pending;
  return n > 0 ? '看板 ' + n : '看板 —';
}

function cronWide(c: CounterCronSummary | null): string {
  if (c == null) return '定时 · 暂无';
  if (c.nextAtMs > 0) return '定时 · ' + c.nextName + ' ' + clockText(c.nextAtMs);
  if (c.failed > 0) return '定时 · ' + c.failed + ' 个失败';
  return '定时 · 暂无';
}

function cronCompact(c: CounterCronSummary | null): string {
  if (c != null && c.nextAtMs > 0) return '定时 ' + clockText(c.nextAtMs);
  if (c != null && c.failed > 0) return '定时 ' + c.failed + ' 失败';
  return '定时 —';
}

/// 「状态 / 状态·创建」共用绑定数据。
/// keys: mode(need|working|idle|offline|setup) head big sub bottom left right sid label
export function heroCardData(
  atomicText: string, tasksText: string, cronText: string, nowMs: number
): Record<string, string> {
  const out: Record<string, string> = {};
  const snap = parseCounterSnapshot(atomicText);
  const tasks = parseTasksSnapshot(tasksText);
  const cron = parseCronSnapshot(cronText);

  const label = snap != null ? snap.instanceLabel : '';
  out['label'] = label;
  out['sid'] = '';
  out['bottom'] = tasksCompact(tasks) + ' · ' + cronCompact(cron);
  out['left'] = tasksWide(tasks);
  out['right'] = cronWide(cron);

  if (snap == null || !snap.configured) {
    out['mode'] = 'setup';
    out['head'] = '未连接';
    out['big'] = '设置 Hermes';
    out['sub'] = '连接你的实例';
    return out;
  }

  if (snap.connection !== 'connected' || !isFresh(snap, nowMs)) {
    out['mode'] = 'offline';
    out['head'] = label.length > 0 ? '离线 · ' + label : '离线';
    out['big'] = label.length > 0 ? label + ' 无响应' : '无响应';
    out['sub'] = snap.updatedAt > 0 ? '最后已知 · ' + clockText(snap.updatedAt) : '还没连上过';
    return out;
  }

  out['head'] = label.length > 0 ? '在线 · ' + label : '在线';

  const need = firstNeed(snap);
  if (need != null) {
    const verb = need.question ? '有问题要问' : '请求批准';
    out['mode'] = 'need';
    out['big'] = '待你处理';
    out['sub'] = verb + ' · ' + safeTitle(need);
    out['sid'] = need.sessionId;
    return out;
  }
  if (snap.agentState === 'waitingApproval') {
    out['mode'] = 'need';
    out['big'] = '待你处理';
    out['sub'] = snap.sessionTitle.length > 0 ? '等你处理 · ' + snap.sessionTitle : '等你处理';
    out['sid'] = snap.sessionId;
    return out;
  }
  if (snap.active.length > 0) {
    const a = snap.active[0];
    out['mode'] = 'working';
    out['big'] = '工作中';
    out['sub'] = safeTitle(a) + ' · ' + activityWord(a);
    out['sid'] = a.sessionId;
    return out;
  }
  if (isActiveState(snap.agentState)) {
    out['mode'] = 'working';
    out['big'] = '工作中';
    let word = stateWord(snap.agentState);
    if (snap.agentState === 'toolExecution' && snap.toolName.length > 0) word = snap.toolName;
    out['sub'] = snap.sessionTitle.length > 0 ? snap.sessionTitle + ' · ' + word : word;
    out['sid'] = snap.sessionId;
    return out;
  }
  out['mode'] = 'idle';
  out['big'] = '暂无动态';
  out['sub'] = '全部空闲';
  return out;
}
