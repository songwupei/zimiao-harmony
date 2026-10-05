import { CharListPage } from '../features/char-list/pages/CharListPage';
import { CharDetailPage, CharRouteParam } from '../features/char-detail/pages/CharDetailPage';

/**
 * 首页：Navigation 路由壳。
 * 路由表：CharDetail（参数 CharRouteParam，见 features/char-detail）。
 */
@Entry
@Component
struct Index {
  @Provide('navStack') navStack: NavPathStack = new NavPathStack();

  @Builder
  pageMap(name: string, param: object) {
    if (name === 'CharDetail') {
      CharDetailPage({ char: (param as CharRouteParam).char })
    }
  }

  build() {
    Navigation(this.navStack) {
      CharListPage()
    }
    .title('字苗')
    .titleMode(NavigationTitleMode.Mini)
    .mode(NavigationMode.Stack)
    .navDestination(this.pageMap)
    .backgroundColor('#F7F5F2')
  }
}
