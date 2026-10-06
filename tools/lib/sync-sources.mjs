// 把设备端 .ets 工具源码同步到 tools/.cache/*.ts，让 node 侧脚本直接跑同一份实现。
// 用法：在脚本最顶部同步调用，然后用顶层 await import 动态引入（静态 import 会先于同步执行）。
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const SRC_DIRS = [
  path.join(ROOT, 'entry/src/main/ets/common/utils'),
  path.join(ROOT, 'entry/src/main/ets/common/constants'),
];
const CACHE = path.join(ROOT, 'tools/.cache');

// .cache 是拍平的目录，源码里的相对导入（./Logger、../constants/Theme）
// 要重写成同目录的显式 .ts，node 才能解析
const IMPORT_RE = /from '(?:\.\.?\/)(?:[^']*\/)?([^'/]+)'/g;

export function syncSources(names) {
  fs.mkdirSync(CACHE, { recursive: true });
  for (const n of names) {
    const from = SRC_DIRS.map((d) => path.join(d, `${n}.ets`)).find((f) => fs.existsSync(f));
    if (from === undefined) {
      throw new Error(`同步源码失败，没找到 ${n}.ets`);
    }
    const to = path.join(CACHE, `${n}.ts`);
    const text = fs.readFileSync(from, 'utf8').replace(IMPORT_RE, (_m, base) => `from './${base}.ts'`);
    let same = false;
    try {
      same = fs.readFileSync(to, 'utf8') === text;
    } catch {
      same = false;
    }
    if (!same) {
      fs.writeFileSync(to, text);
    }
  }
}
