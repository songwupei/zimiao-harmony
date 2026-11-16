import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { LayoutMath } from '../../../common/utils/LayoutMath';
import { CharMeta, StrokeDataLoader } from '../../../common/utils/StrokeDataLoader';
import { LexiconLoader } from '../../../common/utils/LexiconLoader';
import { VariantLoader } from '../../../common/utils/VariantLoader';
import { VariantStore } from '../../../common/utils/VariantStore';
import { VariantChip, VariantForm } from '../../../common/utils/VariantIndex';
import { RegionSettings } from '../../../common/utils/RegionSettings';
import { DictSettings, DictTierState } from '../../../common/utils/DictSettings';
import { Logger } from '../../../common/utils/Logger';
import { CharRouteParam } from '../../char-detail/pages/CharDetailPage';
import { AboutRouteParam } from '../../about/pages/AboutPage';
import { SettingsRouteParam } from '../../settings/pages/SettingsPage';
import { HistoryRouteParam } from '../../history/pages/HistoryPage';

/** Grid 的懒加载数据源 */
class CharListSource implements IDataSource {
  private items: string[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): string {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const i: number = this.listeners.indexOf(listener);
    if (i >= 0) {
      this.listeners.splice(i, 1);
    }
  }

  reload(items: string[]): void {
    this.items = items;
    this.listeners.forEach((l: DataChangeListener) => l.onDataReloaded());
  }
}

/**
 * 搜索词归一化：去声调小写、v→u（便于用 "nv" 搜到 女）。
 * 与 tools/extract-meta.mjs 的 stripTone 保持一致。
 */
function normalizeSearch(s: string): string {
  return s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/v/g, 'u');
}

function isAsciiLetters(s: string): boolean {
  for (let i = 0; i < s.length; i++) {
    const c: string = s[i];
    const ok: boolean = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c === ' ';
    if (!ok) {
      return false;
    }
  }
  return s.trim().length > 0;
}

/** 批量查字最多取多少个不重复汉字（防止整段粘贴把网格撑爆） */
const BATCH_MAX: number = 100;

/** 汉字码点范围：与字库三档一致，扩展 B 是代理对 */
function isHanCodePoint(cp: number): boolean {
  return (cp >= 0x3400 && cp <= 0x4dbf) ||
    (cp >= 0x4e00 && cp <= 0x9fff) ||
    (cp >= 0xf900 && cp <= 0xfaff) ||
    (cp >= 0x20000 && cp <= 0x2a6df);
}

/**
 * 按码点拆出输入里的汉字，标点/字母/空白直接忽略。
 * **不能用 split('')**：扩展 B 的字是一个代理对，拆开就毁了。
 */
function splitHanChars(s: string): string[] {
  const out: string[] = [];
  let i: number = 0;
  while (i < s.length) {
    const cp: number = s.codePointAt(i) as number;
    if (isHanCodePoint(cp)) {
      // 代理对取两位；BMP 取一位。不用 String.fromCodePoint，ArkTS 兼容面更稳。
      out.push(cp > 0xffff ? s.substring(i, i + 2) : s[i]);
      i += cp > 0xffff ? 2 : 1;
    } else {
      i += 1;
    }
  }
  return out;
}

/** 主部首；老数据没有 radicalMain 时退回字形写法，保证旧包还能用 */
function radicalMainOf(meta: CharMeta | undefined): string {
  if (meta === undefined) {
    return '';
  }
  const main: string = meta.radicalMain;
  return main !== undefined && main.length > 0 ? main : meta.radical;
}

/**
 * 汉字列表页：搜索（汉字 / 拼音全拼）+ 筛选（部首 / 笔画数）+ 六列网格。
 */
@Component
export struct CharListPage {
  @Consume('navStack') navStack: NavPathStack;
  @State loading: boolean = true;
  @State keyword: string = '';
  /** 单字简繁提示（旧数据回退）：family[0] 是输入字形 */
  @State variantFamily: string[] = [];
  /** 1.4.0 简繁提示：带 简/繁/正/异/常/台/陆 标签 */
  @State variantChips: VariantChip[] = [];
  /** 浏览模式：browse / stroke / radical */
  @State browseMode: string = 'browse';
  @State totalCount: number = 0;
  @State shownCount: number = 0;

  /** 筛选：空串 / 0 表示不筛 */
  @State filterRadical: string = '';
  @State filterStrokes: number = 0;
  /** 规范级别：空串不筛；'1' / '2' / '3' 对应三级，'0' = 未收入 */
  @State filterTghz: string = '';
  /** 字形：空串不筛；'simp' 规范字，'trad' 繁体字 */
  @State filterVariant: string = '';
  /** 筛选面板模式：'radical' | 'stroke' | 'tghz' | 'variant' */
  @State pickerMode: string = 'radical';
  @State showPickerSheet: boolean = false;
  @State radicalKeyword: string = '';

  private allChars: string[] = [];
  private counts: number[] = [];
  /** 主部首（按字数降序）与其字数 */
  @State radicalList: string[] = [];
  private radicalCounts: Map<string, number> = new Map();
  /** 主部首 → 展示标签，如 水（氵）、手（扌） */
  private mainLabels: Map<string, string> = new Map();
  /** 每个笔画数各有多少字（筛选面板里显示） */
  private strokeCountMap: Map<number, number> = new Map();
  /** 规范级别各有多少字（'0'–'3'） */
  private tghzCounts: Map<string, number> = new Map();
  /** 字形各有多少字（'simp' / 'trad'） */
  private variantCounts: Map<string, number> = new Map();
  /** 必须是 @State：加载完成晚于首帧，普通成员不会触发这一行的重算 */
  @State strokeChoices: number[] = [];
  /** 批量查字：去重后的输入顺序；set 给 matchesKeyword 做 O(1) 判断 */
  private batchOrder: string[] = [];
  private batchSet: Set<string> = new Set<string>();
  private batchUniqueCount: number = 0;
  /**
   * 必须是 @State：batchSet 是普通成员，改它不会触发 build 重算；
   * 筛选栏的显隐和批量结果提示都读这个标志。
   */
  @State batchMode: boolean = false;
  @State batchTruncated: boolean = false;
  @State batchInfo: string = '';
  @State batchMissing: string[] = [];
  private source: CharListSource = new CharListSource();
  /** 深浅模式切换时重建（颜色 getter 重新求值） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;
  @StorageProp('variantRegionTick') @Watch('onRegionChanged') variantRegionTick: number = 0;
  @State themeVersion: number = 0;
  /** 窗口够不够宽屏 —— Breakpoints 从 mediaquery 广播过来（判据见 AppConstants.BP_WIDE_VP） */
  @StorageProp('layoutWide') layoutWide: boolean = false;
  /** 字库范围变化（设置页开关）→ 重建可见字表 */
  @StorageProp('dictTierTick') @Watch('onTierChanged') dictTierTick: number = 0;
  /**
   * 本页盒子自己的实测宽度（vp），0 = 还没量到。
   * **必须量自己**：Split 分栏后这个列表在导航栏里只有 ~256vp，而窗口是 1440 ——
   * 用窗口宽度算列数会得到一个和实际渲染宽完全无关的结果。
   */
  @State boxW: number = 0;

  /** 字帖可用宽度（盒子宽 − 左右内边距）；没量到就是 0，各算式各自兜底 */
  private listAvail(): number {
    return this.boxW > 0 ? Math.max(0, this.boxW - 2 * AppConstants.LIST_PADDING) : 0;
  }

  /** 字帖整块宽度：宽屏上不铺满，居中留白（没量到时先占满） */
  private listW(): Length {
    if (this.boxW <= 0) {
      return '100%';
    }
    return Math.floor(LayoutMath.listWidth(this.listAvail()));
  }

  private onThemeChanged(): void {
    this.themeVersion++;
  }

  private onRegionChanged(): void {
    this.applyFilter();
  }

  /** 滚动时收起导航栏「字苗」；回顶或上滑恢复 */
  private onListScroll(yOffset: number): void {
    if (yOffset > 1) {
      if (!(AppStorage.get<boolean>('listTitleCollapsed') ?? false)) {
        AppStorage.setOrCreate('listTitleCollapsed', true);
      }
    } else if (yOffset < -1) {
      if (AppStorage.get<boolean>('listTitleCollapsed') ?? false) {
        AppStorage.setOrCreate('listTitleCollapsed', false);
      }
    }
  }

  private onListReachStart(): void {
    AppStorage.setOrCreate('listTitleCollapsed', false);
  }

  private switchMode(mode: string): void {
    if (this.browseMode === mode) {
      return;
    }
    this.browseMode = mode;
    if (mode === 'browse') {
      this.filterRadical = '';
      this.filterStrokes = 0;
    } else if (mode === 'stroke') {
      this.filterRadical = '';
      if (this.filterStrokes === 0 && this.strokeChoices.length > 0) {
        this.filterStrokes = this.strokeChoices[0];
      }
    } else {
      this.filterStrokes = 0;
      if (this.filterRadical.length === 0 && this.radicalList.length > 0) {
        this.filterRadical = this.radicalList[0];
      }
    }
    this.applyFilter();
  }

  aboutToAppear(): void {
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      Logger.error('拿不到 HostContext，字表无法加载');
      this.loading = false;
      return;
    }
    // 字义数据在列表页就预读（约 400KB），详情页打开时不再闪一下分段条。
    // 读不到静默降级：一级字少一个「字义」分段，其余功能不受影响。
    LexiconLoader.get().ensureLoaded(ctx).catch((err: Error) => {
      Logger.warn(`字义数据预加载失败：${err.message}`);
    });
    const loader: StrokeDataLoader = StrokeDataLoader.get();
    const tiers: DictTierState = DictSettings.read(ctx);
    // 简繁数据与字表互不依赖；先读它，保证首次 applyFilter 就能用上搜索互通
    VariantLoader.get().ensureLoaded(ctx)
      .then(() => VariantStore.get().ensureLoaded(ctx))
      .then(() => loader.ensureIndex(ctx))
      .then(() => loader.applyTiers(ctx, tiers.tier1, tiers.tier2))
      .then(() => {
        this.reloadVisible();
        this.loading = false;
      })
      .catch((err: Error) => {
        Logger.error(`字表加载失败：${err.message}`);
        this.loading = false;
      });
  }

  /** 从加载器取当前级别的可见字表，重算筛选与网格 */
  private reloadVisible(): void {
    const loader: StrokeDataLoader = StrokeDataLoader.get();
    this.allChars = loader.getCharList();
    this.counts = loader.getStrokeCounts();
    const store: VariantStore = VariantStore.get();
    if (store.hasNewData()) {
      const trad = store.getTraditional();
      if (trad !== undefined) {
        const supplement: string[] = trad.supplementChars();
        for (const ch of supplement) {
          if (this.allChars.indexOf(ch) < 0) {
            this.allChars.push(ch);
            const meta = trad.metaOf(ch);
            this.counts.push(meta === undefined ? 0 : meta.strokeCount);
          }
        }
      }
    }
    this.totalCount = this.allChars.length;
    this.applyFilter();
  }

  /** 70,226 之外的 49 个繁体字用 supplement 元数据兜底 */
  private metaOf(ch: string): CharMeta | undefined {
    const meta: CharMeta | undefined = StrokeDataLoader.get().getMeta(ch);
    if (meta !== undefined) {
      return meta;
    }
    const store: VariantStore = VariantStore.get();
    if (!store.hasNewData()) {
      return undefined;
    }
    const trad = store.getTraditional();
    if (trad === undefined) {
      return undefined;
    }
    const s = trad.metaOf(ch);
    if (s === undefined) {
      return undefined;
    }
    return {
      pinyin: s.pinyin,
      pinyinSearch: s.pinyin.toLowerCase(),
      radical: s.radical,
      radicalMain: s.radical,
      radicalStandard: false,
    };
  }

  /** 设置页切换字库范围后重建（加载期间先不动，启动流程会取最新表） */
  private onTierChanged(): void {
    if (this.loading) {
      return;
    }
    this.reloadVisible();
  }

  /**
   * 单字搜索的简繁互通范围（国 ↔ 國）。拼音、多字、空关键字不扩。
   * 返回空集表示按原来的字面/拼音规则匹配。
   */
  private searchFamily(kwRaw: string, han: string[], byPinyin: boolean): Set<string> {
    const family: Set<string> = new Set<string>();
    if (byPinyin || kwRaw.length === 0 || han.length !== 1) {
      return family;
    }
    const store: VariantStore = VariantStore.get();
    if (store.hasNewData()) {
      const index = store.getIndex();
      if (index !== undefined) {
        const list: string[] = index.familyOf(han[0], RegionSettings.cachedRegion());
        for (const ch of list) {
          family.add(ch);
        }
        return family;
      }
    }
    const list: string[] = VariantLoader.get().family(han[0]);
    for (const ch of list) {
      family.add(ch);
    }
    return family;
  }

  /** 关键字是否命中（与 applyFilter 一致的口径） */
  private matchesKeyword(ch: string, kwRaw: string, py: string, byPinyin: boolean,
    family: Set<string>): boolean {
    if (kwRaw.length === 0) {
      return true;
    }
    // 批量查字：只认输入里出现过的字，按字面命中
    if (this.batchSet.size > 0) {
      return this.batchSet.has(ch);
    }
    if (byPinyin) {
      const meta: CharMeta | undefined = StrokeDataLoader.get().getMeta(ch);
      const search: string = meta === undefined ? '' : meta.pinyinSearch;
      for (const reading of search.split(' ')) {
        if (reading.length > 0 && reading.indexOf(py) >= 0) {
          return true;
        }
      }
      return false;
    }
    // 单字查字：规范字与繁体形互通（「国」也能搜到「國」）
    if (family.size > 0) {
      return family.has(ch);
    }
    return ch.indexOf(kwRaw) >= 0;
  }

  private isBatchMode(): boolean {
    return this.batchMode;
  }

  /** 输入 ≥2 个汉字时进入批量模式：去重、保序、封顶 */
  private enterBatch(han: string[]): void {
    const seen: Set<string> = new Set<string>();
    const order: string[] = [];
    for (const ch of han) {
      if (!seen.has(ch)) {
        seen.add(ch);
        order.push(ch);
      }
    }
    this.batchUniqueCount = order.length;
    this.batchTruncated = order.length > BATCH_MAX;
    this.batchOrder = order.slice(0, BATCH_MAX);
    this.batchSet = new Set<string>(this.batchOrder);
    this.batchMode = true;
    this.batchMissing = [];
    this.batchInfo = '';
  }

  private leaveBatch(): void {
    this.batchOrder = [];
    this.batchSet = new Set<string>();
    this.batchUniqueCount = 0;
    this.batchMode = false;
    this.batchTruncated = false;
    this.batchMissing = [];
    this.batchInfo = '';
  }

  private updateBatchInfo(inputCount: number, found: number, missing: string[]): void {
    const parts: string[] = [`输入 ${inputCount} 字`, `找到 ${found} 字`];
    if (this.batchUniqueCount < inputCount) {
      parts.push(`重复 ${inputCount - this.batchUniqueCount} 字已合并`);
    }
    if (missing.length > 0) {
      parts.push(`未收录 ${missing.length} 字`);
    }
    if (this.batchTruncated) {
      parts.push(`只取前 ${BATCH_MAX} 个`);
    }
    this.batchInfo = parts.join(' · ');
  }

  /**
   * 联动重算两个选择器的候选与计数（faceted）：
   * 部首面板受当前“笔画筛选”约束，笔画面板受当前“部首筛选”约束，两者都受搜索词约束。
   * 面板里只出现真正能筛出字的选项，不会选出空结果。
   */
  private refreshFacets(): void {
    const kwRaw: string = this.keyword.trim();
    const py: string = normalizeSearch(kwRaw);
    const byPinyin: boolean = isAsciiLetters(kwRaw);
    const han: string[] = splitHanChars(kwRaw);
    const family: Set<string> = this.searchFamily(kwRaw, han, byPinyin);
    const loader: StrokeDataLoader = StrokeDataLoader.get();

    const radicalCounter: Map<string, number> = new Map();
    const formCounter: Map<string, Map<string, number>> = new Map();
    const strokeCounter: Map<number, number> = new Map();
    const tghzCounter: Map<string, number> = new Map();
    const variantCounter: Map<string, number> = new Map();
    let maxStrokes: number = 0;

    for (let i = 0; i < this.allChars.length; i++) {
      const ch: string = this.allChars[i];
      if (!this.matchesKeyword(ch, kwRaw, py, byPinyin, family)) {
        continue;
      }
      const meta: CharMeta | undefined = this.metaOf(ch);
      const main: string = radicalMainOf(meta);
      const form: string = meta === undefined ? '' : meta.radical;
      const strokes: number = this.counts[i];
      const level: string = `${loader.getTghzLevel(ch)}`;
      const roles: string[] = this.variantRoles(ch);

      // 四组条件各自算 facet：每个面板只受另外三个面板约束
      const passStroke: boolean = this.filterStrokes === 0 || strokes === this.filterStrokes;
      const passRadical: boolean = this.filterRadical.length === 0 || main === this.filterRadical;
      const passTghz: boolean = this.filterTghz.length === 0 || level === this.filterTghz;
      const passVariant: boolean = this.filterVariant.length === 0 || roles.indexOf(this.filterVariant) >= 0;

      if (passStroke && passTghz && passVariant) {
        if (main.length > 0) {
          radicalCounter.set(main, (radicalCounter.get(main) ?? 0) + 1);
          const forms: Map<string, number> = formCounter.get(main) ?? new Map<string, number>();
          if (form.length > 0) {
            forms.set(form, (forms.get(form) ?? 0) + 1);
          }
          formCounter.set(main, forms);
        }
      }
      if (passRadical && passTghz && passVariant) {
        strokeCounter.set(strokes, (strokeCounter.get(strokes) ?? 0) + 1);
        if (strokes > maxStrokes) {
          maxStrokes = strokes;
        }
      }
      if (passRadical && passStroke && passVariant) {
        tghzCounter.set(level, (tghzCounter.get(level) ?? 0) + 1);
      }
      if (passRadical && passStroke && passTghz) {
        for (const role of roles) {
          variantCounter.set(role, (variantCounter.get(role) ?? 0) + 1);
        }
      }
    }

    const radicals: string[] = [];
    radicalCounter.forEach((count: number, main: string) => {
      radicals.push(main);
    });
    radicals.sort((a: string, b: string) => {
      const d: number = (radicalCounter.get(b) ?? 0) - (radicalCounter.get(a) ?? 0);
      return d !== 0 ? d : (a.codePointAt(0) ?? 0) - (b.codePointAt(0) ?? 0);
    });
    this.radicalList = radicals;
    this.radicalCounts = radicalCounter;

    // 每个主部首挑一个出现最多的字形做标签：水（氵）、手（扌）
    const labels: Map<string, string> = new Map();
    radicals.forEach((main: string) => {
      const forms: Map<string, number> | undefined = formCounter.get(main);
      let best: string = '';
      let bestCount: number = 0;
      if (forms !== undefined) {
        forms.forEach((count: number, form: string) => {
          if (count > bestCount) {
            best = form;
            bestCount = count;
          }
        });
      }
      // 阝 也写出来：邑（阝）/ 阜（阝），用户一眼能对上「右耳/左耳」
      labels.set(main, best.length > 0 && best !== main ? `${main}（${best}）` : main);
    });
    this.mainLabels = labels;

    const choices: number[] = [];
    for (let n = 1; n <= maxStrokes; n++) {
      if ((strokeCounter.get(n) ?? 0) > 0) {
        choices.push(n);
      }
    }
    this.strokeCountMap = strokeCounter;
    this.strokeChoices = choices;
    this.tghzCounts = tghzCounter;
    this.variantCounts = variantCounter;
  }

  private hasFilter(): boolean {
    return this.keyword.trim().length > 0 || this.filterRadical.length > 0 ||
      this.filterStrokes > 0 || this.filterTghz.length > 0 || this.filterVariant.length > 0;
  }

  /** 底栏左边的计数：批量结果和筛选后说「找到」，否则说总字数 */
  private footerCountText(): string {
    if (this.isBatchMode() || this.hasFilter()) {
      return `找到 ${this.shownCount} 字`;
    }
    return `共 ${this.totalCount} 字`;
  }

  private applyFilter(): void {
    const kwRaw: string = this.keyword.trim();
    const han: string[] = splitHanChars(kwRaw);
    const batch: boolean = han.length >= 2;
    const loader: StrokeDataLoader = StrokeDataLoader.get();
    // 单字简繁提示：只在非批量、非拼音、确实有对字形时出现
    this.variantFamily = [];
    this.variantChips = [];
    if (!batch && !isAsciiLetters(kwRaw) && han.length === 1) {
      const store: VariantStore = VariantStore.get();
      if (store.hasNewData()) {
        const index = store.getIndex();
        if (index !== undefined) {
          this.variantChips = index.chips(han[0], RegionSettings.cachedRegion());
        }
      } else {
        const family: string[] = VariantLoader.get().family(han[0]);
        if (family.length > 1) {
          this.variantFamily = family;
        }
      }
    }

    if (batch) {
      this.enterBatch(han);
      // 批量查字是精确查字：不叠加上一次的部首/笔画/规范/字形筛选，
      // 否则用户粘贴一串字后会被旧条件悄悄吃掉一部分。
      this.filterRadical = '';
      this.filterStrokes = 0;
      this.filterTghz = '';
      this.filterVariant = '';
      const list: string[] = [];
      const missing: string[] = [];
      for (const ch of this.batchOrder) {
        const meta: CharMeta | undefined = loader.getMeta(ch);
        // 扩展包关掉后元数据还留在内存里（不再重复读盘），但当前级别的批量
        // 查字不能把它当成已收录：字来自扩展 A/B 且高于当前 tier 时算未收录。
        if (loader.getCharTier(ch) > loader.getTier()) {
          missing.push(ch);
          continue;
        }
        if (meta === undefined && !loader.hasStrokeData(ch)) {
          // 基本区字即使当前 tier 0 不在可见表里，也允许查
          missing.push(ch);
          continue;
        }
        list.push(ch);
      }
      this.batchMissing = missing;
      this.shownCount = list.length;
      this.updateBatchInfo(han.length, list.length, missing);
      this.source.reload(list);
      return;
    }

    this.leaveBatch();
    const py: string = normalizeSearch(kwRaw);
    const byPinyin: boolean = isAsciiLetters(kwRaw);
    const family: Set<string> = this.searchFamily(kwRaw, han, byPinyin);

    // 先联动重算选择器，再筛列表
    this.refreshFacets();

    let list: string[] = [];
    for (let i = 0; i < this.allChars.length; i++) {
      const ch: string = this.allChars[i];
      if (this.filterRadical.length > 0) {
        const meta: CharMeta | undefined = this.metaOf(ch);
        if (radicalMainOf(meta) !== this.filterRadical) {
          continue;
        }
      }
      if (this.filterStrokes > 0 && this.counts[i] !== this.filterStrokes) {
        continue;
      }
      if (this.filterTghz.length > 0 && `${loader.getTghzLevel(ch)}` !== this.filterTghz) {
        continue;
      }
      if (this.filterVariant.length > 0 && !this.matchesVariant(ch, this.filterVariant)) {
        continue;
      }
      if (!this.matchesKeyword(ch, kwRaw, py, byPinyin, family)) {
        continue;
      }
      list.push(ch);
    }
    // 单字简繁互通时把用户实际输入的那个字形排在最前：
    // 搜「國」时「國」在「国」前面，搜「国」同理。
    if (!byPinyin && han.length === 1 && list.length > 1) {
      const exact: string[] = [];
      const others: string[] = [];
      for (const ch of list) {
        if (ch === kwRaw) {
          exact.push(ch);
        } else {
          others.push(ch);
        }
      }
      if (exact.length > 0) {
        list = exact.concat(others);
      }
    }
    this.shownCount = list.length;
    this.source.reload(list);
  }

  private clearFilters(): void {
    this.keyword = '';
    this.filterRadical = '';
    this.filterStrokes = 0;
    this.filterTghz = '';
    this.filterVariant = '';
    this.applyFilter();
  }

  /** 筛选面板里规范级别的四个固定选项 */
  private tghzOptions(): string[] {
    return ['1', '2', '3', '0'];
  }

  /** 字形筛选：规范字 / 繁体字 / 异体 / 台湾异体 */
  private variantOptions(): string[] {
    return ['simp', 'trad', 'variant', 'tw'];
  }

  private variantName(key: string): string {
    if (key === 'trad') {
      return '繁体字';
    }
    if (key === 'variant') {
      return '异体';
    }
    if (key === 'tw') {
      return '台湾异体';
    }
    return '规范字';
  }

  private hasForm(forms: VariantForm[], ch: string): boolean {
    for (const form of forms) {
      if (form.char === ch) {
        return true;
      }
    }
    return false;
  }

  /** 当前地区下这个字的字形角色，可多个（如 眾 同时是异体/台湾异体） */
  private variantRoles(ch: string): string[] {
    const out: string[] = [];
    const store: VariantStore = VariantStore.get();
    if (store.hasNewData()) {
      const index = store.getIndex();
      const trad = store.getTraditional();
      const region: string = RegionSettings.cachedRegion();
      if (index !== undefined) {
        const view = index.view(ch, region);
        if (view !== undefined) {
          if (this.hasForm(view.primary, ch)) {
            out.push('trad');
          } else if (ch !== view.standard && this.hasForm(view.other, ch)) {
            out.push('other');
          }
          if (this.hasForm(view.cnVariants, ch)) {
            out.push('variant');
          }
          if (ch === view.standard) {
            out.push('simp');
          }
        }
      }
      if (trad !== undefined && trad.isTwVariant(ch)) {
        out.push('tw');
      }
    } else {
      out.push(VariantLoader.get().isTraditionalOnly(ch) ? 'trad' : 'simp');
    }
    if (out.length === 0) {
      out.push('simp');
    }
    return out;
  }

  private matchesVariant(ch: string, key: string): boolean {
    if (key.length === 0) {
      return true;
    }
    return this.variantRoles(ch).indexOf(key) >= 0;
  }

  private badgeText(ch: string): string {
    const roles: string[] = this.variantRoles(ch);
    const region: string = RegionSettings.cachedRegion();
    if (roles.indexOf('trad') >= 0) {
      return region === 'tw' ? '正' : '繁';
    }
    if (roles.indexOf('other') >= 0) {
      return region === 'tw' ? '陆' : '台';
    }
    if (roles.indexOf('variant') >= 0) {
      return '异';
    }
    return '';
  }

  private tghzName(key: string): string {
    if (key === '1') {
      return '一级（常用）';
    }
    if (key === '2') {
      return '二级（通用）';
    }
    if (key === '3') {
      return '三级（较生僻）';
    }
    return '未收入';
  }

  /** 主部首的完整标签：水（氵）；没有附形时就是主部首本身 */
  private radicalLabel(main: string): string {
    return this.mainLabels.get(main) ?? main;
  }

  /** 标签里的字形部分（氵），给筛选面板的小字用 */
  private radicalForm(main: string): string {
    const label: string = this.radicalLabel(main);
    const open: number = label.indexOf('（');
    if (open < 0 || !label.endsWith('）')) {
      return '';
    }
    return label.substring(open + 1, label.length - 1);
  }

  private tghzShortName(key: string): string {
    if (key === '1') {
      return '一级';
    }
    if (key === '2') {
      return '二级';
    }
    if (key === '3') {
      return '三级';
    }
    return '未收入';
  }

  private variantInputLabel(): string {
    return VariantLoader.get().isTraditionalOnly(this.variantFamily[0]) ? '繁' : '简';
  }

  private variantCounterLabel(): string {
    return VariantLoader.get().isTraditionalOnly(this.variantFamily[0]) ? '简' : '繁';
  }

  @Builder
  modeTab(label: string, mode: string) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.browseMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.browseMode === mode ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(32)
      .lineHeight(32)
      .layoutWeight(1)
      .backgroundColor(this.browseMode === mode ? AppConstants.COLOR_INK : Color.Transparent)
      .borderRadius(8)
      .onClick(() => {
        this.switchMode(mode);
      })
  }

  @Builder
  modeTabs() {
    Row() {
      this.modeTab('浏览', 'browse')
      this.modeTab('笔画', 'stroke')
      this.modeTab('部首', 'radical')
    }
    .width('100%')
    .constraintSize({ maxWidth: this.listW() })
    .padding(3)
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .borderRadius(10)
    .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
    .margin({ bottom: 8 })
  }

  @Builder
  strokeRail() {
    Scroll() {
      Row() {
        ForEach(this.strokeChoices, (n: number) => {
          Row() {
            Text(`${n} 画`)
              .fontSize(13)
              .fontColor(this.filterStrokes === n ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_PRIMARY)
            Text(`${this.strokeCountMap.get(n) ?? 0}`)
              .fontSize(10)
              .fontColor(this.filterStrokes === n ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_SECONDARY)
              .margin({ left: 4 })
          }
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .margin({ right: 8 })
          .backgroundColor(this.filterStrokes === n ? AppConstants.COLOR_INK : AppConstants.COLOR_CARD_BG)
          .borderRadius(8)
          .border({
            width: 1,
            color: this.filterStrokes === n ? AppConstants.COLOR_INK : AppConstants.COLOR_HAIRLINE
          })
          .onClick(() => {
            this.filterStrokes = n;
            this.applyFilter();
          })
        }, (n: number) => `${n}`)
      }
      .padding({ right: 12 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .constraintSize({ maxWidth: this.listW() })
    .margin({ bottom: 8 })
  }

  @Builder
  radicalRail() {
    Scroll() {
      Row() {
        ForEach(this.radicalList, (main: string) => {
          Row() {
            Text(this.radicalLabel(main))
              .fontSize(13)
              .fontColor(this.filterRadical === main ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_PRIMARY)
            Text(`${this.radicalCounts.get(main) ?? 0}`)
              .fontSize(10)
              .fontColor(this.filterRadical === main ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_SECONDARY)
              .margin({ left: 4 })
          }
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .margin({ right: 8 })
          .backgroundColor(this.filterRadical === main ? AppConstants.COLOR_INK : AppConstants.COLOR_CARD_BG)
          .borderRadius(8)
          .border({
            width: 1,
            color: this.filterRadical === main ? AppConstants.COLOR_INK : AppConstants.COLOR_HAIRLINE
          })
          .onClick(() => {
            this.filterRadical = main;
            this.applyFilter();
          })
        }, (main: string) => main)
      }
      .padding({ right: 12 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .constraintSize({ maxWidth: this.listW() })
    .margin({ bottom: 8 })
  }

  @Builder
  variantChip(ch: string, label: string, clickable: boolean) {
    Row() {
      Text(label)
        .fontSize(9)
        .fontColor(clickable ? AppConstants.COLOR_VERMILION : AppConstants.COLOR_TEXT_SECONDARY)
        .margin({ right: 3 })
      Text(ch)
        .fontSize(18)
        .fontColor(clickable ? AppConstants.COLOR_VERMILION : AppConstants.COLOR_TEXT_PRIMARY)
    }
    .padding({ left: 7, right: 7, top: 2, bottom: 2 })
    .borderRadius(6)
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .border({
      width: 1,
      color: clickable ? AppConstants.COLOR_VERMILION : AppConstants.COLOR_HAIRLINE
    })
    .margin({ right: 6 })
    .onClick(() => {
      if (clickable) {
        this.openDetail(ch);
      }
    })
  }

  /**
   * 单字简繁提示：输入「国」时在搜索框下摆出「简 国 ⇄ 繁 國」，
   * 点对字形直接进详情。数据来自 VariantLoader，不新增加载。
   */
  @Builder
  variantHint() {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
      Text('简繁')
        .fontSize(11)
        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        .margin({ right: 6 })

      if (this.variantChips.length > 1) {
        this.variantChip(this.variantChips[0].char, this.variantChips[0].label, false)
        Text('⇄')
          .fontSize(12)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .margin({ right: 6 })
        ForEach(this.variantChips.slice(1), (chip: VariantChip) => {
          this.variantChip(chip.char, chip.label, true)
        }, (chip: VariantChip) => chip.char)
      } else {
        this.variantChip(this.variantFamily[0], this.variantInputLabel(), false)
        Text('⇄')
          .fontSize(12)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .margin({ right: 6 })
        ForEach(this.variantFamily.slice(1), (ch: string) => {
          this.variantChip(ch, this.variantCounterLabel(), true)
        }, (ch: string) => ch)
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: this.listW() })
    .padding({ left: 2, right: 2, bottom: 6 })
  }

  build() {
    Column() {
      // 搜索：一条写下划线的“书写行”，不是胶囊搜索框
      TextInput({ placeholder: '查字 / 拼音 / 多个汉字（如 兔子）', text: this.keyword })
        .width('100%')
        .constraintSize({ maxWidth: this.listW() })
        .height(46)
        .backgroundColor(Color.Transparent)
        .borderRadius(0)
        .padding({ left: 2, right: 2 })
        .margin({ top: 6, bottom: 2 })
        .onChange((value: string) => {
          this.keyword = value;
          this.applyFilter();
        })
        .cancelButton({ style: CancelButtonStyle.INPUT })
        .border({ width: { bottom: 1.5 }, color: AppConstants.COLOR_HAIRLINE })

      if (!this.isBatchMode() && (this.variantChips.length > 1 || this.variantFamily.length > 1)) {
        this.variantHint()
      }

      if (!this.isBatchMode()) {
        this.modeTabs()
        if (this.browseMode === 'stroke') {
          this.strokeRail()
        } else if (this.browseMode === 'radical') {
          this.radicalRail()
        }
      }

      if (!this.isBatchMode()) {
      // 筛选条：部首 + 笔画数（横向滚动）
      Scroll() {
        Row() {
          if (this.browseMode === 'browse') {
          Text(this.filterRadical.length > 0 ? `部首 ${this.radicalLabel(this.filterRadical)}` : '部首 ▾')
            .fontSize(13)
            .fontColor(this.filterRadical.length > 0 ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_PRIMARY)
            .backgroundColor(this.filterRadical.length > 0 ? AppConstants.COLOR_INK : AppConstants.COLOR_CARD_BG)
            .border({ width: 1, color: this.filterRadical.length > 0 ? AppConstants.COLOR_INK : AppConstants.COLOR_HAIRLINE })
            .borderRadius(8)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .flexShrink(0)
            .margin({ right: 8 })
            .onClick(() => {
              this.radicalKeyword = '';
              this.pickerMode = 'radical';
              this.showPickerSheet = true;
            })

          // 笔画：和部首一样的入口，点开在面板里选
          Text(this.filterStrokes > 0 ? `笔画 ${this.filterStrokes}` : '笔画 ▾')
            .fontSize(13)
            .fontColor(this.filterStrokes > 0 ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_PRIMARY)
            .backgroundColor(this.filterStrokes > 0 ? AppConstants.COLOR_INK : AppConstants.COLOR_CARD_BG)
            .border({ width: 1, color: this.filterStrokes > 0 ? AppConstants.COLOR_INK : AppConstants.COLOR_HAIRLINE })
            .borderRadius(8)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .flexShrink(0)
            .margin({ right: 8 })
            .onClick(() => {
              this.pickerMode = 'stroke';
              this.showPickerSheet = true;
            })
          }

          // 规范级别：一级/二级/三级/未收入
          Text(this.filterTghz.length > 0 ? `规范 ${this.tghzShortName(this.filterTghz)}` : '规范级别 ▾')
            .fontSize(13)
            .fontColor(this.filterTghz.length > 0 ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_PRIMARY)
            .backgroundColor(this.filterTghz.length > 0 ? AppConstants.COLOR_INK : AppConstants.COLOR_CARD_BG)
            .border({ width: 1, color: this.filterTghz.length > 0 ? AppConstants.COLOR_INK : AppConstants.COLOR_HAIRLINE })
            .borderRadius(8)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .flexShrink(0)
            .margin({ right: 8 })
            .onClick(() => {
              this.pickerMode = 'tghz';
              this.showPickerSheet = true;
            })

          // 字形：规范字 / 繁体字
          Text(this.filterVariant.length > 0 ? `字形 ${this.variantName(this.filterVariant)}` : '字形 ▾')
            .fontSize(13)
            .fontColor(this.filterVariant.length > 0 ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_PRIMARY)
            .backgroundColor(this.filterVariant.length > 0 ? AppConstants.COLOR_INK : AppConstants.COLOR_CARD_BG)
            .border({ width: 1, color: this.filterVariant.length > 0 ? AppConstants.COLOR_INK : AppConstants.COLOR_HAIRLINE })
            .borderRadius(8)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .flexShrink(0)
            .margin({ right: 8 })
            .onClick(() => {
              this.pickerMode = 'variant';
              this.showPickerSheet = true;
            })

          if (this.hasFilter()) {
            Text('清除')
              .fontSize(13)
              .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
              .padding({ left: 12, right: 12, top: 5, bottom: 5 })
              .flexShrink(0)
              .onClick(() => this.clearFilters())
          }
        }
        .padding({ right: 12 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .align(Alignment.TopStart)
      .width('100%')
      .constraintSize({ maxWidth: this.listW() })
      .margin({ bottom: 8 })
      }

      if (this.isBatchMode()) {
        Text(this.batchInfo)
          .fontSize(12)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .width('100%')
          .constraintSize({ maxWidth: this.listW() })
          .padding({ left: 2, bottom: 6 })
      }

      if (this.loading) {
        Column() {
          LoadingProgress().width(48).height(48).color(AppConstants.COLOR_INK)
          Text('字表加载中…')
            .fontSize(14)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .margin({ top: 12 })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        if (this.shownCount === 0) {
          // 空结果：给一句指路的，不摆空网格
          Column() {
            Text(this.isBatchMode() ? '这些字都没有收录' : '没找到这个字')
              .fontSize(16)
              .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
            Text(this.isBatchMode() ? '检查一下有没有打错，或到设置里打开扩展字库' :
              '换个拼音拼法，或把部首、笔画的条件去掉再试')
              .fontSize(13)
              .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
              .margin({ top: 8 })
              .textAlign(TextAlign.Center)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          // 字帖页：无间隙的方格表，发丝线分隔，逐格排字
          Grid() {
            LazyForEach(this.source, (item: string) => {
              GridItem() {
                this.charCell(item)
              }
            }, (item: string) => item)
          }
          // 列数按**量到的**盒子宽算：手机 6 列，折叠屏展开/平板更多列，
          // 但格子边长封顶（超了就居中留白，不摊成巨格）
          .columnsTemplate(LayoutMath.gridTemplate(this.listAvail()))
          .columnsGap(0)
          .rowsGap(0)
          .border({ width: { left: 1, top: 1 }, color: AppConstants.COLOR_HAIRLINE })
          .scrollBar(BarState.Off)
          .onScroll((xOffset: number, yOffset: number) => {
            this.onListScroll(yOffset);
          })
          .onReachStart(() => {
            this.onListReachStart();
          })
          .layoutWeight(1)
          .width(this.listW())
        }

        // 底栏**常显**：搜不到字时也要能进记录 / 设置 / 关于，
        // 不能把入口跟着空结果一起藏掉
        Row() {
          Text(this.footerCountText())
            .fontSize(12)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)

          Text('记录')
            .fontSize(12)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .padding(6)
            .onClick(() => {
              this.navStack.pushPathByName('History', new HistoryRouteParam());
            })

          // 设置（字库范围 / 主题 / 记录开关）
          Text('设置')
            .fontSize(12)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .padding(6)
            .onClick(() => {
              this.navStack.pushPathByName('Settings', new SettingsRouteParam());
            })

          Text('关于')
            .fontSize(12)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .padding(6)
            .onClick(() => {
              this.navStack.pushPathByName('About', new AboutRouteParam());
            })
        }
        .width('100%')
        .constraintSize({ maxWidth: this.listW() })
        .padding({ top: 6, bottom: 2 })
        .border({ width: { top: 1 }, color: AppConstants.COLOR_HAIRLINE })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: AppConstants.LIST_PADDING, right: AppConstants.LIST_PADDING })
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
    // 量自己：列数、字号、字帖宽度全从这里出发（Column 默认水平居中，窄的就居中留白）
    .onAreaChange((_o: Area, n: Area) => {
      const w: number = LayoutMath.toVp(n.width);
      if (w !== this.boxW) {
        this.boxW = w;
      }
    })
    .bindSheet(this.showPickerSheet, this.pickerSheet(), this.sheetOptions())
  }

  /**
   * 筛选面板的形态：手机是底部薄板，宽屏（折叠屏展开/平板）改成居中浮层 ——
   * 底部薄板在 1440vp 宽上横成一条，选项隔着半米远，不好点。
   */
  private sheetOptions(): SheetOptions {
    if (this.layoutWide) {
      const wide: SheetOptions = {
        preferType: SheetType.POPUP,
        width: 520,
        height: 640,
        dragBar: false,
        showClose: true,
        onDisappear: () => {
          this.showPickerSheet = false;
        }
      };
      return wide;
    }
    const phone: SheetOptions = {
      height: SheetSize.MEDIUM,
      dragBar: true,
      showClose: true,
      onDisappear: () => {
        this.showPickerSheet = false;
      }
    };
    return phone;
  }

  @Builder
  pickerSheet() {
    Column() {
      if (this.pickerMode === 'radical') {
        TextInput({ placeholder: '搜部首（如 氵）', text: this.radicalKeyword })
          .width('100%')
          .height(40)
          .borderRadius(20)
          .backgroundColor(AppConstants.COLOR_PAGE_BG)
          .padding({ left: 16, right: 16 })
          .margin({ bottom: 10 })
          .onChange((v: string) => {
            this.radicalKeyword = v;
          })

        Grid() {
          ForEach(this.filteredRadicals(), (r: string) => {
            GridItem() {
              Column() {
                Text(r)
                  .fontSize(24)
                  .fontColor(this.filterRadical === r ? AppConstants.COLOR_VERMILION : AppConstants.COLOR_TEXT_PRIMARY)
                Text(this.radicalForm(r).length > 0 ?
                  `${this.radicalForm(r)} · ${this.radicalCounts.get(r) ?? 0}` :
                  `${this.radicalCounts.get(r) ?? 0}`)
                  .fontSize(10)
                  .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .onClick(() => {
                this.filterRadical = r;
                this.showPickerSheet = false;
                this.applyFilter();
              })
            }
          }, (r: string) => r)
        }
        .columnsTemplate('repeat(6, 1fr)')
        .scrollBar(BarState.Off)
        .layoutWeight(1)
        .width('100%')
      } else if (this.pickerMode === 'stroke') {
        // 笔画数：与部首面板同构——数字 + 各有几个字
        Grid() {
          ForEach(this.strokeChoices, (n: number) => {
            GridItem() {
              Column() {
                Text(`${n}`)
                  .fontSize(24)
                  .fontColor(this.filterStrokes === n ? AppConstants.COLOR_VERMILION : AppConstants.COLOR_TEXT_PRIMARY)
                Text(`${this.strokeCountMap.get(n) ?? 0}`)
                  .fontSize(10)
                  .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .onClick(() => {
                this.filterStrokes = this.filterStrokes === n ? 0 : n;
                this.showPickerSheet = false;
                this.applyFilter();
              })
            }
          }, (n: number) => `s${n}`)
        }
        .columnsTemplate('repeat(6, 1fr)')
        .scrollBar(BarState.Off)
        .layoutWeight(1)
        .width('100%')
      } else if (this.pickerMode === 'tghz') {
        // 规范级别：四个固定选项，显示当前其他筛选下各有多少字
        Grid() {
          ForEach(this.tghzOptions(), (key: string) => {
            GridItem() {
              Column() {
                Text(this.tghzName(key))
                  .fontSize(17)
                  .fontWeight(this.filterTghz === key ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.filterTghz === key ? AppConstants.COLOR_VERMILION : AppConstants.COLOR_TEXT_PRIMARY)
                Text(`${this.tghzCounts.get(key) ?? 0} 字`)
                  .fontSize(11)
                  .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                  .margin({ top: 4 })
              }
              .width('100%')
              .height(84)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(this.filterTghz === key ? AppConstants.COLOR_CARD_BG : AppConstants.COLOR_PAGE_BG)
              .borderRadius(10)
              .border({
                width: 1,
                color: this.filterTghz === key ? AppConstants.COLOR_INK : AppConstants.COLOR_HAIRLINE
              })
              .onClick(() => {
                this.filterTghz = this.filterTghz === key ? '' : key;
                this.showPickerSheet = false;
                this.applyFilter();
              })
            }
          }, (key: string) => key)
        }
        .columnsTemplate('repeat(2, 1fr)')
        .columnsGap(12)
        .rowsGap(12)
        .height(200)
        .width('100%')
      } else {
        // 字形：规范字 / 繁体字，显示当前其他筛选下各有多少字
        Grid() {
          ForEach(this.variantOptions(), (key: string) => {
            GridItem() {
              Column() {
                Text(this.variantName(key))
                  .fontSize(17)
                  .fontWeight(this.filterVariant === key ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.filterVariant === key ? AppConstants.COLOR_VERMILION : AppConstants.COLOR_TEXT_PRIMARY)
                Text(`${this.variantCounts.get(key) ?? 0} 字`)
                  .fontSize(11)
                  .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                  .margin({ top: 4 })
              }
              .width('100%')
              .height(84)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(this.filterVariant === key ? AppConstants.COLOR_CARD_BG : AppConstants.COLOR_PAGE_BG)
              .borderRadius(10)
              .border({
                width: 1,
                color: this.filterVariant === key ? AppConstants.COLOR_INK : AppConstants.COLOR_HAIRLINE
              })
              .onClick(() => {
                this.filterVariant = this.filterVariant === key ? '' : key;
                this.showPickerSheet = false;
                this.applyFilter();
              })
            }
          }, (key: string) => key)
        }
        .columnsTemplate('repeat(2, 1fr)')
        .columnsGap(12)
        .rowsGap(12)
        .height(120)
        .width('100%')
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 36, bottom: 16 })
  }

  private filteredRadicals(): string[] {
    const kw: string = this.radicalKeyword.trim();
    if (kw.length === 0) {
      return this.radicalList;
    }
    return this.radicalList.filter((r: string) =>
      r.indexOf(kw) >= 0 || this.radicalLabel(r).indexOf(kw) >= 0);
  }

  /**
   * 打开某个字。
   *
   * 宽屏（Split）下右栏已经在看字时**就地换**，不压栈 —— 否则在平板上连着点
   * 十个字，要按十下返回才退得出去。栈深稳定在 1，返回 = 回到空态引导。
   * 窄屏保持压栈：返回回列表，与手机上一直以来的行为一致。
   */
  private openDetail(ch: string): void {
    const names: string[] = this.navStack.getAllPathName();
    const top: string = names.length > 0 ? names[names.length - 1] : '';
    if (this.layoutWide && top === 'CharDetail') {
      this.navStack.replacePathByName('CharDetail', new CharRouteParam(ch));
      return;
    }
    this.navStack.pushPathByName('CharDetail', new CharRouteParam(ch));
  }

  @Builder
  charCell(ch: string) {
    // 用 Stack 是为了右上角的「繁」角标：它不参与格子居中，也不改格子边长
    Stack({ alignContent: Alignment.TopEnd }) {
      Column() {
        Text(ch)
          // 字号跟着格子走：手机仍是 30，宽屏按同比例放大（上限 34）
          .fontSize(LayoutMath.listFontSize(this.listAvail()))
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
          .maxLines(1)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)

      if (this.badgeText(ch).length > 0) {
        Text(this.badgeText(ch))
          .fontSize(9)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .margin({ top: 3, right: 4 })
      }
    }
    .width('100%')
    .aspectRatio(1)
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .border({ width: { right: 1, bottom: 1 }, color: AppConstants.COLOR_HAIRLINE })
    .onClick(() => {
      this.openDetail(ch);
    })
  }
}
