<script lang="ts">
  import Glyph from "./Glyph.svelte";

  type Option = { ch: string; count: number; pin: string };

  let {
    options,
    value,
    onchange,
  }: {
    options: Option[];
    value: string;
    onchange: (value: string) => void;
  } = $props();

  let open = $state(false);
  let query = $state("");
  let pos = $state({ left: 0, top: 0, width: 0 });
  let rootEl = $state<HTMLDivElement | null>(null);
  let triggerEl = $state<HTMLButtonElement | null>(null);
  let searchEl = $state<HTMLInputElement | null>(null);

  const current = $derived(options.find((item) => item.ch === value) ?? null);

  const filtered = $derived.by(() => {
    const q = query.trim().toLowerCase();
    if (!q) return options;
    return options.filter(
      (item) => item.ch === q || (item.pin && item.pin.includes(q)),
    );
  });

  function place() {
    if (!triggerEl) return;
    const rect = triggerEl.getBoundingClientRect();
    const width = Math.min(520, window.innerWidth - 24);
    const left = Math.max(12, Math.min(rect.left, window.innerWidth - width - 12));
    const height = 384;
    const below = rect.bottom + 8;
    const top =
      below + height > window.innerHeight - 12
        ? Math.max(12, rect.top - height - 8)
        : below;
    pos = { left, top, width };
  }

  function close() {
    if (!open) return;
    open = false;
    triggerEl?.focus();
  }

  function toggle() {
    if (open) {
      close();
      return;
    }
    query = "";
    place();
    open = true;
    requestAnimationFrame(() => searchEl?.focus());
  }

  function pick(ch: string) {
    onchange(ch);
    close();
  }

  function onKey(event: KeyboardEvent) {
    if (event.key === "Escape" && open) {
      event.preventDefault();
      event.stopPropagation();
      close();
    }
  }

  function onPointerDown(event: PointerEvent) {
    if (!open) return;
    const target = event.target as Node;
    if (rootEl?.contains(target)) return;
    close();
  }

  function onResize() {
    if (open) close();
  }

  $effect(() => {
    if (!open) return;
    window.addEventListener("keydown", onKey, true);
    window.addEventListener("pointerdown", onPointerDown, true);
    window.addEventListener("resize", onResize);
    return () => {
      window.removeEventListener("keydown", onKey, true);
      window.removeEventListener("pointerdown", onPointerDown, true);
      window.removeEventListener("resize", onResize);
    };
  });
</script>

<div class="picker" bind:this={rootEl}>
  <button
    class="trigger"
    class:has-value={current !== null}
    bind:this={triggerEl}
    onclick={toggle}
    aria-haspopup="dialog"
    aria-expanded={open}
    title="按部首筛选"
  >
    {#if current}
      <span class="current">
        <Glyph ch={current.ch} cp={current.ch.codePointAt(0) ?? 0} size={14} />
        {current.count}
      </span>
    {:else}
      <span class="current">全部</span>
    {/if}
    <span class="caret" aria-hidden="true">▾</span>
  </button>

  {#if open}
    <div
      class="panel"
      role="dialog"
      aria-label="选择部首"
      style={`left:${pos.left}px; top:${pos.top}px; width:${pos.width}px`}
    >
      <div class="search-row">
        <input
          bind:this={searchEl}
          bind:value={query}
          placeholder="搜部首或拼音，如 氵 / shui"
          spellcheck="false"
          autocomplete="off"
          onkeydown={(event) => {
            if (event.key === "Enter" && filtered.length > 0) pick(filtered[0].ch);
          }}
        />
        <span class="hits">{filtered.length} 个部首</span>
      </div>

      <div class="chips">
        <button class="chip all" class:active={!value} onclick={() => pick("")}
          >全部</button
        >
        {#each filtered as item (item.ch)}
          <button
            class="chip"
            class:active={value === item.ch}
            onclick={() => pick(item.ch)}
            title={`${item.ch} · ${item.count} 字`}
          >
            <Glyph ch={item.ch} cp={item.ch.codePointAt(0) ?? 0} size={22} />
            <small>{item.count}</small>
          </button>
        {/each}
      </div>

      {#if filtered.length === 0}
        <p class="none">没有匹配的部首</p>
      {/if}
    </div>
  {/if}
</div>

<style>
  .picker {
    position: relative;
    display: inline-flex;
  }

  .trigger {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    height: 26px;
    padding: 0 10px;
    border: 1px solid var(--line);
    border-radius: 999px;
    background: var(--paper-2);
    color: var(--ink);
    font-size: 12px;
    white-space: nowrap;
  }

  .trigger:hover {
    background: var(--hover);
  }

  .trigger.has-value {
    border-color: color-mix(in srgb, var(--green) 35%, transparent);
    background: var(--green-soft);
    color: var(--green);
  }

  .current {
    display: inline-flex;
    align-items: center;
    gap: 3px;
    font-variant-numeric: tabular-nums;
  }

  .caret {
    color: var(--muted);
    font-size: 10px;
  }

  .panel {
    position: fixed;
    z-index: 60;
    display: flex;
    flex-direction: column;
    max-height: 384px;
    padding: 10px;
    border: 1px solid var(--line);
    border-radius: 12px;
    background: var(--paper-2);
    box-shadow: 0 18px 48px rgb(0 0 0 / 16%);
    white-space: normal;
  }

  .search-row {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 2px 2px 5px;
  }

  .search-row input {
    flex: 1;
    min-width: 0;
    height: 32px;
    padding: 0 10px;
    border: 1px solid var(--line);
    border-radius: 8px;
    background: var(--paper);
    color: var(--ink);
    font-size: 13px;
  }

  .search-row input:focus {
    outline: none;
    border-color: color-mix(in srgb, var(--green) 55%, var(--line));
    box-shadow: 0 0 0 3px color-mix(in srgb, var(--green) 12%, transparent);
  }

  .hits {
    flex: none;
    color: var(--muted);
    font-size: 11px;
    font-variant-numeric: tabular-nums;
  }

  .chips {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(46px, 1fr));
    gap: 4px;
    padding: 6px 2px 2px;
    overflow-y: auto;
  }

  .chip {
    position: relative;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 1px;
    height: 46px;
    border: 1px solid transparent;
    border-radius: 8px;
    background: transparent;
    color: var(--ink);
  }

  .chip small {
    color: var(--muted);
    font-size: 9px;
    line-height: 1;
    font-variant-numeric: tabular-nums;
  }

  .chip:hover {
    background: var(--hover);
  }

  .chip.active {
    border-color: color-mix(in srgb, var(--green) 35%, transparent);
    background: var(--green-soft);
    color: var(--green);
  }

  .chip.active small {
    color: inherit;
  }

  .chip.all {
    color: var(--muted);
    font-size: 12px;
  }

  .chip.all.active {
    color: var(--green);
  }

  .none {
    margin: 8px 2px 2px;
    color: var(--muted);
    font-size: 12px;
    text-align: center;
  }
</style>
