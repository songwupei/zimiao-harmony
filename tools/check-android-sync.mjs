#!/usr/bin/env node
/**
 * 双端同步校验：版本名 + 字库/文案数据哈希。
 *
 *   node tools/check-android-sync.mjs            # 校验（Android 构建前自动跑）
 *   node tools/check-android-sync.mjs --write    # 重写 shared/data.sha256
 *   node tools/check-android-sync.mjs --release  # 发版校验：versionCode 也必须与 shared 一致
 *
 * 数据只以 rawfile 为源；Android assets 是构建时同步的副本，这里逐文件比对。
 */
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync, readdirSync, statSync, existsSync } from 'node:fs';
import { join, relative, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = dirname(dirname(fileURLToPath(import.meta.url)));
const RAW = join(ROOT, 'entry/src/main/resources/rawfile');
const ASSETS = join(ROOT, 'android/app/src/main/assets');
const MANIFEST = join(ROOT, 'shared/data.sha256');
const DATA_DIRS = ['strokes', 'lexicon', 'licenses'];
const args = new Set(process.argv.slice(2));

// all.json 是生成物：先给一个能照着做的报错，而不是只报“哈希不一致/缺文件”。
const ALL_JSON = join(RAW, 'lexicon/all.json');
if (!existsSync(ALL_JSON)) {
  console.error('✗ 缺 lexicon/all.json：先跑 node tools/prepare-lexicon.mjs（种子在 tools/data/lexicon/）');
  process.exit(1);
}
try {
  const all = JSON.parse(readFileSync(ALL_JSON, 'utf8'));
  if (all.count !== 70226 || all.chars.length !== 70226) {
    console.error(`✗ lexicon/all.json 只有 ${all.count} 条，应为 70,226；` +
      '删除后重跑 node tools/prepare-lexicon.mjs 从种子展开');
    process.exit(1);
  }
} catch (error) {
  console.error(`✗ lexicon/all.json 读取失败：${error.message}`);
  process.exit(1);
}

function sha256(file) {
  return createHash('sha256').update(readFileSync(file)).digest('hex');
}

function walk(dir, base = dir) {
  const out = [];
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) out.push(...walk(p, base));
    else out.push(relative(base, p));
  }
  return out;
}

function collect(base) {
  const map = new Map();
  for (const d of DATA_DIRS) {
    const dir = join(base, d);
    if (!existsSync(dir)) continue;
    for (const rel of walk(dir, base)) {
      map.set(rel, sha256(join(base, rel)));
    }
  }
  return map;
}

let failed = 0;
function bad(msg) {
  console.error(`✗ ${msg}`);
  failed++;
}

const version = JSON.parse(readFileSync(join(ROOT, 'shared/version.json'), 'utf8'));

// ---- 版本 ----
const appJson5 = readFileSync(join(ROOT, 'AppScope/app.json5'), 'utf8');
const hvName = /"versionName":\s*"([^"]+)"/.exec(appJson5)?.[1];
const hvCode = Number(/"versionCode":\s*(\d+)/.exec(appJson5)?.[1]);
const gradle = readFileSync(join(ROOT, 'android/app/build.gradle.kts'), 'utf8');
const avName = /versionName\s*=\s*"([^"]+)"/.exec(gradle)?.[1];
const avCode = Number(/versionCode\s*=\s*(\d+)/.exec(gradle)?.[1]);

if (hvName !== version.versionName) bad(`鸿蒙 versionName=${hvName}，shared=${version.versionName}`);
const androidVersionName = version.platforms.android.versionName || version.versionName;
if (avName !== androidVersionName) bad(`Android versionName=${avName}，期望=${androidVersionName}`);
if (args.has('--release')) {
  if (hvCode !== version.platforms.harmony.versionCode) {
    bad(`鸿蒙 versionCode=${hvCode}，shared=${version.platforms.harmony.versionCode}`);
  }
  if (avCode !== version.platforms.android.versionCode) {
    bad(`Android versionCode=${avCode}，shared=${version.platforms.android.versionCode}`);
  }
} else if (avCode !== version.platforms.android.versionCode) {
  console.warn(`! Android versionCode=${avCode}，shared 记的是 ${version.platforms.android.versionCode}（发版时用 --release 校验）`);
}

// ---- 数据 ----
const rawMap = collect(RAW);
if (args.has('--write')) {
  const lines = [...rawMap.entries()]
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([rel, hash]) => `${hash}  ${rel}`);
  writeFileSync(MANIFEST, lines.join('\n') + '\n');
  console.log(`✓ 已写入 ${relative(ROOT, MANIFEST)}，共 ${lines.length} 个文件`);
} else {
  if (!existsSync(MANIFEST)) {
    bad(`缺 ${relative(ROOT, MANIFEST)}，先跑 --write`);
  } else {
    const want = new Map();
    for (const line of readFileSync(MANIFEST, 'utf8').split('\n')) {
      const m = /^([0-9a-f]{64})  (.+)$/.exec(line.trim());
      if (m) want.set(m[2], m[1]);
    }
    for (const [rel, hash] of want) {
      if (rawMap.get(rel) !== hash) bad(`rawfile 数据变更：${rel}（确认后跑 --write）`);
    }
    const assetMap = collect(ASSETS);
    for (const [rel, hash] of want) {
      const got = assetMap.get(rel);
      if (got === undefined) bad(`Android assets 缺文件：${rel}`);
      else if (got !== hash) bad(`Android assets 未同步：${rel}`);
    }
    console.log(`✓ 数据校验：${want.size} 个文件，rawfile 与 Android assets 一致`);
  }
}

if (failed > 0) {
  console.error(`同步校验失败：${failed} 项`);
  process.exit(1);
}
console.log(`✓ 版本：鸿蒙 ${version.versionName}/${hvCode} · Android ${androidVersionName}/${avCode}`);
