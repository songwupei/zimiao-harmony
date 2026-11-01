#!/usr/bin/env node
// 下载 GF 0012 / GF 0011 的原始资料到 tools/.cache/，并校验 SHA-256。
//
// 这些文件只用于**离线生成** tools/data/radicals/ 里的归部数据，不进安装包、
// 不提交仓库（tools/.cache/ 已在 .gitignore 里）。GF 0012 是语文出版社的
// 扫描版规范，使用前请确认只提取事实性归部结果、不随包分发原文。
//
// 用法：
//   node tools/fetch-radical-sources.mjs
//   node tools/fetch-radical-sources.mjs --force   # 已有缓存也重新下载

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CACHE = path.join(ROOT, 'tools/.cache');
const log = (m) => console.log(`[radical-sources] ${m}`);

const SOURCES = [
  {
    name: 'GF 0012-2009 归部规范 PDF',
    url: 'https://raw.githubusercontent.com/docrealm/docs-standard-gf/main/' +
      'GF%200012-2009%20GB13000.1%E5%AD%97%E7%AC%A6%E9%9B%86%E6%B1%89%E5%AD%97%E9%83%A8%E9%A6%96%E5%BD%92%E9%83%A8%E8%A7%84%E8%8C%83.pdf',
    out: path.join(CACHE, 'gf0012/source/gf0012.pdf'),
    sha256: '3ae1063127f2e25feb5769a08d368459bc5af58f80cb590bedd692b81c0d4484',
  },
  {
    name: 'GF 0011-2009 汉字部首表 PDF（复核用）',
    url: 'https://raw.githubusercontent.com/docrealm/docs-standard-gf/main/' +
      'GF%200011-2009%20%E6%B1%89%E5%AD%97%E9%83%A8%E9%A6%96%E8%A1%A8.pdf',
    out: path.join(CACHE, 'gf0011/source/gf0011.pdf'),
    sha256: 'dffd903d6be287803db43171936190708f6eeb693bbfd9fc260a2557d96aef82',
  },
  {
    name: 'GF 0011 部首表 JSON（leonsilicon，MIT）',
    url: 'https://raw.githubusercontent.com/leonsilicon/' +
      'table-of-indexing-chinese-character-components/master/radicals.json',
    out: path.join(CACHE, 'gf0011/source/radicals.json'),
    sha256: '7b5daf46dff313bab4b1e146abf97891c36b8080b79a1bfa34a5f26d56668b88',
  },
];

function sha256(file) {
  const h = crypto.createHash('sha256');
  h.update(fs.readFileSync(file));
  return h.digest('hex');
}

function download(url, out) {
  fs.mkdirSync(path.dirname(out), { recursive: true });
  const tmp = `${out}.part`;
  log(`下载 ${url}`);
  execFileSync('curl', ['-fsSL', '--max-time', '300', '-o', tmp, url], { stdio: 'inherit' });
  fs.renameSync(tmp, out);
}

const force = process.argv.includes('--force');
let failed = 0;
for (const src of SOURCES) {
  if (fs.existsSync(src.out) && !force) {
    const got = sha256(src.out);
    if (got === src.sha256) {
      log(`${src.name}：缓存命中，校验通过`);
      continue;
    }
    log(`${src.name}：校验和不符，重新下载`);
  }
  try {
    download(src.url, src.out);
    const got = sha256(src.out);
    if (got !== src.sha256) {
      throw new Error(`SHA-256 不符：期望 ${src.sha256}，实际 ${got}`);
    }
    log(`${src.name}：下载完成，校验通过`);
  } catch (err) {
    failed++;
    log(`${src.name}：失败 —— ${err.message}`);
  }
}

if (failed > 0) {
  console.error(`[radical-sources] ${failed} 个文件失败`);
  process.exit(1);
}
log('完成。下一步：node tools/build-gf0011-groups.mjs');
