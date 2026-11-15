/**
 * 查字记录的纯逻辑：合并、上限、分组、CSV/TXT 报表、STD-001 备份编解码。
 *
 * 这一层**不碰文件、不碰 UI、不 import 任何 @kit** —— `tools/test-history.mjs`
 * 会把这份源码同步成 .ts 直接跑。真正的落盘与系统选择器在 HistoryStore /
 * HistoryExport 里；这里只做可以离线断言的部分。
 *
 * 备份信封的字段名与判断顺序照 `~/harmony/standards/STD-001-backup-format.md`：
 *   R1 文件名 / R2 magic / R3 信封 / R4 payloadKind / R5 时间 / R7 char 即 id /
 *   R8 四档 / R10 未知字段 / R11 两层版本。
 * R6（二进制）与 R9（legacy）在字苗不适用，贯标声明里登记。
 */

export class HistoryConst {
  /** 记录上限：回看够用，文件也小（500 条约 25KB） */
  static readonly CAP: number = 500;

  // ---- STD-001 信封（跨应用逐字相同，别改）----
  static readonly MAGIC: string = 'songwupei-backup';
  static readonly ENVELOPE: number = 1;
  static readonly APP_ID: string = 'zimiao';
  static readonly APP_NAME: string = '字苗';
  /** R4：全小写 ASCII、机器比较，改显示名不许动它 */
  static readonly PAYLOAD_KIND: string = 'zimiao.history';
  static readonly PAYLOAD_VERSION: number = 1;
}

/** 一条查字记录：同一个字只留一条，再看就更新时间和次数 */
export class LookupRecord {
  char: string;
  at: number;
  count: number;

  constructor(char: string, at: number, count: number) {
    this.char = char;
    this.at = at;
    this.count = count;
  }
}

/** 导出报表时补上的字典信息（不在记录文件里，按当前字库现查） */
export class HistoryMeta {
  pinyin: string;
  radical: string;
  strokes: number;
  level: number;

  constructor(pinyin: string, radical: string, strokes: number, level: number) {
    this.pinyin = pinyin;
    this.radical = radical;
    this.strokes = strokes;
    this.level = level;
  }
}

/** 一行报表 / 一行记录页 */
export class HistoryRow {
  /** 1 起的序号 */
  index: number;
  char: string;
  at: number;
  count: number;
  pinyin: string;
  radical: string;
  strokes: number;
  level: number;
  /** false = 这个字不在当前字库范围（记录还在，详情可能打不开） */
  known: boolean;

  constructor(index: number, char: string, at: number, count: number, pinyin: string,
    radical: string, strokes: number, level: number, known: boolean) {
    this.index = index;
    this.char = char;
    this.at = at;
    this.count = count;
    this.pinyin = pinyin;
    this.radical = radical;
    this.strokes = strokes;
    this.level = level;
    this.known = known;
  }
}

/** 记录页按本地日分组 */
export class HistoryGroup {
  key: string;
  title: string;
  rows: HistoryRow[];

  constructor(key: string, title: string, rows: HistoryRow[]) {
    this.key = key;
    this.title = title;
    this.rows = rows;
  }
}

/** 备份里"本应用不认识、但要原样带回去"的字段（R10） */
export class BackupKeep {
  /** payload 顶层的未知键 */
  payload: Record<string, Object> = {};
  /** 每条记录里按汉字存的未知键 */
  records: Map<string, Record<string, Object>> = new Map<string, Record<string, Object>>();
}

/** 导入合并的结果，给界面报数 */
export class MergeResult {
  records: LookupRecord[];
  added: number;
  updated: number;
  /** 因 500 上限没留下来的字数 */
  dropped: number;

  constructor(records: LookupRecord[], added: number, updated: number, dropped: number) {
    this.records = records;
    this.added = added;
    this.updated = updated;
    this.dropped = dropped;
  }
}

/** 备份解析结果：ok=false 时 message 是可以直接给用户看的话 */
export class ParseResult {
  ok: boolean;
  message: string;
  records: LookupRecord[];
  keep: BackupKeep;

  constructor(ok: boolean, message: string, records: LookupRecord[], keep: BackupKeep) {
    this.ok = ok;
    this.message = message;
    this.records = records;
    this.keep = keep;
  }
}

/** 本机记录文件的解析结果 */
export class HistoryFile {
  records: LookupRecord[];
  keep: BackupKeep;
  /** false = 文件读不懂（损坏或来自更新版本），调用方应留档后从空开始 */
  valid: boolean;

  constructor(records: LookupRecord[], keep: BackupKeep, valid: boolean) {
    this.records = records;
    this.keep = keep;
    this.valid = valid;
  }
}

/* ================= 记录合并 ================= */

/** 去重、按最近时间倒序、截到 cap。同字取较晚时间 + 较大次数 */
export function normalizeRecords(input: LookupRecord[], cap: number): LookupRecord[] {
  const map: Map<string, LookupRecord> = new Map<string, LookupRecord>();
  for (let i = 0; i < input.length; i++) {
    const r: LookupRecord = input[i];
    if (r.char.length === 0) {
      continue;
    }
    const prev: LookupRecord | undefined = map.get(r.char);
    if (prev === undefined) {
      map.set(r.char, new LookupRecord(r.char, r.at, r.count));
    } else {
      const at: number = r.at > prev.at ? r.at : prev.at;
      const count: number = r.count > prev.count ? r.count : prev.count;
      map.set(r.char, new LookupRecord(r.char, at, count));
    }
  }
  const out: LookupRecord[] = [];
  map.forEach((r: LookupRecord) => {
    out.push(r);
  });
  out.sort((a: LookupRecord, b: LookupRecord) => {
    if (b.at !== a.at) {
      return b.at - a.at;
    }
    // 同一毫秒也要有稳定顺序，否则测试和导出会抖
    return (a.char.codePointAt(0) ?? 0) - (b.char.codePointAt(0) ?? 0);
  });
  const limit: number = cap > 0 ? cap : 0;
  return out.length > limit ? out.slice(0, limit) : out;
}

/** 详情页成功打开一个字：有就次数 +1、提到最前，没有就新增 */
export function recordView(records: LookupRecord[], char: string, now: number,
  cap: number): LookupRecord[] {
  const out: LookupRecord[] = [];
  let found: boolean = false;
  for (let i = 0; i < records.length; i++) {
    const r: LookupRecord = records[i];
    if (r.char === char) {
      out.push(new LookupRecord(char, now, r.count + 1));
      found = true;
    } else {
      out.push(new LookupRecord(r.char, r.at, r.count));
    }
  }
  if (!found) {
    out.push(new LookupRecord(char, now, 1));
  }
  return normalizeRecords(out, cap);
}

/** 删除单条 */
export function removeRecord(records: LookupRecord[], char: string,
  cap: number): LookupRecord[] {
  const out: LookupRecord[] = [];
  for (let i = 0; i < records.length; i++) {
    if (records[i].char !== char) {
      out.push(records[i]);
    }
  }
  return normalizeRecords(out, cap);
}

/**
 * 从备份合并：同字**取最近时间、较大次数**（用户 2026-11-15 定的口径）。
 * 这条规则是幂等的：同一份备份导两次，第二次 added/updated 都是 0。
 */
export function mergeImported(local: LookupRecord[], imported: LookupRecord[],
  cap: number): MergeResult {
  const before: Map<string, LookupRecord> = new Map<string, LookupRecord>();
  for (let i = 0; i < local.length; i++) {
    before.set(local[i].char, local[i]);
  }

  // 备份里同一个字可能出现多次（手工改过/多设备拼过），先按同一条规则并一次
  const incoming: Map<string, LookupRecord> = new Map<string, LookupRecord>();
  for (let i = 0; i < imported.length; i++) {
    const r: LookupRecord = imported[i];
    if (r.char.length === 0) {
      continue;
    }
    const prev: LookupRecord | undefined = incoming.get(r.char);
    if (prev === undefined) {
      incoming.set(r.char, r);
    } else {
      incoming.set(r.char, new LookupRecord(r.char,
        r.at > prev.at ? r.at : prev.at,
        r.count > prev.count ? r.count : prev.count));
    }
  }

  const merged: LookupRecord[] = [];
  for (let i = 0; i < local.length; i++) {
    merged.push(local[i]);
  }
  const pos: Map<string, number> = new Map<string, number>();
  for (let i = 0; i < merged.length; i++) {
    pos.set(merged[i].char, i);
  }

  incoming.forEach((r: LookupRecord) => {
    const at: number = pos.get(r.char) ?? -1;
    if (at < 0) {
      pos.set(r.char, merged.length);
      merged.push(new LookupRecord(r.char, r.at, r.count));
    } else {
      const prev: LookupRecord = merged[at];
      const nextAt: number = r.at > prev.at ? r.at : prev.at;
      const nextCount: number = r.count > prev.count ? r.count : prev.count;
      if (nextAt !== prev.at || nextCount !== prev.count) {
        merged[at] = new LookupRecord(r.char, nextAt, nextCount);
      }
    }
  });

  const out: LookupRecord[] = normalizeRecords(merged, cap);
  const kept: Set<string> = new Set<string>();
  for (let i = 0; i < out.length; i++) {
    kept.add(out[i].char);
  }

  let added: number = 0;
  let updated: number = 0;
  incoming.forEach((r: LookupRecord) => {
    if (!kept.has(r.char)) {
      return;
    }
    const b: LookupRecord | undefined = before.get(r.char);
    if (b === undefined) {
      added++;
    } else if (r.at > b.at || r.count > b.count) {
      updated++;
    }
  });

  const union: Set<string> = new Set<string>();
  before.forEach((_r: LookupRecord, ch: string) => {
    union.add(ch);
  });
  incoming.forEach((_r: LookupRecord, ch: string) => {
    union.add(ch);
  });
  const dropped: number = union.size > out.length ? union.size - out.length : 0;
  return new MergeResult(out, added, updated, dropped);
}

/**
 * 合并导入时留下的未知字段（R10）：本机已有的键优先，缺的从备份补。
 * 这样"导入 → 再导出"不会把别人的字段吃掉。
 */
export function mergeKeep(current: BackupKeep, incoming: BackupKeep): BackupKeep {
  const out: BackupKeep = new BackupKeep();

  const ck: string[] = Object.keys(current.payload);
  for (let i = 0; i < ck.length; i++) {
    out.payload[ck[i]] = current.payload[ck[i]];
  }
  const ik: string[] = Object.keys(incoming.payload);
  for (let i = 0; i < ik.length; i++) {
    if (out.payload[ik[i]] === undefined) {
      out.payload[ik[i]] = incoming.payload[ik[i]];
    }
  }

  current.records.forEach((value: Record<string, Object>, key: string) => {
    out.records.set(key, value);
  });
  incoming.records.forEach((value: Record<string, Object>, key: string) => {
    const prev: Record<string, Object> | undefined = out.records.get(key);
    if (prev === undefined) {
      out.records.set(key, value);
      return;
    }
    const merged: Record<string, Object> = {};
    const pk: string[] = Object.keys(prev);
    for (let i = 0; i < pk.length; i++) {
      merged[pk[i]] = prev[pk[i]];
    }
    const nk: string[] = Object.keys(value);
    for (let i = 0; i < nk.length; i++) {
      if (merged[nk[i]] === undefined) {
        merged[nk[i]] = value[nk[i]];
      }
    }
    out.records.set(key, merged);
  });
  return out;
}

/* ================= 报表行 / 分组 ================= */

export function toRows(records: LookupRecord[], metas: Map<string, HistoryMeta>): HistoryRow[] {
  const rows: HistoryRow[] = [];
  for (let i = 0; i < records.length; i++) {
    const r: LookupRecord = records[i];
    const m: HistoryMeta | undefined = metas.get(r.char);
    if (m === undefined) {
      rows.push(new HistoryRow(i + 1, r.char, r.at, r.count, '', '', 0, 0, false));
    } else {
      rows.push(new HistoryRow(i + 1, r.char, r.at, r.count,
        m.pinyin, m.radical, m.strokes, m.level, true));
    }
  }
  return rows;
}

export function levelText(level: number): string {
  if (level === 1) {
    return '一级';
  }
  if (level === 2) {
    return '二级';
  }
  if (level === 3) {
    return '三级';
  }
  return '未收入';
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

/** 本地时间 YYYY-MM-DD HH:mm（报表给人看；备份里的 at 是 epoch 毫秒） */
export function formatDateTime(at: number): string {
  const d: Date = new Date(at);
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())} ` +
    `${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
}

/** 本地日期 YYYY-MM-DD（文件名用，R1：本机时区的今天，不从 exportedAt 反推） */
export function formatDate(at: number): string {
  const d: Date = new Date(at);
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
}

/** 记录页右侧只显示时分：日期在分组头上 */
export function formatClock(at: number): string {
  const d: Date = new Date(at);
  return `${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
}

function localDayStart(at: number): number {
  const d: Date = new Date(at);
  return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
}

function shiftDays(at: number, days: number): number {
  const d: Date = new Date(at);
  return new Date(d.getFullYear(), d.getMonth(), d.getDate() + days).getTime();
}

function dayTitle(day: number, now: number): string {
  const today: number = localDayStart(now);
  if (day === today) {
    return '今天';
  }
  if (day === shiftDays(today, -1)) {
    return '昨天';
  }
  const d: Date = new Date(day);
  const n: Date = new Date(now);
  if (d.getFullYear() === n.getFullYear()) {
    return `${d.getMonth() + 1}月${d.getDate()}日`;
  }
  return `${d.getFullYear()}年${d.getMonth() + 1}月${d.getDate()}日`;
}

/** 按本地日分组；输入已按 at 倒序，所以连续切组就够 */
export function groupRows(rows: HistoryRow[], now: number): HistoryGroup[] {
  const groups: HistoryGroup[] = [];
  let current: HistoryGroup | undefined = undefined;
  for (let i = 0; i < rows.length; i++) {
    const row: HistoryRow = rows[i];
    const day: number = localDayStart(row.at);
    if (current === undefined || current.key !== `${day}`) {
      current = new HistoryGroup(`${day}`, dayTitle(day, now), []);
      groups.push(current);
    }
    current.rows.push(row);
  }
  return groups;
}

/* ================= 报表格式 ================= */

function csvEscape(s: string): string {
  if (s.indexOf(',') >= 0 || s.indexOf('"') >= 0 || s.indexOf('\n') >= 0 ||
    s.indexOf('\r') >= 0) {
    return `"${s.replace(/"/g, '""')}"`;
  }
  return s;
}

/**
 * CSV：**带 UTF-8 BOM**，Excel / WPS 直接打开不乱码；CRLF 换行。
 * 列顺序固定：序号,汉字,拼音,部首,笔画,规范级别,查看次数,最近查看。
 */
export function formatCsv(rows: HistoryRow[]): string {
  const lines: string[] = [];
  lines.push('序号,汉字,拼音,部首,笔画,规范级别,查看次数,最近查看');
  for (let i = 0; i < rows.length; i++) {
    const row: HistoryRow = rows[i];
    const cells: string[] = [];
    cells.push(`${row.index}`);
    cells.push(csvEscape(row.char));
    cells.push(csvEscape(row.pinyin));
    cells.push(csvEscape(row.radical));
    cells.push(row.strokes > 0 ? `${row.strokes}` : '');
    cells.push(row.known ? csvEscape(levelText(row.level)) : '');
    cells.push(`${row.count}`);
    cells.push(csvEscape(formatDateTime(row.at)));
    lines.push(cells.join(','));
  }
  return `\uFEFF${lines.join('\r\n')}\r\n`;
}

/** TXT：给人打印/发微信的，不追求可再加工 */
export function formatTxt(rows: HistoryRow[], exportedAt: number): string {
  const lines: string[] = [];
  lines.push('字苗 · 查字记录');
  lines.push(`导出时间：${formatDateTime(exportedAt)}`);
  lines.push(`共 ${rows.length} 个字`);
  lines.push('');
  for (let i = 0; i < rows.length; i++) {
    const row: HistoryRow = rows[i];
    if (!row.known) {
      lines.push(`${row.index}. ${row.char}  （不在当前字库范围）  ` +
        `查看 ${row.count} 次  ${formatDateTime(row.at)}`);
      continue;
    }
    const bits: string[] = [];
    if (row.pinyin.length > 0) {
      bits.push(row.pinyin);
    }
    if (row.radical.length > 0) {
      bits.push(`${row.radical}部`);
    }
    if (row.strokes > 0) {
      bits.push(`${row.strokes}画`);
    }
    bits.push(levelText(row.level));
    lines.push(`${row.index}. ${row.char}  ${bits.join(' · ')}  ` +
      `查看 ${row.count} 次  ${formatDateTime(row.at)}`);
  }
  return `${lines.join('\n')}\n`;
}

/** 报表文件名（不是备份，不套 R1）：字苗-查字记录-YYYY-MM-DD.csv */
export function reportFileName(ext: string, at: number): string {
  return `${HistoryConst.APP_NAME}-查字记录-${formatDate(at)}.${ext}`;
}

/** 备份文件名（R1）：字苗-备份-YYYY-MM-DD.json */
export function backupFileName(at: number): string {
  return `${HistoryConst.APP_NAME}-备份-${formatDate(at)}.json`;
}

/* ================= 本机记录文件 ================= */

export function recordsToJson(records: LookupRecord[]): Object[] {
  const out: Object[] = [];
  for (let i = 0; i < records.length; i++) {
    const item: Record<string, Object> = {};
    item['char'] = records[i].char;
    item['at'] = records[i].at;
    item['count'] = records[i].count;
    out.push(item);
  }
  return out;
}

export function recordsFromJson(raw: Object | undefined): LookupRecord[] {
  if (!Array.isArray(raw)) {
    return [];
  }
  const arr: Object[] = raw as Object[];
  const out: LookupRecord[] = [];
  for (let i = 0; i < arr.length; i++) {
    const item: Object = arr[i];
    if (!isPlainObject(item)) {
      continue;
    }
    const m: Record<string, Object> = item as Record<string, Object>;
    const ch: string = strOf(m['char']);
    const at: number = numOf(m['at']);
    const count: number = numOf(m['count']);
    if (isSingleChar(ch) && at > 0 && Math.floor(at) === at &&
      count >= 1 && Math.floor(count) === count) {
      out.push(new LookupRecord(ch, at, count));
    }
  }
  return normalizeRecords(out, HistoryConst.CAP);
}

export function keepToJson(keep: BackupKeep): Record<string, Object> {
  const records: Record<string, Object> = {};
  keep.records.forEach((value: Record<string, Object>, key: string) => {
    records[key] = value;
  });
  const out: Record<string, Object> = {};
  out['payload'] = keep.payload;
  out['records'] = records;
  return out;
}

export function keepFromJson(raw: Object | undefined): BackupKeep {
  const keep: BackupKeep = new BackupKeep();
  if (!isPlainObject(raw)) {
    return keep;
  }
  const obj: Record<string, Object> = raw as Record<string, Object>;
  const payload: Object | undefined = obj['payload'];
  if (isPlainObject(payload)) {
    keep.payload = payload as Record<string, Object>;
  }
  const records: Object | undefined = obj['records'];
  if (isPlainObject(records)) {
    const map: Record<string, Object> = records as Record<string, Object>;
    const keys: string[] = Object.keys(map);
    for (let i = 0; i < keys.length; i++) {
      const value: Object | undefined = map[keys[i]];
      if (isPlainObject(value)) {
        keep.records.set(keys[i], value as Record<string, Object>);
      }
    }
  }
  return keep;
}

/**
 * 本机文件：`{v:1, records:[...], keep:{...}}`。
 * v 比本机新就不猜着读（返回空），避免以后降级安装把数据读坏。
 */
export function parseHistoryFile(text: string): HistoryFile {
  if (text.length === 0) {
    return new HistoryFile([], new BackupKeep(), true);
  }
  let raw: Object;
  try {
    raw = JSON.parse(text) as Object;
  } catch (err) {
    return new HistoryFile([], new BackupKeep(), false);
  }
  if (!isPlainObject(raw)) {
    return new HistoryFile([], new BackupKeep(), false);
  }
  const top: Record<string, Object> = raw as Record<string, Object>;
  const v: number = numOf(top['v']);
  if (v > 1) {
    return new HistoryFile([], new BackupKeep(), false);
  }
  return new HistoryFile(recordsFromJson(top['records']), keepFromJson(top['keep']), true);
}

export function buildHistoryFile(records: LookupRecord[], keep: BackupKeep): string {
  const out: Record<string, Object> = {};
  out['v'] = 1;
  out['records'] = recordsToJson(records);

  // 只留还在记录里的字的未知字段；被 500 上限挤掉的跟着消失，免得越攒越大
  const pruned: BackupKeep = new BackupKeep();
  pruned.payload = keep.payload;
  for (let i = 0; i < records.length; i++) {
    const extra: Record<string, Object> | undefined = keep.records.get(records[i].char);
    if (extra !== undefined) {
      pruned.records.set(records[i].char, extra);
    }
  }
  out['keep'] = keepToJson(pruned);
  return JSON.stringify(out);
}

/* ================= STD-001 备份 ================= */

/**
 * 组装备份 JSON。未知字段先垫底、我们认识的字段压在上面（R10），
 * 同名以本机为准 —— 与奁/咿呀毅芽的做法一致。
 */
export function buildBackupJson(records: LookupRecord[], appVersion: string, device: string,
  exportedAtIso: string, keep: BackupKeep): string {
  const payload: Record<string, Object> = {};
  const pk: string[] = Object.keys(keep.payload);
  for (let i = 0; i < pk.length; i++) {
    payload[pk[i]] = keep.payload[pk[i]];
  }

  const list: Object[] = [];
  for (let i = 0; i < records.length; i++) {
    const r: LookupRecord = records[i];
    const item: Record<string, Object> = {};
    const extra: Record<string, Object> | undefined = keep.records.get(r.char);
    if (extra !== undefined) {
      const ek: string[] = Object.keys(extra);
      for (let k = 0; k < ek.length; k++) {
        item[ek[k]] = extra[ek[k]];
      }
    }
    item['char'] = r.char;
    item['at'] = r.at;
    item['count'] = r.count;
    list.push(item);
  }
  payload['records'] = list;

  const env: Record<string, Object> = {};
  env['magic'] = HistoryConst.MAGIC;
  env['envelope'] = HistoryConst.ENVELOPE;
  env['app'] = HistoryConst.APP_ID;
  env['appName'] = HistoryConst.APP_NAME;
  env['appVersion'] = appVersion;
  env['exportedAt'] = exportedAtIso;
  env['device'] = device;
  env['payloadKind'] = HistoryConst.PAYLOAD_KIND;
  env['payloadVersion'] = HistoryConst.PAYLOAD_VERSION;
  env['payload'] = payload;
  return JSON.stringify(env);
}

function fail(message: string): ParseResult {
  return new ParseResult(false, message, [], new BackupKeep());
}

/**
 * 读一份备份。判断顺序严格照 R8，**每档不许串档**：
 *   1  不是 JSON / 顶层不是对象
 *   2a 自己家 + 认识 → 读；信封/格式更新 → 明确报"来自更新版本"
 *   2b 别人家 → 报名字、不导入
 *   2c 缺键 / 类型不对 → "不完整或已损坏"
 *   4  没有 magic → "这不是备份文件"
 *
 * 校验是**整份**的：任何一条记录不对就整份拒绝，不半量导入（R8 的"应该"项，
 * 这里选严格实现，不登记偏差）。
 */
export function parseBackup(text: string): ParseResult {
  const clean: string = text.length > 0 && text.charCodeAt(0) === 0xFEFF
    ? text.substring(1) : text;

  let raw: Object;
  try {
    raw = JSON.parse(clean) as Object;
  } catch (err) {
    return fail('这不是备份文件（内容不是 JSON）');
  }
  if (!isPlainObject(raw)) {
    return fail('这不是备份文件（顶层不是对象）');
  }
  const top: Record<string, Object> = raw as Record<string, Object>;

  const magic: string = strOf(top['magic']);
  if (magic !== HistoryConst.MAGIC) {
    // 字苗在 1.3.0 才有导出，没有 legacy 格式可认（R9 不适用）
    return fail('这不是备份文件');
  }

  const app: string = strOf(top['app']);
  const writtenName: string = strOf(top['appName']);
  const whoName: string = writtenName.length > 0 ? writtenName : app;
  if (app !== HistoryConst.APP_ID) {
    return fail(app.length > 0
      ? `这是「${whoName}」的备份，请到「${whoName}」里恢复`
      : '这份备份没有写是哪个应用的，本机读不了');
  }

  const envelope: number = numOf(top['envelope']);
  if (!(envelope >= 1) || Math.floor(envelope) !== envelope) {
    return fail('备份文件不完整或已损坏（信封版本号不对）');
  }
  if (envelope > HistoryConst.ENVELOPE) {
    return fail(`备份文件来自更新版本的「${HistoryConst.APP_NAME}」` +
      `（信封 v${envelope}），本机读不了`);
  }

  const kind: string = strOf(top['payloadKind']);
  if (kind.length === 0) {
    return fail('备份文件不完整或已损坏（信封缺少内容格式）');
  }
  if (kind !== HistoryConst.PAYLOAD_KIND) {
    return fail(`这是「${HistoryConst.APP_NAME}」的备份，但内容格式（${kind}）本机读不了`);
  }

  const pv: number = numOf(top['payloadVersion']);
  if (!(pv >= 1) || Math.floor(pv) !== pv) {
    return fail('备份文件不完整或已损坏（格式版本号不对）');
  }
  if (pv > HistoryConst.PAYLOAD_VERSION) {
    return fail(`备份文件来自更新版本的「${HistoryConst.APP_NAME}」` +
      `（格式 v${pv}），本机读不了`);
  }

  const payloadRaw: Object | undefined = top['payload'];
  if (!isPlainObject(payloadRaw)) {
    return fail('备份文件不完整或已损坏（没有 payload）');
  }
  const payload: Record<string, Object> = payloadRaw as Record<string, Object>;

  const recordsRaw: Object | undefined = payload['records'];
  if (!Array.isArray(recordsRaw)) {
    return fail('备份文件不完整或已损坏（没有记录列表）');
  }

  const keep: BackupKeep = new BackupKeep();
  const pk: string[] = Object.keys(payload);
  for (let i = 0; i < pk.length; i++) {
    if (pk[i] !== 'records') {
      keep.payload[pk[i]] = payload[pk[i]];
    }
  }

  const arr: Object[] = recordsRaw as Object[];
  const records: LookupRecord[] = [];
  for (let i = 0; i < arr.length; i++) {
    const item: Object = arr[i];
    if (!isPlainObject(item)) {
      return fail(`备份文件不完整或已损坏（第 ${i + 1} 条记录不是对象）`);
    }
    const m: Record<string, Object> = item as Record<string, Object>;
    const ch: string = strOf(m['char']);
    if (ch.length === 0) {
      return fail(`备份文件不完整或已损坏（第 ${i + 1} 条记录缺少汉字）`);
    }
    if (!isSingleChar(ch)) {
      return fail(`备份文件不完整或已损坏（第 ${i + 1} 条记录不是一个汉字）`);
    }
    const at: number = numOf(m['at']);
    if (!(at > 0) || Math.floor(at) !== at) {
      return fail(`备份文件不完整或已损坏（第 ${i + 1} 条记录的时间不对）`);
    }
    const count: number = numOf(m['count']);
    if (!(count >= 1) || Math.floor(count) !== count) {
      return fail(`备份文件不完整或已损坏（第 ${i + 1} 条记录的次数不对）`);
    }

    const extra: Record<string, Object> = {};
    let extraCount: number = 0;
    const keys: string[] = Object.keys(m);
    for (let k = 0; k < keys.length; k++) {
      const key: string = keys[k];
      if (key !== 'char' && key !== 'at' && key !== 'count') {
        extra[key] = m[key];
        extraCount++;
      }
    }
    if (extraCount > 0) {
      keep.records.set(ch, extra);
    }
    records.push(new LookupRecord(ch, at, count));
  }

  return new ParseResult(true, '', records, keep);
}

/* ================= 小工具 ================= */

function isPlainObject(v: Object | undefined): boolean {
  return v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v);
}

/** 一个汉字：BMP 占 1 个 UTF-16 单元，扩展 B 及以后是代理对（2 个） */
function isSingleChar(s: string): boolean {
  if (s.length === 0) {
    return false;
  }
  const cp: number | undefined = s.codePointAt(0);
  if (cp === undefined) {
    return false;
  }
  return cp > 0xffff ? s.length === 2 : s.length === 1;
}

function strOf(v: Object | undefined): string {
  return typeof v === 'string' ? v as string : '';
}

function numOf(v: Object | undefined): number {
  return typeof v === 'number' ? v as number : 0;
}
