import { CharListPage } from '../features/char-list/pages/CharListPage';
import { CharDetailPage, CharRouteParam } from '../features/char-detail/pages/CharDetailPage';
import { PracticePage } from '../features/practice/pages/PracticePage';
import { AboutPage, AboutRouteParam } from '../features/about/pages/AboutPage';

/**
 * 首页：Navigation 路由壳。
 * 路由表（汉字相关路由参数统一用 CharRouteParam）：
 *   CharDetail — 汉字详情（笔顺动画）
 *   Practice   — 手写练习
 *   About      — 关于 / 开源许可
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
    } else if (name === 'About') {
      AboutPage()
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
    .menus([
      {
        value: '关于',
        action: () => {
          this.navStack.pushPathByName('About', new AboutRouteParam());
        }
      }
    ])
    .backgroundColor('#F7F5F2')
  }
}
