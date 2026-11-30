<script lang="ts">
  import type {
    CharEntry,
    CharStrokeData,
    LexiconEntry,
    StrokeCanvasApi,
    StrokeState,
    VariantInfo,
    VariantRelation,
  } from "../types";
  import { loadCharStrokes, variantInfoFor } from "../catalog";
  import Glyph from "./Glyph.svelte";
  import StrokeCanvas from "./StrokeCanvas.svelte";
  import TianZiGe from "./TianZiGe.svelte";

  let {
    entry,
    lexicon,
    onPick,
    onpresent,
    onaddlesson,
  }: {
    entry: CharEntry | null;
    lexicon: LexiconEntry | null;
    onPick?: (char: string) => void;
    onpresent?: () => void;
    onaddlesson?: (char: string) => void;
  } = $props();

  const LEVELS = ["表外", "一级", "二级", "三级"];
  const TIERS = ["", "默认", "扩展", "全量"];
  const SPEEDS = [0.5, 1, 1.5, 2];

  let strokeData = $state<CharStrokeData | null>(null);
  let loadingStrokes = $state(false);
  let strokeError = $state("");
  let variant = $state<VariantInfo>({ relations: [] });

  let drawn = $state(0);
  let current = $state(0);
  let playing = $state(false);
  let total = $state(0);
  let speed = $state(1);

  let api: StrokeCanvasApi | null = null;

  function levelName(level: number) {
    return LEVELS[level] ?? "表外";
  }

  function handleState(state: StrokeState) {
    drawn = state.drawn;
    current = state.current;
    playing = state.playing;
    total = state.total;
  }

  $effect(() => {
    const char = entry;
    strokeData = null;
    loadingStrokes = false;
    strokeError = "";
    variant = { relations: [] };
    api = null;
    drawn = 0;
    current = 0;
    playing = false;
    total = 0;

    if (!char) return;

    let cancelled = false;

    if (char.hasStrokes) {
      loadingStrokes = true;
      loadCharStrokes(char)
        .then((data) => {
          if (cancelled) return;
          if (!data || data.strokes.length === 0) {
            strokeError = "没有找到分笔数据";
          } else {
            strokeData = data;
            total = data.strokes.length;
          }
          loadingStrokes = false;
        })
        .catch((error) => {
          if (cancelled) return;
          strokeError = String(error);
          loadingStrokes = false;
        });
    }

    variantInfoFor(char.ch)
      .then((info) => {
        if (!cancelled) variant = info;
      })
      .catch(() => {
        /* 字形卡失败不影响查字 */
      });

    return () => {
      cancelled = true;
    };
  });

  const groups = $derived.by(() => {
    const out: Record<string, VariantRelation[]> = {
      script: [],
      variant: [],
      region: [],
      alias: [],
    };
    for (const relation of variant.relations) out[relation.group].push(relation);
    return out;
  });
</script>

<aside class="detail" class:empty={!entry}>
  {#if entry}
    <div class="board-wrap">
      <TianZiGe />
      <div class="board-inner">
        {#if strokeData}
          <StrokeCanvas
            data={strokeData}
            {speed}
            onstate={handleState}
            onready={(value) => (api = value)}
          />
        {:else}
          <div class="static-glyph"><Glyph ch={entry.ch} cp={entry.cp} size={156} /></div>
        {/if}
      </div>
      {#if loadingStrokes}
        <div class="board-loading">载入笔顺…</div>
      {/if}
    </div>

    <div class="pinyin">{entry.pinyin || "—"}</div>

    <div class="tags">
      <span class="radical-tag">
        部首
        <Glyph ch={entry.radical || "—"} cp={(entry.radical || "—").codePointAt(0) ?? 0} size={13} />
        {#if entry.radicalMain && entry.radicalMain !== entry.radical}
          （<Glyph ch={entry.radicalMain} cp={entry.radicalMain.codePointAt(0) ?? 0} size={13} />）
        {/if}
      </span>
      <span>{entry.strokes} 画</span>
      <span>{levelName(entry.level)}</span>
      <span>{TIERS[entry.tier]}</span>
      {#if entry.hasStrokes}
        <span class="ok">可分笔</span>
      {:else}
        <span class="muted">无分笔</span>
      {/if}
    </div>

    {#if strokeData}
      <div class="controls">
        <div class="row three">
          <button
            class="ghost"
            disabled={playing || drawn === 0}
            onclick={() => api?.stepPrev()}
          >上一笔</button>
          <span class="counter">第 {playing ? current + 1 : drawn} / {total} 笔</span>
          <button
            class="ghost"
            disabled={playing || drawn >= total}
            onclick={() => api?.stepNext()}
          >下一笔</button>
        </div>
        <div class="row">
          <button class="primary" disabled={playing} onclick={() => api?.play()}>
            {playing ? "播放中…" : "播放笔顺"}
          </button>
          <button class="ghost" disabled={!playing && drawn === total} onclick={() => api?.reset()}>
            重置
          </button>
          <select
            value={speed}
            onchange={(event) => (speed = Number(event.currentTarget.value))}
            aria-label="笔顺配速"
          >
            {#each SPEEDS as value (value)}
              <option value={value}>{value}×</option>
            {/each}
          </select>
        </div>
      </div>
    {:else if loadingStrokes}
      <p class="note">正在从字库分片载入笔顺…</p>
    {:else if strokeError}
      <p class="note error">笔顺载入失败：{strokeError}</p>
    {:else if !entry.hasStrokes}
      <p class="note">共 {entry.strokes} 画 · 暂无分笔数据</p>
    {/if}

    <div class="action-row">
      <button class="present-btn" onclick={() => onpresent?.()}>全屏演示</button>
      <button class="lesson-btn" onclick={() => onaddlesson?.(entry.ch)}>加入备课</button>
    </div>

    {#if variant.relations.length}
      <div class="section">
        <h3>字形关系</h3>
        {#if groups.script.length}
          <div class="relation-row">
            <span class="relation-kind">简繁</span>
            <div class="related">
              {#each groups.script as item (item.char + item.label)}
                <button
                  class="related-char"
                  onclick={() => onPick?.(item.char)}
                  title={`${item.label}：${item.char}`}
                >
                  <Glyph ch={item.char} cp={item.char.codePointAt(0) ?? 0} size={26} />
                  <small>{item.label}</small>
                </button>
              {/each}
            </div>
          </div>
        {/if}
        {#if groups.variant.length}
          <div class="relation-row">
            <span class="relation-kind">异体</span>
            <div class="related">
              {#each groups.variant as item (item.char + item.label)}
                <button
                  class="related-char"
                  onclick={() => onPick?.(item.char)}
                  title={`${item.label}：${item.char}`}
                >
                  <Glyph ch={item.char} cp={item.char.codePointAt(0) ?? 0} size={26} />
                  <small>{item.label}</small>
                </button>
              {/each}
            </div>
          </div>
        {/if}
        {#if groups.region.length}
          <div class="relation-row">
            <span class="relation-kind">地区</span>
            <div class="related">
              {#each groups.region as item (item.char + item.label)}
                <button
                  class="related-char"
                  onclick={() => onPick?.(item.char)}
                  title={`${item.label}：${item.char}`}
                >
                  <Glyph ch={item.char} cp={item.char.codePointAt(0) ?? 0} size={26} />
                  <small>{item.label}</small>
                </button>
              {/each}
            </div>
          </div>
        {/if}
        {#if groups.alias.length}
          <div class="relation-row">
            <span class="relation-kind">别名</span>
            <div class="related">
              {#each groups.alias as item (item.char + item.label)}
                <button
                  class="related-char"
                  onclick={() => onPick?.(item.char)}
                  title={`${item.label}：${item.char}`}
                >
                  <Glyph ch={item.char} cp={item.char.codePointAt(0) ?? 0} size={26} />
                  <small>{item.label}</small>
                </button>
              {/each}
            </div>
          </div>
        {/if}
      </div>
    {/if}

    <div class="section">
      <h3>简释</h3>
      <p>{lexicon?.gloss || "暂无简释"}</p>
    </div>

    {#if lexicon?.words?.length}
      <div class="section">
        <h3>组词</h3>
        <p>{lexicon.words.join("、")}</p>
      </div>
    {/if}
  {:else}
    <div class="empty-inner">
      <span class="empty-glyph">字</span>
      <p>选一个字看详情</p>
      <p class="muted">拼音 · 部首 · 笔画 · 笔顺</p>
    </div>
  {/if}
</aside>

<style>
  .detail {
    display: flex;
    flex-direction: column;
    gap: 14px;
    min-width: 0;
    padding: 22px 24px 28px;
    overflow-y: auto;
    background: var(--paper-2);
    border-left: 1px solid var(--line);
  }

  .detail.empty {
    align-items: center;
    justify-content: center;
  }

  .board-wrap {
    position: relative;
    width: 100%;
    max-width: 320px;
    aspect-ratio: 1;
    margin: 0 auto;
  }

  .board-inner {
    position: absolute;
    inset: 7%;
  }

  .static-glyph {
    position: absolute;
    inset: 0;
    display: flex;
    align-items: center;
    justify-content: center;
    color: var(--ink);
  }

  .board-loading {
    position: absolute;
    inset: 0;
    display: flex;
    align-items: center;
    justify-content: center;
    border-radius: 12px;
    background: color-mix(in srgb, var(--paper-2) 72%, transparent);
    color: var(--muted);
    font-size: 12px;
  }

  .pinyin {
    margin-top: -2px;
    color: var(--vermilion);
    font-size: 19px;
    letter-spacing: 0.02em;
    text-align: center;
  }

  .tags {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
    justify-content: center;
  }

  .tags span {
    padding: 3px 9px;
    border: 1px solid var(--line);
    border-radius: 999px;
    color: var(--muted);
    font-size: 11px;
  }

  .radical-tag {
    display: inline-flex;
    align-items: center;
    gap: 2px;
  }

  .tags .ok {
    border-color: color-mix(in srgb, var(--green) 35%, transparent);
    color: var(--green);
  }


  .tags .muted {
    opacity: 0.7;
  }

  .controls {
    display: flex;
    flex-direction: column;
    gap: 8px;
    width: 100%;
    max-width: 320px;
    margin: 0 auto;
  }

  .row {
    display: flex;
    align-items: center;
    gap: 8px;
  }

  .row.three {
    justify-content: space-between;
  }

  .counter {
    color: var(--muted);
    font-size: 12px;
    font-variant-numeric: tabular-nums;
  }

  .controls button {
    height: 34px;
    padding: 0 12px;
    border-radius: 8px;
    font-size: 13px;
    transition:
      background 120ms ease,
      border-color 120ms ease,
      opacity 120ms ease;
  }

  .controls button:disabled {
    cursor: default;
    opacity: 0.38;
  }

  .ghost {
    border: 1px solid var(--line);
    background: var(--paper-2);
    color: var(--ink);
  }

  .ghost:not(:disabled):hover {
    background: var(--hover);
  }

  .primary {
    flex: 1;
    border: 1px solid var(--ink);
    background: var(--ink);
    color: var(--paper-2);
  }

  .primary:not(:disabled):hover {
    opacity: 0.88;
  }

  .controls select {
    height: 34px;
    margin-left: auto;
    padding: 0 6px;
    border: 1px solid var(--line);
    border-radius: 8px;
    background: var(--paper-2);
    font-size: 12px;
  }

  .action-row {
    display: flex;
    gap: 8px;
    width: 100%;
    max-width: 320px;
    margin: 0 auto;
  }

  .present-btn,
  .lesson-btn {
    flex: 1;
    height: 36px;
    border-radius: 8px;
    font-size: 13px;
  }

  .present-btn {
    border: 1px solid color-mix(in srgb, var(--green) 35%, transparent);
    background: var(--green-soft);
    color: var(--green);
  }

  .present-btn:hover {
    border-color: var(--green);
  }

  .lesson-btn {
    border: 1px solid var(--line);
    background: var(--paper-2);
    color: var(--ink);
  }

  .lesson-btn:hover {
    background: var(--hover);
  }

  .note {
    margin: 0;
    color: var(--muted);
    font-size: 12px;
    line-height: 1.7;
    text-align: center;
  }

  .note.error {
    color: var(--vermilion);
  }

  .section h3 {
    margin: 0 0 6px;
    color: var(--muted);
    font-size: 11px;
    font-weight: 600;
    letter-spacing: 0.12em;
    text-transform: uppercase;
  }

  .section p {
    margin: 0;
    color: var(--ink);
    font-size: 14px;
    line-height: 1.8;
  }

  .related {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
  }

  .relation-row {
    display: flex;
    gap: 10px;
    margin-bottom: 8px;
  }

  .relation-kind {
    flex: none;
    width: 26px;
    padding-top: 8px;
    color: var(--muted);
    font-size: 11px;
  }

  .related-char {
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 2px;
    width: 46px;
    height: 58px;
    padding: 3px 0 2px;
    border: 1px solid var(--line);
    border-radius: 8px;
    background: var(--paper);
    color: var(--ink);
  }

  .related-char small {
    color: var(--muted);
    font-size: 9px;
    line-height: 1;
  }

  .related-char:hover {
    border-color: var(--green);
    background: var(--selected);
  }

  .muted {
    color: var(--muted);
  }

  .empty-inner {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 6px;
    color: var(--muted);
    text-align: center;
  }

  .empty-glyph {
    margin-bottom: 6px;
    padding: 18px 24px;
    border: 1px dashed var(--line);
    border-radius: 16px;
    color: var(--line);
    font-family: var(--font-glyph);
    font-size: 72px;
    line-height: 1;
  }

  .empty-inner p {
    margin: 0;
    font-size: 13px;
  }
</style>
