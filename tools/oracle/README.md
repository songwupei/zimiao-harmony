# 甲骨文字形素材

图标合成用的字形，取自 Wikimedia Commons 的甲骨文字形系列 SVG：

- `mian.svg` — [File:宀-oracle.svg](https://commons.wikimedia.org/wiki/File:%E5%AE%80-oracle.svg)
- `zi.svg` — [File:子-oracle.svg](https://commons.wikimedia.org/wiki/File:%E5%AD%90-oracle.svg)

两个文件均为 **Public domain**（经 Commons API `extprop=extmetadata` 核实：
`LicenseShortName: Public domain`）。原始字形为殷墟甲骨文字形，本身不存在版权。

合成方式见 `tools/make-icon.mjs`：宀 纵向压扁并裁掉长墙作屋顶，子 缩放置于其下。

内容包围盒（mian: x 64.5–235.5, y 12–288；zi: x 87–213, y 15–285，均在 300×300
用户坐标系内）是渲染实测值，供 make-icon.mjs 排版使用。
