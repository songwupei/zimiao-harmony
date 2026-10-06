# 字苗 · 汉字笔顺学习（HarmonyOS）

给用常用字表学写字的场景做的 ArkTS 应用：汉字列表（搜索 / 拼音 / 部首 / 笔画筛选）→
详情（田字格 + 逐笔动画）→ 手写练习（描红校验）。视觉是「练字本」方向，见 NOTES.md 设计系统一节。

- 包名：`com.songwupei.zimiao`
- 目标：手机（phone）；`compatibleSdkVersion` 5.1.0(18)，可装在 API 26 的设备上
- 环境：`~/harmony/command-line-tools`（命令行套件，无需 DevEco Studio）

## 目录

```
entry/src/main/ets/
├── entryability/EntryAbility.ets
├── pages/Index.ets                     # Navigation 路由壳（CharDetail）
├── common/
│   ├── constants/AppConstants.ets      # 颜色 / 尺寸 / 动画参数
│   ├── utils/PathParser.ets            # SVG path（M/L/Q/C/Z）→ Path2D；中线采样
│   ├── utils/StrokeScorer.ets          # 练习评分：对称平均距离 + 起收笔端点约束
│   ├── utils/StrokeDataLoader.ets      # rawfile 分片加载 + LRU 缓存
│   └── components/
│       ├── TianZiGe.ets                # 田字格（外框 + 十字虚线）
│       └── StrokeCanvas.ets            # 笔顺绘制：静态层 + 动画层
└── features/
    ├── char-list/pages/CharListPage.ets
    ├── char-detail/pages/CharDetailPage.ets
    ├── practice/pages/PracticePage.ets # 手写练习：淡灰底图 + 按笔提交校验
    └── about/pages/
        ├── AboutPage.ets               # 关于 / 数据来源 / 许可全文
        └── PrivacyPage.ets             # 隐私政策（文本与商店提审同源）
entry/src/main/resources/rawfile/
├── strokes/index.json                  # 9574 字表 + 笔画数
├── strokes/b<hex>.json                 # 按 64 码点分桶的笔画数据
└── licenses/                           # Arphic Public License + 数据改动说明
tools/
├── extract-strokes.mjs                 # 笔画数据管线：hanzi-writer-data → rawfile
├── extract-meta.mjs                    # 元数据管线：拼音/部首（MMAH 字典）→ meta.json
├── make-icon.mjs                       # 生成甲骨文「字」应用图标
├── oracle/                             # 图标用的甲骨文字形（公有领域，附来源）
├── preview-render.mjs                  # 离线渲染预览（SVG → PNG，装真机前自检几何）
├── test-scorer.mjs                     # 评分器断言测试（复用真实实现与真实中线数据）
├── verify-data.mjs                     # 全量数据端到端校验（设备端取数公式 + 全路径解析）
├── build-and-sign.sh                   # 编译 + 签名（+ 装机，自用/调试线）
└── build-release.sh                    # 发布构建（发布证书优先，含发布不变式自查）
```

## 构建 / 装机

```bash
source ~/harmony/env.sh

# 只编译
./tools/build-and-sign.sh --unsigned

# 编译 + 签名 + 装到手机（需要 signature/zimiao-debug.p7b，见 signature/README.md）
./tools/build-and-sign.sh --install

# 发布构建（release 模式；有发布证书则用发布签名，没有则降级并警告）
./tools/build-release.sh
```

设备用无线调试时先 `hdc tconn <ip>:<端口>`。装机后启动：
`hdc shell aa start -a EntryAbility -b com.songwupei.zimiao`。

## 上架准备

- 提审材料（介绍文案/隐私要点/内容分级/截图清单/提审清单）：`docs/上架提审材料.md`
- 隐私政策：应用内「关于 → 隐私政策」，正文与商店用文本同源
  （`rawfile/licenses/PRIVACY-POLICY.txt`）
- 发布签名：AGC 的发布证书 + 发布 Profile 放到 `signature/zimiao-release.{cer,p7b}`
  后 `build-release.sh` 自动启用；当前仅有调试签名（只能自装/邀请测试）

## 数据管线

笔画数据来自 `hanzi-writer-data`（Make Me a Hanzi 衍生，**Arphic Public License**，
可商用但要附许可文件并注明改动）。许可文本随包放在 `rawfile/licenses/`，
应用内「关于」页会展示全文。

```bash
node tools/extract-strokes.mjs               # 自动下载（缓存到 tools/.cache）
node tools/extract-strokes.mjs --source DIR  # 或指定已解包目录
node tools/extract-meta.mjs                  # 拼音/部首（同上，自动下载或 --source FILE）
```

坐标系 1024×1024、y 轴朝上；每个字有 `strokes`（轮廓 SVG 路径，M/L/Q/C/Z）
和 `medians`（中线点列）。输出按 64 码点分桶，详情页按需加载单桶（~200KB）并做 LRU 缓存，
避免启动时解析 29MB 全量数据。

## 离线预览

不装机也能核对渲染几何：用真实数据 + 真实 PathParser 生成 SVG 帧，转成 PNG 看：

```bash
node tools/preview-render.mjs   # 产物在 tools/.cache/preview/*.png
```

## 测试

```bash
node tools/verify-data.mjs   # 9574 字全部能按设备端公式取到；11 万条路径全解析、形状校验
node tools/test-scorer.mjs   # 评分器：贴准/抖动/写歪/写一半/轻点/乱涂 共 14 项断言
```

脚本会先把对应的 `.ets` 源码同步到 `tools/.cache/*.ts`，再由 node 直接执行
（TypeScript 直跑），保证测的就是设备上跑的同一份实现。
