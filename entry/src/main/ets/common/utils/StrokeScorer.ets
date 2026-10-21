/**
 * 手写评分 v2：结构硬门 + 软分。
 *
 * 旧版只有「对称平均距离 + 首尾端点附近有用户点」两个判据，两个判据都能被
 * 涂画满足：沿中线来回涂会制造大量近点，把平均距离摊薄；端点检查又是
 * 「中线端点 → 用户折线」，只要求笔迹经过端点，不要求用户从端点起笔/收笔。
 * 于是「贴着中线来回涂、横向大波浪、绕圈」都能通过。
 *
 * v2 的原则是 **容忍手抖，不容忍涂画**：
 *   - 位置类容差保持宽松（儿童手部控制差），但增加结构硬门；
 *   - 平均距离只做软分，不再作为唯一通过条件；
 *   - 每个失败原因单独分类，给孩子的提示不再出现「贴合 28」这种数字。
 *
 * 硬门：
 *   1. 起收笔锚点：用户第一点/最后一点要落在中线起点/终点附近；
 *   2. 覆盖率：中线按固定步长重采样，绝大多数采样点都要被用户笔迹覆盖；
 *   3. 离群点：用户点到中线距离的 p95/max 不能太大（平均距离会漏掉少量大偏离）；
 *   4. 长度比：平滑后的用户路径长 / 中线长不能超过上限（来回涂会翻倍）；
 *   5. 回退率：用户点投影到中线的弧长参数如果来回走，说明在涂而不是在写；
 *   6. 方向：保留旧版的倒着写检查；点画（中线很短）不判方向。
 *
 * 已知局限：不校验笔顺顺序（顺序由练习页按 target 下标逐笔约束）；不判断
 * 笔锋/力度；两笔连成一笔时只会拒掉，不会自动拆分。
 */
export class ScoreResult {
  pass: boolean;
  score: number;
  avgDist: number;
  hint: string;
  /** StrokeFailReason 常量；UI 用它决定提示语气/文案，不靠关键字匹配 */
  reason: number;
  /** 是否值得表扬（通过且各项指标都很干净） */
  praise: boolean;

  constructor(pass: boolean, score: number, avgDist: number, hint: string,
              reason: number = StrokeFailReason.NONE, praise: boolean = false) {
    this.pass = pass;
    this.score = score;
    this.avgDist = avgDist;
    this.hint = hint;
    this.reason = reason;
    this.praise = praise;
  }
}

/**
 * 失败原因。
 *
 * 故意不用 enum：`tools/test-scorer.mjs` 直接把 `.ets` 同步成 `.ts` 后用
 * Node 的 type-stripping 跑；enum 不是可擦除语法，会加载失败。用类的静态
 * 常量既能被 ArkTS 正常使用，也能被 Node 直接执行。
 */
export class StrokeFailReason {
  static readonly NONE: number = 0;
  static readonly TOO_SHORT: number = 1;
  static readonly ENDPOINT: number = 2;
  static readonly REVERSED: number = 3;
  static readonly INCOMPLETE: number = 4;
  static readonly SCRIBBLE: number = 5;
  static readonly OFF_TRACK: number = 6;
  static readonly NOT_CLOSE: number = 7;
}

const GLYPH: number = 1024;
/** 通过阈值：对称平均距离 / 字形边长（软分，不再是唯一判据） */
const PASS_RATIO: number = 0.115;
/** 得分归零的距离比 */
const ZERO_RATIO: number = 0.25;
/** 中线重采样步长（字形单位），用于反向距离 */
const RESAMPLE_STEP: number = 16;
/** 覆盖率检查时中线重采样步长 */
const COVER_STEP: number = 12;
/** 覆盖率距离容差上限（字形比例） */
const COVER_RATIO: number = 0.075;
/**
 * 覆盖率下限：允许 10% 的采样点漏掉。
 * 旧版明确要求“收笔短 15% 也宽容通过”，15% 的尾段会有一部分采样点落在
 * 覆盖率容差之外；这条产品宽容度必须保留，否则正常孩子收笔早一点就被拒。
 * 真正的大段缺失由起收笔锚点拦（短 30% 时端点差已远超容差）。
 */
const COVER_MIN: number = 0.90;
/** 位置类容差的下限（字形单位）：再短的笔画也不能要求孩子贴到像素级 */
const POS_TOL_MIN: number = 45;
/** 位置类容差随笔画长度增长的比例与常数项 */
const POS_TOL_LEN_RATIO: number = 0.18;
const POS_TOL_LEN_PAD: number = 15;
/** 起收笔锚点上限：字形边长的 12% */
const ENDPOINT_RATIO: number = 0.12;
/** 离群点 p95 容差上限：字形边长的 10% */
const P95_RATIO: number = 0.10;
/** p95 容差随笔画长度增长的比例与常数项 */
const P95_LEN_RATIO: number = 0.22;
const P95_LEN_PAD: number = 25;
const P95_MIN: number = 60;
/** 最大离群点容差：字形边长的 25% */
const MAX_RATIO: number = 0.25;
/** 平滑后用户路径长 / 中线长的上限 */
const LEN_RATIO_MAX: number = 2.0;
/** 点画（中线很短）的长度比上限更宽：点本身很小，抖动占比大 */
const LEN_RATIO_MAX_DOT: number = 2.4;
/** 回退率上限：回退路程不能超过笔画长度的 25% */
const BACKTRACK_MAX: number = 0.25;
/**
 * 中线长度小于该值视为点画。
 * 取 160 而不是 100：字库里「永」的点中线长 142（首尾跨度 139），
 * 用 100 会把点画当成普通笔画，两个点（孩子用指尖点一下）会被判太短；
 * 点画不判方向，短一点的撇/提被归进来也没有副作用。
 */
const DOT_LEN: number = 160;
/** 长度/回退率计算前的重采样步长（字形单位） */
const SMOOTH_STEP: number = 8;
/** 平滑窗口上下限（点数），窗口越大越能滤掉高频手抖 */
const SMOOTH_WINDOW_MIN: number = 5;
const SMOOTH_WINDOW_MAX: number = 13;
/** 方向校验：中线首尾距离小于该值（字形单位）视为点，方向无意义 */
const DIRECTION_MIN_SPAN: number = 120;
/** 起点到中线的末端比到起点近到这个比例以下，视为反着起笔 */
const DIRECTION_START_RATIO: number = 0.6;
/** 首尾向量与中线首尾向量的余弦低于该值，视为反向 */
const DIRECTION_COS: number = -0.35;

export class StrokeScorer {
  static evaluate(userPts: number[][], median: number[][]): ScoreResult {
    if (median.length < 2) {
      return new ScoreResult(false, 0, GLYPH, '这一笔没有标准笔画数据', StrokeFailReason.TOO_SHORT);
    }
    const dot: boolean = StrokeScorer.isDot(median);
    const minPts: number = dot ? 1 : 3;
    if (userPts.length < minPts) {
      return new ScoreResult(false, 0, GLYPH, '这一笔太短了，重新写一下', StrokeFailReason.TOO_SHORT);
    }
    // 点画：指尖点一下就只有一个采样点，没有“方向/长度/覆盖”可言，
    // 只看落点离标准点画中线够不够近。
    if (dot && userPts.length === 1) {
      const tapDist: number = StrokeScorer.distToPolyline(userPts[0], median);
      if (tapDist <= GLYPH * 0.10) {
        const tapScore: number = Math.round(100 - tapDist / (GLYPH * 0.10) * 35);
        return new ScoreResult(true, tapScore, tapDist, tapDist <= GLYPH * 0.06 ? '这一笔很漂亮' : '写对了，继续',
          StrokeFailReason.NONE, tapDist <= GLYPH * 0.06);
      }
      return new ScoreResult(false, 40, tapDist, '点的位置不太对，点在灰色笔画上',
        StrokeFailReason.OFF_TRACK, false);
    }

    const medianLen: number = StrokeScorer.polylineLength(median);
    const d1: number = StrokeScorer.meanPointToPolyline(userPts, median);
    const d2: number = StrokeScorer.meanPointToPolyline(StrokeScorer.resample(median, RESAMPLE_STEP), userPts);
    const avg: number = (d1 + d2) / 2;
    const ratio: number = medianLen > 0 ? avg / GLYPH : 1;
    const rawScore: number = Math.round(Math.max(0, Math.min(1, 1 - ratio / ZERO_RATIO)) * 100);

    // ---- 结构指标 ----
    const startGap: number = StrokeScorer.dist(userPts[0], median[0]);
    const endGap: number = StrokeScorer.dist(userPts[userPts.length - 1], median[median.length - 1]);
    const endTol: number = dot ? GLYPH * 0.15 : Math.min(GLYPH * ENDPOINT_RATIO,
      Math.max(POS_TOL_MIN, medianLen * POS_TOL_LEN_RATIO + POS_TOL_LEN_PAD));
    const coverTol: number = Math.min(GLYPH * COVER_RATIO,
      Math.max(POS_TOL_MIN, medianLen * POS_TOL_LEN_RATIO + POS_TOL_LEN_PAD));
    const p95Tol: number = Math.min(GLYPH * P95_RATIO,
      Math.max(P95_MIN, medianLen * P95_LEN_RATIO + P95_LEN_PAD));
    const maxTol: number = dot ? GLYPH * 0.20 : GLYPH * MAX_RATIO;

    // 长度/回退率在平滑后的笔迹上算：原始采样点的高频抖动会把路径长度放大，
    // 直接用会把「手抖得厉害但确实在描」误判成涂画。平滑窗口约等于笔迹线宽，
    // 保留笔画尺度的形状，只滤掉采样噪声。
    const smoothWindow: number = dot ? 3 : StrokeScorer.smoothWindow(medianLen);
    const smoothTrace: number[][] = StrokeScorer.smooth(StrokeScorer.resample(userPts, SMOOTH_STEP), smoothWindow);
    const userLen: number = StrokeScorer.polylineLength(smoothTrace);
    const lenRatio: number = medianLen > 0 ? userLen / medianLen : 0;
    const backtrack: number = dot ? 0 : StrokeScorer.backtrackRatio(smoothTrace, median, medianLen);

    const distances: number[] = [];
    for (const p of userPts) {
      distances.push(StrokeScorer.distToPolyline(p, median));
    }
    const p95: number = StrokeScorer.percentile(distances, 0.95);
    const maxDist: number = StrokeScorer.maxOf(distances);
    const coverage: number = StrokeScorer.coverage(median, userPts, coverTol);
    const reversed: boolean = dot ? false : StrokeScorer.isReversed(userPts, median);

    // ---- 判定顺序：涂画 > 反向 > 起收笔 > 覆盖 > 偏离 > 软距离 ----
    // 涂画放在最前面：截图里的乱涂往往同时“碰到”起收笔端点，先报端点会误导。
    let pass: boolean = true;
    let reason: number = StrokeFailReason.NONE;
    let hint: string = '';
    if (lenRatio > (dot ? LEN_RATIO_MAX_DOT : LEN_RATIO_MAX) || (!dot && backtrack > BACKTRACK_MAX)) {
      pass = false;
      reason = StrokeFailReason.SCRIBBLE;
      hint = '不要来回涂，一笔顺着灰色笔画写';
    } else if (reversed) {
      pass = false;
      reason = StrokeFailReason.REVERSED;
      hint = '笔顺反了：这一笔要从另一头起笔';
    } else if (startGap > endTol || endGap > endTol) {
      pass = false;
      reason = StrokeFailReason.ENDPOINT;
      if (startGap > endTol && endGap > endTol) {
        hint = '从灰色笔画的头写到尾';
      } else if (startGap > endTol) {
        hint = '起笔位置不对：从灰色笔画的头开始';
      } else {
        // 只差收笔：本质是没写完，归到 INCOMPLETE 更贴近孩子的理解
        reason = StrokeFailReason.INCOMPLETE;
        hint = '这一笔没写完整：写到灰色笔画的尾';
      }
    } else if (coverage < COVER_MIN) {
      pass = false;
      reason = StrokeFailReason.INCOMPLETE;
      hint = '这一笔没写完整，跟着灰色笔画走完';
    } else if (p95 > p95Tol || maxDist > maxTol) {
      pass = false;
      reason = StrokeFailReason.OFF_TRACK;
      hint = '贴得有点远，对着灰色笔画再写一次';
    } else if (ratio > PASS_RATIO) {
      pass = false;
      reason = StrokeFailReason.NOT_CLOSE;
      hint = '还不太贴，对着灰色笔画再试一次';
    } else {
      const praise: boolean = rawScore >= 85 && p95 <= GLYPH * 0.075 && lenRatio <= 1.25 && backtrack <= 0.08;
      hint = praise ? '这一笔很漂亮' : '写对了，继续';
      return new ScoreResult(true, rawScore, avg, hint, StrokeFailReason.NONE, praise);
    }
    return new ScoreResult(false, Math.min(rawScore, 55), avg, hint, reason, false);
  }

  /** 中线很短（点、提）视为点画：不判方向，端点/长度容差另算 */
  static isDot(median: number[][]): boolean {
    return StrokeScorer.polylineLength(median) < DOT_LEN;
  }

  /** 中线弧长（字形单位），练习页做实时涂画提醒时也用 */
  static medianLength(median: number[][]): number {
    return StrokeScorer.polylineLength(median);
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

  /** 中线采样点被用户笔迹覆盖的比例（容差内的采样点 / 全部采样点） */
  private static coverage(median: number[][], userPts: number[][], tol: number): number {
    const samples: number[][] = StrokeScorer.resample(median, COVER_STEP);
    if (samples.length === 0) {
      return 1;
    }
    let covered: number = 0;
    for (const p of samples) {
      if (StrokeScorer.distToPolyline(p, userPts) <= tol) {
        covered++;
      }
    }
    return covered / samples.length;
  }

  /**
   * 回退率：把每个用户点投影到中线的弧长参数 s，理想情况 s 单调前进；
   * 来回涂会让总变差远大于净位移，多出来的部分就是回退路程。
   * 返回 (总变差 - 净位移) / 2 / 中线长。
   */
  private static backtrackRatio(userSmooth: number[][], median: number[][], medianLen: number): number {
    if (userSmooth.length < 2 || medianLen <= 0) {
      return 0;
    }
    let prevS: number = StrokeScorer.projectS(userSmooth[0], median);
    const firstS: number = prevS;
    let totalVariation: number = 0;
    for (let i = 1; i < userSmooth.length; i++) {
      const s: number = StrokeScorer.projectS(userSmooth[i], median);
      totalVariation += Math.abs(s - prevS);
      prevS = s;
    }
    const net: number = Math.abs(prevS - firstS);
    return Math.max(0, totalVariation - net) / 2 / medianLen;
  }

  /** 点到折线最近点的弧长位置 */
  private static projectS(p: number[], poly: number[][]): number {
    if (poly.length === 1) {
      return 0;
    }
    let best: number = Number.MAX_VALUE;
    let bestS: number = 0;
    let acc: number = 0;
    for (let i = 1; i < poly.length; i++) {
      const a: number[] = poly[i - 1];
      const b: number[] = poly[i];
      const dx: number = b[0] - a[0];
      const dy: number = b[1] - a[1];
      const len2: number = dx * dx + dy * dy;
      const seg: number = Math.sqrt(len2);
      let t: number = 0;
      if (len2 > 0) {
        t = ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / len2;
        t = Math.max(0, Math.min(1, t));
      }
      const q: number[] = [a[0] + dx * t, a[1] + dy * t];
      const d: number = StrokeScorer.dist(p, q);
      if (d < best) {
        best = d;
        bestS = acc + t * seg;
      }
      acc += seg;
    }
    return bestS;
  }

  /** 平滑窗口：随笔画长度增长，点数窗口控制在 5~13（奇数） */
  private static smoothWindow(medianLen: number): number {
    let w: number = Math.floor(medianLen / 18);
    if (w < SMOOTH_WINDOW_MIN) {
      w = SMOOTH_WINDOW_MIN;
    }
    if (w > SMOOTH_WINDOW_MAX) {
      w = SMOOTH_WINDOW_MAX;
    }
    if (w % 2 === 0) {
      w += 1;
    }
    return w;
  }

  /** 滑动平均；保留首尾点，避免端点在平滑中向内缩 */
  private static smooth(poly: number[][], window: number): number[][] {
    if (poly.length < 3 || window < 3) {
      return poly;
    }
    const half: number = Math.floor(window / 2);
    const out: number[][] = [];
    for (let i = 0; i < poly.length; i++) {
      if (i === 0 || i === poly.length - 1) {
        out.push([poly[i][0], poly[i][1]]);
        continue;
      }
      const from: number = Math.max(0, i - half);
      const to: number = Math.min(poly.length - 1, i + half);
      let sx: number = 0;
      let sy: number = 0;
      let n: number = 0;
      for (let j = from; j <= to; j++) {
        sx += poly[j][0];
        sy += poly[j][1];
        n++;
      }
      out.push([sx / n, sy / n]);
    }
    return out;
  }

  private static percentile(values: number[], p: number): number {
    if (values.length === 0) {
      return GLYPH;
    }
    const sorted: number[] = values.slice();
    sorted.sort((a: number, b: number) => a - b);
    const idx: number = Math.min(sorted.length - 1, Math.ceil(p * (sorted.length - 1)));
    return sorted[idx];
  }

  private static maxOf(values: number[]): number {
    let best: number = 0;
    for (const v of values) {
      if (v > best) {
        best = v;
      }
    }
    return best;
  }

  private static polylineLength(poly: number[][]): number {
    let len: number = 0;
    for (let i = 1; i < poly.length; i++) {
      len += StrokeScorer.dist(poly[i - 1], poly[i]);
    }
    return len;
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
