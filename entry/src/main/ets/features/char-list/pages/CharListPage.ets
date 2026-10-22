import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { LayoutMath } from '../../../common/utils/LayoutMath';
import { CharMeta, StrokeDataLoader } from '../../../common/utils/StrokeDataLoader';
import { LexiconLoader } from '../../../common/utils/LexiconLoader';
import { DictSettings, DictTierState } from '../../../common/utils/DictSettings';
import { Logger } from '../../../common/utils/Logger';
import { CharRouteParam } from '../../char-detail/pages/CharDetailPage';
import { AboutRouteParam } from '../../about/pages/AboutPage';
import { SettingsRouteParam } from '../../settings/pages/SettingsPage';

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

/**
 * 汉字列表页：搜索（汉字 / 拼音全拼）+ 筛选（部首 / 笔画数）+ 六列网格。
 */
@Component
export struct CharListPage {
  @Consume('navStack') navStack: NavPathStack;
  @State loading: boolean = true;
  @State keyword: string = '';
  @State totalCount: number = 0;
  @State shownCount: number = 0;

  /** 筛选：空串 / 0 表示不筛 */
  @State filterRadical: string = '';
  @State filterStrokes: number = 0;
  /** 规范级别：空串不筛；'1' / '2' / '3' 对应三级，'0' = 未收入 */
  @State filterTghz: string = '';
  /** 筛选面板模式：'radical' | 'stroke' | 'tghz' */
  @State pickerMode: string = 'radical';
  @State showPickerSheet: boolean = false;
  @State radicalKeyword: string = '';

  private allChars: string[] = [];
  private counts: number[] = [];
  /** 部首（按字数降序）与其字数 */
  private radicalList: string[] = [];
  private radicalCounts: Map<string, number> = new Map();
  /** 每个笔画数各有多少字（筛选面板里显示） */
  private strokeCountMap: Map<number, number> = new Map();
  /** 规范级别各有多少字（'0'–'3'） */
  private tghzCounts: Map<string, number> = new Map();
  /** 必须是 @State：加载完成晚于首帧，普通成员不会触发这一行的重算 */
  @State strokeChoices: number[] = [];
  private source: CharListSource = new CharListSource();
  /** 深浅模式切换时重建（颜色 getter 重新求值） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;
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
    loader.ensureIndex(ctx)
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
    this.totalCount = this.allChars.length;
    this.applyFilter();
  }

  /** 设置页切换字库范围后重建（加载期间先不动，启动流程会取最新表） */
  private onTierChanged(): void {
    if (this.loading) {
      return;
    }
    this.reloadVisible();
  }

  /** 关键字是否命中（与 applyFilter 一致的口径） */
  private matchesKeyword(ch: string, kwRaw: string, py: string, byPinyin: boolean): boolean {
    if (kwRaw.length === 0) {
      return true;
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
    return ch.indexOf(kwRaw) >= 0;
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
    const loader: StrokeDataLoader = StrokeDataLoader.get();

    const radicalCounter: Map<string, number> = new Map();
    const strokeCounter: Map<number, number> = new Map();
    const tghzCounter: Map<string, number> = new Map();
    let maxStrokes: number = 0;

    for (let i = 0; i < this.allChars.length; i++) {
      const ch: string = this.allChars[i];
      if (!this.matchesKeyword(ch, kwRaw, py, byPinyin)) {
        continue;
      }
      const meta: CharMeta | undefined = loader.getMeta(ch);
      const radical: string = meta === undefined ? '' : meta.radical;
      const strokes: number = this.counts[i];
      const level: string = `${loader.getTghzLevel(ch)}`;

      // 三组条件各自算 facet：每个面板只受另外两个面板约束
      const passStroke: boolean = this.filterStrokes === 0 || strokes === this.filterStrokes;
      const passRadical: boolean = this.filterRadical.length === 0 || radical === this.filterRadical;
      const passTghz: boolean = this.filterTghz.length === 0 || level === this.filterTghz;

      if (passStroke && passTghz) {
        if (radical.length > 0) {
          radicalCounter.set(radical, (radicalCounter.get(radical) ?? 0) + 1);
        }
      }
      if (passRadical && passTghz) {
        strokeCounter.set(strokes, (strokeCounter.get(strokes) ?? 0) + 1);
        if (strokes > maxStrokes) {
          maxStrokes = strokes;
        }
      }
      if (passRadical && passStroke) {
        tghzCounter.set(level, (tghzCounter.get(level) ?? 0) + 1);
      }
    }

    const radicals: string[] = [];
    radicalCounter.forEach((count: number, radical: string) => {
      radicals.push(radical);
    });
    radicals.sort((a: string, b: string) => {
      const d: number = (radicalCounter.get(b) ?? 0) - (radicalCounter.get(a) ?? 0);
      return d !== 0 ? d : (a.codePointAt(0) ?? 0) - (b.codePointAt(0) ?? 0);
    });
    this.radicalList = radicals;
    this.radicalCounts = radicalCounter;

    const choices: number[] = [];
    for (let n = 1; n <= maxStrokes; n++) {
      if ((strokeCounter.get(n) ?? 0) > 0) {
        choices.push(n);
      }
    }
    this.strokeCountMap = strokeCounter;
    this.strokeChoices = choices;
    this.tghzCounts = tghzCounter;
  }

  private hasFilter(): boolean {
    return this.keyword.trim().length > 0 || this.filterRadical.length > 0 ||
      this.filterStrokes > 0 || this.filterTghz.length > 0;
  }

  private applyFilter(): void {
    const kwRaw: string = this.keyword.trim();
    const py: string = normalizeSearch(kwRaw);
    const byPinyin: boolean = isAsciiLetters(kwRaw);
    const loader: StrokeDataLoader = StrokeDataLoader.get();

    // 先联动重算两个选择器，再筛列表
    this.refreshFacets();

    const list: string[] = [];
    for (let i = 0; i < this.allChars.length; i++) {
      const ch: string = this.allChars[i];
      if (this.filterRadical.length > 0) {
        const meta: CharMeta | undefined = loader.getMeta(ch);
        if (meta === undefined || meta.radical !== this.filterRadical) {
          continue;
        }
      }
      if (this.filterStrokes > 0 && this.counts[i] !== this.filterStrokes) {
        continue;
      }
      if (this.filterTghz.length > 0 && `${loader.getTghzLevel(ch)}` !== this.filterTghz) {
        continue;
      }
      if (!this.matchesKeyword(ch, kwRaw, py, byPinyin)) {
        continue;
      }
      list.push(ch);
    }
    this.shownCount = list.length;
    this.source.reload(list);
  }

  private clearFilters(): void {
    this.keyword = '';
    this.filterRadical = '';
    this.filterStrokes = 0;
    this.filterTghz = '';
    this.applyFilter();
  }

  /** 筛选面板里规范级别的四个固定选项 */
  private tghzOptions(): string[] {
    return ['1', '2', '3', '0'];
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

  build() {
    Column() {
      // 搜索：一条写下划线的“书写行”，不是胶囊搜索框
      TextInput({ placeholder: '查字 / 拼音（如 miao）', text: this.keyword })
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

      // 筛选条：部首 + 笔画数（横向滚动）
      Scroll() {
        Row() {
          Text(this.filterRadical.length > 0 ? `部首 ${this.filterRadical}` : '部首 ▾')
            .fontSize(13)
            .fontColor(this.filterRadical.length > 0 ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_PRIMARY)
            .backgroundColor(this.filterRadical.length > 0 ? AppConstants.COLOR_INK : AppConstants.COLOR_CARD_BG)
            .border({ width: 1, color: this.filterRadical.length > 0 ? AppConstants.COLOR_INK : AppConstants.COLOR_HAIRLINE })
            .borderRadius(8)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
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
            .margin({ right: 8 })
            .onClick(() => {
              this.pickerMode = 'stroke';
              this.showPickerSheet = true;
            })

          // 规范级别：一级/二级/三级/未收入
          Text(this.filterTghz.length > 0 ? `规范 ${this.tghzShortName(this.filterTghz)}` : '规范级别 ▾')
            .fontSize(13)
            .fontColor(this.filterTghz.length > 0 ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_PRIMARY)
            .backgroundColor(this.filterTghz.length > 0 ? AppConstants.COLOR_INK : AppConstants.COLOR_CARD_BG)
            .border({ width: 1, color: this.filterTghz.length > 0 ? AppConstants.COLOR_INK : AppConstants.COLOR_HAIRLINE })
            .borderRadius(8)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .margin({ right: 8 })
            .onClick(() => {
              this.pickerMode = 'tghz';
              this.showPickerSheet = true;
            })

          if (this.hasFilter()) {
            Text('清除')
              .fontSize(13)
              .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
              .padding({ left: 12, right: 12, top: 5, bottom: 5 })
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
      } else if (this.shownCount === 0) {
        // 空结果：给一句指路的，不摆空网格
        Column() {
          Text('没找到这个字')
            .fontSize(16)
            .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
          Text('换个拼音拼法，或把部首、笔画的条件去掉再试')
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
        .layoutWeight(1)
        .width(this.listW())

        Row() {
          Text(this.hasFilter() ? `找到 ${this.shownCount} 字` : `共 ${this.totalCount} 字`)
            .fontSize(12)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)

          // 设置（字库范围）/ 关于入口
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
                Text(`${this.radicalCounts.get(r) ?? 0}`)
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
      } else {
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
    return this.radicalList.filter((r: string) => r.indexOf(kw) >= 0);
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
    Column() {
      Text(ch)
        // 字号跟着格子走：手机仍是 30，宽屏按同比例放大（上限 34）
        .fontSize(LayoutMath.listFontSize(this.listAvail()))
        .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
        .maxLines(1)
    }
    .width('100%')
    .aspectRatio(1)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .border({ width: { right: 1, bottom: 1 }, color: AppConstants.COLOR_HAIRLINE })
    .onClick(() => {
      this.openDetail(ch);
    })
  }
}
