import { GlyphCoverage } from '../utils/GlyphCoverage';
import { foldCompatChar } from '../utils/GlyphFold';

/**
 * 一个字：系统字体有字形就正常画；没有就画「□ + 码位」。
 *
 * 列表、详情字头、查字记录共用。缺字形时 Text 在鸿蒙上会渲染成空白，
 * 孩子会以为格子坏了；给出码位至少能定位是哪个字，也能复制去别处查。
 */
@Component
export struct CharGlyph {
  ch: string = '';
  glyphSize: number = 30;
  glyphColor: string = '#23211E';
  /** 占位时是否显示码位；字帖大格子里用 true，小格子也保留（7sp 起） */
  showCode: boolean = true;

  private shown(): string {
    return foldCompatChar(this.ch);
  }

  private codeText(): string {
    const cp: number = this.shown().codePointAt(0) ?? 0;
    return `U+${cp.toString(16).toUpperCase()}`;
  }

  private boxSize(): number {
    return Math.max(12, Math.round(this.glyphSize * 0.62));
  }

  private codeSize(): number {
    return Math.min(14, Math.max(7, Math.round(this.glyphSize * 0.2)));
  }

  build() {
    if (GlyphCoverage.isMissing(this.shown())) {
      Column() {
        Text('□')
          .fontSize(this.boxSize())
          .fontColor(this.glyphColor)
          .maxLines(1)
        if (this.showCode) {
          Text(this.codeText())
            .fontSize(this.codeSize())
            .fontColor(this.glyphColor)
            .maxLines(1)
            .margin({ top: 2 })
        }
      }
      .alignItems(HorizontalAlign.Center)
      .justifyContent(FlexAlign.Center)
    } else {
      Text(this.shown())
        .fontSize(this.glyphSize)
        .fontColor(this.glyphColor)
        .maxLines(1)
    }
  }
}
