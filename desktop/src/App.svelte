<script lang="ts">
  import { onMount } from "svelte";
  import { invoke } from "@tauri-apps/api/core";
  import {
    filterEntries,
    groupByStrokes,
    loadLexicon,
    loadManifest,
    loadTier,
    type GridRow,
  } from "./lib/catalog";
  import type { CharEntry, Filters, Lesson, LexiconEntry, Manifest, Tier } from "./lib/types";
  import { loadLessons, newLesson, saveLessons } from "./lib/lessons";
  import { ensureFontsForTier } from "./lib/fonts";
  import { isTauri } from "./lib/platform";
  import VirtualGrid from "./lib/components/VirtualGrid.svelte";
  import DetailPanel from "./lib/components/DetailPanel.svelte";
  import PrepPanel from "./lib/components/PrepPanel.svelte";
  import RadicalPicker from "./lib/components/RadicalPicker.svelte";
  import Settings from "./lib/components/Settings.svelte";
  import { applyTheme, loadTheme, type Theme } from "./lib/theme";

  const TIERS: { value: Tier; label: string }[] = [
    { value: 1, label: "默认 9,574" },
    { value: 2, label: "扩展 27,506" },
    { value: 3, label: "全量 70,226" },
  ];

  type View = "search" | "prep";

  let tier = $state<Tier>(1);
  let entries = $state<CharEntry[]>([]);
  let loading = $state(true);
  let error = $state("");

  let view = $state<View>("search");
  let theme = $state<Theme>(loadTheme());
  let settingsOpen = $state(false);
  let lessons = $state<Lesson[]>([]);
  let lessonsLoaded = $state(false);
  let activeLessonId = $state<string | null>(null);
  let allEntries = $state<CharEntry[]>([]);
  let allLoading = $state(false);
  let toast = $state("");
  let toastTimer: ReturnType<typeof setTimeout> | null = null;
  let saveChain: Promise<void> = Promise.resolve();

  let query = $state("");
  let levelFilter = $state<number | null>(null);
  let strokeFilter = $state(0);
  let radicalFilter = $state("");
  let onlyStrokes = $state(false);

  let selected = $state<CharEntry | null>(null);
  let lexicon = $state<LexiconEntry | null>(null);
  let manifest = $state<Manifest | null>(null);

  let columns = $state(6);
  let listEl = $state<HTMLElement | null>(null);
  let searchEl = $state<HTMLInputElement | null>(null);

  let filters = $derived.by(
    (): Filters => ({
      level: levelFilter,
      strokes: strokeFilter === 0 ? null : strokeFilter,
      radical: radicalFilter || null,
      onlyStrokes,
    }),
  );

  let radicalOptions = $derived.by(() => {
    const counts = new Map<string, number>();
    const pinyin = new Map<string, string>();
    for (const entry of entries) {
      pinyin.set(entry.ch, entry.pinyinSearch);
      const key = entry.radicalMain || entry.radical;
      if (!key) continue;
      counts.set(key, (counts.get(key) ?? 0) + 1);
    }
    return [...counts.entries()]
      .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0], "zh"))
      .slice(0, 320)
      .map(([ch, count]) => ({ ch, count, pin: pinyin.get(ch) ?? "" }));
  });

  let filtered = $derived(filterEntries(entries, query, filters));
  let groups = $derived(groupByStrokes(filtered));

  // 笔画下拉不能写死 1–48：全量档有 52 画（䨻）和 64 画（𪚥、𠔻）。
  // 按当前字库档统计；切档后选项和字数一起变，搜索/其它筛选不会把选项筛没。
  let strokeOptions = $derived.by(() =>
    groupByStrokes(entries)
      .filter((group) => group.strokes > 0)
      .map((group) => ({ strokes: group.strokes, count: group.items.length })),
  );

  // 切档后原来选中的笔画可能已经不存在（例如 64 画切回默认档），回“全部”。
  $effect(() => {
    if (strokeFilter !== 0 && !strokeOptions.some((item) => item.strokes === strokeFilter)) {
      strokeFilter = 0;
    }
  });

  let rows = $derived.by((): GridRow[] => {
    const out: GridRow[] = [];
    for (const group of groups) {
      out.push({ kind: "header", strokes: group.strokes, count: group.items.length });
      for (let i = 0; i < group.items.length; i += columns) {
        out.push({ kind: "chars", items: group.items.slice(i, i + columns) });
      }
    }
    return out;
  });

  let resetKey = $derived(
    `${tier}|${query}|${levelFilter}|${strokeFilter}|${radicalFilter}|${onlyStrokes}`,
  );

  onMount(() => {
    const params = new URLSearchParams(window.location.search);
    const initial = params.get("q");
    if (initial) query = initial;

    const requestedTier = Number(params.get("tier"));
    if (requestedTier === 1 || requestedTier === 2 || requestedTier === 3) {
      tier = requestedTier;
    }
    if (params.get("view") === "prep") view = "prep";

    loadLessons()
      .then((list) => {
        lessons = list;
        activeLessonId = list[0]?.id ?? null;
        lessonsLoaded = true;
      })
      .catch((reason) => {
        lessonsLoaded = true;
        showToast(`字表载入失败：${reason}`);
      });

    loadManifest()
      .then((value) => (manifest = value))
      .catch(() => {
        /* manifest 缺失不影响查字 */
      });

    const observer = new ResizeObserver(() => {
      const width = listEl?.clientWidth ?? 800;
      columns = Math.max(3, Math.floor((width - 12) / 82));
    });
    if (listEl) observer.observe(listEl);

    const onKey = (event: KeyboardEvent) => {
      const tag = (event.target as HTMLElement | null)?.tagName;
      if (event.key === "Escape" && settingsOpen) {
        settingsOpen = false;
        return;
      }
      if (
        event.key === "/" &&
        view === "search" &&
        tag !== "INPUT" &&
        tag !== "TEXTAREA" &&
        tag !== "SELECT"
      ) {
        event.preventDefault();
        searchEl?.focus();
        searchEl?.select();
      }
      if (event.key === "Escape") {
        if (tag === "INPUT" || tag === "TEXTAREA") {
          (event.target as HTMLElement).blur();
          return;
        }
        query = "";
        selected = null;
        lexicon = null;
      }
      if (
        event.key.toLowerCase() === "p" &&
        tag !== "INPUT" &&
        tag !== "TEXTAREA" &&
        tag !== "SELECT" &&
        selected
      ) {
        event.preventDefault();
        void openPresentation();
      }
    };
    window.addEventListener("keydown", onKey);

    return () => {
      observer.disconnect();
      window.removeEventListener("keydown", onKey);
    };
  });

  $effect(() => {
    applyTheme(theme);
  });

  $effect(() => {
    if (view === "prep") void ensureAllEntries();
  });

  $effect(() => {
    const activeTier = tier;
    ensureFontsForTier(activeTier).catch(() => {
      /* 字体失败就退回系统字体，不阻塞查字 */
    });
  });

  $effect(() => {
    const activeTier = tier;
    let cancelled = false;
    loading = true;
    error = "";
    selected = null;
    lexicon = null;
    radicalFilter = "";

    loadTier(activeTier)
      .then((list) => {
        if (cancelled) return;
        entries = list;
        loading = false;
      })
      .catch((reason) => {
        if (cancelled) return;
        error = String(reason);
        loading = false;
      });

    return () => {
      cancelled = true;
    };
  });

  // 单字精确搜索时直接开详情，省一次点击。
  // 只对“查询词变化”自动打开一次：点字形关系里的繁体/异体时，selected 会变，
  // 但 query 没变，不能把它抢回原来的字（否则笔画数看起来一直不变）。
  let lastAutoQuery = "";
  $effect(() => {
    const q = query.trim();
    if (filtered.length !== 1) {
      lastAutoQuery = "";
      return;
    }
    const only = filtered[0];
    if (q !== only.ch || lastAutoQuery === q) return;
    lastAutoQuery = q;
    if (selected?.ch !== only.ch) void select(only);
  });

  function showToast(message: string) {
    toast = message;
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      toast = "";
      toastTimer = null;
    }, 2200);
  }

  function commitLessons(next: Lesson[]) {
    lessons = next;
    saveChain = saveChain
      .then(() => saveLessons(next))
      .catch((reason) => showToast(`字表保存失败：${reason}`));
    return saveChain;
  }

  function ensureActiveLesson(): Lesson {
    const found = lessons.find((lesson) => lesson.id === activeLessonId) ?? lessons[0];
    if (found) {
      if (!activeLessonId) activeLessonId = found.id;
      return found;
    }
    const created = newLesson("我的字表");
    lessons = [created];
    activeLessonId = created.id;
    void commitLessons(lessons);
    return created;
  }

  async function addToLesson(char: string) {
    if (!lessonsLoaded) {
      showToast("字表还在载入，稍后再试");
      return;
    }
    const lesson = ensureActiveLesson();
    if (lesson.chars.includes(char)) {
      showToast(`「${lesson.name}」里已有 ${char}`);
      return;
    }
    const next = lessons.map((item) =>
      item.id === lesson.id
        ? { ...item, chars: [...item.chars, char], updatedAt: new Date().toISOString() }
        : item,
    );
    await commitLessons(next);
    showToast(`已加入「${lesson.name}」`);
  }

  async function ensureAllEntries() {
    if (allEntries.length || allLoading) return;
    allLoading = true;
    try {
      allEntries = await loadTier(3);
    } catch (reason) {
      showToast(`全量字库载入失败：${reason}`);
    } finally {
      allLoading = false;
    }
  }

  function openChar(char: string) {
    view = "search";
    const found = entries.find((item) => item.ch === char) ?? allEntries.find((item) => item.ch === char);
    if (found) void select(found);
    else query = char;
  }

  async function openPresentation() {
    if (!selected) return;
    if (isTauri()) {
      try {
        await invoke("open_presentation", { char: selected.ch, tier: selected.tier });
      } catch (reason) {
        console.error("打开演示失败", reason);
      }
    } else {
      window.open(
        `/?present=1&char=${encodeURIComponent(selected.ch)}&tier=${selected.tier}`,
        "_blank",
        "noopener",
      );
    }
  }

  function pickChar(char: string) {
    const found = entries.find((item) => item.ch === char);
    if (found) {
      void select(found);
    } else {
      query = char;
    }
  }

  async function select(entry: CharEntry) {
    selected = entry;
    lexicon = null;
    try {
      const map = await loadLexicon();
      if (selected?.ch === entry.ch) lexicon = map.get(entry.ch) ?? null;
    } catch {
      /* 字义载入失败不阻塞查字 */
    }
  }

  function levelName(level: number | null): string {
    if (level === null) return "全部";
    return ["表外", "一级", "二级", "三级"][level] ?? "表外";
  }

  function clearFilters() {
    query = "";
    levelFilter = null;
    strokeFilter = 0;
    radicalFilter = "";
    onlyStrokes = false;
    selected = null;
    lexicon = null;
  }
</script>

<div class="app">
  <header class="topbar">
    <div class="brand">
      <span class="logo">字苗</span>
      <span class="sub">桌面版</span>
    </div>

    <nav class="tabs" aria-label="主视图">
      <button class:active={view === "search"} onclick={() => (view = "search")}>查字</button>
      <button class:active={view === "prep"} onclick={() => (view = "prep")}>备课</button>
    </nav>

    {#if view === "search"}
    <label class="search">
      <span class="search-icon" aria-hidden="true">⌕</span>
      <input
        bind:this={searchEl}
        bind:value={query}
        placeholder="搜字 / 拼音 / 笔画…"
        spellcheck="false"
        autocomplete="off"
      />
      {#if query}
        <button class="clear" onclick={() => (query = "")} aria-label="清空搜索">×</button>
      {/if}
    </label>

    <select
      class="tier"
      value={tier}
      onchange={(event) => (tier = Number(event.currentTarget.value) as Tier)}
      aria-label="字库范围"
    >
      {#each TIERS as item (item.value)}
        <option value={item.value}>{item.label}</option>
      {/each}
    </select>

    <div class="count">{filtered.length.toLocaleString()} 字</div>
    {:else}
      <div class="topbar-note">字表 · 批量加入 · 字帖打印</div>
    {/if}

    <button class="icon-btn" onclick={() => (settingsOpen = true)} aria-label="设置" title="设置">
      ⚙
    </button>
  </header>

  {#if view === "search"}
  <div class="filters">
    <span class="filter-label">规范级别</span>
    <button
      class:active={levelFilter === null}
      aria-pressed={levelFilter === null}
      onclick={() => (levelFilter = null)}>全部</button
    >
    {#each [1, 2, 3, 0] as level}
      <button
        class:active={levelFilter === level}
        aria-pressed={levelFilter === level}
        onclick={() => (levelFilter = level)}
      >
        {levelName(level)}
      </button>
    {/each}

    <span class="sep"></span>

    <span class="filter-label">笔画</span>
    <select
      value={strokeFilter}
      onchange={(event) => (strokeFilter = Number(event.currentTarget.value))}
      aria-label="笔画筛选"
    >
      <option value={0}>全部</option>
      {#each strokeOptions as option (option.strokes)}
        <option value={option.strokes}>{option.strokes} 画 · {option.count.toLocaleString()} 字</option>
      {/each}
    </select>

    <span class="sep"></span>

    <span class="filter-label">部首</span>
    <RadicalPicker
      options={radicalOptions}
      value={radicalFilter}
      onchange={(value) => (radicalFilter = value)}
    />

    <label class="check">
      <input type="checkbox" bind:checked={onlyStrokes} />
      只看可分笔
    </label>

    <span class="hint">按 <kbd>/</kbd> 搜索</span>
  </div>
  {/if}

  {#if view === "search"}
  <main class="content">
    <section class="list-pane" bind:this={listEl}>
      {#if loading}
        <div class="state">载入字库…</div>
      {:else if error}
        <div class="state error">
          字库载入失败：{error}
          <small>先在 desktop 目录跑 <code>npm run data</code>，再用 <code>npm run desktop</code> 启动。</small>
        </div>
      {:else if filtered.length === 0}
        <div class="state">
          <span>没有匹配的字</span>
          <button class="clear-filters" onclick={clearFilters}>清除搜索和筛选</button>
        </div>
      {:else}
        <VirtualGrid
          {rows}
          {columns}
          selectedCh={selected?.ch ?? null}
          {resetKey}
          onSelect={select}
        />
      {/if}
    </section>

    <DetailPanel
      entry={selected}
      {lexicon}
      onPick={pickChar}
      onpresent={openPresentation}
      onaddlesson={addToLesson}
    />
  </main>
  {:else}
    <main class="content prep-content">
      <PrepPanel
        {lessons}
        activeId={activeLessonId}
        entries={allEntries}
        loadingEntries={allLoading}
        onchange={commitLessons}
        onactive={(id) => (activeLessonId = id)}
        onopen={openChar}
      />
    </main>
  {/if}

  <footer class="statusbar">
    <span>字苗 {manifest?.appVersion ?? "—"}</span>
    <span>数据 {manifest?.dataVersion ?? "—"} · schema {manifest?.schemaVersion ?? "—"}</span>
    <span>{entries.length.toLocaleString()} 字 · {lessons.length} 张字表 · 离线</span>
  </footer>

  {#if settingsOpen}
    <Settings
      {theme}
      {manifest}
      onchange={(value) => (theme = value)}
      onclose={() => (settingsOpen = false)}
    />
  {/if}

  {#if toast}<div class="toast">{toast}</div>{/if}
</div>

<style>
  .app {
    display: flex;
    flex-direction: column;
    height: 100vh;
    background: var(--paper);
  }

  .topbar {
    display: flex;
    align-items: center;
    gap: 18px;
    height: 64px;
    padding: 0 20px;
    border-bottom: 1px solid var(--line);
    background: color-mix(in srgb, var(--paper) 88%, transparent);
    backdrop-filter: blur(8px);
  }

  .brand {
    display: flex;
    align-items: baseline;
    gap: 8px;
    flex: none;
  }

  .tabs {
    display: flex;
    gap: 2px;
    padding: 3px;
    border: 1px solid var(--line);
    border-radius: 9px;
    background: var(--paper-2);
  }

  .tabs button {
    height: 26px;
    padding: 0 12px;
    border: 0;
    border-radius: 6px;
    background: transparent;
    color: var(--muted);
    font-size: 12px;
  }

  .tabs button:hover {
    color: var(--ink);
  }

  .tabs button.active {
    background: var(--green-soft);
    color: var(--green);
  }

  .topbar-note {
    flex: 1;
    color: var(--muted);
    font-size: 12px;
  }

  .icon-btn {
    flex: none;
    width: 32px;
    height: 32px;
    border: 1px solid var(--line);
    border-radius: 8px;
    background: var(--paper-2);
    color: var(--muted);
    font-size: 15px;
    line-height: 1;
  }

  .icon-btn:hover {
    background: var(--hover);
    color: var(--ink);
  }

  .logo {
    font-family: var(--font-glyph);
    font-size: 26px;
    letter-spacing: 0.06em;
  }

  .sub {
    color: var(--muted);
    font-size: 11px;
    letter-spacing: 0.08em;
  }

  .search {
    display: flex;
    align-items: center;
    gap: 8px;
    flex: 1;
    max-width: 560px;
    height: 38px;
    padding: 0 12px;
    border: 1px solid var(--line);
    border-radius: 10px;
    background: var(--paper-2);
  }

  .search:focus-within {
    border-color: color-mix(in srgb, var(--green) 55%, var(--line));
    box-shadow: 0 0 0 3px color-mix(in srgb, var(--green) 12%, transparent);
  }

  .search-icon {
    color: var(--muted);
    font-size: 20px;
    line-height: 1;
  }

  .search input {
    flex: 1;
    min-width: 0;
    border: 0;
    outline: 0;
    background: transparent;
    font-size: 14px;
  }

  .clear {
    border: 0;
    background: transparent;
    color: var(--muted);
    font-size: 20px;
    line-height: 1;
  }

  .tier {
    height: 34px;
    padding: 0 8px;
    border: 1px solid var(--line);
    border-radius: 8px;
    background: var(--paper-2);
    font-size: 12px;
  }

  .count {
    min-width: 84px;
    color: var(--muted);
    font-size: 12px;
    text-align: right;
    font-variant-numeric: tabular-nums;
  }

  .filters {
    display: flex;
    align-items: center;
    gap: 8px;
    height: 46px;
    padding: 0 20px;
    border-bottom: 1px solid var(--line);
    overflow-x: auto;
    white-space: nowrap;
  }

  .filter-label {
    color: var(--muted);
    font-size: 11px;
    letter-spacing: 0.08em;
  }

  .filters button,
  .filters select {
    height: 26px;
    padding: 0 10px;
    border: 1px solid transparent;
    border-radius: 999px;
    background: transparent;
    color: var(--muted);
    font-size: 12px;
  }

  .filters button:hover {
    background: var(--hover);
    color: var(--ink);
  }

  .filters button.active {
    border-color: color-mix(in srgb, var(--green) 35%, transparent);
    background: var(--green-soft);
    color: var(--green);
  }

  .filters select {
    border-color: var(--line);
    background: var(--paper-2);
    color: var(--ink);
  }

  .sep {
    width: 1px;
    height: 16px;
    margin: 0 4px;
    background: var(--line);
  }

  .check {
    display: flex;
    align-items: center;
    gap: 5px;
    color: var(--muted);
    font-size: 12px;
  }

  .check input {
    accent-color: var(--green);
  }

  .hint {
    margin-left: auto;
    color: var(--muted);
    font-size: 11px;
  }

  kbd {
    padding: 1px 5px;
    border: 1px solid var(--line);
    border-radius: 4px;
    background: var(--paper-2);
    font-family: var(--font-ui);
    font-size: 10px;
  }

  .content {
    display: grid;
    grid-template-columns: minmax(0, 1fr) 380px;
    flex: 1;
    min-height: 0;
  }

  .content.prep-content {
    display: block;
  }

  .list-pane {
    min-width: 0;
    min-height: 0;
    position: relative;
  }

  .state {
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 8px;
    height: 100%;
    color: var(--muted);
    font-size: 14px;
  }

  .state.error {
    color: var(--vermilion);
    text-align: center;
    line-height: 1.8;
  }

  .state small {
    color: var(--muted);
    font-size: 12px;
  }

  .clear-filters {
    height: 30px;
    padding: 0 14px;
    border: 1px solid var(--line);
    border-radius: 999px;
    background: var(--paper-2);
    color: var(--ink);
    font-size: 12px;
  }

  .clear-filters:hover {
    background: var(--hover);
  }

  .state code {
    padding: 1px 5px;
    border-radius: 4px;
    background: var(--hover);
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 11px;
  }

  .statusbar {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 16px;
    height: 26px;
    padding: 0 20px;
    border-top: 1px solid var(--line);
    color: var(--muted);
    font-size: 10px;
    letter-spacing: 0.04em;
  }

  .toast {
    position: fixed;
    bottom: 44px;
    left: 50%;
    z-index: 80;
    padding: 8px 14px;
    border-radius: 8px;
    background: color-mix(in srgb, var(--ink) 88%, transparent);
    color: var(--paper-2);
    font-size: 12px;
    transform: translateX(-50%);
    pointer-events: none;
  }

  @media (max-width: 1040px) {
    .content {
      grid-template-columns: minmax(0, 1fr) 320px;
    }

    .count {
      display: none;
    }
  }
</style>
