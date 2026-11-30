const MIN_MS = 350;
const MAX_MS = 1100;
const MS_PER_UNIT = 1.2;
const SCALED_MIN = 200;
const SCALED_MAX = 2400;

/** 中线折线总长度（字形坐标）。 */
export function medianLength(median: number[][]): number {
  let length = 0;
  for (let i = 1; i < median.length; i++) {
    const dx = median[i][0] - median[i - 1][0];
    const dy = median[i][1] - median[i - 1][1];
    length += Math.hypot(dx, dy);
  }
  return length;
}

/** 取中线从头到 progress（按弧长）的折线，末点插值。 */
export function prefixUpTo(median: number[][], progress: number): number[][] {
  if (median.length === 0) return [];
  if (progress <= 0) return [[median[0][0], median[0][1]]];
  if (progress >= 1) return median.map((point) => [point[0], point[1]]);

  const target = medianLength(median) * progress;
  const points: number[][] = [[median[0][0], median[0][1]]];
  let walked = 0;

  for (let i = 1; i < median.length; i++) {
    const dx = median[i][0] - median[i - 1][0];
    const dy = median[i][1] - median[i - 1][1];
    const segment = Math.hypot(dx, dy);
    if (walked + segment >= target && segment > 0) {
      const t = (target - walked) / segment;
      points.push([median[i - 1][0] + dx * t, median[i - 1][1] + dy * t]);
      return points;
    }
    walked += segment;
    points.push([median[i][0], median[i][1]]);
  }

  return points;
}

/** 与手机版 AnimTiming 一致：350–1100ms 基础时长，按配速缩放，再钳 200–2400ms。 */
export function strokeDuration(medianLen: number, speed: number): number {
  const base = Math.min(MAX_MS, Math.max(MIN_MS, medianLen * MS_PER_UNIT));
  const scaled = base / Math.max(0.25, speed);
  return Math.round(Math.min(SCALED_MAX, Math.max(SCALED_MIN, scaled)));
}
