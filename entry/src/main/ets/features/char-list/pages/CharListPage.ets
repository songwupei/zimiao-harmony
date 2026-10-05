import { common } from '@kit.AbilityKit';
import { AppConstants } from '../../../common/constants/AppConstants';
import { StrokeDataLoader } from '../../../common/utils/StrokeDataLoader';
import { Logger } from '../../../common/utils/Logger';
import { CharRouteParam } from '../../char-detail/pages/CharDetailPage';
import { AboutRouteParam } from '../../about/pages/AboutPage';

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
 * 汉字列表页：搜索框 + 六列网格。
 */
@Component
export struct CharListPage {
  @Consume('navStack') navStack: NavPathStack;
  @State loading: boolean = true;
  @State keyword: string = '';
  @State totalCount: number = 0;
  @State shownCount: number = 0;

  private allChars: string[] = [];
  private source: CharListSource = new CharListSource();

  aboutToAppear(): void {
    const ctx: common.Context | undefined = this.getUIContext().getHostContext();
    if (ctx === undefined) {
      Logger.error('拿不到 HostContext，字表无法加载');
      this.loading = false;
      return;
    }
    StrokeDataLoader.get().ensureIndex(ctx)
      .then(() => {
        this.allChars = StrokeDataLoader.get().getCharList();
        this.totalCount = this.allChars.length;
        this.applyFilter('');
        this.loading = false;
      })
      .catch((err: Error) => {
        Logger.error(`字表加载失败：${err.message}`);
        this.loading = false;
      });
  }

  private applyFilter(raw: string): void {
    const kw: string = raw.trim();
    const list: string[] = kw.length === 0
      ? this.allChars
      : this.allChars.filter((c: string) => c.indexOf(kw) >= 0);
    this.shownCount = list.length;
    this.source.reload(list);
  }

  build() {
    Column() {
      // 搜索框
      TextInput({ placeholder: '查一个字', text: this.keyword })
        .width('100%')
        .height(44)
        .borderRadius(22)
        .backgroundColor(AppConstants.COLOR_CARD_BG)
        .padding({ left: 18, right: 18 })
        .margin({ top: 8, bottom: 8 })
        .onChange((value: string) => {
          this.keyword = value;
          this.applyFilter(value);
        })

      if (this.loading) {
        Column() {
          LoadingProgress().width(48).height(48).color(AppConstants.COLOR_ACCENT)
          Text('字表加载中…')
            .fontSize(14)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .margin({ top: 12 })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        Grid() {
          LazyForEach(this.source, (item: string) => {
            GridItem() {
              this.charCell(item)
            }
          }, (item: string) => item)
        }
        .columnsTemplate('repeat(6, 1fr)')
        .columnsGap(8)
        .rowsGap(8)
        .scrollBar(BarState.Off)
        .layoutWeight(1)
        .width('100%')

        Row() {
          Text(this.keyword.trim().length === 0
            ? `共 ${this.totalCount} 字`
            : `找到 ${this.shownCount} 字`)
            .fontSize(12)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)

          // 关于/开源许可入口（menus 不给图标在真机上渲染成空圆，改为文字按钮）
          Text('关于')
            .fontSize(12)
            .fontColor(AppConstants.COLOR_TEXT_SECONDARY)
            .padding(6)
            .onClick(() => {
              this.navStack.pushPathByName('About', new AboutRouteParam());
            })
        }
        .width('100%')
        .margin({ top: 4, bottom: 6 })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 12, right: 12 })
    .backgroundColor(AppConstants.COLOR_PAGE_BG)
  }

  @Builder
  charCell(ch: string) {
    Column() {
      Text(ch)
        .fontSize(30)
        .fontColor(AppConstants.COLOR_TEXT_PRIMARY)
    }
    .width('100%')
    .aspectRatio(1)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(AppConstants.COLOR_CARD_BG)
    .borderRadius(10)
    .border({ width: 1, color: AppConstants.COLOR_CARD_BORDER })
    .onClick(() => {
      this.navStack.pushPathByName('CharDetail', new CharRouteParam(ch));
    })
  }
}
