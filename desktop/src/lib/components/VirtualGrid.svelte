<script lang="ts">
  import type { GridRow } from "../catalog";
  import type { CharEntry } from "../types";
  import Glyph from "./Glyph.svelte";

  let {
    rows,
    columns,
    selectedCh = null,
    resetKey = "",
    onSelect,
  }: {
    rows: GridRow[];
    columns: number;
    selectedCh?: string | null;
    resetKey?: string;
    onSelect: (entry: CharEntry) => void;
  } = $props();

  const HEADER_H = 40;
  const ROW_H = 76;
  const OVERSCAN = 6;

  let scrollEl = $state<HTMLDivElement | null>(null);
  let scrollTop = $state(0);
  let viewportHeight = $state(600);

  let layout = $derived.by(() => {
    let top = 0;
    return rows.map((row) => {
      const height = row.kind === "header" ? HEADER_H : ROW_H;
      const item = { ...row, top, height };
      top += height;
      return item;
    });
  });

  let totalHeight = $derived(
    layout.length ? layout[layout.length - 1].top + layout[layout.length - 1].height : 0,
  );

  let visible = $derived.by(() => {
    if (!layout.length) return [];
    let start = 0;
    for (let i = 0; i < layout.length; i++) {
      if (layout[i].top + layout[i].height >= scrollTop) {
        start = i;
        break;
      }
    }
    start = Math.max(0, start - OVERSCAN);
    let end = start;
    const bottom = scrollTop + viewportHeight;
    while (end < layout.length && layout[end].top < bottom) end++;
    end = Math.min(layout.length, end + OVERSCAN);
    return layout.slice(start, end);
  });

  function measure() {
    if (!scrollEl) return;
    viewportHeight = scrollEl.clientHeight;
    scrollTop = scrollEl.scrollTop;
  }

  $effect(() => {
    // 查询/筛选/档位/列数变化时回到顶部。
    resetKey;
    const el = scrollEl;
    if (el) el.scrollTop = 0;
    scrollTop = 0;
  });

  $effect(() => {
    const el = scrollEl;
    if (!el) return;
    const observer = new ResizeObserver(() => measure());
    observer.observe(el);
    measure();
    return () => observer.disconnect();
  });
</script>

<div
  class="scroll"
  bind:this={scrollEl}
  onscroll={() => {
    if (scrollEl) scrollTop = scrollEl.scrollTop;
  }}
>
  <div class="spacer" style:height={`${totalHeight}px`}>
    {#each visible as row (row.kind === "header" ? `h-${row.strokes}` : `r-${row.top}`)}
      <div class="row" style:top={`${row.top}px`} style:height={`${row.height}px`}>
        {#if row.kind === "header"}
          <div class="group-head">
            <strong>{row.strokes} 画</strong>
            <span>{row.count.toLocaleString()} 字</span>
          </div>
        {:else if row.kind === "chars"}
          <div class="cells" style={`grid-template-columns: repeat(${columns}, minmax(0, 1fr))`}>
            {#each row.items as entry (entry.ch)}
              <button
                class="cell"
                class:selected={selectedCh === entry.ch}
                onclick={() => onSelect(entry)}
                title={`${entry.ch} ${entry.pinyin || ""}`}
                aria-label={`${entry.ch}，${entry.strokes} 画，${entry.pinyin || "无拼音"}`}
              >
                <span class="ch"><Glyph ch={entry.ch} cp={entry.cp} size={30} /></span>
                <span class="py">{entry.pinyin || "—"}</span>
              </button>
            {/each}
          </div>
        {/if}
      </div>
    {/each}
  </div>
</div>

<style>
  .scroll {
    height: 100%;
    overflow-y: auto;
    overscroll-behavior: contain;
    scrollbar-gutter: stable;
  }

  .spacer {
    position: relative;
  }

  .row {
    position: absolute;
    left: 0;
    right: 0;
  }

  .group-head {
    display: flex;
    align-items: center;
    gap: 10px;
    height: 100%;
    padding: 0 8px;
    color: var(--muted);
    font-size: 12px;
    letter-spacing: 0.04em;
  }

  .group-head strong {
    color: var(--green);
    font-weight: 600;
  }

  .cells {
    display: grid;
    gap: 6px;
    padding: 0 6px 6px;
  }

  .cell {
    position: relative;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 1px;
    height: 64px;
    padding: 0;
    border: 1px solid transparent;
    border-radius: 10px;
    background: transparent;
    color: var(--ink);
    cursor: pointer;
    transition:
      background 120ms ease,
      border-color 120ms ease;
  }

  .cell:hover {
    background: var(--hover);
  }

  .cell.selected {
    background: var(--selected);
    border-color: var(--green);
  }

  .ch {
    display: flex;
    align-items: center;
    justify-content: center;
    height: 36px;
    line-height: 1;
  }

  .py {
    max-width: 100%;
    overflow: hidden;
    color: var(--muted);
    font-size: 10px;
    line-height: 1.2;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

</style>
