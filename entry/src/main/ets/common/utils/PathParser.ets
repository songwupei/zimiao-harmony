/**
 * SVG path 解析：把笔画路径字符串转成命令表，再转成 Path2D 供 Canvas 使用。
 *
 * 数据实测只用到 M / L / Q / C / Z 五个大写指令（绝对坐标），
 * tools/extract-strokes.mjs 在管线里对此做了强校验，这里不再处理相对坐标。
 */
export class PathCmd {
  op: string;
  args: number[];

  constructor(op: string, args: number[]) {
    this.op = op;
    this.args = args;
  }
}

export class PathParser {
  /** "M 518 382 Q 572 385 623 389 Z" → [M(518,382), Q(572,385,623,389), Z] */
  static parse(d: string): PathCmd[] {
    const cmds: PathCmd[] = [];
    let i: number = 0;
    let op: string = '';
    let nums: number[] = [];

    while (i < d.length) {
      const c: string = d[i];
      if (c === ' ' || c === ',' || c === '\n' || c === '\t') {
        i++;
        continue;
      }
      if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')) {
        if (op.length > 0) {
          PathParser.emit(cmds, op, nums);
        }
        op = c.toUpperCase();
        nums = [];
        i++;
        continue;
      }
      // 数字：可带负号与小数点
      let j: number = i;
      if (d[j] === '-' || d[j] === '+') {
        j++;
      }
      while (j < d.length && ((d[j] >= '0' && d[j] <= '9') || d[j] === '.')) {
        j++;
      }
      nums.push(Number.parseFloat(d.substring(i, j)));
      i = j;
    }
    if (op.length > 0) {
      PathParser.emit(cmds, op, nums);
    }
    return cmds;
  }

  private static emit(cmds: PathCmd[], op: string, nums: number[]): void {
    if (op === 'M' || op === 'L') {
      // M 后面多余的坐标对按 L 处理（SVG 规范）
      for (let k = 0; k + 1 < nums.length; k += 2) {
        cmds.push(new PathCmd(k === 0 ? op : 'L', [nums[k], nums[k + 1]]));
      }
    } else if (op === 'Q') {
      for (let k = 0; k + 3 < nums.length; k += 4) {
        cmds.push(new PathCmd('Q', [nums[k], nums[k + 1], nums[k + 2], nums[k + 3]]));
      }
    } else if (op === 'C') {
      for (let k = 0; k + 5 < nums.length; k += 6) {
        cmds.push(new PathCmd('C', [nums[k], nums[k + 1], nums[k + 2], nums[k + 3], nums[k + 4], nums[k + 5]]));
      }
    } else if (op === 'Z') {
      cmds.push(new PathCmd('Z', []));
    }
  }

  static buildPath2D(cmds: PathCmd[]): Path2D {
    const p: Path2D = new Path2D();
    for (const cmd of cmds) {
      if (cmd.op === 'M') {
        p.moveTo(cmd.args[0], cmd.args[1]);
      } else if (cmd.op === 'L') {
        p.lineTo(cmd.args[0], cmd.args[1]);
      } else if (cmd.op === 'Q') {
        p.quadraticCurveTo(cmd.args[0], cmd.args[1], cmd.args[2], cmd.args[3]);
      } else if (cmd.op === 'C') {
        p.bezierCurveTo(cmd.args[0], cmd.args[1], cmd.args[2], cmd.args[3], cmd.args[4], cmd.args[5]);
      } else if (cmd.op === 'Z') {
        p.closePath();
      }
    }
    return p;
  }

  /** 中线折线总长度（字形坐标单位） */
  static medianLength(median: number[][]): number {
    let len: number = 0;
    for (let i = 1; i < median.length; i++) {
      const dx: number = median[i][0] - median[i - 1][0];
      const dy: number = median[i][1] - median[i - 1][1];
      len += Math.sqrt(dx * dx + dy * dy);
    }
    return len;
  }

  /**
   * 取中线从头到 progress（0..1，按弧长）的一段折线，末点按比例插值。
   * 用于逐笔动画的“运笔前缘”。
   */
  static prefixUpTo(median: number[][], progress: number): number[][] {
    const pts: number[][] = [];
    if (median.length === 0) {
      return pts;
    }
    if (progress <= 0) {
      pts.push([median[0][0], median[0][1]]);
      return pts;
    }
    if (progress >= 1) {
      return median.map((p: number[]) => [p[0], p[1]]);
    }
    const total: number = PathParser.medianLength(median);
    const target: number = total * progress;
    let acc: number = 0;
    pts.push([median[0][0], median[0][1]]);
    for (let i = 1; i < median.length; i++) {
      const dx: number = median[i][0] - median[i - 1][0];
      const dy: number = median[i][1] - median[i - 1][1];
      const seg: number = Math.sqrt(dx * dx + dy * dy);
      if (acc + seg >= target && seg > 0) {
        const t: number = (target - acc) / seg;
        pts.push([median[i - 1][0] + dx * t, median[i - 1][1] + dy * t]);
        return pts;
      }
      acc += seg;
      pts.push([median[i][0], median[i][1]]);
    }
    return pts;
  }
}
