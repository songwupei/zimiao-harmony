# 实现记录

与 `ds.md`（工程搭建指令文档）的偏离、以及踩过的坑。动代码前先看这个。

## 一、与 ds.md 的偏离

| ds.md 的说法 | 实际做法 | 原因 |
|---|---|---|
| DevEco Studio 建工程 / API 26 (HarmonyOS 7) | 手工搭标准 hvigor 工程，`compatibleSdkVersion: 5.1.0(18)` | 本机是命令行套件 5.1.0.840（SDK API 18），没有 DevEco GUI；API 18 编译产物可正常安装在 API 26 的设备上（咿呀毅芽/奁已实测） |
| 笔画数据从 cnchar 源码提取 | 改用 `hanzi-writer-data`（Make Me a Hanzi 衍生） | 实测 cnchar 系（`cnchar-order` 70KB、`cnchar-draw` 56KB）里 **0 条 SVG 路径**，只有笔画数/笔画名等元数据，做不了轮廓动画。hanzi-writer-data 的 `strokes`（轮廓）+ `medians`（中线）正是需要的格式 |
| `product/default/src/main/ets/...` 目录 | 标准 `entry/src/main/ets/`，内部分 `common/` `features/` | ds.md 的布局不是可编译的 hvigor 布局；分层思想保留 |
| medians 是 `"M ..."` 字符串 | medians 是点数组 `[[x,y],...]` | 数据实际格式如此，且点数组更好做采样/打分 |
| 平面单文件 JSON | 按 64 码点分 353 个分片 + LRU 缓存 | 全量 29MB，启动时整包解析会卡；分片后详情页只解析 ~200KB |

## 二、关键实现决策

- **坐标变换**：数据是 1024×1024、y 轴朝上。画布用
  `setTransform(s, 0, 0, -s, 0, size)` 一步翻转+缩放。
- **逐笔动画**：两层 Canvas。底层画已完成笔画；顶层只画当前笔——先整笔填充轮廓，
  再 `globalCompositeOperation = 'destination-in'`，用沿中线推进的粗折线（带宽 150/1024）
  做遮罩求交。进度 ≥ 0.93 时直接整笔落墨，抹掉遮罩前缘毛刺。
  这样得到的运笔视觉接近 hanzi-writer，且不依赖 OffscreenCanvas。
- **动画接力**：父页在 `onStrokeDone` 里递增 `playToken` 触发下一笔（子组件不做连播调度）。
- **离线验证**：`tools/preview-render.mjs` 复用真实 PathParser（node 直接跑 .ets 复制出的 .ts）
  生成 SVG 帧转 PNG，装机前已核对过 一/口/永/女/赢 的静态与半程运笔帧（见 tools/.cache/preview）。
- **签名**：沿用 habit/奁 的账号级 p12/cer，`keyAlias` 仍是 `habit-debug`；
  p7b 按包名单独生成，等 AGC 下载。
- **许可合规**：首页右上「关于」→ 关于页展示数据来源/改动说明与 Arphic Public License
  全文（运行时从 `rawfile/licenses/` 读取，不重复维护文本）。
- **练习评分**（`StrokeScorer`）：对称平均距离（用户点→中线折线、中线重采样点→用户折线，
  取平均）按 1024 归一化，比值 ≤ 0.09 通过。单边距离会被“只写一小段”蒙混（缺失部分被
  均值摊薄），所以另加起收笔端点约束（两端各 16% 字形边长的容差）——只写 35% 会判“没写完整”，
  收笔短 15% 仍宽容通过。评分器有离线断言测试：`node tools/test-scorer.mjs`（14 项）。
  已知局限：**不校验书写方向**，倒着描能通过（v2 加方向约束）。
- **练习交互**：按笔提交——写好一笔点「提交」校验，通过才落墨进入下一笔；不通过保留笔迹
  提示重写。落墨显示的是用户自己的笔迹，不是标准字形。
- **练习页视觉**：底下是同一个 `PathParser` 出的淡灰整字底图，当前目标笔稍深；
  用户笔迹线宽 34/1024（`AppConstants.PRACTICE_INK_WIDTH`）。

## 三、许可义务（不要删）

笔画数据是 Arphic Public License：可商用、App 代码不必开源，但要求
① 随分发附 `ARPHICPL.TXT`（已在 `rawfile/licenses/`）；
② 格式转换算“修改”，须注明改动并提供数据获取途径（已在
`rawfile/licenses/STROKE-DATA-NOTICE.txt` 与各分片的 `meta` 字段注明；
**如果上架，建议在应用内“关于/开源许可”页展示这两份文本**——v1 尚未做这个页面）。

## 四、待办

- [ ] **真机验证**（卡在 AGC p7b）：列表滚动、逐笔动画、练习手感——评分阈值、
  线宽、是否改“提笔自动校验”都要在真机上调
- [ ] v2：评分加书写方向/笔顺顺序约束（当前倒着描能通过）
- [ ] v2：列表加拼音/部首/笔画数信息与筛选（需引入 cnchar 构建期抽元数据，MIT）
- [ ] HAP 里 rawfile 是未压缩的（30MB）。可选优化：预压缩分片 + 运行时解压，或改按需下载
- [ ] 应用图标目前沿用奁的占位图
