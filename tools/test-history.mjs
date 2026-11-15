#!/usr/bin/env node
// 查字记录 / 报表 / STD-001 备份的离线测试。
// 源码复用真实实现（同 tools/test-layout.mjs 的做法），不重写一份规则。
//
// 用法：node tools/test-history.mjs

import { syncSources } from './lib/sync-sources.mjs';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

syncSources(['LookupHistory']);
const H = await import('./.cache/LookupHistory.ts');

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SAMPLES = path.join(ROOT, 'docs/standards/samples');
function sample(name) {
  return fs.readFileSync(path.join(SAMPLES, name), 'utf8');
}

let failures = 0;

function eq(name, actual, expect) {
  const a = typeof actual === 'object' && actual !== null ? JSON.stringify(actual) : `${actual}`;
  const e = typeof expect === 'object' && expect !== null ? JSON.stringify(expect) : `${expect}`;
  const ok = a === e;
  if (!ok) failures++;
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}  ->  ${a}${ok ? '' : `（期望 ${e}）`}`);
}

function ok(name, cond, detail = '') {
  if (!cond) failures++;
  console.log(`${cond ? 'PASS' : 'FAIL'}  ${name}${detail ? `  ${detail}` : ''}`);
}

function chars(records) {
  return records.map((r) => r.char).join('');
}

function find(records, ch) {
  return records.find((r) => r.char === ch);
}

// 固定本地时间，避免跑测试时跨午夜导致分组抖动
const NOW = new Date(2026, 10, 15, 12, 0, 0).getTime();
const TODAY_10 = new Date(2026, 10, 15, 10, 30, 0).getTime();
const YESTERDAY_9 = new Date(2026, 10, 14, 9, 0, 0).getTime();
const OLDER = new Date(2026, 9, 3, 8, 0, 0).getTime();

// ---------------------------------------------------------------- 记录合并
console.log('— 记录：同字合并与顺序');

let records = [];
records = H.recordView(records, '永', 1000, 500);
eq('新记录 count', records[0].count, 1);
records = H.recordView(records, '永', 2000, 500);
eq('再看 count +1', records[0].count, 2);
eq('再看 at 更新', records[0].at, 2000);
records = H.recordView(records, '苗', 3000, 500);
eq('最近的在最前', records[0].char, '苗');
eq('顺序', chars(records), '苗永');
eq('同字只有一条', records.filter((r) => r.char === '永').length, 1);

let capped = [];
const capChars = ['一', '二', '三', '四', '五'];
for (let i = 0; i < capChars.length; i++) {
  capped = H.recordView(capped, capChars[i], i + 1, 3);
}
eq('上限 3 条', capped.length, 3);
eq('保留最近的 3 个', chars(capped), '五四三');
ok('最旧的被挤掉', !capped.some((r) => r.char === '一'));

const removed = H.removeRecord(records, '永', 500);
eq('删除单条', chars(removed), '苗');

// ---------------------------------------------------------------- 导入合并
console.log('— 导入：取最近时间、较大次数，且幂等');

const local = [
  new H.LookupRecord('永', 1000, 2),
  new H.LookupRecord('国', 500, 1)
];
const imported = [
  new H.LookupRecord('永', 2000, 5),
  new H.LookupRecord('苗', 1500, 1),
  new H.LookupRecord('国', 400, 9)
];
const merged = H.mergeImported(local, imported, 500);
eq('永 at 取较晚', find(merged.records, '永').at, 2000);
eq('永 count 取较大', find(merged.records, '永').count, 5);
eq('国 at 取较晚（本机）', find(merged.records, '国').at, 500);
eq('国 count 取较大（备份）', find(merged.records, '国').count, 9);
eq('新增 1', merged.added, 1);
eq('更新 2', merged.updated, 2);
eq('没超上限', merged.dropped, 0);

const again = H.mergeImported(merged.records, imported, 500);
eq('重导 added = 0', again.added, 0);
eq('重导 updated = 0', again.updated, 0);
eq('重导记录不变', JSON.stringify(again.records.map((r) => [r.char, r.at, r.count])),
  JSON.stringify(merged.records.map((r) => [r.char, r.at, r.count])));

const capLocal = [
  new H.LookupRecord('一', 1, 1),
  new H.LookupRecord('二', 2, 1),
  new H.LookupRecord('三', 3, 1)
];
const capImported = [
  new H.LookupRecord('四', 4, 1),
  new H.LookupRecord('五', 5, 1)
];
const capMerged = H.mergeImported(capLocal, capImported, 3);
eq('超上限保留 3 条', capMerged.records.length, 3);
eq('超上限 dropped 2', capMerged.dropped, 2);
eq('保留最近的', chars(capMerged.records), '五四三');

// ---------------------------------------------------------------- 行与分组
console.log('— 报表行 / 按天分组');

const metas = new Map();
metas.set('永', new H.HistoryMeta('yǒng', '水', 5, 1));
metas.set('苗', new H.HistoryMeta('miáo', '艹', 8, 1));

const sorted = [
  new H.LookupRecord('永', TODAY_10, 2),
  new H.LookupRecord('苗', YESTERDAY_9, 1),
  new H.LookupRecord('国', OLDER, 3)
];
const rows = H.toRows(sorted, metas);
eq('序号从 1 起', rows[0].index, 1);
eq('补上拼音', rows[0].pinyin, 'yǒng');
eq('未知字 known=false', H.toRows([new H.LookupRecord('〇', TODAY_10, 1)], metas)[0].known, false);

const groups = H.groupRows(rows, NOW);
eq('三组', groups.length, 3);
eq('组标题', groups.map((g) => g.title).join('|'), '今天|昨天|10月3日');
eq('今天组 1 条', groups[0].rows.length, 1);

// ---------------------------------------------------------------- CSV / TXT
console.log('— CSV / TXT 报表');

const csvRows = [
  new H.HistoryRow(1, '永', TODAY_10, 2, 'yǒng', '水', 5, 1, true),
  new H.HistoryRow(2, '〇', TODAY_10, 1, '', '', 0, 0, false),
  new H.HistoryRow(3, '苗', TODAY_10, 1, 'a,b', '艹', 8, 2, true)
];
const csv = H.formatCsv(csvRows);
ok('CSV 带 BOM', csv.charCodeAt(0) === 0xFEFF);
ok('CSV 用 CRLF', csv.includes('\r\n'));
ok('CSV 表头', csv.includes('序号,汉字,拼音,部首,笔画,规范级别,查看次数,最近查看'));
ok('CSV 转义逗号', csv.includes('"a,b"'));
ok('CSV 未知字级别留空', csv.includes('〇,,, ,,1,') || csv.includes('〇,,,'));
ok('CSV 行数', csv.split('\r\n').filter((l) => l.length > 0).length, 4);

const txt = H.formatTxt(csvRows, NOW);
ok('TXT 标题', txt.startsWith('字苗 · 查字记录'));
ok('TXT 导出时间', txt.includes('导出时间：2026-11-15 12:00'));
ok('TXT 总数字', txt.includes('共 3 个字'));
ok('TXT 未知字说明', txt.includes('（不在当前字库范围）'));
ok('TXT 一级字', txt.includes('一级'));

const ts = new Date(2026, 10, 15, 1, 2, 3).getTime();
eq('报表文件名', H.reportFileName('csv', ts), '字苗-查字记录-2026-11-15.csv');
eq('备份文件名', H.backupFileName(ts), '字苗-备份-2026-11-15.json');

// ---------------------------------------------------------------- 备份信封
console.log('— STD-001 备份：信封与字段');

const backupRecords = [
  new H.LookupRecord('永', 1763000000000, 3),
  new H.LookupRecord('苗', 1763000001000, 1)
];
const keep = new H.BackupKeep();
const backupText = H.buildBackupJson(backupRecords, '1.3.0', 'emulator',
  '2026-11-15T05:33:02.123Z', keep);
const env = JSON.parse(backupText);
eq('magic', env.magic, 'songwupei-backup');
eq('envelope', env.envelope, 1);
eq('app', env.app, 'zimiao');
eq('appName', env.appName, '字苗');
eq('appVersion', env.appVersion, '1.3.0');
eq('exportedAt ISO', env.exportedAt, '2026-11-15T05:33:02.123Z');
eq('device', env.device, 'emulator');
eq('payloadKind', env.payloadKind, 'zimiao.history');
eq('payloadVersion', env.payloadVersion, 1);
eq('payload 记录数', env.payload.records.length, 2);
eq('payload at 是 epoch 毫秒', env.payload.records[0].at, 1763000000000);

const parsed = H.parseBackup(backupText);
eq('正常备份可读', parsed.ok, true);
eq('读回记录数', parsed.records.length, 2);
eq('读回顺序保持', chars(parsed.records), '永苗');

// ---------------------------------------------------------------- R8 四档
console.log('— STD-001 备份：R8 每档不串档');

eq('不是 JSON', H.parseBackup('nope').message, '这不是备份文件（内容不是 JSON）');
eq('顶层是数组', H.parseBackup('[]').message, '这不是备份文件（顶层不是对象）');
eq('没有 magic', H.parseBackup('{}').message, '这不是备份文件');

const foreign = JSON.parse(backupText);
foreign.app = 'lian';
foreign.appName = '奁';
eq('别人家的备份', H.parseBackup(JSON.stringify(foreign)).message,
  '这是「奁」的备份，请到「奁」里恢复');

const newerEnv = JSON.parse(backupText);
newerEnv.envelope = 2;
ok('信封版本更新', H.parseBackup(JSON.stringify(newerEnv)).message.includes('信封 v2'));
ok('信封版本更新文案', H.parseBackup(JSON.stringify(newerEnv)).message.includes('本机读不了'));

const newerPayload = JSON.parse(backupText);
newerPayload.payloadVersion = 2;
ok('格式版本更新', H.parseBackup(JSON.stringify(newerPayload)).message.includes('格式 v2'));

const wrongKind = JSON.parse(backupText);
wrongKind.payloadKind = 'zimiao.other';
ok('内容格式不认识', H.parseBackup(JSON.stringify(wrongKind)).message.includes('内容格式'));
ok('内容格式不认识不导', H.parseBackup(JSON.stringify(wrongKind)).ok === false);

const noPayload = JSON.parse(backupText);
delete noPayload.payload;
eq('缺 payload', H.parseBackup(JSON.stringify(noPayload)).message,
  '备份文件不完整或已损坏（没有 payload）');

const noRecords = JSON.parse(backupText);
delete noRecords.payload.records;
eq('缺记录列表', H.parseBackup(JSON.stringify(noRecords)).message,
  '备份文件不完整或已损坏（没有记录列表）');

const badRecord = JSON.parse(backupText);
badRecord.payload.records[1] = 'not-an-object';
ok('记录不是对象', H.parseBackup(JSON.stringify(badRecord)).message.includes('第 2 条记录不是对象'));

const badAt = JSON.parse(backupText);
badAt.payload.records[0].at = 'yesterday';
ok('时间类型不对', H.parseBackup(JSON.stringify(badAt)).message.includes('时间不对'));

const fracEnv = JSON.parse(backupText);
fracEnv.envelope = 1.5;
ok('信封版本不是整数',
  H.parseBackup(JSON.stringify(fracEnv)).message.includes('信封版本号不对'));

const fracPv = JSON.parse(backupText);
fracPv.payloadVersion = 1.5;
ok('格式版本不是整数',
  H.parseBackup(JSON.stringify(fracPv)).message.includes('格式版本号不对'));

const multiChar = JSON.parse(backupText);
multiChar.payload.records[0].char = '永苗';
ok('记录不是一个汉字',
  H.parseBackup(JSON.stringify(multiChar)).message.includes('不是一个汉字'));

const extB = JSON.parse(backupText);
extB.payload.records[0].char = '𠀀';
eq('扩展 B 单字仍可读', H.parseBackup(JSON.stringify(extB)).ok, true);

const badCount = JSON.parse(backupText);
badCount.payload.records[0].count = 0;
ok('次数非法', H.parseBackup(JSON.stringify(badCount)).message.includes('次数不对'));

const emptyBackup = H.buildBackupJson([], '1.3.0', '', '2026-11-15T05:33:02.123Z',
  new H.BackupKeep());
const emptyParsed = H.parseBackup(emptyBackup);
eq('空备份可读', emptyParsed.ok, true);
eq('空备份 0 条', emptyParsed.records.length, 0);

// ---------------------------------------------------------------- R10 透传
console.log('— STD-001 备份：R10 未知字段');

const withFuture = JSON.parse(backupText);
withFuture.payload.futureField = { hello: 'world' };
withFuture.payload.records[0].note = '来自未来';
const futureParsed = H.parseBackup(JSON.stringify(withFuture));
eq('收下 payload 未知字段', futureParsed.keep.payload['futureField'].hello, 'world');
eq('收下记录未知字段', futureParsed.keep.records.get('永').note, '来自未来');

const rebuilt = H.buildBackupJson(futureParsed.records, '1.3.0', '',
  '2026-11-15T05:33:02.123Z', futureParsed.keep);
const rebuiltEnv = JSON.parse(rebuilt);
eq('再导出带回 payload 未知字段', rebuiltEnv.payload.futureField.hello, 'world');
eq('再导出带回记录未知字段', rebuiltEnv.payload.records[0].note, '来自未来');

const curKeep = new H.BackupKeep();
curKeep.payload['x'] = 'current';
const incKeep = new H.BackupKeep();
incKeep.payload['x'] = 'incoming';
incKeep.payload['y'] = 'new';
const mergedKeep = H.mergeKeep(curKeep, incKeep);
eq('同名以本机为准', mergedKeep.payload['x'], 'current');
eq('新键补进来', mergedKeep.payload['y'], 'new');

// ---------------------------------------------------------------- 本机文件
console.log('— 本机记录文件');

const fileText = H.buildHistoryFile(backupRecords, keep);
const fileParsed = H.parseHistoryFile(fileText);
eq('本机文件可读', fileParsed.records.length, 2);
eq('本机文件按最近排序', chars(fileParsed.records), '苗永');
eq('坏文件按空处理', H.parseHistoryFile('nope').records.length, 0);
eq('未来版本不猜着读', H.parseHistoryFile('{"v":2,"records":[]}').records.length, 0);
eq('内部文件里的多字记录跳过',
  H.parseHistoryFile('{"v":1,"records":[{"char":"永苗","at":1,"count":1}]}').records.length, 0);
eq('内部文件里的非整数次数跳过',
  H.parseHistoryFile('{"v":1,"records":[{"char":"永","at":1,"count":1.5}]}').records.length, 0);

const pruneKeep = new H.BackupKeep();
pruneKeep.records.set('永', { note: 'x' });
pruneKeep.records.set('苗', { note: 'y' });
const pruned = H.parseHistoryFile(H.buildHistoryFile([new H.LookupRecord('永', 1, 1)], pruneKeep));
eq('被挤掉的字的未知字段也清掉', pruned.keep.records.has('苗'), false);
eq('还在的字的未知字段保留', pruned.keep.records.get('永').note, 'x');

// ---------------------------------------------------------------- 贯标样例
console.log('— 贯标样例（docs/standards/samples）');

const selfSample = H.parseBackup(sample('example-self.json'));
eq('example-self 可读', selfSample.ok, true);
eq('example-self 2 条', selfSample.records.length, 2);
eq('example-self R10 payload 级', selfSample.keep.payload['digestTemplates'][0],
  'R10 payload 级未知字段');
eq('example-self R10 记录级', selfSample.keep.records.get('永').note, 'R10 记录级未知字段');

const selfRebuilt = JSON.parse(H.buildBackupJson(selfSample.records, '1.3.0', 'emulator',
  '2026-11-15T05:33:02.123Z', selfSample.keep));
eq('example-self 再导出 payload 级未知字段', selfRebuilt.payload.digestTemplates[0],
  'R10 payload 级未知字段');
eq('example-self 再导出记录级未知字段', selfRebuilt.payload.records[0].note, 'R10 记录级未知字段');

const emptySample = H.parseBackup(sample('empty.json'));
eq('empty 可读', emptySample.ok, true);
eq('empty 0 条', emptySample.records.length, 0);

eq('not-json 文案', H.parseBackup(sample('not-json.json')).message,
  '这不是备份文件（内容不是 JSON）');
eq('not-ours 文案', H.parseBackup(sample('not-ours.json')).message, '这不是备份文件');
eq('foreign-lian 文案', H.parseBackup(sample('foreign-lian.json')).message,
  '这是「奁」的备份，请到「奁」里恢复');
ok('newer-envelope 文案', H.parseBackup(sample('newer-envelope.json')).message.includes('信封 v2'));
ok('newer-payload 文案', H.parseBackup(sample('newer-payload.json')).message.includes('格式 v2'));
eq('broken-no-payload 文案', H.parseBackup(sample('broken-no-payload.json')).message,
  '备份文件不完整或已损坏（没有 payload）');
eq('broken-no-records 文案', H.parseBackup(sample('broken-no-records.json')).message,
  '备份文件不完整或已损坏（没有记录列表）');
ok('broken-bad-record 文案',
  H.parseBackup(sample('broken-bad-record.json')).message.includes('第 1 条记录的次数不对'));
eq('broken-top-array 文案', H.parseBackup(sample('broken-top-array.json')).message,
  '这不是备份文件（顶层不是对象）');
ok('broken-wrong-kind 文案',
  H.parseBackup(sample('broken-wrong-kind.json')).message.includes('内容格式（zimiao.other）'));

// ---------------------------------------------------------------- 汇总
console.log('');
if (failures > 0) {
  console.log(`FAILED: ${failures} 项不通过`);
  process.exitCode = 1;
} else {
  console.log('全部通过');
}
