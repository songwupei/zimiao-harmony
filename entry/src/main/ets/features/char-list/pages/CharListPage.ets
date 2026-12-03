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
import { foldCompatChar } from '../../../common/utils/GlyphFold';
import { CharGlyph } from '../../../common/components/CharGlyph';
import { CharRouteParam } from '../../char-detail/pages/CharDetailPage';
import { AboutRouteParam } from '../../about/pages/AboutPage';
import { SettingsRouteParam } from '../../settings/pages/SettingsPage';
import { HistoryRouteParam } from '../../history/pages/HistoryPage';

/**
 * 分段列表的数据源（LazyForEach）。
 *
 * 只把「当前要显示的段」交给 List：List 只创建、布局屏幕内的段，
 * 滑出去的段连节点带格子一起销毁；不再像 ForEach 那样首屏把 1–48 画
 * 全建出来（默认档 9,574 字时是 9,574 个格子）。
 */
class SectionSource implements IDataSource {
  private items: ListSection[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): ListSection {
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

  /** 搜索/筛选/列数变化后整段替换；onDataReloaded 让 LazyForEach 重取数据 */
  reload(items: ListSection[]): void {
    this.items = items;
    this.listeners.forEach((l: DataChangeListener) => l.onDataReloaded());
  }
}

/**
 * 搜索词归一化：去声调小写、v→u（便于用 "nv" 搜到 女）。
 * 与 tools/lib/pinyin.mjs 的 stripTone 保持一致。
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

/**
 * 段头固定高度（vp）。
 * LazyForEach + ListItemGroup 的 childrenMainSize 要按它算每段总高；
 * 改视觉高度时这里必须一起改，否则笔画定位的滚动位置会偏。
 */
const SECTION_HEADER_VP: number = 32;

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
      // 兼容汉字先 NFKC 折到统一字：输入 龜 应该查到 龜，而不是一个看不见的字。
      out.push(foldCompatChar(cp > 0xffff ? s.substring(i, i + 2) : s[i]));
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
 * 一个笔画段：段头 + 字符 + 按当前列数切好的行。
 *
 * `key` 是给 ForEach 用的**内容键**，不能只拿笔画数当键：分段是按笔画分的，
 * 搜索/筛选前后同一个笔画数的段一直都在，ArkUI 见到键没变就会直接复用旧组件
 * （官方规则：键值存在则不创建新组件，也不把新数据同步给子组件），
 * 于是「查材」得到的「七画 · 1 字」会被首屏的「七画 · 几百字」挡住。
 * 把列数、字数、逐字哈希拼进来，内容一变键就变，该段才会真正重建。
 */
/**
 * 一个段内部的行数据源（LazyForEach）。
 * 组内也用懒加载：即使 ListItemGroup 被建出来，也只创建屏幕内的行；
 * tier 2 的 70,226 字不会再攥出几万个 Text 节点（实测 RSS 会到 1.5GB）。
 */
class SectionRowSource implements IDataSource {
  private rows: string[][] = [];
  private listeners: DataChangeListener[] = [];

  constructor(rows: string[][]) {
    this.rows = rows;
  }

  totalCount(): number {
    return this.rows.length;
  }

  getData(index: number): string[] {
    return this.rows[index];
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
}

class ListSection {
  stroke: number;
  chars: string[];
  rows: string[][];
  key: string;
  /** 行高（vp）：格子是正方形，行高 = 格子边长 */
  rowHeight: number;
  /** 给 ListItemGroup 的高度信息：组内每行等高 */
  rowMainSize: ChildrenMainSize;
  /** 组内行的 LazyForEach 数据源 */
  rowSource: SectionRowSource;

  constructor(stroke: number, chars: string[], rows: string[][], columns: number, rowHeight: number) {
    this.stroke = stroke;
    this.chars = chars;
    this.rows = rows;
    this.rowHeight = rowHeight;
    this.rowMainSize = new ChildrenMainSize(rowHeight);
    this.rowSource = new SectionRowSource(rows);
    let hash: number = 0;
    for (let i = 0; i < chars.length; i++) {
      hash = (hash * 131 + (chars[i].codePointAt(0) ?? 0)) % 2147483647;
    }
    this.key = `${stroke}:${columns}:${chars.length}:${hash}`;
  }

  /** 段在主轴方向的总高（段头 + 行数×行高），给 List 的 childrenMainSize 用 */
  height(): number {
    return SECTION_HEADER_VP + this.rows.length * this.rowHeight;
  }
}

/**
 * 汉字列表页：搜索（汉字 / 拼音全拼）+ 筛选（部首 / 笔画数）+ 按笔画分段的连续长列表。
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
  @State totalCount: number = 0;
  @State shownCount: number = 0;

  /** 筛选：空串 / 0 表示不筛 */
  @State filterRadical: string = '';
  /** 规范级别：空串不筛；'1' / '2' / '3' 对应三级，'0' = 未收入 */
  @State filterTghz: string = '';
  /** 字形：空串不筛；'simp' 规范字，'trad' 繁体字 */
  @State filterVariant: string = '';
  /** 筛选面板模式：'strokeJump' | 'radical' | 'tghz' | 'variant' */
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
  /** 按笔画分段后的列表数据（普通成员：UI 由 source 通知刷新） */
  private sections: ListSection[] = [];
  /** 喂给 LazyForEach 的段数据源 */
  private source: SectionSource = new SectionSource();
  /** List 的总高信息：LazyForEach 跳远处的段要靠它算准，否则主线程会卡死 */
  private listMainSize: ChildrenMainSize = new ChildrenMainSize(SECTION_HEADER_VP);
  private mainSizeCount: number = 0;
  /** 当前列数（跟盒子宽走），切行时要用 */
  @State columns: number = 6;
  /** List 的滚动控制器：笔画定位要滚到某个段 */
  private scroller: Scroller = new Scroller();
  /** 已排好序的全量字表：笔画 → 部首顺序 → 码点 */
  private sortedChars: string[] = [];
  private sortedStrokes: number[] = [];
  /** 与 allChars 平行的字典数据缓存：筛选时不再逐字查 map */
  private charMain: string[] = [];
  private charForm: string[] = [];
  private charLevel: string[] = [];
  private charRoles: string[][] = [];
  /** 与 sortedChars 平行，applyFilter 直接用 */
  private sortedMain: string[] = [];
  private sortedForm: string[] = [];
  private sortedLevel: string[] = [];
  private sortedRoles: string[][] = [];
  private radicalOrder: Map<string, number> = new Map();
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
    // 简繁角色缓存跟着地区走，换地区要连同缓存一起重建
    this.reloadVisible();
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
    // 可见字表**只来自 dict 当前档**。traditional 的角色层（34,994）只做简繁
    // 映射/筛选，绝不在这里追加：它的 supplement 里有 49 个兼容汉字/Ext C，
    // 没有拼音/笔画，系统字体也没字形，追加进列表只会得到空白格子（1.4.1 审核问题）。
    this.totalCount = this.allChars.length;
    this.buildCharCaches(loader);
    this.rebuildSorted();
    this.columns = this.boxW > 0 ? LayoutMath.listColumns(this.listAvail()) : 6;
    this.applyFilter();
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
      // 数据里的空格只分隔多音字读音；旧数据有 "bia o" 这种坏串，
      // 按空格切会漏掉 biao。这里先把空白去掉再比，和桌面 normPinyin 同口径。
      const search: string = meta === undefined ? '' : meta.pinyinSearch.replace(/\s+/g, '');
      const needle: string = py.replace(/\s+/g, '');
      return needle.length > 0 && search.length > 0 && search.indexOf(needle) >= 0;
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

  /** 按 allChars 建主部首/附形/规范级别的平行缓存 */
  private buildCharCaches(loader: StrokeDataLoader): void {
    const n: number = this.allChars.length;
    this.charMain = new Array<string>(n);
    this.charForm = new Array<string>(n);
    this.charLevel = new Array<string>(n);
    this.charRoles = new Array<string[]>(n);
    const region: string = RegionSettings.cachedRegion();
    for (let i = 0; i < n; i++) {
      const ch: string = this.allChars[i];
      const meta: CharMeta | undefined = loader.getMeta(ch);
      this.charMain[i] = radicalMainOf(meta);
      this.charForm[i] = meta === undefined ? '' : meta.radical;
      this.charLevel[i] = `${loader.getTghzLevel(ch)}`;
      // 简繁角色按地区缓存一次：70,226 字每敲一个键都算会卡（实测 1.5s/次）
      this.charRoles[i] = this.variantRoles(ch, region);
    }
  }

  /** 全量字表排序：笔画 → 部首顺序（部首本字笔画、码点）→ 字码点 */
  private rebuildSorted(): void {
    const loader: StrokeDataLoader = StrokeDataLoader.get();
    const n: number = this.allChars.length;
    const mains: string[] = [];
    for (let i = 0; i < n; i++) {
      const main: string = this.charMain[i];
      if (main.length > 0 && mains.indexOf(main) < 0) {
        mains.push(main);
      }
    }
    mains.sort((a: string, b: string) => {
      const sa: number = loader.getStrokeCount(a);
      const sb: number = loader.getStrokeCount(b);
      if (sa !== sb) {
        return sa - sb;
      }
      return (a.codePointAt(0) ?? 0) - (b.codePointAt(0) ?? 0);
    });
    const order: Map<string, number> = new Map();
    for (let i = 0; i < mains.length; i++) {
      order.set(mains[i], i);
    }
    this.radicalOrder = order;

    // 排序比较器只用数字数组：不能在里面 metaOf/radicalMainOf，
    // 70,226 字时那是 200 多万次 map 查询 + 字符串比较（实测 3.7s）。
    const strokeEff: number[] = new Array<number>(n);
    const mainOrd: number[] = new Array<number>(n);
    const cps: number[] = new Array<number>(n);
    const idx: number[] = new Array<number>(n);
    for (let i = 0; i < n; i++) {
      const ra: number = this.counts[i];
      // 0 画 = 笔画未知的补遗字，排到最后，不要顶在最前面
      strokeEff[i] = ra === 0 ? 999 : ra;
      mainOrd[i] = order.get(this.charMain[i]) ?? 9999;
      cps[i] = this.allChars[i].codePointAt(0) ?? 0;
      idx[i] = i;
    }
    idx.sort((ia: number, ib: number) => {
      const d: number = strokeEff[ia] - strokeEff[ib];
      if (d !== 0) {
        return d;
      }
      const o: number = mainOrd[ia] - mainOrd[ib];
      if (o !== 0) {
        return o;
      }
      return cps[ia] - cps[ib];
    });
    const chars: string[] = new Array<string>(n);
    const strokes: number[] = new Array<number>(n);
    const sortedMain: string[] = new Array<string>(n);
    const sortedForm: string[] = new Array<string>(n);
    const sortedLevel: string[] = new Array<string>(n);
    const sortedRoles: string[][] = new Array<string[]>(n);
    for (let k = 0; k < n; k++) {
      const i: number = idx[k];
      chars[k] = this.allChars[i];
      strokes[k] = this.counts[i];
      sortedMain[k] = this.charMain[i];
      sortedForm[k] = this.charForm[i];
      sortedLevel[k] = this.charLevel[i];
      sortedRoles[k] = this.charRoles[i];
    }
    this.sortedChars = chars;
    this.sortedStrokes = strokes;
    this.sortedMain = sortedMain;
    this.sortedForm = sortedForm;
    this.sortedLevel = sortedLevel;
    this.sortedRoles = sortedRoles;
  }

  private makeRows(chars: string[]): string[][] {
    const rows: string[][] = [];
    const cols: number = this.columns > 0 ? this.columns : 6;
    for (let i = 0; i < chars.length; i += cols) {
      rows.push(chars.slice(i, i + cols));
    }
    return rows;
  }

  private sectionsFrom(chars: string[], strokes: number[]): ListSection[] {
    const out: ListSection[] = [];
    const cols: number = this.columns > 0 ? this.columns : 6;
    const rowH: number = this.cellSide();
    let curStroke: number = -2;
    let cur: string[] = [];
    for (let i = 0; i < chars.length; i++) {
      const st: number = strokes[i];
      if (st !== curStroke) {
        if (cur.length > 0) {
          out.push(new ListSection(curStroke, cur, this.makeRows(cur), cols, rowH));
        }
        cur = [];
        curStroke = st;
      }
      cur.push(chars[i]);
    }
    if (cur.length > 0) {
      out.push(new ListSection(curStroke, cur, this.makeRows(cur), cols, rowH));
    }
    return out;
  }

  /**
   * 换段：数组与数据源必须一起更新。
   * 只改 this.sections 的话 LazyForEach 不知道数据变了，还会显示旧段。
   */
  private setSections(next: ListSection[]): void {
    this.sections = next;
    // 先量总高再换数据：List 要靠它把 48 段的位置算出来，跳转才不会卡住
    const sizes: number[] = [];
    for (let i = 0; i < next.length; i++) {
      sizes.push(next[i].height());
    }
    this.listMainSize.splice(0, this.mainSizeCount, sizes);
    this.mainSizeCount = next.length;
    this.source.reload(next);
    // 换段后必须回顶：LazyForEach 停在深滚动位置换数据源时，可见区还按旧偏移算，
    // 会显示旧段甚至卡死主线程（实测停在十画时搜「材」触发 THREAD_BLOCK_6S）。
    try {
      this.scroller.scrollToIndex(0, false);
    } catch (err) {
      // List 还没挂上（首次加载）时 scroller 未绑定，忽略
    }
  }

  /** 汉字数字：一画 … 四十八画 */
  private cnNumber(n: number): string {
    const digits: string[] = ['零', '一', '二', '三', '四', '五', '六', '七', '八', '九'];
    if (n <= 10) {
      return n === 10 ? '十' : digits[n];
    }
    if (n < 20) {
      return `十${digits[n - 10]}`;
    }
    const tens: number = Math.floor(n / 10);
    const ones: number = n % 10;
    return `${digits[tens]}十${ones === 0 ? '' : digits[ones]}`;
  }

  private sectionTitle(sec: ListSection): string {
    if (sec.stroke < 0) {
      return '批量查字';
    }
    if (sec.stroke === 0) {
      return `补遗 · ${sec.chars.length} 字`;
    }
    return `${this.cnNumber(sec.stroke)}画 · ${sec.chars.length} 字`;
  }

  /**
   * 重建筛选结果/分段列表。
   * `computeFacets` 只给筛选面板打开时用：四个计数和 variantRoles 命中是 70,226 字
   * 时每键 0.7s 的大头，平时搜索不需要它们；`rebuildSections=false` 让面板打开时
   * 只补计数、不重建列表/不回顶。
   */
  private applyFilter(computeFacets: boolean = false, rebuildSections: boolean = true): void {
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

    // 批量查字：按输入顺序精确查，不叠加筛选，也不受搜索词整体匹配影响
    if (batch) {
      this.enterBatch(han);
      this.filterRadical = '';
      this.filterTghz = '';
      this.filterVariant = '';
      const list: string[] = [];
      const missing: string[] = [];
      for (const ch of this.batchOrder) {
        const meta: CharMeta | undefined = loader.getMeta(ch);
        // 扩展包关掉后元数据还在内存里，但当前级别不能把它算作已收录
        if (loader.getCharTier(ch) > loader.getTier()) {
          missing.push(ch);
          continue;
        }
        if (meta === undefined && !loader.hasStrokeData(ch)) {
          missing.push(ch);
          continue;
        }
        list.push(ch);
      }
      this.batchMissing = missing;
      this.shownCount = list.length;
      this.updateBatchInfo(han.length, list.length, missing);
      this.setSections([new ListSection(-1, list, this.makeRows(list),
        this.columns > 0 ? this.columns : 6, this.cellSide())]);
      this.radicalList = [];
      this.strokeChoices = [];
      this.strokeCountMap = new Map();
      this.tghzCounts = new Map();
      this.variantCounts = new Map();
      return;
    }

    this.leaveBatch();
    const py: string = normalizeSearch(kwRaw);
    const byPinyin: boolean = isAsciiLetters(kwRaw);
    // 单字搜索按折叠后的字匹配（输入 龜 查 龜）；拼音/多字保持原词
    const kwHan: string = han.length === 1 && !byPinyin ? han[0] : kwRaw;
    const family: Set<string> = this.searchFamily(kwHan, han, byPinyin);

    const radicalCounter: Map<string, number> = new Map();
    const formCounter: Map<string, Map<string, number>> = new Map();
    const strokeCounter: Map<number, number> = new Map();
    const tghzCounter: Map<string, number> = new Map();
    const variantCounter: Map<string, number> = new Map();
    const filtered: string[] = [];
    const filteredStrokes: number[] = [];

    for (let i = 0; i < this.sortedChars.length; i++) {
      const ch: string = this.sortedChars[i];
      const main: string = this.sortedMain[i];
      const form: string = this.sortedForm[i];
      const strokes: number = this.sortedStrokes[i];
      const level: string = this.sortedLevel[i];
      const roles: string[] = this.sortedRoles[i];
      const passRadical: boolean = this.filterRadical.length === 0 || main === this.filterRadical;
      const passTghz: boolean = this.filterTghz.length === 0 || level === this.filterTghz;
      const passVariant: boolean = this.filterVariant.length === 0 || roles.indexOf(this.filterVariant) >= 0;
      const passKeyword: boolean = this.matchesKeyword(ch, kwHan, py, byPinyin, family);

      if (passRadical && passTghz && passVariant && passKeyword) {
        filtered.push(ch);
        filteredStrokes.push(strokes);
      }
      if (computeFacets) {
        if (passRadical && passTghz && passVariant && passKeyword && strokes > 0) {
          strokeCounter.set(strokes, (strokeCounter.get(strokes) ?? 0) + 1);
        }
        if (passTghz && passVariant && passKeyword && main.length > 0) {
          radicalCounter.set(main, (radicalCounter.get(main) ?? 0) + 1);
          const forms: Map<string, number> = formCounter.get(main) ?? new Map<string, number>();
          if (form.length > 0) {
            forms.set(form, (forms.get(form) ?? 0) + 1);
          }
          formCounter.set(main, forms);
        }
        if (passRadical && passVariant && passKeyword) {
          tghzCounter.set(level, (tghzCounter.get(level) ?? 0) + 1);
        }
        if (passRadical && passTghz && passKeyword) {
          for (const role of roles) {
            variantCounter.set(role, (variantCounter.get(role) ?? 0) + 1);
          }
        }
      }
    }

    if (computeFacets) {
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
        labels.set(main, best.length > 0 && best !== main ? `${main}（${best}）` : main);
      });
      this.mainLabels = labels;

      const choices: number[] = [];
      strokeCounter.forEach((count: number, n: number) => {
        if (count > 0) {
          choices.push(n);
        }
      });
      choices.sort((a: number, b: number) => a - b);
      this.strokeCountMap = strokeCounter;
      this.strokeChoices = choices;
      this.tghzCounts = tghzCounter;
      this.variantCounts = variantCounter;
    }
    if (rebuildSections) {
      this.setSections(this.sectionsFrom(filtered, filteredStrokes));
      this.shownCount = filtered.length;
    }
  }

  private hasFilter(): boolean {
    return this.keyword.trim().length > 0 || this.filterRadical.length > 0 ||
      this.filterTghz.length > 0 || this.filterVariant.length > 0;
  }

  private footerCountText(): string {
    if (this.isBatchMode() || this.hasFilter()) {
      return `找到 ${this.shownCount} 字`;
    }
    return `共 ${this.totalCount} 字`;
  }

  private clearFilters(): void {
    this.keyword = '';
    this.filterRadical = '';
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
  private variantRoles(ch: string, region: string = RegionSettings.cachedRegion()): string[] {
    const out: string[] = [];
    const store: VariantStore = VariantStore.get();
    if (store.hasNewData()) {
      const index = store.getIndex();
      const trad = store.getTraditional();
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
    const region: string = RegionSettings.cachedRegion();
    const roles: string[] = this.variantRoles(ch, region);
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

  /**
   * 打开筛选面板：先按当前关键字/其他筛选补算面板计数。
   * 不重建列表、不回顶——面板只是叠加条件，列表位置不该被改。
   */
  private openPicker(mode: string): void {
    this.pickerMode = mode;
    this.applyFilter(true, false);
    this.showPickerSheet = true;
  }

  /** 筛选条：笔画定位 + 部首 + 规范级别 + 字形（与安卓同构，和部首同级） */
  @Builder
  filterBar() {
    Scroll() {
      Row() {
        Text('笔画 ▾')
          .fontSize(13)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
          .backgroundColor(AppConstants.COLOR_CARD_BG)
          .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
          .borderRadius(8)
          .padding({ left: 12, right: 12, top: 5, bottom: 5 })
          .flexShrink(0)
          .margin({ right: 8 })
          .onClick(() => {
            this.openPicker('strokeJump');
          })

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
            this.openPicker('radical');
          })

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
            this.openPicker('tghz');
          })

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
            this.openPicker('variant');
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

  @Builder
  sectionHeader(sec: ListSection) {
    Row() {
      Text(this.sectionTitle(sec))
        .fontSize(12)
        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
    }
    .width('100%')
    .padding({ left: 2, top: 10, bottom: 6 })
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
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
        }, (chip: VariantChip) => `${chip.char}-${chip.label}`)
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
        this.filterBar()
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
          // 按笔画分段的连续长列表：段头吸顶，段内按部首聚集
          List({ scroller: this.scroller }) {
            LazyForEach(this.source, (sec: ListSection) => {
              ListItemGroup({ header: this.sectionHeader(sec) }) {
                LazyForEach(sec.rowSource, (row: string[], rowIndex: number) => {
                  ListItem() {
                    Row() {
                      ForEach(row, (ch: string) => {
                        this.charCell(ch)
                      }, (ch: string) => `${sec.stroke}-${ch}`)
                    }
                    .width(this.rowWidth())
                    .justifyContent(FlexAlign.Start)
                  }
                }, (row: string[], rowIndex: number) => `${sec.key}-${rowIndex}`)
              }
              .childrenMainSize(sec.rowMainSize)
            }, (sec: ListSection) => sec.key)
          }
          .childrenMainSize(this.listMainSize)
          .sticky(StickyStyle.Header)
          .scrollBar(BarState.Off)
          .onScrollIndex((start: number, end: number) => {
            this.onListScroll(start > 0 ? 2 : 0);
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
        const cols: number = w > 0 ? LayoutMath.listColumns(this.listAvail()) : 6;
        if (cols !== this.columns) {
          this.columns = cols;
          this.applyFilter();
        }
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
      } else if (this.pickerMode === 'strokeJump') {
        // 笔画定位：选画数，滚到对应段；不改筛选条件
        Grid() {
          ForEach(this.strokeChoices, (n: number) => {
            GridItem() {
              Column() {
                Text(`${this.cnNumber(n)}画`)
                  .fontSize(17)
                  .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
                Text(`${this.strokeCountMap.get(n) ?? 0} 字`)
                  .fontSize(10)
                  .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                  .margin({ top: 2 })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .onClick(() => {
                this.showPickerSheet = false;
                this.jumpToStroke(n);
              })
            }
          }, (n: number) => `j${n}`)
        }
        .columnsTemplate('repeat(4, 1fr)')
        .columnsGap(8)
        .rowsGap(8)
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

  private rowWidth(): Length {
    const cols: number = this.columns > 0 ? this.columns : 6;
    const avail: number = this.listAvail();
    if (avail <= 0) {
      return '100%';
    }
    return LayoutMath.listCell(avail, cols) * cols;
  }

  private cellSide(): number {
    const cols: number = this.columns > 0 ? this.columns : 6;
    const avail: number = this.listAvail();
    return avail > 0 ? LayoutMath.listCell(avail, cols) : 44;
  }

  private jumpToStroke(n: number): void {
    for (let i = 0; i < this.sections.length; i++) {
      if (this.sections[i].stroke === n) {
        // 不要平滑滚动：LazyForEach 会在动画途中把跨过的所有段逐段建出来，
        // 从一画跳到三十三画时主线程会直接卡死（THREAD_BLOCK_6S）。
        this.scroller.scrollToIndex(i, false);
        return;
      }
    }
  }

  @Builder
  charCell(ch: string) {
    // 用 Stack 是为了右上角的「繁」角标：它不参与格子居中，也不改格子边长
    Stack({ alignContent: Alignment.TopEnd }) {
      Column() {
        // 字号跟着格子走：手机仍是 30，宽屏按同比例放大（上限 34）
        // 缺字形的字（扩展 B/兼容区）会画成「□ + 码位」，不再是空白
        CharGlyph({
          ch: ch,
          glyphSize: LayoutMath.listFontSize(this.listAvail()),
          glyphColor: AppConstants.COLOR_TEXT_PRIMARY
        })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)

      if (this.badgeText(ch).length > 0) {
        Text(this.badgeText(ch))
          .fontSize(9)
          .fontColor(AppConstants.COLOR_VERMILION)
          .margin({ top: 3, right: 4 })
      }
    }
    .width(this.cellSide())
    .aspectRatio(1)
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .border({ width: { right: 1, bottom: 1 }, color: AppConstants.COLOR_HAIRLINE })
    .onClick(() => {
      this.openDetail(ch);
    })
  }
}
