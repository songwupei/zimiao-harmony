import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { CharMeta, StrokeDataLoader } from '../../../common/utils/StrokeDataLoader';
import {
  HistoryConst,
  HistoryGroup,
  HistoryMeta,
  HistoryRow,
  LookupRecord,
  MergeResult,
  ParseResult,
  backupFileName,
  buildBackupJson,
  formatClock,
  formatCsv,
  formatTxt,
  groupRows,
  levelText,
  parseBackup,
  reportFileName,
  toRows
} from '../../../common/utils/LookupHistory';
import { HistoryExport, SaveOutcome } from '../../../common/utils/HistoryExport';
import { HistoryStore } from '../../../common/utils/HistoryStore';
import { Logger } from '../../../common/utils/Logger';
import { CharGlyph } from '../../../common/components/CharGlyph';
import { CharRouteParam } from '../../char-detail/pages/CharDetailPage';

/** 路由参数：查字记录页不接参数，保留类是为了与 Settings/About 的路由写法一致 */
export class HistoryRouteParam {
}

/**
 * 查字记录页。
 *
 * 数据只存本机 `filesDir/lookup-history.json`（HistoryStore）。这一页负责：
 *   - 按本地日分组回看，点一行进详情；
 *   - 左滑删单条、清空全部；
 *   - 导出 CSV / TXT 报表，或按 STD-001 导出可导回来的 JSON 备份；
 *   - 从备份导入并合并（同字取最近时间、较大次数）。
 *
 * 导出走系统「另存为」，不需要任何权限。
 */
@Component
export struct HistoryPage {
  @Consume('navStack') navStack: NavPathStack;
  @State loading: boolean = true;
  @State records: LookupRecord[] = [];
  @State rows: HistoryRow[] = [];
  @State groups: HistoryGroup[] = [];
  @State showExportSheet: boolean = false;
  @State busy: boolean = false;
  @State errorText: string = '';
  /** 深浅模式切换时重建（颜色 getter 重新求值） */
  @StorageProp('colorModeTick') @Watch('onThemeChanged') colorModeTick: number = 0;
  @State themeVersion: number = 0;
  /** 宽屏时导出面板改成居中浮层，和列表页的筛选项一致 */
  @StorageProp('layoutWide') layoutWide: boolean = false;

  private ctx: common.Context | undefined = undefined;

  private onThemeChanged(): void {
    this.themeVersion++;
  }

  aboutToAppear(): void {
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      Logger.error('拿不到 HostContext，查字记录无法读取');
      this.errorText = '读不到应用上下文，请退出重试';
      this.loading = false;
      return;
    }
    this.ctx = ctx;
    // 记录里要补拼音/部首/笔画，先保证字库索引在
    const loader: StrokeDataLoader = StrokeDataLoader.get();
    loader.ensureIndex(ctx)
      .then(() => HistoryStore.get().ensureLoaded(ctx))
      .then(() => {
        this.refresh();
        this.loading = false;
      })
      .catch((err: Error) => {
        Logger.error(`读查字记录失败：${err.message}`);
        this.errorText = '读取查字记录失败，请退出重进';
        this.loading = false;
      });
  }

  /** 从详情返回时记录可能变了（同一个字次数 +1），重新读一遍 */
  private onShown(): void {
    if (this.loading || this.ctx === undefined) {
      return;
    }
    this.refresh();
  }

  private refresh(): void {
    const recs: LookupRecord[] = HistoryStore.get().getRecords();
    const loader: StrokeDataLoader = StrokeDataLoader.get();
    const metas: Map<string, HistoryMeta> = new Map<string, HistoryMeta>();
    for (let i = 0; i < recs.length; i++) {
      const ch: string = recs[i].char;
      const meta: CharMeta | undefined = loader.getMeta(ch);
      if (meta === undefined) {
        continue;
      }
      const radical: string = meta.radicalMain.length > 0 ? meta.radicalMain : meta.radical;
      metas.set(ch, new HistoryMeta(meta.pinyin, radical,
        loader.getStrokeCount(ch), loader.getTghzLevel(ch)));
    }
    this.records = recs;
    this.rows = toRows(recs, metas);
    this.groups = groupRows(this.rows, Date.now());
  }

  private metaLine(row: HistoryRow): string {
    const bits: string[] = [];
    if (row.pinyin.length > 0) {
      bits.push(row.pinyin);
    }
    if (row.radical.length > 0) {
      bits.push(row.radical);
    }
    if (row.strokes > 0) {
      bits.push(`${row.strokes}画`);
    }
    bits.push(levelText(row.level));
    return bits.join(' · ');
  }

  /** 宽屏换字规矩与列表页一致：栈顶已经是详情就就地换，不压栈 */
  private openDetail(ch: string): void {
    const meta: CharMeta | undefined = StrokeDataLoader.get().getMeta(ch);
    if (meta === undefined) {
      this.toast('这个字不在当前字库范围，去设置里打开扩展字库');
      return;
    }
    const names: string[] = this.navStack.getAllPathName();
    const top: string = names.length > 0 ? names[names.length - 1] : '';
    if (this.layoutWide && top === 'CharDetail') {
      this.navStack.replacePathByName('CharDetail', new CharRouteParam(ch));
      return;
    }
    this.navStack.pushPathByName('CharDetail', new CharRouteParam(ch));
  }

  private onHeaderAction(kind: string): void {
    if (this.busy) {
      return;
    }
    if (kind === 'import') {
      this.doImport();
    } else if (kind === 'export') {
      if (this.rows.length > 0) {
        this.showExportSheet = true;
      }
    } else if (kind === 'clear') {
      this.confirmClear();
    }
  }

  private confirmClear(): void {
    if (this.rows.length === 0) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '清空查字记录？',
      message: '清空后不能恢复。建议先导出一份备份。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清空',
        fontColor: AppConstants.COLOR_VERMILION,
        action: () => {
          this.doClear();
        }
      }
    });
  }

  private async doClear(): Promise<void> {
    const ctx: common.Context | undefined = this.ctx;
    if (ctx === undefined || this.busy) {
      return;
    }
    this.busy = true;
    try {
      await HistoryStore.get().clear(ctx);
      this.refresh();
      this.toast('已清空');
    } catch (err) {
      this.showMessage('清空失败', (err as Error).message);
    } finally {
      this.busy = false;
    }
  }

  private async doRemove(ch: string): Promise<void> {
    const ctx: common.Context | undefined = this.ctx;
    if (ctx === undefined || this.busy) {
      return;
    }
    this.busy = true;
    try {
      await HistoryStore.get().remove(ctx, ch);
      this.refresh();
    } catch (err) {
      this.showMessage('删除失败', (err as Error).message);
    } finally {
      this.busy = false;
    }
  }

  private async doExport(kind: string): Promise<void> {
    const ctx: common.Context | undefined = this.ctx;
    if (ctx === undefined || this.busy) {
      return;
    }
    this.showExportSheet = false;
    this.busy = true;
    try {
      const now: number = Date.now();
      let content: string = '';
      let name: string = '';
      let suffixes: string[] = [];

      if (kind === 'csv') {
        content = formatCsv(this.rows);
        name = reportFileName('csv', now);
        suffixes = ['.csv'];
      } else if (kind === 'txt') {
        content = formatTxt(this.rows, now);
        name = reportFileName('txt', now);
        suffixes = ['.txt'];
      } else {
        content = buildBackupJson(this.records, HistoryExport.appVersion(),
          HistoryExport.deviceName(), HistoryExport.exportedAtIso(),
          HistoryStore.get().getKeep());
        name = backupFileName(now);
        suffixes = ['.json'];
      }

      const outcome: SaveOutcome = await HistoryExport.saveText(ctx, content, name, suffixes);
      if (outcome.saved) {
        this.toast(kind === 'json' ? '备份已导出' : '已导出');
      }
    } catch (err) {
      this.showMessage('导出失败', this.errText(err));
    } finally {
      this.busy = false;
    }
  }

  private async doImport(): Promise<void> {
    const ctx: common.Context | undefined = this.ctx;
    if (ctx === undefined || this.busy) {
      return;
    }
    this.busy = true;
    try {
      const uri: string = await HistoryExport.pickBackup(ctx);
      if (uri.length === 0) {
        return;
      }
      const text: string = HistoryExport.readUriText(uri);
      const parsed: ParseResult = parseBackup(text);
      if (!parsed.ok) {
        this.showMessage('这个备份不能导入', parsed.message);
        return;
      }
      const result: MergeResult = await HistoryStore.get().importRecords(ctx,
        parsed.records, parsed.keep);
      this.refresh();
      this.showMessage('导入完成', this.importSummary(result));
    } catch (err) {
      this.showMessage('导入失败', this.errText(err));
    } finally {
      this.busy = false;
    }
  }

  private importSummary(result: MergeResult): string {
    if (result.added === 0 && result.updated === 0 && result.dropped === 0) {
      return '备份里没有新的查字记录。';
    }
    const parts: string[] = [];
    if (result.added > 0) {
      parts.push(`新增 ${result.added} 条`);
    }
    if (result.updated > 0) {
      parts.push(`更新 ${result.updated} 条`);
    }
    if (result.dropped > 0) {
      parts.push(`超出 ${HistoryConst.CAP} 条上限，${result.dropped} 条没有保留`);
    }
    return `${parts.join('，')}。`;
  }

  private errText(err: Object): string {
    const message: string = err instanceof Error ? err.message : JSON.stringify(err);
    return message.length > 0 ? message : '请稍后再试';
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
    } catch (err) {
      Logger.warn(`提示消息没弹出来：${(err as Error).message}`);
    }
  }

  private showMessage(title: string, message: string): void {
    this.getUIContext().showAlertDialog({
      title: title,
      message: message,
      confirm: {
        value: '知道了',
        action: () => {
        }
      }
    });
  }

  private sheetOptions(): SheetOptions {
    if (this.layoutWide) {
      const wide: SheetOptions = {
        preferType: SheetType.POPUP,
        width: 520,
        height: 400,
        dragBar: false,
        showClose: true,
        onDisappear: () => {
          this.showExportSheet = false;
        }
      };
      return wide;
    }
    const phone: SheetOptions = {
      height: 380,
      dragBar: true,
      showClose: true,
      onDisappear: () => {
        this.showExportSheet = false;
      }
    };
    return phone;
  }

  @Builder
  groupHeader(title: string) {
    Text(title)
      .fontSize(12)
      .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
      .width('100%')
      .padding({ left: 2, top: 14, bottom: 6 })
      .backgroundColor(AppConstants.COLOR_PAGE_BG)
  }

  @Builder
  rowView(row: HistoryRow) {
    Row() {
      // 缺字形的字（扩展 B/兼容区）画成「□ + 码位」，历史里也不留空白
      Column() {
        CharGlyph({
          ch: row.char,
          glyphSize: 28,
          glyphColor: AppConstants.COLOR_TEXT_PRIMARY
        })
      }
      .width(44)
      .justifyContent(FlexAlign.Center)

      Column() {
        if (row.known) {
          Text(this.metaLine(row))
            .fontSize(12)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else {
          Text('不在当前字库范围')
            .fontSize(12)
            .fontColor(AppConstants.COLOR_VERMILION)
        }
        if (row.count > 1) {
          Text(`查看 ${row.count} 次`)
            .fontSize(11)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .margin({ top: 2 })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 8 })

      Text(formatClock(row.at))
        .fontSize(12)
        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
    }
    .width('100%')
    .height(58)
    .padding({ left: 2, right: 4 })
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .border({ width: { bottom: 1 }, color: AppConstants.COLOR_HAIRLINE })
    .onClick(() => {
      this.openDetail(row.char);
    })
  }

  @Builder
  deleteAction(row: HistoryRow) {
    Row() {
      Text('删除')
        .fontSize(14)
        .fontColor(AppConstants.COLOR_ON_INK)
    }
    .height('100%')
    .padding({ left: 22, right: 22 })
    .backgroundColor(AppConstants.COLOR_VERMILION)
    .onClick(() => {
      this.doRemove(row.char);
    })
  }

  @Builder
  headerAction(label: string, enabled: boolean, kind: string) {
    Text(label)
      .fontSize(13)
      .fontColor(enabled ? AppConstants.COLOR_TEXT_PRIMARY : AppConstants.COLOR_TEXT_SECONDARY)
      .opacity(enabled ? 1 : 0.35)
      .enabled(enabled)
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .onClick(() => {
        this.onHeaderAction(kind);
      })
  }

  @Builder
  header() {
    Row() {
      Column() {
        Text(this.loading ? '读取中…' :
          (this.rows.length > 0 ? `共 ${this.rows.length} 个字` : '还没有记录'))
          .fontSize(13)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        Text('只保存在本机')
          .fontSize(11)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .margin({ top: 2 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      this.headerAction('导入', !this.busy && !this.loading, 'import')
      this.headerAction('导出', this.rows.length > 0 && !this.busy && !this.loading, 'export')
      this.headerAction('清空', this.rows.length > 0 && !this.busy && !this.loading, 'clear')
    }
    .width('100%')
    // 平板分栏后右栏可能很宽；一行字和元信息拉太开不好读，和列表页同宽居中
    .constraintSize({ maxWidth: AppConstants.LIST_MAX_WIDTH })
    .padding({ top: 8, bottom: 10 })
    .border({ width: { bottom: 1 }, color: AppConstants.COLOR_HAIRLINE })
  }

  @Builder
  emptyState() {
    Column() {
      Text('还没有查字记录')
        .fontSize(17)
        .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
      Text('查过的字会自动记在这里，只保存在本机。')
        .fontSize(13)
        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        .margin({ top: 8 })
        .textAlign(TextAlign.Center)
      Text('从备份导入')
        .fontSize(14)
        .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
        .padding({ left: 18, right: 18, top: 8, bottom: 8 })
        .margin({ top: 22 })
        .borderRadius(8)
        .border({ width: 1, color: AppConstants.COLOR_HAIRLINE })
        .onClick(() => {
          this.onHeaderAction('import');
        })
    }
    .layoutWeight(1)
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  exportOption(title: string, desc: string, kind: string) {
    Row() {
      Column() {
        Text(title)
          .fontSize(16)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
        Text(desc)
          .fontSize(12)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .margin({ top: 3 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: 14 })
    .onClick(() => {
      this.doExport(kind);
    })
  }

  @Builder
  exportSheet() {
    Column() {
      Column() {
        Text('导出查字记录')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
        Text('文件只保存到你选择的位置，不会上传。')
          .fontSize(12)
          .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
          .margin({ top: 4 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 20, right: 20, top: 18, bottom: 12 })

      Divider().color(AppConstants.COLOR_HAIRLINE)
      this.exportOption('CSV 表格', 'Excel / WPS 打开，方便排序统计', 'csv')
      Divider().color(AppConstants.COLOR_HAIRLINE)
      this.exportOption('TXT 文本', '适合打印或发微信', 'txt')
      Divider().color(AppConstants.COLOR_HAIRLINE)
      this.exportOption('JSON 备份', '含全部记录，可在本应用导入恢复', 'json')

      Text('备份文件按跨应用标准生成，换设备也能导回来。')
        .fontSize(11)
        .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
        .width('100%')
        .padding({ left: 20, right: 20, top: 14 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    NavDestination() {
      Column() {
        this.header()

        if (this.loading) {
          Column() {
            LoadingProgress().width(44).height(44).color(AppConstants.COLOR_INK)
            Text('读取查字记录…')
              .fontSize(13)
              .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
              .margin({ top: 12 })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.errorText.length > 0) {
          Column() {
            Text(this.errorText)
              .fontSize(14)
              .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
              .textAlign(TextAlign.Center)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.rows.length === 0) {
          this.emptyState()
        } else {
          List() {
            ForEach(this.groups, (group: HistoryGroup) => {
              ListItemGroup({ header: this.groupHeader(group.title) }) {
                ForEach(group.rows, (row: HistoryRow) => {
                  ListItem() {
                    this.rowView(row)
                  }
                  .swipeAction({ end: this.deleteAction(row) })
                }, (row: HistoryRow) => `${row.char}-${row.at}`)
              }
            }, (group: HistoryGroup) => group.key)
          }
          .width('100%')
          .constraintSize({ maxWidth: AppConstants.LIST_MAX_WIDTH })
          .layoutWeight(1)
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16 })
      .bindSheet(this.showExportSheet, this.exportSheet(), this.sheetOptions())
    }
    .title('查字记录')
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
    .onShown(() => {
      this.onShown();
    })
  }
}
