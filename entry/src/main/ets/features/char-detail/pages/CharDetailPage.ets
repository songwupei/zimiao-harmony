import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { CharMeta, CharStrokeData, StrokeDataLoader } from '../../../common/utils/StrokeDataLoader';
import { LexEntry, LexiconLoader } from '../../../common/utils/LexiconLoader';
import { PoemLine, PoemLineLoader } from '../../../common/utils/PoemLineLoader';
import { VariantLoader } from '../../../common/utils/VariantLoader';
import { VariantChip, VariantForm } from '../../../common/utils/VariantIndex';
import { VariantStore } from '../../../common/utils/VariantStore';
import { RegionSettings } from '../../../common/utils/RegionSettings';
import { HistoryStore } from '../../../common/utils/HistoryStore';
import { PlaybackSettings } from '../../../common/utils/PlaybackSettings';
import { Logger } from '../../../common/utils/Logger';
import { LayoutMath } from '../../../common/utils/LayoutMath';
import { foldCompatChar } from '../../../common/utils/GlyphFold';
import { GlyphCoverage } from '../../../common/utils/GlyphCoverage';
import { CharGlyph } from '../../../common/components/CharGlyph';
import { TianZiGe } from '../../../common/components/TianZiGe';
import { StrokeCanvas } from '../../../common/components/StrokeCanvas';

/** 路由参数：列表页 → 详情页 */
export class CharRouteParam {
  char: string;

  constructor(char: string) {
    // 兼容汉字统一折到统一字，详情页/记录里不再出现一个看不见的字
    this.char = foldCompatChar(char);
  }
}

/**
 * 汉字详情页：田字格 + 逐笔动画，配上一笔/下一笔、播放/重置控制。
 */
@Component
export struct CharDetailPage {
  @Consume('navStack') navStack: NavPathStack;
  /** @Prop 而不是普通成员：宽屏换字走 replacePathByName，参数必须能同步进来 */
  @Prop char: string = '';

  /** 数据（就绪后才为 true；@State 只负责触发重建，数据本体在 dataRef） */
  @State loaded: boolean = false;
  @State failed: boolean = false;
  private dataRef: CharStrokeData = { strokes: [], medians: [] };

  /** 已静态绘制的笔画数 */
  @State drawn: number = 0;
  /** 正在书写的笔画序号（0 起），仅动画期间有意义 */
  @State current: number = 0;
  /** 自增 → 画布停止动画并清空顶层 */
  @State stopToken: number = 0;
  /** 自增 → 画布从第 0 笔开始播放并自行接力 */
  @State playToken: number = 0;
  @State playing: boolean = false;
  /** 字头小注（拼音 / 部首） */
  @State pinyin: string = '';
  @State radical: string = '';
  /** 规范主部首；和 radical 不同时显示成「⺈（刀）」 */
  @State radicalMain: string = '';
  /** true = GF 0012 规范归部；false = 康熙/扩展区口径 */
  @State radicalStandard: boolean = true;
  /** 扩展字：只有元数据，没有分笔笔顺几何 */
  @State noStrokes: boolean = false;
  @State strokeCount: number = 0;
  /** 《通用规范汉字表》级别：1/2/3；0 = 未收入 */
  @State tghzLevel: number = 0;
  /** 扩展 B 区的字：系统字体多半没有字形，只能查字 */
  @State glyphRisk: boolean = false;
  /** 田字格边长（vp），由量取容器算出；0 = 还没量到（此时不建板面，免得先画错一帧） */
  @State boardSide: number = 0;
  /**
   * 这个页面自己够不够摆左右两栏（判据见 AppConstants.PANE_MIN_WIDTH）。
   * 用**页面自己的实测尺寸**判，不是窗口尺寸：Split 后内容区只剩
   * 「窗口宽 − 导航栏宽」，折叠屏展开时 712−280=432vp —— 在那里硬摆两栏，
   * 田字格只剩 ~190vp，还不如单栏的 ~406vp。
   */
  @State twoPane: boolean = false;

  /** 手机端分段：0 = 笔顺，1 = 字义（平板不分段，右栏常驻） */
  @State tab: number = 0;
  /** 一级字才有的简释与组词；没有数据时保持原布局 */
  @State gloss: string = '';
  @State words: string[] = [];
  @State hasLexicon: boolean = false;
  /** 与这个字相关的一两句名句；没有匹配时卡片不出现 */
  @State poemLines: PoemLine[] = [];
  /** 繁体专用字：对应的规范字（字头下显示「繁体字 · 规范字 国」，可点） */
  @State tradOnly: boolean = false;
  @State traditionalOf: string = '';
  /** 规范字的繁体形，可能多个（发 → 發 / 髮） */
  @State tradForms: string[] = [];
  /** 1.4.0 字形卡：当前地区的主字形/另一地区/异体/别名 */
  @State variantChips: VariantChip[] = [];
  @State variantNew: boolean = false;
  @State variantSummary: string = '';
  @State variantNote: string = '';
  @State twOnlyNoStandard: boolean = false;

  @State speed: number = AppConstants.DEFAULT_SPEED;
  /** 深浅模式切换时重建（颜色 getter 重新求值；画布由 StrokeCanvas 自己重绘） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;
  @StorageProp('variantRegionTick') @Watch('onRegionChanged') variantRegionTick: number = 0;
  @State themeVersion: number = 0;

  private onThemeChanged(): void {
    this.themeVersion++;
  }

  private onRegionChanged(): void {
    this.refreshVariant();
  }

  /** 系统字体缺这个字的字形（只对扩展 B/兼容区做检测，结果有缓存） */
  private missingGlyph(): boolean {
    return this.glyphRisk && GlyphCoverage.isMissing(this.char);
  }

  private codePointLabel(): string {
    const cp: number = this.char.codePointAt(0) ?? 0;
    return `U+${cp.toString(16).toUpperCase()}`;
  }

  /** 从 1.4.0 索引重算字形卡：一句话说明 + 主字形列表 */
  private refreshVariant(): void {
    const store: VariantStore = VariantStore.get();
    const index = store.getIndex();
    const traditional = store.getTraditional();
    const region: string = RegionSettings.cachedRegion();
    this.variantChips = [];
    this.variantNew = false;
    this.variantSummary = '';
    this.variantNote = '';
    this.twOnlyNoStandard = false;
    let standard: string = '';
    if (store.hasNewData() && index !== undefined) {
      const chips: VariantChip[] = index.chips(this.char, region);
      if (chips.length > 0) {
        this.variantNew = true;
        this.variantChips = chips;
      }
      const view = index.view(this.char, region);
      if (view !== undefined) {
        standard = view.standard;
        const trad: string[] = view.cnTrad.map((f: VariantForm) => f.char);
        const tw: string[] = view.twStandard.map((f: VariantForm) => f.char);
        tw.sort((a: string, b: string) => a === view.standard ? -1 : (b === view.standard ? 1 : 0));
        this.variantSummary = `大陆：${view.standard}` +
          (trad.length > 0 ? `（繁体 ${trad.join('、')}）` : '') +
          `｜台湾：${tw.length > 0 ? tw.join('、') : '—'}`;
        let note: string = '';
        if (view.conflict === 'glyph_diff') {
          note = '两岸写法略有不同。';
        } else if (view.conflict === 'classification_diff') {
          const overlap: string[] = view.cnVariants.map((f: VariantForm) => f.char)
            .filter((c: string) => tw.indexOf(c) >= 0);
          note = overlap.length > 0
            ? `${overlap.join('、')} 在大陆算异体，在台湾算标准字。`
            : '两岸对字形的分类不同。';
        } else if (view.conflict === 'trad_variant_diff') {
          note = '两岸对繁体/异体的归类不同。';
        } else if (view.conflict === 'partial') {
          note = '两岸只是部分对应。';
        } else if (view.conflict === 'tw_only') {
          note = '这是台湾标准字，大陆规范字表里没有对应字。';
        } else if (view.conflict === 'cn_only') {
          note = '这是大陆规范字，台湾没有对应标准字。';
        }
        if (view.twShared) {
          note = note.length > 0 ? `${note} 两岸通用。` : '两岸通用。';
        }
        this.variantNote = note;
      }
    }
    if (traditional !== undefined) {
      const item = traditional.get(this.char);
      if (item !== undefined) {
        // 只有“这个字形本身不是规范字、又只属于台湾标准”时才提示；
        // 尸 这类规范字不再误报“无大陆规范字”。
        this.twOnlyNoStandard = item.simplifiedCn.length === 0 && item.twRoles.length > 0 &&
          (standard.length === 0 || this.char !== standard);
      }
    }
    if (this.variantSummary.length === 0 && this.twOnlyNoStandard) {
      this.variantSummary = '台湾标准字，无大陆规范字';
    }
  }

  aboutToAppear(): void {
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      Logger.error('拿不到 HostContext，笔画数据无法加载');
      this.failed = true;
      return;
    }
    // 配速是同步小设置，先读出来；读不到按 1×，不影响下面的数据加载
    this.speed = PlaybackSettings.read(ctx);
    // 字义与笔画互不依赖：字义读不到就少一个分段，不拖慢笔画
    LexiconLoader.get().ensureLoaded(ctx).then(() => {
      const entry: LexEntry | undefined = LexiconLoader.get().get(this.char);
      if (entry !== undefined) {
        this.gloss = entry.gloss;
        this.words = entry.words;
        this.hasLexicon = true;
      }
    }).catch((err: Error) => {
      Logger.warn(`读取「${this.char}」字义失败：${err.message}`);
    });
    // 名句与字义也互不依赖：没有匹配的字不显示卡片
    PoemLineLoader.get().ensureLoaded(ctx).then(() => {
      this.poemLines = PoemLineLoader.get().get(this.char);
    }).catch((err: Error) => {
      Logger.warn(`读取「${this.char}」名句失败：${err.message}`);
    });
    // 简繁对照与笔画也互不依赖：读不到就不显示互链，不影响笔顺
    VariantLoader.get().ensureLoaded(ctx).then(() => {
      const variants: VariantLoader = VariantLoader.get();
      this.tradOnly = variants.isTraditionalOnly(this.char);
      if (this.tradOnly) {
        this.traditionalOf = variants.simplifiedForm(this.char);
      } else {
        this.tradForms = variants.traditionalForms(this.char);
      }
    }).catch((err: Error) => {
      Logger.warn(`读取「${this.char}」简繁对照失败：${err.message}`);
    });
    // 1.4.0：新索引优先；失败时上面的旧 VariantLoader 仍然兜底
    VariantStore.get().ensureLoaded(ctx).then(() => {
      this.refreshVariant();
    }).catch((err: Error) => {
      Logger.warn(`读取 1.4.0 简繁数据失败：${err.message}`);
    });
    const loader: StrokeDataLoader = StrokeDataLoader.get();
    loader.ensureIndex(ctx)
      .then(async () => {
        await VariantStore.get().ensureLoaded(ctx);
        const meta: CharMeta | undefined = loader.getMeta(this.char);
        if (meta === undefined && !loader.hasStrokeData(this.char)) {
          const store: VariantStore = VariantStore.get();
          const trad = store.getTraditional();
          const supplement = trad === undefined ? undefined : trad.metaOf(this.char);
          if (supplement !== undefined) {
            // 70,226 外的 49 个繁体/异体：只有元数据，没有分笔几何
            this.pinyin = supplement.pinyin;
            this.radical = supplement.radical;
            this.radicalMain = supplement.radical;
            this.radicalStandard = false;
            this.strokeCount = supplement.strokeCount;
            this.tghzLevel = 0;
            this.glyphRisk = true;
            this.noStrokes = true;
            this.loaded = true;
            HistoryStore.get().record(ctx, this.char).catch((err: Error) => {
              Logger.warn(`记录查字失败：${err.message}`);
            });
            return;
          }
          // 字表外的字（扩展 B 等）：不是「暂无分笔数据」，是根本没有这个字
          Logger.warn(`字表里没有「${this.char}」`);
          this.failed = true;
          return;
        }
        // 字确实存在才记：失败的、字表外的字不进查字记录。
        // 不 await —— 记录写盘失败不该拖慢或打断查字本身。
        HistoryStore.get().record(ctx, this.char).catch((err: Error) => {
          Logger.warn(`记录查字失败：${err.message}`);
        });
        if (meta !== undefined) {
          this.pinyin = meta.pinyin;
          this.radical = meta.radical;
          this.radicalMain = meta.radicalMain;
          this.radicalStandard = meta.radicalStandard;
        }
        this.strokeCount = loader.getStrokeCount(this.char);
        this.tghzLevel = loader.getTghzLevel(this.char);
        this.glyphRisk = loader.mayLackGlyph(this.char);
        if (!loader.hasStrokeData(this.char)) {
          // 扩字后的生僻字：只有拼音/部首/笔画数，没有分笔几何
          this.noStrokes = true;
          this.loaded = true;
          return;
        }
        const d: CharStrokeData | undefined = await loader.loadChar(ctx, this.char);
        if (d === undefined) {
          Logger.warn(`「${this.char}」标了有分笔数据，但分片里取不到`);
          this.failed = true;
          return;
        }
        this.dataRef = d;
        this.loaded = true;
      })
      .catch((err: Error) => {
        Logger.error(`加载「${this.char}」失败：${err.message}`);
        this.failed = true;
      });
  }

  private total(): number {
    return this.dataRef.strokes.length;
  }

  /** 有简释或名句，才显示「字义」分段 / 右栏 */
  private hasExtras(): boolean {
    return this.hasLexicon || this.poemLines.length > 0;
  }

  /** 规范级别名称（只在 tghzLevel > 0 时调用） */
  private tghzName(): string {
    if (this.tghzLevel === 1) {
      return '一级字（常用）';
    }
    if (this.tghzLevel === 2) {
      return '二级字（通用）';
    }
    return '三级字（较生僻）';
  }

  /**
   * 量取容器尺寸变化 → 重算板面边长。
   * 折叠展开、旋转、进/出分栏、拖分屏条都会走到这里。
   */
  private onStageChanged(boxW: number, boxH: number): void {
    const side: number = LayoutMath.boardSide(boxW, boxH);
    if (side !== this.boardSide) {
      this.boardSide = side;
    }
  }

  private play(): void {
    if (this.total() === 0) {
      return;
    }
    this.playing = true;
    this.drawn = 0;
    this.current = 0;
    this.stopToken++;
    this.playToken++; // 画布从第 0 笔开始并自行接力
  }

  private reset(): void {
    this.playing = false;
    this.drawn = 0;
    this.current = 0;
    this.stopToken++;
  }

  private prevStroke(): void {
    if (this.playing || this.drawn === 0) {
      return;
    }
    this.stopToken++;
    this.drawn--;
  }

  private nextStroke(): void {
    if (this.playing || this.drawn >= this.total()) {
      return;
    }
    this.stopToken++;
    this.drawn++;
  }

  /** 手机端切换「笔顺 / 字义」。切走时画布会被移除，先停掉接力动画 */
  private switchTab(next: number): void {
    if (this.tab === next) {
      return;
    }
    if (this.playing) {
      this.playing = false;
      this.current = this.drawn;
      this.stopToken++;
    }
    this.tab = next;
  }

  /** 部首显示：字形附形 + 括号里的规范主部首（相同时只显示一个） */
  private radicalLabel(): string {
    if (this.radicalMain.length > 0 && this.radicalMain !== this.radical) {
      return `${this.radical}（${this.radicalMain}）`;
    }
    return this.radical;
  }

  /**
   * 简繁互跳。与列表页同一套规矩：宽屏（本页已经分两栏）就地换字，
   * 窄屏压栈 —— 否则在平板上连着点几个繁体形，返回要按好几次。
   */
  private openVariant(ch: string): void {
    if (ch.length === 0 || ch === this.char) {
      return;
    }
    const names: string[] = this.navStack.getAllPathName();
    const top: string = names.length > 0 ? names[names.length - 1] : '';
    if (this.twoPane && top === 'CharDetail') {
      this.navStack.replacePathByName('CharDetail', new CharRouteParam(ch));
      return;
    }
    this.navStack.pushPathByName('CharDetail', new CharRouteParam(ch));
  }

  /** 字头下的简繁关系：繁体专用字回链规范字，规范字列出繁体形，都可点 */
  /** 1.4.0 字形卡：一句话 + 字形芯片，不再平铺四个抽象术语 */
  @Builder
  glyphCard() {
    if (this.variantChips.length > 1 || this.variantSummary.length > 0 || this.variantNote.length > 0) {
      Column() {
        Row() {
          Text('字形')
            .fontSize(13)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          Text(` · ${RegionSettings.regionLabel(RegionSettings.cachedRegion())}`)
            .fontSize(11)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .layoutWeight(1)
        }
        .width('100%')
        .margin({ bottom: 6 })

        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
          ForEach(this.variantChips, (chip: VariantChip, index: number) => {
            Row() {
              Text(chip.label)
                .fontSize(9)
                .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
                .margin({ right: 3 })
              Text(chip.char)
                .fontSize(20)
                .fontWeight(FontWeight.Medium)
                .fontColor(chip.char === this.char ? AppConstants.COLOR_TEXT_PRIMARY : AppConstants.COLOR_VERMILION)
            }
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .margin({ right: 8, bottom: 4 })
            .borderRadius(6)
            .backgroundColor(AppConstants.COLOR_CARD_BG)
            .border({
              width: 1,
              color: chip.char === this.char ? AppConstants.COLOR_HAIRLINE : AppConstants.COLOR_VERMILION
            })
            .onClick(() => {
              if (chip.char !== this.char) {
                this.openVariant(chip.char);
              }
            })
          }, (chip: VariantChip, index: number) => `${chip.char}-${index}`)
        }
        .width('100%')

        if (this.variantSummary.length > 0) {
          Text(this.variantSummary)
            .fontSize(13)
            .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
            .lineHeight(20)
            .width('100%')
            .margin({ top: 6 })
        }
        if (this.variantNote.length > 0) {
          Text(this.variantNote)
            .fontSize(11)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .lineHeight(17)
            .width('100%')
            .margin({ top: 4 })
        }
      }
      .width('100%')
      .padding(14)
      .backgroundColor(AppConstants.COLOR_CARD_BG)
      .borderRadius(12)
      .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
      .margin({ bottom: 12 })
    }
  }

  @Builder
  variantLine() {
    if (this.tradOnly && this.traditionalOf.length > 0) {
      Row() {
        Text('繁体字')
          .fontSize(13)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        Text(' · 规范字 ')
          .fontSize(13)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        Text(this.traditionalOf)
          .fontSize(20)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppConstants.COLOR_VERMILION)
          .decoration({ type: TextDecorationType.Underline, color: AppConstants.COLOR_VERMILION })
          .onClick(() => this.openVariant(this.traditionalOf))
      }
      .alignItems(VerticalAlign.Center)
      .width('100%')
      .margin({ bottom: 8 })
    } else if (this.tradForms.length > 0) {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        Text('繁体')
          .fontSize(13)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .margin({ right: 6 })
        ForEach(this.tradForms, (form: string) => {
          Text(form)
            .fontSize(20)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppConstants.COLOR_VERMILION)
            .decoration({ type: TextDecorationType.Underline, color: AppConstants.COLOR_VERMILION })
            .margin({ right: 10 })
            .onClick(() => this.openVariant(form))
        }, (form: string) => form)
      }
      .width('100%')
      .margin({ bottom: 8 })
    }
  }

  /** 字头小注：拼音 + 部首 + 规范级别（板面、字义页共用） */
  @Builder
  infoHeader() {
    Column() {
      if (this.missingGlyph()) {
        Text(`系统字体缺此字形 · ${this.codePointLabel()}`)
          .fontSize(12)
          .fontColor(AppConstants.COLOR_VERMILION)
          .width('100%')
          .margin({ bottom: 6 })
      }
      // 拼音和部首是孩子认字时最先看的注音信息，字号要压得住格子。
      Row() {
        Text(this.pinyin)
          .fontSize(22)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
          .layoutWeight(1)
        if (this.radical.length > 0) {
          Row() {
            Text('部首')
              .fontSize(13)
              .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            Text(this.radicalLabel())
              .fontSize(this.radicalLabel().length > 2 ? 17 : 20)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppConstants.COLOR_VERMILION)
              .margin({ left: 4 })
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: 10, right: 10, top: 2, bottom: 2 })
          .borderRadius(14)
          .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
        }
      }
      .alignItems(VerticalAlign.Center)
      .width('100%')
      .margin({ bottom: 4 })

      // 通用规范汉字表级别：规范字标出一/二/三级，表外字明示未收入
      if (this.tghzLevel > 0) {
        Text() {
          Span('通用规范汉字表 · ').fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          Span(this.tghzName())
            .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
            .fontWeight(FontWeight.Medium)
        }
        .fontSize(13)
        .width('100%')
        .margin({ bottom: 8 })
      } else {
        Text('未收入通用规范汉字表')
          .fontSize(13)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .width('100%')
          .margin({ bottom: 8 })
      }

      // 画数：与安卓信息行对齐，字义页也能直接看到
      if (this.total() > 0) {
        Text(`${this.total()} 画`)
          .fontSize(13)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .width('100%')
          .margin({ bottom: 8 })
      }

    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** 意思卡 */
  @Builder
  meaningCard() {
    Column() {
      Text('意思')
        .fontSize(13)
        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        .margin({ bottom: 8 })
      Text(this.gloss)
        .fontSize(17)
        .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
        .lineHeight(30)
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .borderRadius(12)
    .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
    .margin({ bottom: 12 })
  }

  /** 组词卡：词用芯片排，多了自动换行 */
  @Builder
  wordsCard() {
    Column() {
      Text('组词')
        .fontSize(13)
        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        .margin({ bottom: 10 })
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
        ForEach(this.words, (word: string) => {
          Row() {
            Text(word)
              .fontSize(16)
              .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
              .textAlign(TextAlign.Center)
          }
          .height(34)
          .alignItems(VerticalAlign.Center)
          .padding({ left: 12, right: 12 })
          .margin({ right: 8, bottom: 8 })
          .borderRadius(8)
          .backgroundColor(AppConstants.COLOR_PAGE_BG)
          .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
        }, (word: string) => word)
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .borderRadius(12)
    .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
    .margin({ bottom: 12 })
  }

  /** 名句出处：《篇名》 作者（朝代） */
  private poemSource(item: PoemLine): string {
    const dynasty: string = item.dynasty.length > 0 ? `（${item.dynasty}）` : '';
    return `《${item.title}》 ${item.author}${dynasty}`;
  }

  /** 名句卡：一年级诵读本里的原句，最多两句 */
  @Builder
  poemCard() {
    Column() {
      Text('名句')
        .fontSize(13)
        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        .margin({ bottom: 10 })
      ForEach(this.poemLines, (item: PoemLine, index: number) => {
        Column() {
          Text(item.text)
            .fontSize(17)
            .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
            .lineHeight(30)
            .width('100%')
          Text(this.poemSource(item))
            .fontSize(13)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .lineHeight(20)
            .width('100%')
            .margin({ top: 2 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .margin({ bottom: index < this.poemLines.length - 1 ? 12 : 0 })
      }, (item: PoemLine) => `${item.poemId}:${item.text}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .borderRadius(12)
    .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
    .margin({ bottom: 12 })
  }

  /** 顶栏右侧：练习 / 描红（与安卓一致） */
  @Builder
  headerMenus() {
    Row() {
      Text('练习')
        .fontSize(14)
        .fontColor(AppConstants.COLOR_VERMILION)
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .onClick(() => {
          this.navStack.pushPathByName('Practice', new CharRouteParam(this.char));
        })
      if (this.loaded) {
        Text('描红')
          .fontSize(14)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .onClick(() => {
            this.navStack.pushPathByName('Trace', new CharRouteParam(this.char));
          })
      }
    }
  }

  /** 手机端「笔顺 / 字义」分段开关 */
  @Builder
  tabBar() {
    Row() {
      Row() {
        // Text 自己带 layoutWeight 时内容区不一定撑满，textAlign 会失效；
        // 用 Row 占权重、Text 宽 100% 才能真正居中。
        Row() {
          Text('笔顺')
            .fontSize(14)
            .fontWeight(this.tab === 0 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.tab === 0 ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_SECONDARY)
            .textAlign(TextAlign.Center)
            .width('100%')
        }
        .layoutWeight(1)
        .height(34)
        .alignItems(VerticalAlign.Center)
        .borderRadius(8)
        .backgroundColor(this.tab === 0 ? AppConstants.COLOR_INK : Color.Transparent)
        .onClick(() => this.switchTab(0))

        Row() {
          Text('字义')
            .fontSize(14)
            .fontWeight(this.tab === 1 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.tab === 1 ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_SECONDARY)
            .textAlign(TextAlign.Center)
            .width('100%')
        }
        .layoutWeight(1)
        .height(34)
        .alignItems(VerticalAlign.Center)
        .borderRadius(8)
        .backgroundColor(this.tab === 1 ? AppConstants.COLOR_INK : Color.Transparent)
        .onClick(() => this.switchTab(1))
      }
      .width('100%')
      .padding(3)
      .backgroundColor(AppConstants.COLOR_CARD_BG)
      .borderRadius(10)
      .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 10 })
    .constraintSize({ maxWidth: AppConstants.CONTENT_MAX_WIDTH })
  }

  /** 手机端字义页：没有板面，整页滚动 */
  @Builder
  meaningPage() {
    Scroll() {
      Column() {
        this.infoHeader()
        this.glyphCard()
        if (this.gloss.length > 0) {
          this.meaningCard()
        }
        if (this.words.length > 0) {
          this.wordsCard()
        }
        if (this.poemLines.length > 0) {
          this.poemCard()
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 4, bottom: 24 })
      .constraintSize({ maxWidth: AppConstants.CONTENT_MAX_WIDTH })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    // Scroll 的 align(Top) 同时把窄内容水平居中
    .align(Alignment.Top)
  }

  /** 平板右栏：字义卡 + 组词卡 + 分隔线 + 原有控制，整栏可滚 */
  @Builder
  sidePanel() {
    Scroll() {
      Column() {
        this.glyphCard()
        if (this.gloss.length > 0) {
          this.meaningCard()
        }
        if (this.words.length > 0) {
          this.wordsCard()
        }
        if (this.poemLines.length > 0) {
          this.poemCard()
        }
        Divider()
          .strokeWidth(1)
          .color(AppConstants.COLOR_HAIRLINE)
          .margin({ top: 18, bottom: 18 })
        this.strokeControls()
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 4, bottom: 24 })
    }
    .width(AppConstants.PANE_PANEL_WIDTH)
    .height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  /** 配速：0.5× / 1× / 1.5× / 2×，存本机；播放中改会重播当前笔 */
  private changeSpeed(value: number): void {
    if (value === this.speed) {
      return;
    }
    this.speed = value;
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      return;
    }
    PlaybackSettings.save(ctx, value).catch((err: Error) => {
      Logger.warn(`保存配速失败：${err.message}`);
    });
  }

  @Builder
  speedRow() {
    Row() {
      Text('配速')
        .fontSize(13)
        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        .margin({ right: 8 })

      ForEach(AppConstants.ANIM_SPEED_LEVELS, (value: number) => {
        // 用 Button 而不是 Text：Button 的文字水平/垂直都天然居中，
        // Text 在权重分配的容器里会按内容宽布局，textAlign 不生效。
        Button(`${value}×`)
          .type(ButtonType.Normal)
          .fontSize(13)
          .fontColor(this.speed === value ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_PRIMARY)
          .height(32)
          .layoutWeight(1)
          .padding(0)
          .borderRadius(8)
          .backgroundColor(this.speed === value ? AppConstants.COLOR_INK : AppConstants.COLOR_CARD_BG)
          .border({
            width: 1,
            color: this.speed === value ? AppConstants.COLOR_INK : AppConstants.COLOR_HAIRLINE
          })
          .margin({ left: 6 })
          .onClick(() => {
            this.changeSpeed(value);
          })
      }, (value: number) => `${value}`)
    }
    .width('100%')
    .padding({ left: 8, right: 8 })
    .margin({ bottom: 12 })
  }

  /** 笔画控制（上一笔/下一笔、配速、播放/重置、开始练习） */
  @Builder
  strokeControls() {
    if (this.noStrokes) {
      // 扩字后的生僻字：没有分笔几何，只能给笔画数；
      // 扩展 B 区还可能连系统字形都没有，不能描红
      Column() {
        Text(`共 ${this.strokeCount} 画`)
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
          .margin({ bottom: 8 })
        if (this.glyphRisk) {
          Text('这个字属于扩展 B 区，系统字体通常没有它的字形，' +
            '这里会显示成「□ + 码位」。只能查拼音、部首和笔画数，不能描红或练习。')
            .fontSize(14)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .textAlign(TextAlign.Center)
            .lineHeight(22)
        } else {
          Text('这个字暂时没有分笔笔顺数据，可以先照着格子里灰色的字整字描红。')
            .fontSize(14)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .textAlign(TextAlign.Center)
            .lineHeight(22)
            .margin({ bottom: 20 })
          Button('照着写')
            .type(ButtonType.Normal)
            .borderRadius(8)
            .fontSize(16)
            .height(46)
            .width('100%')
            .backgroundColor(AppConstants.COLOR_INK)
            .fontColor(AppConstants.COLOR_ON_INK)
            .onClick(() => {
              this.navStack.pushPathByName('Trace', new CharRouteParam(this.char));
            })
        }
      }
      .width('100%')
      .padding({ left: 8, right: 8 })
      .margin({ bottom: this.twoPane ? 0 : 20 })
    } else {
      // 笔画控制
      Row() {
        Button('上一笔')
          .type(ButtonType.Normal)
          .borderRadius(8)
          .fontSize(15)
          .height(40)
          .backgroundColor(AppConstants.COLOR_CARD_BG)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
          .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
          .enabled(!this.playing && this.drawn > 0)
          .onClick(() => this.prevStroke())

        Text(`第 ${this.playing ? this.current + 1 : this.drawn} / ${this.total()} 笔`)
          .fontSize(16)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)

        Button('下一笔')
          .type(ButtonType.Normal)
          .borderRadius(8)
          .fontSize(15)
          .height(40)
          .backgroundColor(AppConstants.COLOR_CARD_BG)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
          .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
          .enabled(!this.playing && this.drawn < this.total())
          .onClick(() => this.nextStroke())
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .padding({ left: 8, right: 8 })
      .margin({ bottom: 16 })

      this.speedRow()

      // 操作按钮：主动作用墨色，红色只留给“正在写的那一笔”
      Row() {
        Button('播放笔顺')
          .type(ButtonType.Normal)
          .borderRadius(8)
          .fontSize(16)
          .height(46)
          .layoutWeight(1)
          .backgroundColor(AppConstants.COLOR_INK)
          .fontColor(AppConstants.COLOR_ON_INK)
          .enabled(!this.playing)
          .onClick(() => this.play())

        Button('重置')
          .type(ButtonType.Normal)
          .borderRadius(8)
          .fontSize(16)
          .height(46)
          .layoutWeight(1)
          .backgroundColor(AppConstants.COLOR_CARD_BG)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
          .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
          .margin({ left: 12 })
          .enabled(this.playing || this.drawn > 0)
          .onClick(() => this.reset())
      }
      .width('100%')
      .padding({ left: 8, right: 8 })
      .margin({ bottom: 12 })

      // 进入手写练习
      Row() {
        Button('开始练习')
          .type(ButtonType.Normal)
          .borderRadius(8)
          .fontSize(16)
          .height(46)
          .width('100%')
          .backgroundColor(AppConstants.COLOR_CARD_BG)
          .fontColor(AppConstants.COLOR_INK)
          .border({ width: 1.5, color: AppConstants.COLOR_INK })
          .onClick(() => {
            this.navStack.pushPathByName('Practice', new CharRouteParam(this.char));
          })
      }
      .width('100%')
      .padding({ left: 8, right: 8 })
      .margin({ bottom: this.twoPane ? 0 : 20 })
    }
  }

  build() {
    NavDestination() {
      Column() {
        if (this.failed) {
          Column() {
            Text('这个字暂时没有笔画数据').fontSize(16).fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (!this.loaded) {
          Column() {
            LoadingProgress().width(48).height(48).color(AppConstants.COLOR_INK)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          // 外层只负责量尺寸：**不受限宽影响** —— 若把 maxWidth 也压在这一层，
          // 就会出现「限宽 → 量到 560 → 判成单栏 → 继续限宽」的死锁
          Column() {
            // 手机：有字义或名句才出现分段；平板不分段
            if (!this.twoPane && this.hasExtras()) {
              this.tabBar()
            }
            if (!this.twoPane && this.hasExtras() && this.tab === 1) {
              this.meaningPage()
            } else {
              Flex({
                // 一棵树两种排布：页面自己够宽（≥PANE_MIN_WIDTH）就左右分栏，否则上下单栏。
                // 用 Flex 换主轴而不是 if/else 写两份 —— 换断点时板面不重建，
                // 正在播放的笔顺动画不会被打断。
                direction: this.twoPane ? FlexDirection.Row : FlexDirection.Column,
                // Flex 的交叉轴默认是 Start（Row/Column 才是 Center），
                // 不写 Stretch，单栏时格子容器不会占满宽度 —— 而且现象很隐蔽
                alignItems: ItemAlign.Stretch
              }) {
                // ① 板面区
                Column() {
                  // 字头小注与格子同宽
                  Column() {
                    this.infoHeader()
                  }
                  .width(this.boardSide > 0 ? this.boardSide : '100%')

                  // 板面的**量取容器**：它拿到多少空间，田字格就从这里算。
                  // 量的是容器、钉的是内层边长 —— 不能用「画布 ctx 反读边长」那套，
                  // 那读到的是上一次排布的结果（折叠/旋转的头一帧就是错的）。
                  Column() {
                    if (this.boardSide > 0) {
                      // 田字格 + 笔画两层画布
                      Stack() {
                        TianZiGe()
                        if (this.noStrokes) {
                          // 没有分笔数据：整字用系统字体浅浅地垫在格子里，
                          // 孩子可以照着整字描红（描红页同样的画法）；
                          // 系统字体没字形时 CharGlyph 会画「□ + 码位」，不再是空白
                          CharGlyph({
                            ch: this.char,
                            glyphSize: this.boardSide * 0.72,
                            glyphColor: AppConstants.COLOR_GUIDE_FAINT
                          })
                        } else {
                          StrokeCanvas({
                            charData: this.dataRef,
                            drawnStrokes: this.drawn,
                            stopToken: this.stopToken,
                            playToken: this.playToken,
                            speed: this.speed,
                            onStrokeStart: (index: number) => {
                              this.current = index;
                            },
                            onStrokeDone: (index: number) => {
                              // 逐笔接力由画布自己完成，这里只维护计数与墨色
                              this.drawn = index + 1;
                            },
                            onPlayFinished: () => {
                              this.playing = false;
                            }
                          })
                        }
                      }
                      .width(this.boardSide)
                      .height(this.boardSide)
                    }
                  }
                  .width('100%')
                  .layoutWeight(1)
                  .justifyContent(FlexAlign.Center)
                  .onAreaChange((_o: Area, n: Area) => {
                    this.onStageChanged(LayoutMath.toVp(n.width), LayoutMath.toVp(n.height));
                  })
                }
                .layoutWeight(1)

                // ② 控制区：双栏时是靠右一列（有字义就把字义卡一并放进去），
                //    单栏时在下面一整块
                if (this.twoPane) {
                  if (this.hasExtras()) {
                    this.sidePanel()
                  } else {
                    // 二级、三级字没有字义/名句：维持原来的垂直居中控制栏
                    Column() {
                      this.strokeControls()
                    }
                    .width(AppConstants.PANE_PANEL_WIDTH)
                    .justifyContent(FlexAlign.Center)
                    .padding({ left: 12, right: 12 })
                  }
                } else {
                  Column() {
                    this.strokeControls()
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                }
              }
              .width('100%')
              .layoutWeight(1)
              // 单栏：一块居中的「纸」；双栏：板面和控制挨着，别中间空一大块
              .constraintSize({
                maxWidth: this.twoPane ? AppConstants.TWO_PANE_MAX_WIDTH : AppConstants.CONTENT_MAX_WIDTH
              })
            }
          }
          .width('100%')
          .height('100%')
          .onAreaChange((_o: Area, n: Area) => {
            const two: boolean = LayoutMath.twoPane(LayoutMath.toVp(n.width), LayoutMath.toVp(n.height));
            if (two !== this.twoPane) {
              this.twoPane = two;
            }
          })
        }
      }
      .width('100%')
      .height('100%')
    }
    .title(this.missingGlyph() ? '缺字形' : this.char)
    .menus(this.headerMenus())
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
  }
}
