# 字苗 · STD-001 验收样例

给逐档验收用的，配合 `../implementation.md` §4。跑 `node tools/test-history.mjs`
会读这个目录、逐份断言解析结果与文案；设备上也能从记录页「导入」逐份试。

| 文件 | 验哪一档 | 期望 |
|---|---|---|
| `example-self.json` | R1–R7 正路 + R10 | 导入成功 2 条；`digestTemplates` / `note` 两级未知字段再导出仍带着 |
| `empty.json` | 2a 合法但空 | 成功，0 条 |
| `not-json.json` | 1 | `这不是备份文件（内容不是 JSON）` |
| `broken-top-array.json` | 1 | `这不是备份文件（顶层不是对象）` |
| `not-ours.json` | 4 | `这不是备份文件` |
| `foreign-lian.json` | 2b | `这是「奁」的备份，请到「奁」里恢复`（不导入） |
| `newer-envelope.json` | 2a 来自更新版本 | `…（信封 v2），本机读不了` |
| `newer-payload.json` | 2a 来自更新版本 | `…（格式 v2），本机读不了` |
| `broken-wrong-kind.json` | 2a 内容格式不认 | `这是「字苗」的备份，但内容格式（zimiao.other）本机读不了` |
| `broken-no-payload.json` | 2c 损坏 | `备份文件不完整或已损坏（没有 payload）` |
| `broken-no-records.json` | 2c 损坏 | `备份文件不完整或已损坏（没有记录列表）` |
| `broken-bad-record.json` | 2c 损坏 | `备份文件不完整或已损坏（第 1 条记录的次数不对）` |

字苗没有旧格式，所以不需要 legacy 样例 —— 这是 STD-001 R9 的「不适用」。
