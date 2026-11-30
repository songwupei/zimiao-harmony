<script lang="ts">
  import { onMount } from "svelte";
  import type { CharStrokeData, StrokeCanvasApi, StrokeState } from "../types";
  import { medianLength, prefixUpTo, strokeDuration } from "../stroke";

  let {
    data,
    speed = 1,
    showAll = true,
    onstate,
    onready,
  }: {
    data: CharStrokeData;
    speed?: number;
    /** 首次/重置时显示整字；播放仍从第 0 笔开始。 */
    showAll?: boolean;
    onstate?: (state: StrokeState) => void;
    onready?: (api: StrokeCanvasApi) => void;
  } = $props();

  const GLYPH = 1024;
  const OFFSET_Y = 113;
  const SNAP = 0.93;
  const BAND_MAX = 150;
  const BAND_MIN = 64;

  let host = $state<HTMLDivElement | null>(null);
  let doneCanvas = $state<HTMLCanvasElement | null>(null);
  let animCanvas = $state<HTMLCanvasElement | null>(null);

  let paths: Path2D[] = [];
  let medians: number[][][] = [];
  let lens: number[] = [];

  let drawn = 0;
  let current = 0;
  let playing = false;
  let animIndex = -1;
  let progress = 0;
  let chaining = false;
  let raf = 0;
  let startedAt = 0;
  let duration = 0;

  function notify() {
    onstate?.({ drawn, current, playing, total: paths.length });
  }

  function context(canvas: HTMLCanvasElement | null): CanvasRenderingContext2D | null {
    return canvas?.getContext("2d") ?? null;
  }

  function color(name: string): string {
    if (!host) return "#222824";
    return getComputedStyle(host).getPropertyValue(name).trim() || "#222824";
  }

  function fit() {
    if (!host || !doneCanvas || !animCanvas) return;
    const side = Math.max(1, host.clientWidth || 320);
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const pixels = Math.round(side * dpr);
    for (const canvas of [doneCanvas, animCanvas]) {
      if (canvas.width !== pixels || canvas.height !== pixels) {
        canvas.width = pixels;
        canvas.height = pixels;
      }
    }
  }

  function transform(ctx: CanvasRenderingContext2D) {
    const scale = ctx.canvas.width / GLYPH;
    ctx.setTransform(scale, 0, 0, -scale, 0, ctx.canvas.width - scale * OFFSET_Y);
  }

  function clear(ctx: CanvasRenderingContext2D) {
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.canvas.width, ctx.canvas.height);
  }

  function drawDone() {
    const ctx = context(doneCanvas);
    if (!ctx) return;
    clear(ctx);
    if (ctx.canvas.width <= 1) return;
    transform(ctx);
    ctx.fillStyle = color("--ink");
    const count = Math.min(drawn, paths.length);
    for (let i = 0; i < count; i++) ctx.fill(paths[i]);
  }

  function drawAnim() {
    const ctx = context(animCanvas);
    if (!ctx) return;
    clear(ctx);
    if (ctx.canvas.width <= 1 || animIndex < 0 || progress <= 0) return;
    transform(ctx);

    const path = paths[animIndex];
    if (!path) return;
    ctx.fillStyle = color("--vermilion");
    ctx.fill(path);

    if (progress >= SNAP) return;

    const length = lens[animIndex] ?? 0;
    const band = Math.min(BAND_MAX, Math.max(BAND_MIN, length * 0.9));
    const points = prefixUpTo(medians[animIndex] ?? [], progress);
    if (points.length === 0) return;

    ctx.save();
    ctx.globalCompositeOperation = "destination-in";
    ctx.strokeStyle = "#000000";
    ctx.lineWidth = band;
    ctx.lineCap = "round";
    ctx.lineJoin = "round";
    ctx.beginPath();
    ctx.moveTo(points[0][0], points[0][1]);
    if (points.length === 1) {
      ctx.lineTo(points[0][0], points[0][1]);
    } else {
      for (let i = 1; i < points.length; i++) ctx.lineTo(points[i][0], points[i][1]);
    }
    ctx.stroke();
    ctx.restore();
  }

  function cancelFrame() {
    if (raf) cancelAnimationFrame(raf);
    raf = 0;
  }

  function startStroke(index: number) {
    if (!paths[index]) return;
    cancelFrame();
    animIndex = index;
    current = index;
    progress = 0;
    duration = strokeDuration(lens[index] ?? 0, speed);
    startedAt = performance.now();
    drawAnim();
    notify();
    raf = requestAnimationFrame(tick);
  }

  function tick(now: number) {
    if (animIndex < 0) return;
    const ratio = duration <= 0 ? 1 : Math.min(1, (now - startedAt) / duration);
    progress = ratio;
    drawAnim();

    if (ratio < 1) {
      raf = requestAnimationFrame(tick);
      return;
    }

    drawn = animIndex + 1;
    current = drawn;
    animIndex = -1;
    progress = 0;
    drawDone();
    drawAnim();

    if (chaining && drawn < paths.length) {
      startStroke(drawn);
    } else {
      playing = false;
      chaining = false;
      notify();
    }
  }

  function play() {
    if (paths.length === 0) return;
    cancelFrame();
    playing = true;
    chaining = true;
    drawn = 0;
    current = 0;
    animIndex = -1;
    progress = 0;
    drawDone();
    drawAnim();
    startStroke(0);
  }

  function reset() {
    cancelFrame();
    playing = false;
    chaining = false;
    animIndex = -1;
    progress = 0;
    drawn = showAll ? paths.length : 0;
    current = drawn;
    drawDone();
    drawAnim();
    notify();
  }

  function stepNext() {
    if (playing || drawn >= paths.length) return;
    cancelFrame();
    animIndex = -1;
    progress = 0;
    drawn += 1;
    current = drawn;
    drawDone();
    drawAnim();
    notify();
  }

  function stepPrev() {
    if (playing || drawn === 0) return;
    cancelFrame();
    animIndex = -1;
    progress = 0;
    drawn -= 1;
    current = drawn;
    drawDone();
    drawAnim();
    notify();
  }

  $effect(() => {
    const value = data;
    paths = value.strokes.map((path) => {
      try {
        return new Path2D(path);
      } catch {
        return new Path2D();
      }
    });
    medians = value.medians ?? [];
    lens = medians.map((median) => medianLength(median));
    reset();
    if (showAll && paths.length > 0) {
      drawn = paths.length;
      current = drawn;
      drawDone();
      drawAnim();
      notify();
    }
  });

  $effect(() => {
    // 播放中改配速：当前笔按新速度从头重播，后面的笔继续。
    const nextSpeed = speed;
    void nextSpeed;
    if (playing && animIndex >= 0) startStroke(animIndex);
  });

  onMount(() => {
    const redraw = () => {
      fit();
      drawDone();
      drawAnim();
    };
    const observer = new ResizeObserver(redraw);
    if (host) observer.observe(host);

    const media = window.matchMedia("(prefers-color-scheme: dark)");
    media.addEventListener("change", redraw);

    const themeObserver = new MutationObserver(redraw);
    themeObserver.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ["data-theme"],
    });

    fit();
    drawDone();
    drawAnim();
    onready?.({ play, reset, stepPrev, stepNext });

    return () => {
      observer.disconnect();
      media.removeEventListener("change", redraw);
      themeObserver.disconnect();
      cancelFrame();
    };
  });
</script>

<div class="stroke-canvas" bind:this={host}>
  <canvas class="layer" bind:this={doneCanvas} aria-hidden="true"></canvas>
  <canvas class="layer" bind:this={animCanvas} aria-hidden="true"></canvas>
</div>

<style>
  .stroke-canvas {
    position: absolute;
    inset: 0;
  }

  .layer {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
  }
</style>
