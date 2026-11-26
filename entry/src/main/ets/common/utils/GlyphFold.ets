/**
 * 兼容汉字折叠（纯逻辑，可离线测试）。
 *
 * Unicode 的「CJK 兼容汉字」（U+F900–FAFF / U+2F800–2FA1F）是统一汉字的
 * round-trip 映射，不是独立的字：系统字体经常没有它们的字形，列表里会显示
 * 成空白。输入/搜索/路由/历史统一折叠到统一字，避免再出现「一个看不见的字」。
 */

/** 兼容汉字区（BMP 与补充区） */
export function isCompatIdeograph(char: string): boolean {
  const cp: number = char.codePointAt(0) ?? 0;
  return (cp >= 0xf900 && cp <= 0xfaff) || (cp >= 0x2f800 && cp <= 0x2fa1f);
}

/** 汉字码点范围：覆盖 URO / 扩展 A / 扩展 B 及以后（与字库口径一致） */
function isHanCodePoint(cp: number): boolean {
  return (cp >= 0x3400 && cp <= 0x4dbf) ||
    (cp >= 0x4e00 && cp <= 0x9fff) ||
    (cp >= 0xf900 && cp <= 0xfaff) ||
    (cp >= 0x20000 && cp <= 0x3ffff);
}

/**
 * 兼容汉字 → 统一字。
 *
 * 只对兼容区做 NFKC，且要求结果仍是一个汉字：避免把 ㍿ 之类折成多字
 * （「株式会社」），也避免折成非汉字符号。非兼容字原样返回。
 */
export function foldCompatChar(char: string): string {
  if (char.length === 0 || !isCompatIdeograph(char)) {
    return char;
  }
  const folded: string = char.normalize('NFKC');
  const cp: number = folded.codePointAt(0) ?? 0;
  const units: number = cp > 0xffff ? 2 : 1;
  if (folded.length === units && isHanCodePoint(cp)) {
    return folded;
  }
  return char;
}
