import { invoke } from "@tauri-apps/api/core";
import type {
  CharEntry,
  CharStrokeData,
  Filters,
  LexiconEntry,
  Manifest,
  RawDict,
  RawIndex,
  RawMeta,
  Tier,
  VariantInfo,
} from "./types";

const tierCache = new Map<Tier, Promise<CharEntry[]>>();
const shardCache = new Map<string, Promise<RawStrokeShard>>();
let traditionalPromise: Promise<{
  byChar: Map<string, TraditionalRow>;
  reverse: Map<string, string[]>;
}> | null = null;
let dictPromise: Promise<RawDict> | null = null;
let lexiconPromise: Promise<Map<string, LexiconEntry>> | null = null;
let manifestPromise: Promise<Manifest> | null = null;

function isTauri(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

async function readJson<T>(path: string): Promise<T> {
  if (isTauri()) {
    const text = await invoke<string>("read_resource", { path });
    return JSON.parse(text) as T;
  }

  // 浏览器预览：Vite 中间件把 resources/data 挂到 /dev-data。
  const response = await fetch(`/dev-data/${path.replace(/^data\//, "")}`);
  if (!response.ok) {
    throw new Error(`读不到 ${path}（HTTP ${response.status}）；先跑 npm run data`);
  }
  return (await response.json()) as T;
}

function loadDict(): Promise<RawDict> {
  dictPromise ??= readJson<RawDict>("data/dict.json");
  return dictPromise;
}

/** 去声调、去空格、小写：pinyinSearch 有的条目带空格（如 "tia n"）。 */
export function normPinyin(value: string): string {
  return (value || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/\s+/g, "")
    .toLowerCase()
    // 输入法习惯用 v 代替 ü（nv / lv），数据里的 pinyinSearch 已归一成 u。
    .replace(/v/g, "u");
}

function levelMap(dict: RawDict): Map<string, number> {
  const map = new Map<string, number>();
  if (!dict.tghz) return map;
  for (let i = 0; i < dict.chars.length; i++) {
    const level = dict.tghz.charCodeAt(i) - 48;
    if (level >= 1 && level <= 3) map.set(dict.chars[i], level);
  }
  return map;
}

async function loadTier1(): Promise<CharEntry[]> {
  const [index, meta, dict] = await Promise.all([
    readJson<RawIndex>("data/index.json"),
    readJson<RawMeta>("data/meta.json"),
    loadDict(),
  ]);
  const levels = levelMap(dict);
  return index.chars.map((ch, i) => ({
    ch,
    cp: ch.codePointAt(0) ?? 0,
    strokes: index.strokeCounts[i] ?? 0,
    pinyin: meta.pinyin[i] ?? "",
    pinyinSearch: normPinyin(meta.pinyinSearch[i] ?? ""),
    radical: meta.radicals[i] ?? "",
    radicalMain: meta.radicalMains[i] ?? "",
    level: levels.get(ch) ?? 0,
    hasStrokes: true,
    tier: 1,
  }));
}

function fromDict(src: RawDict, tier: Tier): CharEntry[] {
  return src.chars.map((ch, i) => {
    const rawLevel = src.tghz ? src.tghz.charCodeAt(i) - 48 : 0;
    return {
      ch,
      cp: ch.codePointAt(0) ?? 0,
      strokes: src.strokeCounts[i] ?? 0,
      pinyin: src.pinyin[i] ?? "",
      pinyinSearch: normPinyin(src.pinyinSearch[i] ?? ""),
      radical: src.radicals[i] ?? "",
      radicalMain: src.radicalMains[i] ?? "",
      level: rawLevel >= 1 && rawLevel <= 3 ? rawLevel : 0,
      hasStrokes: (src.hasStrokes?.[i] ?? 0) === 1,
      tier,
    };
  });
}

async function loadTierN(tier: 2 | 3): Promise<CharEntry[]> {
  const [dict, extA, extB] = await Promise.all([
    loadDict(),
    readJson<RawDict>("data/dict-ext-a.json"),
    tier === 3 ? readJson<RawDict>("data/dict-ext-b.json") : Promise.resolve(null),
  ]);

  // 三份文件的码位段不重叠；用 Map 防一手重复，同时保留基准表的顺序。
  const merged = new Map<string, CharEntry>();
  for (const src of [dict, extA, extB]) {
    if (!src) continue;
    for (const entry of fromDict(src, tier)) merged.set(entry.ch, entry);
  }
  return [...merged.values()];
}

export function loadTier(tier: Tier): Promise<CharEntry[]> {
  let pending = tierCache.get(tier);
  if (!pending) {
    pending = (tier === 1 ? loadTier1() : loadTierN(tier)).catch((error) => {
      tierCache.delete(tier);
      throw error;
    });
    tierCache.set(tier, pending);
  }
  return pending;
}

export function loadManifest(): Promise<Manifest> {
  manifestPromise ??= readJson<Manifest>("data/manifest.json");
  return manifestPromise;
}

export function loadLexicon(): Promise<Map<string, LexiconEntry>> {
  lexiconPromise ??= readJson<{
    chars: string[];
    pinyin: string[];
    glosses: string[];
    words: string[][];
  }>("data/lexicon/all.json").then((raw) => {
    const map = new Map<string, LexiconEntry>();
    for (let i = 0; i < raw.chars.length; i++) {
      map.set(raw.chars[i], {
        pinyin: raw.pinyin[i] ?? "",
        gloss: raw.glosses[i] ?? "",
        words: raw.words[i] ?? [],
      });
    }
    return map;
  });
  return lexiconPromise;
}

const HAN_RE = /\p{Script=Han}/u;

export function filterEntries(entries: CharEntry[], query: string, filters: Filters): CharEntry[] {
  let out = entries;

  if (filters.level !== null) out = out.filter((entry) => entry.level === filters.level);
  if (filters.strokes !== null) out = out.filter((entry) => entry.strokes === filters.strokes);
  if (filters.radical !== null) {
    out = out.filter((entry) => (entry.radicalMain || entry.radical) === filters.radical);
  }
  if (filters.onlyStrokes) out = out.filter((entry) => entry.hasStrokes);

  const raw = query.trim();
  if (!raw) return out;

  // 单字：精确查；数字：笔画；其余按拼音前缀/包含。
  if ([...raw].length === 1 && HAN_RE.test(raw)) {
    return out.filter((entry) => entry.ch === raw);
  }
  if (/^\d+$/.test(raw)) {
    const strokes = Number(raw);
    return out.filter((entry) => entry.strokes === strokes);
  }

  const needle = normPinyin(raw);
  if (!needle) return out;
  return out.filter(
    (entry) => entry.pinyinSearch.startsWith(needle) || entry.pinyinSearch.includes(needle),
  );
}

interface RawStrokeShard {
  base: number;
  chars: string[];
  data: CharStrokeData[];
}

/** 按码点桶懒加载笔画分片；同一个桶只读一次。 */
export function loadCharStrokes(entry: CharEntry): Promise<CharStrokeData | null> {
  if (!entry.hasStrokes) return Promise.resolve(null);

  const bucketBase = entry.cp & ~63;
  const path = `data/strokes/b${bucketBase.toString(16)}.json`;
  let pending = shardCache.get(path);
  if (!pending) {
    pending = readJson<RawStrokeShard>(path).catch((error) => {
      shardCache.delete(path);
      throw error;
    });
    shardCache.set(path, pending);
  }

  return pending.then((shard) => {
    const index = shard.chars.indexOf(entry.ch);
    return index >= 0 ? (shard.data[index] ?? null) : null;
  });
}

interface TraditionalRow {
  cn: string[];
  tw: string[];
  simplified: string[];
}

function loadTraditional() {
  traditionalPromise ??= readJson<{ chars: (string | number | string[])[][] }>(
    "data/traditional-library.json",
  ).then((raw) => {
    const byChar = new Map<string, TraditionalRow>();
    const reverse = new Map<string, string[]>();

    for (const row of raw.chars) {
      const char = row[0] as string;
      const cn = (row[1] as string[]) ?? [];
      const tw = (row[2] as string[]) ?? [];
      const simplified = [
        ...((row[5] as string[]) ?? []),
        ...((row[6] as string[]) ?? []),
      ];
      byChar.set(char, { cn, tw, simplified });
      for (const simple of simplified) {
        const list = reverse.get(simple);
        if (list) list.push(char);
        else reverse.set(simple, [char]);
      }
    }
    return { byChar, reverse };
  });
  return traditionalPromise;
}

/** 字形卡：角色标签 + 简繁/异体互链。 */
export async function variantInfoFor(char: string): Promise<VariantInfo> {
  const { byChar, reverse } = await loadTraditional();
  const self = byChar.get(char);
  const badges: string[] = [];

  if (self) {
    if (self.cn.includes("trad")) badges.push("繁体");
    if (self.cn.includes("variant")) badges.push("异体");
    if (self.cn.includes("alias")) badges.push("别名");
    if (self.tw.includes("variant")) badges.push("台湾异体");
  }

  const related = new Set<string>(self?.simplified ?? []);
  for (const traditional of reverse.get(char) ?? []) related.add(traditional);
  related.delete(char);

  return { badges, related: [...related].slice(0, 10) };
}

export interface StrokeGroup {
  strokes: number;
  items: CharEntry[];
}

export function groupByStrokes(entries: CharEntry[]): StrokeGroup[] {
  const groups = new Map<number, CharEntry[]>();
  for (const entry of entries) {
    const bucket = groups.get(entry.strokes);
    if (bucket) bucket.push(entry);
    else groups.set(entry.strokes, [entry]);
  }
  return [...groups.entries()]
    .sort((a, b) => a[0] - b[0])
    .map(([strokes, items]) => ({ strokes, items }));
}

export type GridRow =
  | { kind: "header"; strokes: number; count: number }
  | { kind: "chars"; items: CharEntry[] };
