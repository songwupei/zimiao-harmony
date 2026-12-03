#!/usr/bin/env node
// 构建前确保 rawfile/lexicon/all.json 存在且是全量 70,226 条。
//
// 背景：all.json 是 gitignore 的生成物。换机/切分支时如果它缺席，打包会
// 悄悄退回旧 9,574 条（手机 1.5.1/1.5.2、桌面 1.5.3 都踩过），所以把
// 全量快照压成种子放进 git，构建脚本先跑这里；缺了就从种子展开，条数
// 不对就直接失败，不产出一个「骉没有字义」的包。
//
//   node tools/prepare-lexicon.mjs          # 幂等检查/展开
//   node tools/prepare-lexicon.mjs --status # 只看状态
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const OUT = path.join(ROOT, "entry/src/main/resources/rawfile/lexicon/all.json");
const SEED = path.join(ROOT, "tools/data/lexicon/all-70226.json.gz");
const EXPECTED = 70226;

function fail(message) {
  console.error(`✗ ${message}`);
  process.exit(1);
}

function assertFull(data, where) {
  if (data.count !== EXPECTED || data.chars.length !== EXPECTED ||
      data.glosses.length !== EXPECTED) {
    throw new Error(`${where} 不是全量字义：count=${data.count} ` +
      `chars=${data.chars?.length} glosses=${data.glosses?.length}，期望 ${EXPECTED}`);
  }
}

if (!fs.existsSync(OUT)) {
  if (!fs.existsSync(SEED)) {
    fail(`缺 ${path.relative(ROOT, OUT)}，也没有种子 ${path.relative(ROOT, SEED)}；` +
      "从 1.5.0 HAP 解出 all.json 或先提交种子");
  }
  const raw = zlib.gunzipSync(fs.readFileSync(SEED));
  const data = JSON.parse(raw.toString("utf8"));
  try {
    assertFull(data, path.relative(ROOT, SEED));
  } catch (error) {
    fail(error.message);
  }
  fs.mkdirSync(path.dirname(OUT), { recursive: true });
  fs.writeFileSync(OUT, raw);
  console.log(`✓ 已从种子展开全量字义：${data.count} 条`);
} else {
  const data = JSON.parse(fs.readFileSync(OUT, "utf8"));
  try {
    assertFull(data, path.relative(ROOT, OUT));
  } catch (error) {
    fail(`${error.message}\n  删除 ${path.relative(ROOT, OUT)} 后重跑本脚本即可从种子重建；` +
      "如果是刚改完数据，先跑 tools/lexicon-llm/production/export-full.py");
  }
  if (process.argv.includes("--status")) {
    console.log(`✓ ${path.relative(ROOT, OUT)}：${data.count} 条`);
  }
}
