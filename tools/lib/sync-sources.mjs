// 把设备端 .ets 工具源码同步到 tools/.cache/*.ts，让 node 侧脚本直接跑同一份实现。
// 用法：在脚本最顶部同步调用，然后用顶层 await import 动态引入（静态 import 会先于同步执行）。
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const SRC = path.join(ROOT, 'entry/src/main/ets/common/utils');
const CACHE = path.join(ROOT, 'tools/.cache');

export function syncSources(names) {
  fs.mkdirSync(CACHE, { recursive: true });
  for (const n of names) {
    const from = path.join(SRC, `${n}.ets`);
    const to = path.join(CACHE, `${n}.ts`);
    const buf = fs.readFileSync(from);
    let same = false;
    try {
      same = fs.readFileSync(to).equals(buf);
    } catch {
      same = false;
    }
    if (!same) {
      fs.writeFileSync(to, buf);
    }
  }
}
