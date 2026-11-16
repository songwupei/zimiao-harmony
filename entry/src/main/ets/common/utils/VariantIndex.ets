/**
 * 简繁关系索引（纯逻辑，可离线测试）。
 *
 * 数据来自 rawfile/strokes/variants-region.json：
 *   - 7,507 个规范字：3,177 个官方附件1 条目 + 4,330 个只有台湾标准形的规范字
 *   - 每条带 cnTrad / cnVariants / cnAliases / twStandard / conflict / twShared
 *
 * 地区只影响「主字形/角标」；搜索两边都认。
 */
export interface VariantForm {
  char: string;
  status: string;
  level?: string;
}

export interface VariantEntry {
  standard: string;
  level: number;
  cnTrad: VariantForm[];
  cnVariants: VariantForm[];
  cnAliases: VariantForm[];
  twStandard: VariantForm[];
  twShared: boolean;
  conflict: string;
  status: string;
}

export interface VariantChip {
  char: string;
  label: string;
}

export interface VariantView {
  input: string;
  standard: string;
  inputLabel: string;
  primary: VariantForm[];
  other: VariantForm[];
  cnTrad: VariantForm[];
  cnVariants: VariantForm[];
  cnAliases: VariantForm[];
  twStandard: VariantForm[];
  conflict: string;
  twShared: boolean;
}

export class VariantIndex {
  private byStandard: Map<string, VariantEntry> = new Map();
  /** 必须 multimap：鍾 同时对应 钟 和 锺 */
  private searchMap: Map<string, string[]> = new Map();

  constructor(entries: VariantEntry[]) {
    for (const entry of entries) {
      this.byStandard.set(entry.standard, entry);
      this.addSearch(entry.standard, entry.standard);
      for (const form of entry.cnTrad) {
        this.addSearch(form.char, entry.standard);
      }
      for (const form of entry.cnVariants) {
        this.addSearch(form.char, entry.standard);
      }
      for (const form of entry.cnAliases) {
        this.addSearch(form.char, entry.standard);
      }
      for (const form of entry.twStandard) {
        this.addSearch(form.char, entry.standard);
      }
    }
  }

  private addSearch(form: string, standard: string): void {
    if (form.length === 0) {
      return;
    }
    let list: string[] | undefined = this.searchMap.get(form);
    if (list === undefined) {
      list = [];
      this.searchMap.set(form, list);
    }
    if (list.indexOf(standard) < 0) {
      list.push(standard);
    }
  }

  /** 任何字形（规范字/繁体/异体/别名/台湾标准）能命中的规范字 */
  standardsOf(char: string): string[] {
    return this.searchMap.get(char) ?? [];
  }

  has(char: string): boolean {
    return this.searchMap.has(char);
  }

  /** 优先精确标准字；否则取第一个命中（鍾 取 钟，列表可再展示 锺） */
  entryOf(char: string): VariantEntry | undefined {
    const exact: VariantEntry | undefined = this.byStandard.get(char);
    if (exact !== undefined) {
      return exact;
    }
    const standards: string[] = this.standardsOf(char);
    for (const standard of standards) {
      const entry: VariantEntry | undefined = this.byStandard.get(standard);
      if (entry !== undefined) {
        return entry;
      }
    }
    return undefined;
  }

  /**
   * 单字在当前地区的视图。
   * cn 模式：主字形 = 附件1 繁体；other = 台湾标准。
   * tw 模式：主字形 = 台湾标准；other = 大陆繁体。
   */
  view(char: string, region: string): VariantView | undefined {
    const entry: VariantEntry | undefined = this.entryOf(char);
    if (entry === undefined) {
      return undefined;
    }
    const tw: boolean = region === 'tw';
    return {
      input: char,
      standard: entry.standard,
      inputLabel: this.labelOf(char, region),
      primary: tw ? entry.twStandard : entry.cnTrad,
      other: tw ? entry.cnTrad : entry.twStandard,
      cnTrad: entry.cnTrad,
      cnVariants: entry.cnVariants,
      cnAliases: entry.cnAliases,
      twStandard: entry.twStandard,
      conflict: entry.conflict,
      twShared: entry.twShared,
    };
  }

  /**
   * 搜索提示芯片：第一片是输入字形，后面是主字形/另一地区/异体/别名。
   * 同一字形只出现一次，标签按优先级取（主字形 > 另一地区 > 异体 > 别名）。
   */
  chips(char: string, region: string): VariantChip[] {
    const view: VariantView | undefined = this.view(char, region);
    if (view === undefined) {
      return [];
    }
    const out: VariantChip[] = [{ char: char, label: view.inputLabel }];
    const seen: Set<string> = new Set<string>();
    seen.add(char);
    const push = (forms: VariantForm[], label: string): void => {
      for (const form of forms) {
        if (!seen.has(form.char)) {
          seen.add(form.char);
          out.push({ char: form.char, label: label });
        }
      }
    };
    push(view.primary, region === 'tw' ? '正' : '繁');
    push(view.other, region === 'tw' ? '陆' : '台');
    push(view.cnVariants, '异');
    push(view.cnAliases, '常');
    return out;
  }

  familyOf(char: string, region: string): string[] {
    const out: string[] = [];
    for (const chip of this.chips(char, region)) {
      out.push(chip.char);
    }
    return out;
  }

  /** 简 / 繁 / 正 / 异 / 常 / 台 / 陆；空串表示找不到关系 */
  labelOf(char: string, region: string): string {
    const entry: VariantEntry | undefined = this.entryOf(char);
    if (entry === undefined) {
      return '';
    }
    if (entry.standard === char) {
      return '简';
    }
    const inTrad: boolean = this.hasForm(entry.cnTrad, char);
    const inTw: boolean = this.hasForm(entry.twStandard, char);
    const inVariant: boolean = this.hasForm(entry.cnVariants, char);
    const inAlias: boolean = this.hasForm(entry.cnAliases, char);
    if (region === 'tw') {
      if (inTw) {
        return '正';
      }
      if (inTrad) {
        return '陆';
      }
    } else {
      if (inTrad) {
        return '繁';
      }
      if (inTw) {
        return '台';
      }
    }
    if (inVariant) {
      return '异';
    }
    if (inAlias) {
      return '常';
    }
    return '';
  }

  private hasForm(forms: VariantForm[], char: string): boolean {
    for (const form of forms) {
      if (form.char === char) {
        return true;
      }
    }
    return false;
  }
}
