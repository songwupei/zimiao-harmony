import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { DictSettings, DictTierState } from '../../../common/utils/DictSettings';
import { DictCounts, StrokeDataLoader } from '../../../common/utils/StrokeDataLoader';
import { HistorySettings } from '../../../common/utils/HistorySettings';
import { ThemeMode, ThemeSettings } from '../../../common/utils/ThemeSettings';
import { RegionMode, RegionSettings } from '../../../common/utils/RegionSettings';
import { Logger } from '../../../common/utils/Logger';
import { HistoryRouteParam } from '../../history/pages/HistoryPage';

/** 路由参数：设置页不接参数，保留类是为了与 About/CharDetail 的路由写法一致 */
export class SettingsRouteParam {
}

/**
 * 设置页：字库范围。
 *
 * 两个开关是累加的（二号包含一号），与加载器的 tier 0/1/2 一一对应：
 *   全关     9,574 字，全部有分笔笔顺，可查、可描红、可练习；
 *   一号开  27,506 字，新增字可查、可整字描红，不能进练习；
 *   二号开  70,226 字，再新增的字系统字体多半没有字形，只能查字。
 *
 * 切换时先把可见字表切过去，再落盘；落盘失败就回退，避免“这次能用、
 * 重启又变回去”的不一致。
 */
@Component
export struct SettingsPage {
  @Consume('navStack') navStack: NavPathStack;
  @State tier1: boolean = false;
  @State tier2: boolean = false;
  @State loading: boolean = true;
  @State applying: boolean = false;
  @State currentCount: number = 0;
  @State baseCount: number = 0;
  @State baseTotal: number = 0;
  @State extACount: number = 0;
  @State extBCount: number = 0;
  @State errorText: string = '';
  /** 主题：跟随系统 / 浅色 / 深色 */
  @State themeMode: string = ThemeMode.SYSTEM;
  @State themeApplying: boolean = false;
  @State themeError: string = '';
  /** 字形标准：auto / cn / tw（只影响繁/正体标注） */
  @State regionMode: string = RegionMode.AUTO;
  @State regionApplying: boolean = false;
  @State regionError: string = '';
  /** 记录查字历史开关（默认开；关掉只停止新增，不删已有） */
  @State historyEnabled: boolean = true;
  @State historyApplying: boolean = false;
  @State historyError: string = '';
  /** 深浅模式切换时重建（颜色 getter 重新求值） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;
  @State themeVersion: number = 0;

  private ctx: common.Context | undefined = undefined;

  private onThemeChanged(): void {
    this.themeVersion++;
  }

  aboutToAppear(): void {
    this.ctx = this.getUIContext().getHostContext();
    if (this.ctx === undefined) {
      Logger.error('拿不到 HostContext，设置页无法读取字库');
      this.errorText = '读不到应用上下文，请退出重试';
      this.loading = false;
      return;
    }
    const ctx: common.Context = this.ctx;
    this.themeMode = ThemeSettings.read(ctx);
    this.regionMode = RegionSettings.read(ctx);
    this.historyEnabled = HistorySettings.read(ctx);
    const state: DictTierState = DictSettings.read(ctx);
    this.tier1 = state.tier1;
    this.tier2 = state.tier2;

    const loader: StrokeDataLoader = StrokeDataLoader.get();
    loader.ensureIndex(ctx)
      .then(() => loader.applyTiers(ctx, this.tier1, this.tier2))
      .then(() => {
        const counts: DictCounts = loader.getCounts();
        this.baseCount = counts.strokes;
        this.baseTotal = counts.base;
        this.extACount = counts.extA;
        this.extBCount = counts.extB;
        this.currentCount = loader.getCharList().length;
        this.loading = false;
      })
      .catch((err: Error) => {
        Logger.error(`设置页加载字库失败：${err.message}`);
        this.errorText = '字库加载失败，请退出重进';
        this.loading = false;
      });
  }

  /** 切换开关。tier2 为 true 时自动打开 tier1；关闭 tier1 时自动关闭 tier2 */
  private async changeTier(which: number, isOn: boolean): Promise<void> {
    const ctx: common.Context | undefined = this.ctx;
    if (ctx === undefined || this.loading || this.applying) {
      return;
    }
    let t1: boolean = this.tier1;
    let t2: boolean = this.tier2;
    if (which === 1) {
      t1 = isOn;
      if (!isOn) {
        t2 = false;
      }
    } else {
      t2 = isOn;
      if (isOn) {
        t1 = true;
      }
    }
    if (t1 === this.tier1 && t2 === this.tier2) {
      return;
    }

    const prev1: boolean = this.tier1;
    const prev2: boolean = this.tier2;
    this.tier1 = t1;
    this.tier2 = t2;
    this.applying = true;
    this.errorText = '';
    const loader: StrokeDataLoader = StrokeDataLoader.get();
    try {
      await loader.applyTiers(ctx, t1, t2);
      await DictSettings.save(ctx, t1, t2);
      this.currentCount = loader.getCharList().length;
    } catch (err) {
      Logger.error(`切换字库范围失败：${(err as Error).message}`);
      this.errorText = '设置没有保存成功，已恢复原来的字库范围';
      this.tier1 = prev1;
      this.tier2 = prev2;
      try {
        await loader.applyTiers(ctx, prev1, prev2);
        this.currentCount = loader.getCharList().length;
      } catch (revertErr) {
        Logger.error(`回退字库范围失败：${(revertErr as Error).message}`);
      }
    } finally {
      this.applying = false;
    }
  }

  /** 千分位：27506 → 27,506。设置页数字多，分行更好读 */
  private fmt(n: number): string {
    return `${n}`.replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  }

  private summary(): string {
    if (this.loading) {
      return '正在读取字库…';
    }
    if (this.tier2) {
      return `当前可用 ${this.fmt(this.currentCount)} 字：其中 ${this.fmt(this.baseCount)} 字有分笔笔顺，` +
        `可查、可描红、可练习；其余只能查字或整字描红。`;
    }
    if (this.tier1) {
      return `当前可用 ${this.fmt(this.currentCount)} 字：其中 ${this.fmt(this.baseCount)} 字可完整练习；` +
        `新增的 ${this.fmt(this.currentCount - this.baseCount)} 字可查、可整字描红，不能进练习。`;
    }
    return `当前可用 ${this.fmt(this.baseCount)} 字：每个字都有分笔笔顺，` +
      `查字、笔顺动画、练习打分都能正常使用。`;
  }

  @Builder
  tierRow(which: number) {
    Row() {
      Column() {
        Text(which === 1 ? '扩展字库' : '扩展 B 区字库（实验）')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
        Text(which === 1
          ? `增加 ${this.fmt(this.baseTotal - this.baseCount + this.extACount)} 个基本区生僻字和扩展 A 区字。` +
            `字能正常显示，可以整字描红，但没有分笔笔顺，不能进练习打分。`
          : `再增加 ${this.fmt(this.extBCount)} 个古字和方言字。` +
            `系统字体多半没有这些字，可能显示成方框；只能查字，不能描红或练习。`)
          .fontSize(13)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .lineHeight(20)
          .margin({ top: 4 })
        Text(this.loading ? '' : (which === 1
          ? `共 ${this.fmt(this.baseTotal + this.extACount)} 字`
          : `共 ${this.fmt(this.baseTotal + this.extACount + this.extBCount)} 字`))
          .fontSize(11)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .margin({ top: 6 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      // 加载中保留开关位置（只置灰），右侧固定槽位转小圈 —— 整行不跳
      Toggle({ type: ToggleType.Switch, isOn: which === 1 ? this.tier1 : this.tier2 })
        .selectedColor(AppConstants.COLOR_INK)
        .enabled(!this.loading && !this.applying)
        .margin({ left: 12 })
        .onChange((isOn: boolean) => {
          this.changeTier(which, isOn);
        })
      Column() {
        if (this.applying) {
          LoadingProgress()
            .width(20)
            .height(20)
            .color(AppConstants.COLOR_INK)
        }
      }
      .width(20)
      .height(20)
      .margin({ left: 8 })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: 16, bottom: 16 })
  }

  /**
   * 换主题：先切应用配置（系统组件跟着变），再换调色板、落盘。
   * 固定浅/深立刻重绘；跟随系统交给 EntryAbility 的 onConfigurationUpdate。
   */
  private async changeTheme(mode: string): Promise<void> {
    const ctx: common.Context | undefined = this.ctx;
    if (ctx === undefined || this.themeApplying || mode === this.themeMode) {
      return;
    }
    const prev: string = this.themeMode;
    this.themeMode = mode;
    this.themeApplying = true;
    this.themeError = '';
    try {
      // 先更新 cached：setColorMode 可能同步触发 onConfigurationUpdate，
      // 那边读 cached() 决定系统栏颜色，不能等 save 之后
      ThemeSettings.setCached(mode);
      ThemeSettings.applyColorMode(ctx, mode);
      if (mode === ThemeMode.SYSTEM) {
        // setColorMode(NOT_SET) 之后配置通常已同步更新；没更新的情况由
        // EntryAbility.onConfigurationUpdate 兜底
        ThemeSettings.applyPalette(ThemeSettings.systemDark(ctx));
      } else {
        ThemeSettings.applyPalette(mode === ThemeMode.DARK);
      }
      await ThemeSettings.save(ctx, mode);
    } catch (err) {
      Logger.error(`切换主题失败：${(err as Error).message}`);
      this.themeMode = prev;
      this.themeError = '主题没有保存成功，已恢复原来的设置';
      ThemeSettings.setCached(prev);
      try {
        ThemeSettings.applyColorMode(ctx, prev);
        if (prev === ThemeMode.SYSTEM) {
          ThemeSettings.applyPalette(ThemeSettings.systemDark(ctx));
        } else {
          ThemeSettings.applyPalette(prev === ThemeMode.DARK);
        }
      } catch (revertErr) {
        Logger.error(`回退主题失败：${(revertErr as Error).message}`);
      }
    } finally {
      this.themeApplying = false;
    }
  }

  private async changeRegion(mode: string): Promise<void> {
    const ctx: common.Context | undefined = this.ctx;
    if (ctx === undefined || this.regionApplying || mode === this.regionMode) {
      return;
    }
    const prev: string = this.regionMode;
    this.regionMode = mode;
    this.regionApplying = true;
    this.regionError = '';
    try {
      await RegionSettings.save(ctx, mode);
    } catch (err) {
      Logger.error(`保存字形标准失败：${(err as Error).message}`);
      this.regionMode = prev;
      this.regionError = '字形标准没有保存成功，已恢复原来的设置';
    } finally {
      this.regionApplying = false;
    }
  }

  private async changeHistory(isOn: boolean): Promise<void> {
    const ctx: common.Context | undefined = this.ctx;
    if (ctx === undefined || this.historyApplying) {
      return;
    }
    const prev: boolean = this.historyEnabled;
    this.historyEnabled = isOn;
    this.historyApplying = true;
    this.historyError = '';
    try {
      await HistorySettings.save(ctx, isOn);
    } catch (err) {
      Logger.error(`保存查字记录开关失败：${(err as Error).message}`);
      this.historyEnabled = prev;
      this.historyError = '记录开关没有保存成功，已恢复原来的设置';
    } finally {
      this.historyApplying = false;
    }
  }

  @Builder
  themeOption(label: string, mode: string) {
    Text(label)
      .fontSize(14)
      .fontWeight(this.themeMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.themeMode === mode ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(34)
      .lineHeight(34)
      .layoutWeight(1)
      .borderRadius(8)
      .backgroundColor(this.themeMode === mode ? AppConstants.COLOR_INK : Color.Transparent)
      .onClick(() => {
        this.changeTheme(mode);
      })
  }

  @Builder
  themeSection() {
    Text('主题')
      .fontSize(20)
      .fontWeight(FontWeight.Medium)
      .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
      .margin({ top: 8, bottom: 6 })

    Text('默认跟随系统。选浅色或深色后，应用不再随系统切换。')
      .fontSize(13)
      .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
      .lineHeight(21)
      .margin({ bottom: 12 })

    Row() {
      this.themeOption('跟随系统', ThemeMode.SYSTEM)
      this.themeOption('浅色', ThemeMode.LIGHT)
      this.themeOption('深色', ThemeMode.DARK)
    }
    .width('100%')
    .padding(3)
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .borderRadius(10)
    .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })

    if (this.themeError.length > 0) {
      Text(this.themeError)
        .fontSize(13)
        .fontColor(AppConstants.COLOR_VERMILION)
        .width('100%')
        .margin({ top: 8 })
    }
  }

  @Builder
  regionOption(label: string, mode: string) {
    Text(label)
      .fontSize(14)
      .fontWeight(this.regionMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.regionMode === mode ? AppConstants.COLOR_ON_INK : AppConstants.COLOR_TEXT_SECONDARY)
      .textAlign(TextAlign.Center)
      .height(34)
      .lineHeight(34)
      .layoutWeight(1)
      .backgroundColor(this.regionMode === mode ? AppConstants.COLOR_INK : Color.Transparent)
      .borderRadius(8)
      .onClick(() => {
        this.changeRegion(mode);
      })
  }

  @Builder
  regionSection() {
    Text('字形标准')
      .fontSize(20)
      .fontWeight(FontWeight.Medium)
      .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
      .margin({ top: 24, bottom: 6 })

    Text('默认跟随系统地区。只影响「繁 / 正体」的标注，搜索两边都认；界面语言不变。')
      .fontSize(13)
      .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
      .lineHeight(21)
      .margin({ bottom: 12 })

    Row() {
      this.regionOption('跟随系统', RegionMode.AUTO)
      this.regionOption('大陆', RegionMode.CN)
      this.regionOption('台湾', RegionMode.TW)
    }
    .width('100%')
    .padding(3)
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .borderRadius(10)
    .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })

    if (this.regionMode === RegionMode.AUTO) {
      Text(`当前跟随系统：${RegionSettings.regionLabel(RegionSettings.regionForMode(RegionMode.AUTO))}`)
        .fontSize(13)
        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        .width('100%')
        .margin({ top: 8 })
    }

    if (this.regionError.length > 0) {
      Text(this.regionError)
        .fontSize(13)
        .fontColor(AppConstants.COLOR_VERMILION)
        .width('100%')
        .margin({ top: 8 })
    }
  }

  @Builder
  historySection() {
    Divider()
      .color(AppConstants.COLOR_HAIRLINE)
      .margin({ top: 8, bottom: 22 })

    Text('查字记录')
      .fontSize(20)
      .fontWeight(FontWeight.Medium)
      .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
      .margin({ bottom: 6 })

    Text('查过的字会自动记在本机，方便回看。关掉只停止新增，已有记录不删。')
      .fontSize(13)
      .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
      .lineHeight(21)
      .margin({ bottom: 12 })

    Column() {
      Row() {
        Column() {
          Text('记录查字历史')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
          Text('只保存在本机；可随时在「查字记录」里清空或导出。')
            .fontSize(13)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .lineHeight(20)
            .margin({ top: 4 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Toggle({ type: ToggleType.Switch, isOn: this.historyEnabled })
          .selectedColor(AppConstants.COLOR_INK)
          .enabled(!this.historyApplying)
          .margin({ left: 12 })
          .onChange((isOn: boolean) => {
            this.changeHistory(isOn);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ left: 16, right: 16, top: 16, bottom: 16 })

      Divider().color(AppConstants.COLOR_HAIRLINE)

      Row() {
        Text('查看查字记录')
          .fontSize(15)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
          .layoutWeight(1)
        Text('›')
          .fontSize(20)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 14 })
      .onClick(() => {
        this.navStack.pushPathByName('History', new HistoryRouteParam());
      })
    }
    .width('100%')
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .borderRadius(12)
    .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })

    if (this.historyError.length > 0) {
      Text(this.historyError)
        .fontSize(13)
        .fontColor(AppConstants.COLOR_VERMILION)
        .width('100%')
        .margin({ top: 8 })
    }
  }

  build() {
    NavDestination() {
      Scroll() {
        Column() {
          this.themeSection()

          this.regionSection()

          Text('字库范围')
            .fontSize(20)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
            .margin({ top: 28, bottom: 6 })

          Text('默认只开有分笔笔顺的字，保证查到的每个字都能播放笔顺、进入练习。' +
            '默认字库也包含常用繁体字（如「國」「學」），列表里可以按「字形」筛选；' +
            '扩展字库用来查生僻字，属于可选功能。')
            .fontSize(13)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .lineHeight(21)
            .margin({ bottom: 18 })

          // 两个开关 + 当前状态
          Column() {
            this.tierRow(1)
            Divider()
              .color(AppConstants.COLOR_HAIRLINE)
            this.tierRow(2)
          }
          .width('100%')
          .padding({ left: 16, right: 16 })
          .backgroundColor(AppConstants.COLOR_CARD_BG)
          .borderRadius(12)
          .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })

          // 当前可用字数的口径
          Text(this.summary())
            .fontSize(13)
            .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
            .lineHeight(21)
            .width('100%')
            .padding(14)
            .margin({ top: 14 })
            .backgroundColor(AppConstants.COLOR_CARD_BG)
            .borderRadius(10)
            .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })

          if (this.tier2) {
            Text('提示：扩展 B 区的字在多数设备上没有字形，列表里会用「□ + 码位」代替显示。这是系统字体缺字，不是应用出错。')
              .fontSize(13)
              .fontColor(AppConstants.COLOR_VERMILION)
              .lineHeight(20)
              .width('100%')
              .padding(14)
              .margin({ top: 10 })
              .backgroundColor(AppConstants.COLOR_CARD_BG)
              .borderRadius(10)
              .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
          }

          if (this.errorText.length > 0) {
            Text(this.errorText)
              .fontSize(13)
              .fontColor(AppConstants.COLOR_VERMILION)
              .width('100%')
              .margin({ top: 10 })
          }

          // 口径说明：为什么默认关闭、为什么二号是实验
          Column() {
            Text('为什么默认关闭？')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
              .margin({ bottom: 6 })
            Text('只有带分笔笔顺数据的字，才能逐笔演示和练习打分。默认字库只放这些字，' +
              '所以每一个字都能“满分使用”。')
              .fontSize(13)
              .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
              .lineHeight(21)

            Text('为什么二号是“实验”？')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
              .margin({ top: 14, bottom: 6 })
            Text('扩展 B 区有四万多个字，手机和平板自带的字体基本都没有这些字形。' +
              '打开后可以按拼音或部首查字、看规范级别；系统字体没有的字，格子里会显示成「□ + 码位」。')
              .fontSize(13)
              .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
              .lineHeight(21)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: 22, bottom: 8 })

          this.historySection()
          Blank().height(24)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .constraintSize({ maxWidth: AppConstants.TEXT_MAX_WIDTH })
        .padding({ left: 20, right: 20 })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .title('设置')
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
  }
}
