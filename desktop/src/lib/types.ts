export type Tier = 1 | 2 | 3;

/** 与 rawfile/strokes/index.json 对齐：默认档 9,574 字。 */
export interface RawIndex {
  count: number;
  chars: string[];
  strokeCounts: number[];
}

/** 与 rawfile/strokes/meta.json 对齐：默认档的拼音/部首。 */
export interface RawMeta {
  count: number;
  chars: string[];
  pinyin: string[];
  pinyinSearch: string[];
  radicals: string[];
  radicalMains: string[];
}

/** dict.json / dict-ext-a.json / dict-ext-b.json 的列式结构。 */
export interface RawDict {
  count: number;
  chars: string[];
  pinyin: string[];
  pinyinSearch: string[];
  radicals: string[];
  radicalMains: string[];
  strokeCounts: number[];
  hasStrokes?: number[];
  /** 与 chars 对齐的规范级别串：0 表外，1/2/3 对应三级。 */
  tghz?: string;
}

export interface CharEntry {
  ch: string;
  cp: number;
  strokes: number;
  pinyin: string;
  pinyinSearch: string;
  radical: string;
  radicalMain: string;
  level: number;
  hasStrokes: boolean;
  tier: Tier;
}

export interface Manifest {
  appVersion: string;
  dataVersion: string;
  schemaVersion: number;
  generatedAt: string;
  withStrokes: boolean;
  counts: Record<string, number>;
}

export interface Lesson {
  id: string;
  name: string;
  note: string;
  chars: string[];
  createdAt: string;
  updatedAt: string;
}

export type VariantGroup = "script" | "variant" | "region" | "alias";

/** 一条字形关系：对方字 + 分组 + 方向标签（简/繁/异体/正字/台湾常用…）。 */
export interface VariantRelation {
  char: string;
  group: VariantGroup;
  label: string;
}

export interface VariantInfo {
  relations: VariantRelation[];
}

export interface StrokeCanvasApi {
  play(): void;
  reset(): void;
  stepPrev(): void;
  stepNext(): void;
}

export interface StrokeState {
  drawn: number;
  current: number;
  playing: boolean;
  total: number;
}

export interface CharStrokeData {
  strokes: string[];
  medians: number[][][];
}

export interface LexiconEntry {
  pinyin: string;
  gloss: string;
  words: string[];
}

export interface Filters {
  level: number | null;
  strokes: number | null;
  radical: string | null;
  onlyStrokes: boolean;
}
