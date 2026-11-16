/**
 * 34,994 繁体/异体角色层（纯逻辑，可离线测试）。
 *
 * 数据来自 rawfile/strokes/traditional-library.json：
 *   - chars: 34,993 条（`〓` 在 skip 里）
 *   - 29,823 条 tw_variant_member=1（DB 的 29,824 含 `〓`）
 *   - 3,297 条无大陆规范字映射
 *   - 49 个 70,226 外字符的 supplement（拼音/笔画/部首）
 */
export interface TraditionalSupplement {
  char: string;
  codepoint: string;
  pinyin: string;
  bopomofo: string;
  strokeCount: number;
  radical: string;
  reason: string;
}

export interface TraditionalChar {
  char: string;
  cnRoles: string[];
  twRoles: string[];
  twVariantMember: boolean;
  charsets: string[];
  simplifiedCn: string[];
  simplifiedTw: string[];
  hasGloss: boolean;
}

export interface TraditionalLibrary {
  version: number;
  generated: string;
  source: string;
  count: number;
  twVariantCount: number;
  twUnmappedCount: number;
  twOnlyCount: number;
  charsets: string[];
  skip: string[];
  supplement: TraditionalSupplement[];
  chars: (string | number | string[])[][];
}

export class TraditionalIndex {
  private byChar: Map<string, TraditionalChar> = new Map();
  private supplement: Map<string, TraditionalSupplement> = new Map();
  private skip: Set<string> = new Set();
  private charsetNames: string[] = [];
  private dataCount: number = 0;
  private twVariantTotal: number = 0;

  constructor(library: TraditionalLibrary) {
    this.charsetNames = library.charsets;
    this.dataCount = library.count;
    this.twVariantTotal = library.twVariantCount;
    for (const row of library.chars) {
      const char: string = row[0] as string;
      const mask: number = row[4] as number;
      const charsets: string[] = [];
      for (let i = 0; i < this.charsetNames.length; i++) {
        if ((mask & (1 << i)) !== 0) {
          charsets.push(this.charsetNames[i]);
        }
      }
      this.byChar.set(char, {
        char: char,
        cnRoles: row[1] as string[],
        twRoles: row[2] as string[],
        twVariantMember: (row[3] as number) === 1,
        charsets: charsets,
        simplifiedCn: row[5] as string[],
        simplifiedTw: row[6] as string[],
        hasGloss: (row[7] as number) === 1,
      });
    }
    for (const item of library.supplement) {
      this.supplement.set(item.char, item);
    }
    for (const char of library.skip) {
      this.skip.add(char);
    }
  }

  get(char: string): TraditionalChar | undefined {
    return this.byChar.get(char);
  }

  has(char: string): boolean {
    return this.byChar.has(char);
  }

  isTwVariant(char: string): boolean {
    const item: TraditionalChar | undefined = this.byChar.get(char);
    return item !== undefined && item.twVariantMember;
  }

  /** 70,226 外字符的元数据；其他字返回 undefined，由 70,226 dict 提供 */
  metaOf(char: string): TraditionalSupplement | undefined {
    return this.supplement.get(char);
  }

  supplementChars(): string[] {
    const out: string[] = [];
    for (const key of this.supplement.keys()) {
      out.push(key);
    }
    return out;
  }

  isSkipped(char: string): boolean {
    return this.skip.has(char);
  }

  count(): number {
    return this.dataCount;
  }

  visibleCount(): number {
    return this.byChar.size;
  }

  twVariantCount(): number {
    return this.twVariantTotal;
  }
}
