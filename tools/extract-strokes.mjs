#!/usr/bin/env node
// 笔画数据管线：hanzi-writer-data（Make Me a Hanzi 衍生）→ rawfile 分片 JSON
//
// 输出：
//   entry/src/main/resources/rawfile/strokes/index.json     字表（主 CJK 块在前，按码点升序）+ 笔画数
//   entry/src/main/resources/rawfile/strokes/b<hex>.json    分片，每 256 个码点一桶
//   entry/src/main/resources/rawfile/licenses/ARPHICPL.TXT  原样附带的许可文件
//   entry/src/main/resources/rawfile/licenses/STROKE-DATA-NOTICE.txt
//
// 用法：
//   node tools/extract-strokes.mjs                # 自动下载（有缓存则用缓存）
//   node tools/extract-strokes.mjs --source DIR   # 用已解包的 hanzi-writer-data 目录
//
// 数据坐标系：1024 × 1024，y 轴朝上（描画时要翻转）。
// 许可：Arphic Public License（可商用，需附许可文件并注明改动，见 NOTICE）。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';

const HWD_VERSION = '2.0.1';
const HWD_TGZ = `https://registry.npmjs.org/hanzi-writer-data/-/hanzi-writer-data-${HWD_VERSION}.tgz`;

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CACHE_DIR = path.join(ROOT, 'tools', '.cache');
const OUT_STROKES = path.join(ROOT, 'entry', 'src', 'main', 'resources', 'rawfile', 'strokes');
const OUT_LICENSES = path.join(ROOT, 'entry', 'src', 'main', 'resources', 'rawfile', 'licenses');
const TODAY = new Date().toISOString().slice(0, 10);

function log(msg) { console.log(`[strokes] ${msg}`); }

function resolveSourceDir() {
  const argIdx = process.argv.indexOf('--source');
  if (argIdx !== -1) {
    const dir = process.argv[argIdx + 1];
    if (!dir || !fs.existsSync(dir)) throw new Error(`--source 目录不存在：${dir}`);
    return path.resolve(dir);
  }
  const unpacked = path.join(CACHE_DIR, `hanzi-writer-data-${HWD_VERSION}`);
  if (fs.existsSync(path.join(unpacked, 'package.json'))) return unpacked;
  fs.mkdirSync(CACHE_DIR, { recursive: true });
  const tgz = path.join(CACHE_DIR, `hanzi-writer-data-${HWD_VERSION}.tgz`);
  if (!fs.existsSync(tgz)) {
    log(`下载 ${HWD_TGZ}`);
    execFileSync('curl', ['-fsSL', '-o', tgz, HWD_TGZ], { stdio: 'inherit' });
  }
  log(`解包到 ${unpacked}`);
  fs.mkdirSync(unpacked, { recursive: true });
  execFileSync('tar', ['xzf', tgz, '-C', unpacked, '--strip-components=1']);
  return unpacked;
}

// ---- SVG path 校验：本数据集只应出现 M/L/Q/C/Z（大写绝对坐标）+ 数字 ----
const ALLOWED_OPS = new Set(['M', 'L', 'Q', 'C', 'Z']);
function checkPath(d, char, idx) {
  if (!/^M[\s,]/.test(d)) throw new Error(`${char} 第 ${idx} 笔不是以 M 开头：${d.slice(0, 40)}`);
  const bad = d.replace(/[MLQCZ0-9eE+\-.,\s]/g, '');
  if (bad.length > 0) throw new Error(`${char} 第 ${idx} 笔含未知指令 "${bad}"`);
  for (const m of d.matchAll(/[A-Za-z]/g)) {
    if (!ALLOWED_OPS.has(m[0])) throw new Error(`${char} 第 ${idx} 笔含未支持指令 ${m[0]}`);
  }
}

function main() {
  const src = resolveSourceDir();
  const files = fs.readdirSync(src).filter((f) => f.endsWith('.json') && f !== 'package.json');
  log(`源目录 ${src}，共 ${files.length} 个字符文件`);

  const chars = [];
  for (const f of files) {
    const ch = f.replace(/\.json$/, '');
    if ([...ch].length !== 1) throw new Error(`非单字符文件名：${f}`);
    chars.push(ch);
  }
  // 主 CJK 块（一、丁、丂…）排前面，其余（扩展A、部首等）排后面；各自按码点升序
  const cpOf = (c) => c.codePointAt(0);
  chars.sort((a, b) => {
    const pa = cpOf(a) >= 0x4e00 && cpOf(a) <= 0x9fff ? 0 : 1;
    const pb = cpOf(b) >= 0x4e00 && cpOf(b) <= 0x9fff ? 0 : 1;
    return pa !== pb ? pa - pb : cpOf(a) - cpOf(b);
  });

  const buckets = new Map(); // base -> { chars: [], data: [] }
  const indexChars = [];
  const indexCounts = [];
  let totalStrokes = 0;
  let maxStrokeLen = 0;
  let nonBmp = 0;
  let softOutliers = 0;

  for (const ch of chars) {
    const raw = fs.readFileSync(path.join(src, `${ch}.json`), 'utf8');
    const j = JSON.parse(raw);
    if (!Array.isArray(j.strokes) || j.strokes.length === 0) throw new Error(`${ch} 无笔画`);
    if (!Array.isArray(j.medians) || j.medians.length !== j.strokes.length) {
      throw new Error(`${ch} 笔画与中线数量不一致：${j.strokes.length} vs ${j.medians?.length}`);
    }
    j.strokes.forEach((d, i) => checkPath(d, ch, i));
    for (const median of j.medians) {
      if (!Array.isArray(median) || median.length < 2) throw new Error(`${ch} 中线点不足`);
      for (const p of median) {
        if (!Array.isArray(p) || p.length !== 2) throw new Error(`${ch} 中线点格式错误`);
        // 中线是手工近似，允许略微出格；离谱的才视为数据损坏
        if (p[0] < -256 || p[0] > 1280 || p[1] < -256 || p[1] > 1280) {
          throw new Error(`${ch} 中线点严重越界：${p}`);
        }
        if (p[0] < 0 || p[0] > 1024 || p[1] < 0 || p[1] > 1024) softOutliers++;
      }
    }
    const cp = cpOf(ch);
    if (cp > 0xffff) nonBmp++;
    const base = (cp >> 6) << 6; // 64 码点一桶：单桶 ~180KB，按需加载解析不卡手
    if (!buckets.has(base)) buckets.set(base, { chars: [], data: [] });
    const bucket = buckets.get(base);
    bucket.chars.push(ch);
    bucket.data.push({ strokes: j.strokes, medians: j.medians });
    indexChars.push(ch);
    indexCounts.push(j.strokes.length);
    totalStrokes += j.strokes.length;
    maxStrokeLen = Math.max(maxStrokeLen, ...j.strokes.map((s) => s.length));
  }

  fs.mkdirSync(OUT_STROKES, { recursive: true });
  fs.mkdirSync(OUT_LICENSES, { recursive: true });

  const notice = `Derived from hanzi-writer-data ${HWD_VERSION} (Make Me a Hanzi). ` +
    `Repacked from per-character files into codepoint buckets by tools/extract-strokes.mjs on ${TODAY}. ` +
    `Arphic Public License — see ARPHICPL.TXT. Source: https://github.com/chanind/hanzi-writer-data`;

  const index = {
    meta: notice,
    generated: TODAY,
    count: indexChars.length,
    chars: indexChars,
    strokeCounts: indexCounts,
  };
  fs.writeFileSync(path.join(OUT_STROKES, 'index.json'), JSON.stringify(index));

  let shardBytes = 0;
  for (const [base, bucket] of [...buckets.entries()].sort((a, b) => a[0] - b[0])) {
    const name = `b${base.toString(16)}.json`;
    const shard = { meta: notice, base, chars: bucket.chars, data: bucket.data };
    const text = JSON.stringify(shard);
    fs.writeFileSync(path.join(OUT_STROKES, name), text);
    shardBytes += Buffer.byteLength(text);
  }

  // 许可文件原样附带（APL 第 1 条要求不得改动地保留）
  fs.copyFileSync(path.join(src, 'ARPHICPL.TXT'), path.join(OUT_LICENSES, 'ARPHICPL.TXT'));
  fs.writeFileSync(path.join(OUT_LICENSES, 'STROKE-DATA-NOTICE.txt'),
    `笔画数据来源与改动说明\n` +
    `================================\n\n` +
    `原始数据：hanzi-writer-data ${HWD_VERSION}（github.com/chanind/hanzi-writer-data，\n` +
    `衍生自 Make Me a Hanzi 项目，字形数据出自 Arphic 字体，采用 Arphic Public License）。\n\n` +
    `本应用中的改动：${TODAY}，由 tools/extract-strokes.mjs 将逐字 JSON 文件重新打包为\n` +
    `按码点分桶的分片格式（strokes/*.json），除此之外笔画路径与中线数据未做任何修改。\n\n` +
    `许可：Arphic Public License，完整文本见同目录 ARPHICPL.TXT。\n` +
    `改后的数据同样按 Arphic Public License 提供，可通过重新运行上述脚本获得。\n`);

  const indexBytes = Buffer.byteLength(fs.readFileSync(path.join(OUT_STROKES, 'index.json'), 'utf8'));
  log(`字表 ${indexChars.length} 字 / 共 ${totalStrokes} 笔 / 最长路径 ${maxStrokeLen} 字符`);
  log(`index.json ${(indexBytes / 1024).toFixed(0)}KB，分片 ${buckets.size} 个 共 ${(shardBytes / 1024 / 1024).toFixed(1)}MB`);
  log(`非 BMP 字符 ${nonBmp} 个；中线轻微出格点 ${softOutliers} 个（允许）；许可文件已写入 licenses/`);
  log('完成');
}

main();
