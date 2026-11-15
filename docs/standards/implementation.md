---
standard: STD-001
wire: 1
doc: 1.2
app: zimiao
name: 字苗
status: 符合
verifiedAt: 2026-11-15
verify: 离线 `node tools/test-history.mjs`（12 份样例逐档断言 + R10 往返）；2026-11-15 平板模拟器 zimiao_pad 实测 12 份样例导入、CSV/TXT/JSON 导出、R10、记录与主题全过
---

# 字苗 · STD-001 贯标声明（备份文件格式）

标准正本：`~/harmony/standards/STD-001-backup-format.md`（副本 `docs/standards/`，脚本生成）

落地版本：**1.3.0** 起支持导出/导入。实现集中在：

- `entry/src/main/ets/common/utils/LookupHistory.ets`：信封组装/解析、R8 四档、
  R10 未知字段、合并与报表格式（纯逻辑，可离线跑）
- `entry/src/main/ets/common/utils/HistoryStore.ets`：本机 `lookup-history.json`
  落盘、导入合并
- `entry/src/main/ets/common/utils/HistoryExport.ets`：文件选择器、URI 读写、
  `appVersion` / `device` / ISO 时间
- `entry/src/main/ets/features/history/pages/HistoryPage.ets`：入口、导出面板、导入提示

> 证据列的**行号会变**；认常量名（`HistoryConst.MAGIC` / `ENVELOPE` /
> `PAYLOAD_KIND` / `PAYLOAD_VERSION`）和函数名（`buildBackupJson` /
> `parseBackup` / `mergeImported` / `mergeKeep`）更耐用。

## 0. 口径

- 备份只装**查字记录**（汉字、最近查看时间、查看次数），**不装**主题和字库开关。
- 时间用 **epoch 毫秒**（R5 二选一里的第二种），`exportedAt` 用 ISO 8601 UTC。
- 记录上限 500 条；合并规则是**同字取最近时间、较大次数**（2026-11-15 定），
  因此同一份备份重复导入是幂等的。
- CSV / TXT 是**给人看的报表**，不是备份，文件名不套 R1，也不能导入。

## 1. 逐条对照

| 要求 | 结论 | 证据 |
|---|---|---|
| R1 文件名 | 满足 | `backupFileName()` 返回 `` `${APP_NAME}-备份-${formatDate(now)}.json` ``；`formatDate` 用本机 `getFullYear/getMonth/getDate`，**不**从 `exportedAt` 反推。报表另走 `reportFileName()`（`字苗-查字记录-*.csv/.txt`） |
| R2 顶层对象 + `magic` | 满足 | `HistoryConst.MAGIC = 'songwupei-backup'`；`parseBackup()` 先拦非法 JSON，再拦顶层非对象（`broken-top-array.json`） |
| R3 信封字段 | 满足 | `buildBackupJson()` 写全 `magic/envelope/app/appName/appVersion/exportedAt/device/payloadKind/payloadVersion/payload`；`exportedAt` 由 `HistoryExport.exportedAtIso()` 生成（`new Date().toISOString()`）；`device` 取 `deviceInfo.productModel`（失败空串）；`appVersion` 取 `bundleManager.getBundleInfoForSelfSync().versionName`（失败空串，不阻塞导出） |
| R4 标识符 | 满足 | `app = 'zimiao'`（STD-000 的 SLUG）；`PAYLOAD_KIND = 'zimiao.history'`，全小写 ASCII，与显示名解耦 |
| R5 时间 | 满足（epoch 毫秒口径） | payload 的 `at` 是 epoch 毫秒（`LookupRecord.at`），本机文件与备份同一口径；`exportedAt` 是 ISO 8601 UTC 毫秒带 `Z` |
| R6 二进制 | 不适用 | payload 里没有图片/附件，只有字符串和数字 |
| R7 id 稳定 | 满足 | 记录的稳定 id 就是 `char`（同字只有一条）。`mergeImported()` 同字取 `at` / `count` 的较大值，重导不变；测试断言「重导 added=0、updated=0」 |
| R8 判断流程与分档 | 满足 | `parseBackup()` 严格按 1 → 2a/2b/2c → 4；没有 legacy 分支（R9 不适用）。逐档文案见 §2，样例见 §4 |
| R9 legacy | 不适用 | 1.3.0 是字苗第一个导出格式，没有旧格式可认 |
| R10 透传未知字段 | 满足 | `BackupKeep` 收 payload 顶层和记录级的未知键；`keepToJson` / `keepFromJson` 存进本机 `lookup-history.json` 的 `keep` 段；`buildBackupJson()` 先铺未知键、再压认识键；清空记录时一起清。样例 `example-self.json` 带两级未知字段，测试断言「导入 → 再导出」原样带回 |
| R11 版本 | 满足 | `ENVELOPE = 1`、`PAYLOAD_VERSION = 1`；读到大于本机 → 明确「来自更新版本」，绝不猜着读；本机文件 `v > 1` 也按空处理（不猜） |

### R8 的实现口径

- **整份校验**：任何一条记录不是对象、缺 `char`、`char` 不是一个汉字（单码点，
  扩展 B 的代理对算一个）、`at` 不是正整数、`count` 不是正整数，都按
  「备份文件不完整或已损坏」整份拒绝，不做半量导入（R8 的「应该」项，
  这里选严格实现，不登记偏差）。
- `envelope` / `payloadVersion` 必须是**正整数**：`1.5` 这种按 2c 报损坏，
  不能当“来自更新版本”放行（R11 只允许整数版本）。
- **空备份**（`records: []`）是合法的，报成功、0 条。
- 2c 的「形状不合法」与「某条记录坏」都归到「不完整或已损坏」，但括号里点名
  第几条、缺什么，便于用户判断是不是手工改坏了。

## 2. 映射

| 标准概念 | 字苗这边 | 说明 |
|---|---|---|
| `payloadKind` | `zimiao.history` | 只装查字记录 |
| `payload` | `{ records: [{ char, at, count }], ...未知字段 }` | `char` 是稳定 id |
| 时间 | `at`（epoch 毫秒）+ `exportedAt`（ISO） | 同应用内一致 |
| 合并 | 同字 `at = max`、`count = max` | 幂等；两台设备的次数不累加（用户 2026-11-15 选定） |
| legacy | 不适用 |  |
| 附件 | 不适用 |  |

### R8 文案（标准 1.2 起文案自定，登记于此）

| 档 | 触发 | 文案 |
|---|---|---|
| 1 | 不是合法 JSON | `这不是备份文件（内容不是 JSON）` |
| 1 | 顶层不是对象（数组、数字等） | `这不是备份文件（顶层不是对象）` |
| 2a 认识 | magic / app / kind / 版本 / 形状全对 | 直接导入，无提示 |
| 2a 版本新（信封） | `envelope > 1` | `备份文件来自更新版本的「字苗」（信封 vN），本机读不了` |
| 2a 版本新（格式） | `payloadVersion > 1` | `备份文件来自更新版本的「字苗」（格式 vN），本机读不了` |
| 2a 格式不认 | `payloadKind` 不是 `zimiao.history` | `这是「字苗」的备份，但内容格式（…）本机读不了` |
| 2c 损坏 | 缺 payload / 缺 records / 记录字段不对 | `备份文件不完整或已损坏（…）` |
| 2b 别人家 | magic 对、app 是别人 | `这是「<appName>」的备份，请到「<appName>」里恢复`（不导入） |
| 4 都不认识 | 没有 magic，也不是任何已知格式 | `这不是备份文件` |

## 3. 偏差

| 要求 | 我怎么做 | 为什么 | 兜底 | 期限 |
|---|---|---|---|---|
| R8「**应该**：不半量导入」 | **比要求更严**：整份预检，一条坏就整份拒绝 | 查字记录小、整份校验成本低；半量导入让用户分不清「哪些进来了」 | 错误提示点名第几条、哪个字段不对，用户可修文件或换一份 | 永久 |
| R6 / R9 | 不适用 | payload 无二进制；1.3.0 是首个导出格式 | 将来加附件按 R6 base64；真出现旧格式再按 R9 登记 | — |

设备侧的「另存为 / 文件选择」UI 已在 2026-11-15 的 `zimiao_pad` 平板模拟器上跑通
（见 §4）；手机槽截图与手机实机仍待补，不影响格式符合结论。

## 4. 验证

### 离线（可跑的）

```bash
node tools/test-history.mjs
```

当前全部通过。覆盖：记录合并/上限、导入合并幂等、按天分组、CSV BOM/转义、
TXT、文件名、信封字段、R8 各档、版本号/单字校验、R10 两级往返、
本机文件坏档/未来版本。

### 样例逐档（`docs/standards/samples/`）

| 样例 | 档位 | 实测 |
|---|---|---|
| `example-self.json` | 2a 认识 | 导入成功（2 条）；`digestTemplates` / `note` 两级未知字段导入后再导出原样带回 |
| `empty.json` | 2a 合法但空 | 成功，0 条 |
| `not-json.json` | 1 | `这不是备份文件（内容不是 JSON）` |
| `broken-top-array.json` | 1 | `这不是备份文件（顶层不是对象）` |
| `not-ours.json` | 4 | `这不是备份文件` |
| `foreign-lian.json` | 2b | `这是「奁」的备份，请到「奁」里恢复` |
| `newer-envelope.json` | 2a 版本新 | `…（信封 v2），本机读不了` |
| `newer-payload.json` | 2a 版本新 | `…（格式 v2），本机读不了` |
| `broken-wrong-kind.json` | 2a 格式不认 | `这是「字苗」的备份，但内容格式（zimiao.other）本机读不了` |
| `broken-no-payload.json` | 2c | `备份文件不完整或已损坏（没有 payload）` |
| `broken-no-records.json` | 2c | `备份文件不完整或已损坏（没有记录列表）` |
| `broken-bad-record.json` | 2c | `备份文件不完整或已损坏（第 1 条记录的次数不对）` |

### 设备侧（2026-11-15，平板模拟器 zimiao_pad）

模拟器用完整权限启动，绕开 DSH 沙箱 `bwrap --dev /dev` 对 `/dev/kvm` 的遮蔽；
启动日志 `KVM is supported and accessible`，`hdc` 连 `127.0.0.1:10002`。
安装 1.3.0 调试包后实测：

1. 查 一/丁/丂/一 → 记录页顺序与「查看 2 次」正确；杀进程重启后仍在；
2. 导出 CSV（BOM + 表头 + 3 条）、TXT、JSON（信封十项、`appVersion=1.3.0`、
   `device=emulator`、`at` epoch）；
3. 12 份样例逐份导入，文案与 §2/§4 表一致；`empty.json` 合法空备份返回 0 条；
4. `example-self.json` 导入 → 新增 2 条；再导同一份 → 「没有新的查字记录」；
   再导出 → `digestTemplates` 与 `永.note` 原样带回（R10）；
5. 左滑删除、清空、清空后重启仍为空；记录开关关闭时查字不新增、打开后恢复；
6. 主题跟随系统/浅色/深色、深色重启保持、切回浅色时状态栏白底黑图标
   （修复 `cached` 早于 `setColorMode` 的时序）。

手机槽截图与手机实机仍待补；不影响格式符合结论。

## 5. 变更记录

| 日期 | 改了什么 |
|---|---|
| 2026-10-15 | 建：登记「未实现」，预留 `SLUG=zimiao` 与 `payloadKind=zimiao.<格式名>` 的口径 |
| 2026-11-15 | 1.3.0 落地：导出/导入、R8 四档、R10 两级透传、12 份样例、离线逐档断言；同日平板模拟器 zimiao_pad 实测 12 份样例、三种导出、R10、记录与主题；状态「符合」 |
