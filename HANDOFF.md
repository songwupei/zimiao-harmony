# 交接存档

**存档时间**：2026-10-06
**状态**：**已在真机（ALN-AL10）反复验证**：装机、列表、详情笔顺动画、练习描红、搜索与筛选都跑通了。
版本 0.1.0（versionCode 1000）。签名单已就位（signature/zimiao-debug.p7b）。

---

## 一、怎么恢复工作

```bash
# 1. 环境
source ~/harmony/env.sh

# 2. 设备（无线调试，当前在线）
hdc tconn 192.168.43.1:<手机无线调试显示的端口号>

# 3. 编译 + 签名 + 装机 + 启动
cd /home/songwp/NutstoreFiles/2-Code/zimiao-app
./tools/build-and-sign.sh --install
# 注意 versionCode 只能递增；降级安装会报 install version downgrade，先 hdc uninstall

# 4. 离线测试（不需要设备）
node tools/verify-data.mjs    # 全量数据端到端校验
node tools/test-scorer.mjs    # 评分器 14 项断言
node tools/preview-render.mjs # 渲染几何预览 PNG（tools/.cache/preview/）
```

签名单生成步骤：`signature/README.md`（证书已复用 habit 那套，只差 AGC 的 p7b）。

---

## 二、已完成（代码可编译；几何/评分已离线验证）

| 模块 | 说明 |
|---|---|
| 数据管线 | hanzi-writer-data → 9574 字 / 353 分片（64 码点/桶）+ 字表；许可文件随包 |
| 列表页 | 搜索 + 6 列网格（LazyForEach，9574 字） |
| 详情页 | 田字格 + 逐笔动画（两层 Canvas，destination-in 运笔遮罩），上一笔/下一笔/播放/重置 |
| 练习页 | 淡灰底图 + 按时提交校验（对称平均距离 + 起收笔端点约束），落用户自己的笔迹 |
| 关于页 | 数据来源 + Arphic 许可 + 字典署名（运行时读 rawfile/licenses/） |
| 搜索/筛选 | 拼音全拼（多音、去声调）、部首/笔画数半模态面板（互相联动、零选项隐藏），取交集 |
| 视觉 | 练字本方向：近白纸底 + 发丝线 + 练字格绿 + 朱砂描红；甲骨文「字」图标；**深/浅色双模式**（真机均已验证） |
| 布局 | 字形纵向偏移修正（GlyphTransform.OFFSET_Y=113），字落田字格正中 |

离线验证：`永/口/女/赢` 等字的静态与半程运笔帧肉眼核对过；评分器 14 项断言
（含「只写 35%」「收笔短 15%」边界）全过；`verify-data` 确认 11 万条路径全部可解析、
每字都能被设备端公式取到。

## 三、⚠️ 未做 / 下一步

- [ ] 练习页改版后的视觉复查（绿格 + 淡朱目标笔 + 落墨过渡 220ms）
- [ ] 评分阈值手感（已放宽一次：PASS_RATIO 0.115 / 端点 0.20），不够松再调
- [ ] 评分不校验书写方向（倒着描能过）——v2
- [ ] 上线前核实 MMAH 字典许可条款（README 当时未取到）
- [ ] HAP 31MB（rawfile 未压缩）；要压体积可预压缩分片 + 运行时解压

## 四、约定

- 提交历史：`11f889e` 骨架+数据+动画 → `2aca217` 练习页 → `a6f2ca8` 关于页 → `07121f8` 真机修复一轮 → `2afa416` 练字本设计改版+搜索筛选
- 动代码前先看 `NOTES.md`（与 ds.md 的偏离、许可义务、设计决策）
- 离线脚本都通过 `tools/lib/sync-sources.mjs` 自动同步 `.ets` → `.cache/*.ts`，
  测的就是设备端同一份实现
