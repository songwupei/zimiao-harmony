import { CharListPage } from '../features/char-list/pages/CharListPage';
import { CharDetailPage, CharRouteParam } from '../features/char-detail/pages/CharDetailPage';
import { PracticePage } from '../features/practice/pages/PracticePage';

/**
 * 首页：Navigation 路由壳。
 * 路由表（参数统一用 CharRouteParam）：
 *   CharDetail — 汉字详情（笔顺动画）
 *   Practice   — 手写练习
 */
@Entry
@Component
struct Index {
  @Provide('navStack') navStack: NavPathStack = new NavPathStack();

  @Builder
  pageMap(name: string, param: object) {
    if (name === 'CharDetail') {
      CharDetailPage({ char: (param as CharRouteParam).char })
    } else if (name === 'Practice') {
      PracticePage({ char: (param as CharRouteParam).char })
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
