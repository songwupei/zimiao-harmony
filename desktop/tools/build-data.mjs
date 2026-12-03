#!/usr/bin/env node
// 把鸿蒙工程的 rawfile 数据搬进桌面端资源目录，生成 manifest。
//
//   node tools/build-data.mjs               # 目录/字义/简繁/许可 + 353 个笔画分片（约 36MB）
//   node tools/build-data.mjs --no-strokes  # 只带目录（约 7MB；没有逐笔动画）
//
// 数据只在鸿蒙工程的 rawfile 里改，这里不维护第二份。

import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { dirname, join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const DESKTOP = resolve(HERE, "..");
const SOURCE = resolve(DESKTOP, "..");
const RAW = resolve(SOURCE, "entry/src/main/resources/rawfile");
const OUT = resolve(DESKTOP, "src-tauri/resources/data");
const VERSION = JSON.parse(readFileSync(resolve(SOURCE, "shared/version.json"), "utf8"));
const PKG = JSON.parse(readFileSync(resolve(DESKTOP, "package.json"), "utf8"));
const WITH_STROKES = !process.argv.includes("--no-strokes");

// 先确保 rawfile 里是全量 70,226 条字义；缺了会从 tools/data 的种子展开。
// 桌面 1.5.3 就是因为这里拿到旧的 9,574 条，骉才没有「简释」。
execFileSync(process.execPath, [resolve(SOURCE, "tools/prepare-lexicon.mjs")], {
  stdio: "inherit",
});

function fail(message) {
  console.error(`✗ ${message}`);
  process.exit(1);
}

function readJson(path) {
  try {
    return JSON.parse(readFileSync(path, "utf8"));
  } catch (error) {
    fail(`读不了 ${path}：${error.message}`);
  }
}

function copyDir(src, dst, filter = () => true) {
  if (!existsSync(src)) fail(`缺目录 ${src}`);
  mkdirSync(dst, { recursive: true });
  for (const entry of readdirSync(src, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      copyDir(join(src, entry.name), join(dst, entry.name), filter);
    } else if (entry.isFile() && filter(entry.name)) {
      copyFileSync(join(src, entry.name), join(dst, entry.name));
    }
  }
}

function walk(dir, base = dir) {
  const out = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory()) out.push(...walk(full, base));
    else if (entry.isFile()) out.push(relative(base, full).split(sep).join("/"));
  }
  return out;
}

function humanSize(bytes) {
  if (bytes < 1024) return `${bytes}B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)}KB`;
  return `${(bytes / 1024 / 1024).toFixed(1)}MB`;
}

if (!OUT.startsWith(DESKTOP + sep)) fail(`输出目录越界：${OUT}`);

const FILES = [
  ["strokes/index.json", "index.json"],
  ["strokes/meta.json", "meta.json"],
  ["strokes/dict.json", "dict.json"],
  ["strokes/dict-ext-a.json", "dict-ext-a.json"],
  ["strokes/dict-ext-b.json", "dict-ext-b.json"],
  ["strokes/variants.json", "variants.json"],
  ["strokes/variants-region.json", "variants-region.json"],
  ["strokes/traditional-library.json", "traditional-library.json"],
  ["lexicon/all.json", "lexicon/all.json"],
  ["lexicon/level1.json", "lexicon/level1.json"],
  ["lexicon/poem-lines.json", "lexicon/poem-lines.json"],
];

rmSync(OUT, { recursive: true, force: true });
mkdirSync(OUT, { recursive: true });

for (const [from, to] of FILES) {
  const src = join(RAW, from);
  if (!existsSync(src)) fail(`缺文件 ${src}`);
  const dst = join(OUT, to);
  mkdirSync(dirname(dst), { recursive: true });
  copyFileSync(src, dst);
}

copyDir(join(RAW, "licenses"), join(OUT, "licenses"));

// 字体许可（Android 端字体目录里的三份文本）
for (const name of ["FONT-NOTICE.txt", "OFL-LXGW.txt", "OFL-Plangothic.txt"]) {
  const src = join(SOURCE, "android/fonts", name);
  if (existsSync(src)) copyFileSync(src, join(OUT, "licenses", name));
}
if (WITH_STROKES) {
  copyDir(join(RAW, "strokes"), join(OUT, "strokes"), (name) => /^b[0-9a-f]+\.json$/i.test(name));
}

// ---- 校验 ----
const index = readJson(join(OUT, "index.json"));
const meta = readJson(join(OUT, "meta.json"));
const dict = readJson(join(OUT, "dict.json"));
const extA = readJson(join(OUT, "dict-ext-a.json"));
const extB = readJson(join(OUT, "dict-ext-b.json"));
const lexicon = readJson(join(OUT, "lexicon/all.json"));

const counts = {
  tier1: index.count,
  tier2: dict.count + extA.count,
  tier3: dict.count + extA.count + extB.count,
};

const expected = { tier1: 9574, tier2: 27506, tier3: 70226 };
for (const [key, value] of Object.entries(expected)) {
  if (counts[key] !== value) fail(`${key} 字数 ${counts[key]}，期望 ${value}`);
}

if (index.chars.length !== index.count || index.strokeCounts.length !== index.count) {
  fail("index.json 列长度不一致");
}
if (meta.chars.length !== meta.count || meta.pinyin.length !== meta.count) {
  fail("meta.json 列长度不一致");
}
if (dict.tghz && dict.tghz.length !== dict.count) {
  fail(`dict.json tghz 长度 ${dict.tghz.length} != ${dict.count}`);
}
const strokeCount = dict.hasStrokes ? dict.hasStrokes.filter(Boolean).length : 0;
if (strokeCount !== 9574) fail(`dict.json 可分笔字数 ${strokeCount}，期望 9574`);
if (lexicon.count < counts.tier1) {
  fail(`lexicon 条数 ${lexicon.count}，少于默认档 ${counts.tier1}`);
}
const lexiconChars = new Set(lexicon.chars);
const missingTier1 = index.chars.filter((char) => !lexiconChars.has(char)).length;
if (missingTier1 > 0) fail(`lexicon 缺默认档 ${missingTier1} 字`);

// ---- manifest ----
const manifest = {
  appVersion: PKG.version,
  dataVersion: VERSION.platforms?.desktop?.dataVersion ?? VERSION.dataVersion,
  schemaVersion: VERSION.schemaVersion ?? 3,
  generatedAt: new Date().toISOString(),
  withStrokes: WITH_STROKES,
  counts,
  lexiconTotal: lexicon.count,
  files: {},
};

let totalBytes = 0;
for (const rel of walk(OUT).sort()) {
  const full = join(OUT, rel);
  const body = readFileSync(full);
  totalBytes += statSync(full).size;
  manifest.files[rel] = {
    size: body.length,
    sha256: createHash("sha256").update(body).digest("hex"),
  };
}
writeFileSync(join(OUT, "manifest.json"), `${JSON.stringify(manifest, null, 2)}\n`);

console.log("✓ 字苗桌面数据已生成");
console.log(`  ${OUT}`);
console.log(`  默认 ${counts.tier1.toLocaleString()} · 扩展 ${counts.tier2.toLocaleString()} · 全量 ${counts.tier3.toLocaleString()}`);
console.log(`  schema ${manifest.schemaVersion} · data ${manifest.dataVersion} · app ${manifest.appVersion}`);
console.log(`  文件 ${Object.keys(manifest.files).length} 个 · ${humanSize(totalBytes)}`);
if (!WITH_STROKES) console.log("  笔画分片未包含（--no-strokes；详情动画不可用）");
