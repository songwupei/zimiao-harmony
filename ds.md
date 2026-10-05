关于“字毅”这个名字，风险比“字苗”和“字芽”都要高。搜索结果显示，“字毅”已在第41类（教育娱乐） 有商标记录，这是一个直接冲突。虽然你定位为“工具类”，但应用市场审核时，名称若与已有教育类商标高度近似，被驳回的风险很大。另外，工商信息中也有多家以“字毅”命名的个体工商户和企业存续，虽然行业不直接相关，但会增加品牌混淆的可能性。

建议：除非你确认第41类“字毅”商标已失效或能获得授权，否则不建议使用。如果坚持要用，务必先在中国商标网做一次精确的商标状态查询。

---

🏗️ “字苗”ArkTS 工程搭建方案（可直接交给 Claude Code）

以下是一份结构化的工程搭建指令文档，涵盖了从环境配置到核心模块的完整执行步骤。

---

📋 工程搭建指令文档

项目代号：字苗
目标平台：HarmonyOS 7 (API 26)
核心依赖：cnchar（仅数据层）、ArkTS Canvas、华为 Account Kit

---

步骤 1：创建工程

```
在 DevEco Studio 中创建新工程：
- 模板：Application → Empty Ability
- 工程名称：ZiMiao
- Bundle Name：com.zimiao.app
- Compatible SDK：API 26 (HarmonyOS 7)
- Device Type：Phone（仅手机）
- Language：ArkTS
- Model：Stage Model
```

---

步骤 2：创建三层目录结构

```
在工程根目录下创建以下目录和文件：

/entry/src/main/ets/
├── common/                          # 公共能力层
│   ├── constants/
│   │   └── AppConstants.ets         # 颜色、尺寸、字库配置常量
│   ├── utils/
│   │   ├── StrokeDataLoader.ets     # 笔画数据加载器
│   │   ├── PathParser.ets           # SVG path 解析工具
│   │   └── Logger.ets               # 日志工具
│   └── components/
│       ├── StrokeCanvas.ets         # 笔顺绘制 Canvas 组件
│       └── TianZiGe.ets             # 田字格背景组件
│
├── features/                        # 基础特性层
│   ├── char-list/                   # 汉字列表模块
│   │   └── pages/
│   │       └── CharListPage.ets
│   ├── char-detail/                 # 汉字详情 + 笔顺动画模块
│   │   └── pages/
│   │       └── CharDetailPage.ets
│   └── practice/                    # 手写练习模块
│       └── pages/
│           └── PracticePage.ets
│
└── product/default/
    └── src/main/ets/
        ├── entryability/
        │   └── EntryAbility.ets
        └── pages/
            └── Index.ets            # 首页路由
```

---

步骤 3：数据层实现

3.1 放置数据文件

```
从 cnchar 源码提取笔画数据，转换为以下格式的 JSON：
/entry/src/main/resources/rawfile/stroke_data_basic.json
/entry/src/main/resources/rawfile/stroke_data_extended.json

单个汉字的 JSON 结构：
{
  "char": "一",
  "strokes": ["M ...", "M ..."],
  "medians": ["M ...", "M ..."]
}
```

3.2 实现 StrokeDataLoader.ets

```typescript
// 功能要求：
// 1. 异步加载 rawfile 中的 JSON 文件
// 2. 构建 Map<string, CharStrokeData> 索引
// 3. 提供 getByChar(char: string): CharStrokeData | undefined
// 4. 支持按字库等级（basic / extended）加载
// 5. 首次加载后缓存到内存
```

---

步骤 4：Canvas 渲染层实现

4.1 实现 StrokeCanvas.ets（核心组件）

```typescript
// 组件接口：
@Component
export struct StrokeCanvas {
  @Prop charData: CharStrokeData
  @Prop currentStrokeIndex: number
  @Prop drawingColor: string
  @Prop strokeWidth: number

  private context: CanvasRenderingContext2D

  build() {
    Canvas(this.context)
      .width('100%')
      .height('100%')
      .onReady(() => {
        // 初始化：绘制田字格背景 + 已完成的笔画
      })
  }

  // 方法：
  // - drawAllStrokes(): 绘制所有笔画（静态）
  // - drawStrokesUpTo(index: number): 绘制第 0 到 index 笔
  // - animateStroke(index: number): 动画绘制第 index 笔
  // - clearCanvas(): 清空画布
}
```

4.2 实现 PathParser.ets

```typescript
// 功能要求：
// 1. parsePath(pathStr: string): PathCommand[]
//    将 SVG path 字符串解析为命令数组
//    支持 M/L/C/Q/Z 指令
// 2. 将解析后的命令转换为 CanvasRenderingContext2D 的绘制调用
```

---

步骤 5：页面层实现

5.1 CharListPage.ets（汉字列表页）

```
功能：
- 顶部搜索框
- 汉字网格（每行 6 个，圆角卡片）
- 点击卡片跳转到 CharDetailPage，传递 char 参数
- 支持按部首/拼音筛选（v1 可先不做）
```

5.2 CharDetailPage.ets（汉字详情页，核心页面）

```
布局（从上到下）：
┌─────────────────────────────────┐
│  ← 返回        汉字：一          │  ← 顶部栏
├─────────────────────────────────┤
│                                 │
│        [田字格 + 笔顺动画]        │  ← StrokeCanvas 组件
│                                 │
├─────────────────────────────────┤
│  ◀ 上一笔    第 3/5 笔    下一笔 ▶ │  ← 笔画控制栏
├─────────────────────────────────┤
│  [播放动画]  [重置]  [开始练习]   │  ← 操作按钮
└─────────────────────────────────┘

状态变量：
- selectedChar: string
- currentStrokeIndex: number
- isAnimating: boolean
- animationSpeed: number

逻辑：
- onAppear: 加载字数据，初始化 Canvas
- 点击"播放动画": 逐笔调用 animateStroke()
- 点击"开始练习": 切换到 PracticePage
```

5.3 PracticePage.ets（手写练习页）

```
布局：
┌─────────────────────────────────┐
│  练习：一    进度：3/5           │
├─────────────────────────────────┤
│                                 │
│     [田字格 + 淡灰色笔画底图]      │
│     [用户手写笔迹层]              │
│                                 │
├─────────────────────────────────┤
│  [提交]  [重写]                  │
└─────────────────────────────────┘

逻辑：
- onTouch 事件采集用户笔迹点
- 提交时：将用户笔迹与标准中线路径做相似度比对
- 相似度算法：采样中线路径点，计算用户笔迹点到中线的平均距离
- 评分标准：平均距离 < 阈值 → 通过，否则提示重写
```

---

步骤 6：首页路由与导航

Index.ets

```typescript
// 使用 Navigation 组件管理页面路由
// 路由表：
// - 'CharList' → CharListPage
// - 'CharDetail' → CharDetailPage（参数：char）
// - 'Practice' → PracticePage（参数：char, strokeIndex）
```

---

步骤 7：华为账号登录（可选，v1 可先跳过）

如果 v1 不做账号体系，此步骤可跳过。

```
集成 Account Kit：
1. 在 AGC 中开通 Account Kit 服务
2. 在 module.json5 中声明权限：
   ohos.permission.ACCOUNT_MANAGER
3. 使用 HuaweiIDProvider 和 AuthenticationController
   获取用户 UnionID
4. 登录按钮放在"我的"页面（v1 可先隐藏）
```

---

步骤 8：验证清单

完成以上步骤后，逐项验证：

```
□ 工程能正常编译，无 ArkTS 语法错误
□ rawfile 中的 JSON 能成功加载和解析
□ Canvas 能绘制单个汉字的静态笔画
□ 逐笔动画能正常播放，速度可调
□ 田字格背景正确显示
□ 列表页点击汉字能跳转到详情页
□ 手写练习能采集笔迹并给出评分
□ 页面返回时状态正确重置
```

---

步骤 9：后续迭代（v2+）

```
- 学习进度追踪（完成字数、正确率）
- 错题本（记录评分不通过的汉字）
- 字帖 PDF 导出（端侧生成）
- 扩展字库按需下载
- 华为账号登录 + 进度云端同步
```

---

这份文档可以直接交给 Claude Code 执行。建议按步骤 1→3→4→5→8 的顺序推进，先跑通“列表 → 详情 → 笔顺动画”的核心链路，再叠加练习和字帖功能。如果 Claude Code 在执行中遇到 ArkTS API 的具体用法问题，可以随时把报错信息发给我，我来协助排查。