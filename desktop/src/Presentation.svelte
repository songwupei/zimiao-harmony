<script lang="ts">
  import { onMount } from "svelte";
  import { getCurrentWindow } from "@tauri-apps/api/window";
  import { loadCharStrokes, loadLexicon, loadTier } from "./lib/catalog";
  import { ensureFontsForTier } from "./lib/fonts";
  import { isTauri } from "./lib/platform";
  import type {
    CharEntry,
    CharStrokeData,
    LexiconEntry,
    StrokeCanvasApi,
    StrokeState,
    Tier,
  } from "./lib/types";
  import Glyph from "./lib/components/Glyph.svelte";
  import TianZiGe from "./lib/components/TianZiGe.svelte";
  import StrokeCanvas from "./lib/components/StrokeCanvas.svelte";

  const params = new URLSearchParams(window.location.search);
  const initialChar = params.get("char") || "永";
  const rawTier = Number(params.get("tier") || 1);
  const tier: Tier = rawTier === 2 || rawTier === 3 ? rawTier : 1;
  const tierLabel = tier === 3 ? "全量" : tier === 2 ? "扩展" : "默认";

  let entries = $state<CharEntry[]>([]);
  let entry = $state<CharEntry | null>(null);
  let strokeData = $state<CharStrokeData | null>(null);
  let lexicon = $state<LexiconEntry | null>(null);
  let loading = $state(true);
  let error = $state("");
  let strokeError = $state("");

  let index = $state(-1);
  let api: StrokeCanvasApi | null = null;
  let drawn = $state(0);
  let current = $state(0);
  let playing = $state(false);
  let total = $state(0);

  let showGrid = $state(true);
  let showInfo = $state(true);
  let dark = $state(false);
  let showChrome = $state(true);
  let chromeTimer: ReturnType<typeof setTimeout> | null = null;
  let loadToken = 0;

  function handleState(state: StrokeState) {
    drawn = state.drawn;
    current = state.current;
    playing = state.playing;
    total = state.total;
  }

  function revealChrome() {
    showChrome = true;
    if (chromeTimer) clearTimeout(chromeTimer);
    chromeTimer = setTimeout(() => {
      showChrome = false;
      chromeTimer = null;
    }, 2600);
  }

  async function applyChar(next: CharEntry) {
    const token = ++loadToken;
    entry = next;
    index = entries.findIndex((item) => item.ch === next.ch);
    strokeData = null;
    strokeError = "";
    lexicon = null;
    drawn = 0;
    current = 0;
    playing = false;
    total = 0;
    api = null;

    history.replaceState(
      null,
      "",
      `?present=1&char=${encodeURIComponent(next.ch)}&tier=${tier}`,
    );

    if (next.hasStrokes) {
      try {
        const data = await loadCharStrokes(next);
        if (token !== loadToken) return;
        if (!data || data.strokes.length === 0) {
          strokeError = "没有找到分笔数据";
        } else {
          strokeData = data;
          total = data.strokes.length;
        }
      } catch (reason) {
        if (token === loadToken) strokeError = String(reason);
      }
    }

    try {
      const map = await loadLexicon();
      if (token === loadToken) lexicon = map.get(next.ch) ?? null;
    } catch {
      /* 字义失败不影响演示 */
    }
  }

  function move(delta: number) {
    if (entries.length === 0) return;
    const next = Math.min(entries.length - 1, Math.max(0, index + delta));
    if (next === index) return;
    void applyChar(entries[next]);
  }

  async function toggleFullscreen() {
    try {
      if (isTauri()) {
        const window = getCurrentWindow();
        const fullscreen = await window.isFullscreen();
        await window.setFullscreen(!fullscreen);
      } else if (document.fullscreenElement) {
        await document.exitFullscreen();
      } else {
        await document.documentElement.requestFullscreen();
      }
    } catch {
      /* 平台不支持就算了 */
    }
  }

  async function close() {
    try {
      if (isTauri()) await getCurrentWindow().close();
      else window.close();
    } catch {
      /* ignore */
    }
  }

  function onKey(event: KeyboardEvent) {
    const key = event.key;

    if (key === "Escape") {
      event.preventDefault();
      void close();
    } else if (key === " " || event.code === "Space") {
      event.preventDefault();
      if (playing) api?.reset();
      else api?.play();
    } else if (key === "ArrowLeft") {
      event.preventDefault();
      api?.stepPrev();
    } else if (key === "ArrowRight") {
      event.preventDefault();
      api?.stepNext();
    } else if (key === "PageUp" || key === "ArrowUp") {
      event.preventDefault();
      move(-1);
    } else if (key === "PageDown" || key === "ArrowDown") {
      event.preventDefault();
      move(1);
    } else if (key.toLowerCase() === "g") {
      showGrid = !showGrid;
    } else if (key.toLowerCase() === "p") {
      showInfo = !showInfo;
    } else if (key.toLowerCase() === "b") {
      dark = !dark;
    } else if (key.toLowerCase() === "f") {
      void toggleFullscreen();
    } else if (key.toLowerCase() === "r") {
      api?.reset();
    }

    revealChrome();
  }

  onMount(() => {
    const onMove = () => revealChrome();
    document.addEventListener("keydown", onKey);
    window.addEventListener("mousemove", onMove);
    revealChrome();

    void (async () => {
      try {
        await ensureFontsForTier(tier);
        entries = await loadTier(tier);
        const first =
          entries.find((item) => item.ch === initialChar) ??
          entries.find((item) => item.hasStrokes) ??
          entries[0];
        if (!first) throw new Error("字库为空");
        await applyChar(first);
      } catch (reason) {
        error = String(reason);
      } finally {
        loading = false;
      }
    })();

    return () => {
      document.removeEventListener("keydown", onKey);
      window.removeEventListener("mousemove", onMove);
      if (chromeTimer) clearTimeout(chromeTimer);
    };
  });
</script>

<div class="present" class:dark onmousemove={revealChrome} role="application" aria-label="字苗演示">
  {#if loading}
    <div class="center">载入演示…</div>
  {:else if error}
    <div class="center error">{error}</div>
  {:else if entry}
    <div class="stage">
      <div class="board" class:no-grid={!showGrid}>
        {#if showGrid}<TianZiGe />{/if}
        <div class="board-inner">
          {#if strokeData}
            {#key `${entry.ch}-${dark}`}
              <StrokeCanvas
                data={strokeData}
                showAll
                onstate={handleState}
                onready={(value) => (api = value)}
              />
            {/key}
          {:else}
            <div class="static"><Glyph ch={entry.ch} cp={entry.cp} size={340} /></div>
          {/if}
        </div>
      </div>
    </div>

    {#if showInfo}
      <div class="info">
        <div class="pinyin">{entry.pinyin || "—"}</div>
        {#if lexicon?.gloss}<p>{lexicon.gloss}</p>{/if}
        {#if total > 0}
          <p class="hint-line">第 {playing ? current + 1 : drawn} / {total} 笔</p>
        {:else if !entry.hasStrokes}
          <p class="hint-line">共 {entry.strokes} 画 · 暂无分笔数据</p>
        {/if}
        {#if strokeError}<p class="hint-line">{strokeError}</p>{/if}
      </div>
    {/if}

    {#if showChrome}
      <div class="chrome">
        <div class="brand">字苗 · 演示 <span>{tierLabel}</span></div>
        <div class="nav">
          <button onclick={() => move(-1)} disabled={index <= 0}>上一字</button>
          <span>{index + 1} / {entries.length.toLocaleString()}</span>
          <button onclick={() => move(1)} disabled={index >= entries.length - 1}>下一字</button>
        </div>
        <div class="hint">
          Space 播放 · ←→ 笔画 · PgUp/PgDn 换字 · G 格 · P 信息 · B 底色 · F 全屏 · Esc 退出
        </div>
      </div>
      <button class="close" onclick={close} aria-label="关闭演示">×</button>
    {/if}
  {/if}
</div>

<style>
  .present {
    --paper: #f7f5ee;
    --ink: #1f2421;
    --vermilion: #b3402e;
    --line: #d9d4c5;
    --grid-line: #cfc9b8;
    --muted: #7c8178;

    position: fixed;
    inset: 0;
    display: flex;
    align-items: center;
    justify-content: center;
    overflow: hidden;
    background: var(--paper);
    color: var(--ink);
  }

  .present.dark {
    --paper: #0f1310;
    --ink: #f1eee4;
    --vermilion: #e27a64;
    --line: #2a302b;
    --grid-line: #39423a;
    --muted: #9aa095;
  }

  .stage {
    display: flex;
    align-items: center;
    justify-content: center;
    width: 100%;
    height: 100%;
    padding: 3vh 3vw 9vh;
  }

  .board {
    position: relative;
    width: min(78vh, 78vw);
    aspect-ratio: 1;
  }

  .board-inner {
    position: absolute;
    inset: 7%;
  }

  .static {
    position: absolute;
    inset: 0;
    display: flex;
    align-items: center;
    justify-content: center;
    color: var(--ink);
  }

  .info {
    position: absolute;
    left: 50%;
    bottom: 3.2vh;
    width: min(80vw, 900px);
    transform: translateX(-50%);
    text-align: center;
    pointer-events: none;
  }

  .pinyin {
    color: var(--vermilion);
    font-size: clamp(20px, 3vw, 34px);
    letter-spacing: 0.04em;
  }

  .info p {
    margin: 6px 0 0;
    color: var(--muted);
    font-size: clamp(13px, 1.4vw, 17px);
    line-height: 1.5;
  }

  .info .hint-line {
    font-size: 12px;
    opacity: 0.8;
  }

  .chrome {
    position: absolute;
    top: 0;
    left: 0;
    right: 0;
    display: flex;
    align-items: center;
    gap: 18px;
    padding: 16px 58px 16px 22px;
    background: linear-gradient(
      to bottom,
      color-mix(in srgb, var(--paper) 88%, transparent),
      transparent
    );
    color: var(--muted);
    font-size: 12px;
  }

  .brand {
    color: var(--ink);
    font-size: 14px;
    letter-spacing: 0.06em;
  }

  .brand span {
    margin-left: 6px;
    color: var(--muted);
    font-size: 10px;
  }

  .nav {
    display: flex;
    align-items: center;
    gap: 8px;
  }

  .nav button {
    height: 28px;
    padding: 0 10px;
    border: 1px solid var(--line);
    border-radius: 7px;
    background: transparent;
    color: var(--muted);
    font-size: 11px;
  }

  .nav button:not(:disabled):hover {
    background: color-mix(in srgb, var(--ink) 8%, transparent);
    color: var(--ink);
  }

  .nav button:disabled {
    opacity: 0.3;
  }

  .hint {
    margin-left: auto;
    white-space: nowrap;
  }

  .close {
    position: absolute;
    top: 12px;
    right: 14px;
    width: 32px;
    height: 32px;
    border: 0;
    border-radius: 50%;
    background: transparent;
    color: var(--muted);
    font-size: 24px;
    line-height: 1;
  }

  .close:hover {
    background: color-mix(in srgb, var(--ink) 8%, transparent);
    color: var(--ink);
  }

  .center {
    color: var(--muted);
    font-size: 16px;
  }

  .center.error {
    color: var(--vermilion);
    max-width: 70vw;
    text-align: center;
    line-height: 1.8;
  }

  @media (max-width: 900px) {
    .hint {
      display: none;
    }
  }
</style>
