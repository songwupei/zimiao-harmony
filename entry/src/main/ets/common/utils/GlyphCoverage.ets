import { text } from '@kit.ArkGraphics2D';
import { Logger } from './Logger';
import { foldCompatChar } from './GlyphFold';

/**
 * 字形可用性检测（带缓存）。
 *
 * 鸿蒙的系统字体对「扩展 B/C…」和兼容汉字经常一个字都没有，Text 直接渲染
 * 成空白，而且 measureText 的宽度仍是 90（实测），所以**不能靠宽度判断**。
 * 这里用 graphics.text 组一个最小段落，取 glyph run 的字形序号：
 * 字体链里没有任何字形时 glyph id 为 0（实测 U+20000 / U+2F81D / U+FFFF），
 * 有字形时非 0（木 / 龜 / U+2ADFF 都是非 0）。
 *
 * 只检查风险区（扩展 A/B…、兼容区），常用汉字直接返回可显示，不付检测成本；
 * 结果按字缓存，一个格子只测一次。
 */
export class GlyphCoverage {
  private static cache: Map<string, boolean> = new Map();
  private static collection: text.FontCollection | null = null;
  private static warned: boolean = false;

  /** 需要实际检测的字形范围：扩展 A、扩展 B 及以后、兼容汉字 */
  private static needsCheck(char: string): boolean {
    const cp: number = char.codePointAt(0) ?? 0;
    return (cp >= 0x3400 && cp <= 0x4dbf) ||
      (cp >= 0x20000 && cp <= 0x3ffff) ||
      (cp >= 0xf900 && cp <= 0xfaff) ||
      (cp >= 0x2f800 && cp <= 0x2fa1f);
  }

  /** true = 系统字体链里没有这个字的字形（Text 会渲染成空白） */
  static isMissing(char: string): boolean {
    const ch: string = foldCompatChar(char);
    if (ch.length === 0 || !GlyphCoverage.needsCheck(ch)) {
      return false;
    }
    const cached: boolean | undefined = GlyphCoverage.cache.get(ch);
    if (cached !== undefined) {
      return !cached;
    }
    const ok: boolean = GlyphCoverage.hasGlyph(ch);
    GlyphCoverage.cache.set(ch, ok);
    return !ok;
  }

  private static hasGlyph(ch: string): boolean {
    try {
      if (GlyphCoverage.collection === null) {
        GlyphCoverage.collection = text.FontCollection.getGlobalInstance();
      }
      const style: text.TextStyle = { fontSize: 20 };
      const paragraphStyle: text.ParagraphStyle = { textStyle: style };
      const builder: text.ParagraphBuilder =
        new text.ParagraphBuilder(paragraphStyle, GlyphCoverage.collection);
      builder.addText(ch);
      const paragraph: text.Paragraph = builder.build();
      paragraph.layoutSync(80);
      const lines = paragraph.getTextLines();
      for (let i = 0; i < lines.length; i++) {
        const runs = lines[i].getGlyphRuns();
        for (let j = 0; j < runs.length; j++) {
          const glyphs: number[] = runs[j].getGlyphs();
          for (let k = 0; k < glyphs.length; k++) {
            if (glyphs[k] !== 0) {
              return true;
            }
          }
        }
      }
      return false;
    } catch (err) {
      // 检测失败按「可显示」处理，宁可显示原字也不要误伤成占位
      if (!GlyphCoverage.warned) {
        GlyphCoverage.warned = true;
        Logger.warn(`字形检测失败，按可显示处理：${(err as Error).message}`);
      }
      return true;
    }
  }
}
