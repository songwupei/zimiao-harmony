/**
 * 手写评分：用户笔迹点列 vs 标准中线。
 *
 * 指标：对称平均距离——用户点到中线折线的平均距离、与中线重采样点到用户折线的
 * 平均距离，取两者平均，再按字形边长（1024）归一化。单边距离会漏掉“只写了一小段”
 * 这类情况，取双边可以覆盖。
 *
 * 已知局限：不校验笔画方向与书写顺序（倒着写也能通过），v2 再加方向约束。
 */
export class ScoreResult {
  pass: boolean;
  score: number;
  avgDist: number;
  hint: string;

  constructor(pass: boolean, score: number, avgDist: number, hint: string) {
    this.pass = pass;
    this.score = score;
    this.avgDist = avgDist;
    this.hint = hint;
  }
}

const GLYPH: number = 1024;
/** 通过阈值：对称平均距离 / 字形边长 */
const PASS_RATIO: number = 0.115;
/** 得分归零的距离比 */
const ZERO_RATIO: number = 0.25;
/** 中线重采样步长（字形单位），用于反向距离 */
const RESAMPLE_STEP: number = 16;
/** 起笔/收笔必须落在中线端点的这个比例半径内，否则视为没写完整 */
const ENDPOINT_RATIO: number = 0.20;
/** 中线首尾距离小于该值（字形单位）视为"点"，方向无意义、不校验方向 */
const DIRECTION_MIN_SPAN: number = 120;
/** 起点到中线的末端比到起点近到这个比例以下，视为反着起笔 */
const DIRECTION_START_RATIO: number = 0.6;
/** 首尾向量与中线首尾向量的余弦低于该值，视为反向 */
const DIRECTION_COS: number = -0.35;

export class StrokeScorer {
  static evaluate(userPts: number[][], median: number[][]): ScoreResult {
    if (userPts.length < 3 || median.length < 2) {
      return new ScoreResult(false, 0, GLYPH, '这一笔太短了，重新写一下');
    }
    const d1: number = StrokeScorer.meanPointToPolyline(userPts, median);
    const d2: number = StrokeScorer.meanPointToPolyline(StrokeScorer.resample(median, RESAMPLE_STEP), userPts);
    const avg: number = (d1 + d2) / 2;
    const ratio: number = avg / GLYPH;
    const rawScore: number = Math.round(Math.max(0, Math.min(1, 1 - ratio / ZERO_RATIO)) * 100);
    let score: number = rawScore;
    let hint: string = '还不太贴，重写这一笔试试';
    let pass: boolean = ratio <= PASS_RATIO;

    // 只写一小段时，缺失部分会被平均距离“摊薄”，单靠比值会误判通过，
    // 所以再要求起笔、收笔都落在中线两端附近。
    const tol: number = GLYPH * ENDPOINT_RATIO;
    const startGap: number = StrokeScorer.distToPolyline(median[0], userPts);
    const endGap: number = StrokeScorer.distToPolyline(median[median.length - 1], userPts);
    if (startGap > tol || endGap > tol) {
      pass = false;
      score = Math.min(rawScore, 55);
      hint = `这一笔没写完整（贴合 ${rawScore}）`;
    } else if (pass && StrokeScorer.isReversed(userPts, median)) {
      // 倒着写：距离上"贴"得很好，但方向反了——对教笔顺是硬伤，必须拦下
      pass = false;
      score = Math.min(rawScore, 55);
      hint = '笔顺反了：这一笔要从另一头起笔';
    } else if (pass) {
      hint = rawScore >= 85 ? '这一笔很漂亮' : '写对了，继续';
    } else {
      hint = `还不太贴（贴合 ${rawScore}），对着深色笔画再试试`;
    }
    return new ScoreResult(pass, score, avg, hint);
  }

  /**
   * 是否反着写：同时满足
   * ① 用户起点明显更靠近中线的末端（而不是起点）；
   * ② 用户首尾向量的方向与中线首尾向量相反（余弦明显为负）。
   * 两个条件都要满足才判反向，避免对孩子的手写抖动/回勾误伤；
   * 短笔画（点）首尾距离太小，方向无意义，直接放行。
   */
  static isReversed(userPts: number[][], median: number[][]): boolean {
    const mStart: number[] = median[0];
    const mEnd: number[] = median[median.length - 1];
    const span: number = StrokeScorer.dist(mStart, mEnd);
    if (span < DIRECTION_MIN_SPAN) {
      return false;
    }
    const uStart: number[] = userPts[0];
    const uEnd: number[] = userPts[userPts.length - 1];
    const dStartStart: number = StrokeScorer.dist(uStart, mStart);
    const dStartEnd: number = StrokeScorer.dist(uStart, mEnd);
    const ux: number = uEnd[0] - uStart[0];
    const uy: number = uEnd[1] - uStart[1];
    const uLen: number = Math.sqrt(ux * ux + uy * uy);
    if (uLen < 1) {
      return false;
    }
    const mx: number = mEnd[0] - mStart[0];
    const my: number = mEnd[1] - mStart[1];
    const cos: number = (ux * mx + uy * my) / (uLen * span);
    return dStartEnd < dStartStart * DIRECTION_START_RATIO && cos < DIRECTION_COS;
  }

  /** 点到折线的平均最短距离 */
  static meanPointToPolyline(pts: number[][], poly: number[][]): number {
    if (pts.length === 0 || poly.length === 0) {
      return GLYPH;
    }
    let sum: number = 0;
    for (const p of pts) {
      sum += StrokeScorer.distToPolyline(p, poly);
    }
    return sum / pts.length;
  }

  private static distToPolyline(p: number[], poly: number[][]): number {
    if (poly.length === 1) {
      return StrokeScorer.dist(p, poly[0]);
    }
    let best: number = Number.MAX_VALUE;
    for (let i = 1; i < poly.length; i++) {
      const d: number = StrokeScorer.distToSegment(p, poly[i - 1], poly[i]);
      if (d < best) {
        best = d;
      }
    }
    return best;
  }

  private static distToSegment(p: number[], a: number[], b: number[]): number {
    const dx: number = b[0] - a[0];
    const dy: number = b[1] - a[1];
    const len2: number = dx * dx + dy * dy;
    let t: number = 0;
    if (len2 > 0) {
      t = ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / len2;
      t = Math.max(0, Math.min(1, t));
    }
    return StrokeScorer.dist(p, [a[0] + dx * t, a[1] + dy * t]);
  }

  private static dist(a: number[], b: number[]): number {
    const dx: number = a[0] - b[0];
    const dy: number = a[1] - b[1];
    return Math.sqrt(dx * dx + dy * dy);
  }

  /** 按固定步长重采样折线（首点起，含末尾点） */
  static resample(poly: number[][], step: number): number[][] {
    const out: number[][] = [];
    if (poly.length === 0) {
      return out;
    }
    out.push([poly[0][0], poly[0][1]]);
    if (poly.length === 1) {
      return out;
    }
    let since: number = 0; // 距上一个采样点已走过的长度
    for (let i = 1; i < poly.length; i++) {
      const ax: number = poly[i - 1][0];
      const ay: number = poly[i - 1][1];
      const dx: number = poly[i][0] - ax;
      const dy: number = poly[i][1] - ay;
      const seg: number = Math.sqrt(dx * dx + dy * dy);
      if (seg <= 1e-6) {
        continue;
      }
      let d: number = 0; // 本段内已推进的距离
      while (since + (seg - d) >= step) {
        d += step - since;
        const t: number = d / seg;
        out.push([ax + dx * t, ay + dy * t]);
        since = 0;
      }
      since += seg - d;
    }
    const last: number[] = out[out.length - 1];
    const ep: number[] = poly[poly.length - 1];
    if (StrokeScorer.dist(last, ep) > 1) {
      out.push([ep[0], ep[1]]);
    }
    return out;
  }
}
