<script lang="ts">
  import { onMount } from "svelte";
  import { fontFamilyFor } from "../fonts";
  import { newLesson, printWorksheet } from "../lessons";
  import type { CharEntry, Lesson } from "../types";
  import Glyph from "./Glyph.svelte";

  let {
    lessons,
    activeId,
    entries,
    loadingEntries,
    onchange,
    onactive,
    onopen,
  }: {
    lessons: Lesson[];
    activeId: string | null;
    entries: CharEntry[];
    loadingEntries: boolean;
    onchange: (lessons: Lesson[]) => void;
    onactive: (id: string) => void;
    onopen: (char: string) => void;
  } = $props();

  type GridType = "tian" | "mi" | "blank";

  let batchText = $state("");
  let batchInfo = $state("");
  let worksheetOpen = $state(false);
  let cols = $state(4);
  let rows = $state(8);
  let gridType = $state<GridType>("tian");
  let trace = $state(true);
  let showPinyin = $state(true);
  let showTitle = $state(true);
  let printError = $state("");

  let charMap = $derived(new Map(entries.map((entry) => [entry.ch, entry])));
  let active = $derived(lessons.find((lesson) => lesson.id === activeId) ?? lessons[0] ?? null);

  let pages = $derived.by(() => {
    const chars = active?.chars ?? [];
    const perPage = Math.max(1, cols * rows);
    const count = Math.max(1, Math.ceil(chars.length / perPage));
    return Array.from({ length: count }, (_, page) =>
      Array.from({ length: perPage }, (_, index) => chars[page * perPage + index] ?? null),
    );
  });

  let cellSize = $derived(
    Math.max(
      16,
      Math.min(40, (186 - (cols - 1) * 3) / cols, (252 - (rows - 1) * 3) / rows),
    ),
  );

  function now() {
    return new Date().toISOString();
  }

  function update(patch: Partial<Lesson>) {
    if (!active) return;
    onchange(
      lessons.map((lesson) =>
        lesson.id === active.id ? { ...lesson, ...patch, updatedAt: now() } : lesson,
      ),
    );
  }

  function createLesson() {
    const lesson = newLesson(`字表 ${lessons.length + 1}`);
    onchange([...lessons, lesson]);
    onactive(lesson.id);
  }

  function deleteLesson() {
    if (!active) return;
    if (!confirm(`删除「${active.name}」？`)) return;
    const next = lessons.filter((lesson) => lesson.id !== active.id);
    onchange(next);
    onactive(next[0]?.id ?? "");
  }

  function addChars(chars: string[]) {
    if (!active || chars.length === 0) return;
    const merged = [...active.chars];
    for (const char of chars) {
      if (!merged.includes(char)) merged.push(char);
    }
    update({ chars: merged });
  }

  function removeChar(char: string) {
    if (!active) return;
    update({ chars: active.chars.filter((item) => item !== char) });
  }

  function moveChar(index: number, delta: number) {
    if (!active) return;
    const next = [...active.chars];
    const target = index + delta;
    if (target < 0 || target >= next.length) return;
    [next[index], next[target]] = [next[target], next[index]];
    update({ chars: next });
  }

  function addBatch() {
    if (!active || loadingEntries) return;
    const raw = batchText.trim();
    if (!raw) return;

    const unique = [...new Set([...raw].filter((char) => /\p{Script=Han}/u.test(char)))];
    const known = unique.filter((char) => charMap.has(char));
    const unknown = unique.length - known.length;
    const before = active.chars.length;
    const added = known.filter((char) => !active.chars.includes(char)).length;

    addChars(known);

    batchText = "";
    batchInfo = `解析 ${unique.length} 字，加入 ${added} 个${unknown ? `，${unknown} 个未收录/未识别` : ""}（原 ${before} 字）`;
  }

  function familyOf(char: string | null): string {
    return fontFamilyFor(char?.codePointAt(0) ?? 0);
  }

  async function doPrint() {
    printError = "";
    try {
      await printWorksheet();
    } catch (reason) {
      printError = String(reason);
    }
  }

  function clamp(value: number, min: number, max: number): number {
    return Math.min(max, Math.max(min, Math.round(value) || min));
  }

  onMount(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape" && worksheetOpen) {
        worksheetOpen = false;
        event.stopPropagation();
      }
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  });
</script>

<div class="prep">
  <aside class="side">
    <div class="side-head">
      <h2>字表</h2>
      <button onclick={createLesson}>+ 新建</button>
    </div>

    {#if lessons.length === 0}
      <p class="side-empty">还没有字表</p>
    {/if}

    <div class="lesson-list">
      {#each lessons as lesson (lesson.id)}
        <button
          class:active={lesson.id === active?.id}
          onclick={() => onactive(lesson.id)}
          title={lesson.note || lesson.name}
        >
          <span>{lesson.name}</span>
          <small>{lesson.chars.length} 字</small>
        </button>
      {/each}
    </div>
  </aside>

  <section class="work">
    {#if active}
      <header class="work-head">
        <input
          class="name"
          value={active.name}
          onchange={(event) => update({ name: event.currentTarget.value.trim() || "未命名字表" })}
          aria-label="字表名称"
        />
        <div class="actions">
          <button onclick={() => (worksheetOpen = true)} disabled={active.chars.length === 0}>
            生成字帖
          </button>
          <button class="danger" onclick={deleteLesson}>删除</button>
        </div>
      </header>

      <textarea
        class="note"
        placeholder="备注（年级、课次、教学重点…）"
        value={active.note}
        onchange={(event) => update({ note: event.currentTarget.value })}
      ></textarea>

      <div class="work-meta">
        {active.chars.length} 字 · 更新 {new Date(active.updatedAt).toLocaleString("zh-CN", {
          month: "2-digit",
          day: "2-digit",
          hour: "2-digit",
          minute: "2-digit",
        })}
        {#if loadingEntries}<span class="loading">· 正在载入全量字库…</span>{/if}
      </div>

      <div class="chars">
        {#each active.chars as char, index (char)}
          <div class="char">
            <button class="char-main" onclick={() => onopen(char)} title="在查字页打开">
              <Glyph ch={char} cp={char.codePointAt(0) ?? 0} size={34} />
              <span>{charMap.get(char)?.pinyin ?? ""}</span>
            </button>
            <div class="char-actions">
              <button onclick={() => moveChar(index, -1)} disabled={index === 0} title="前移">←</button>
              <button
                onclick={() => moveChar(index, 1)}
                disabled={index === active.chars.length - 1}
                title="后移"
              >→</button>
              <button onclick={() => removeChar(char)} title="移出字表">×</button>
            </div>
          </div>
        {/each}

        {#if active.chars.length === 0}
          <p class="empty">
            还没有字。从查字页点「加入备课」，或在下面批量粘贴一段文字。
          </p>
        {/if}
      </div>

      <div class="batch">
        <h3>批量加入</h3>
        <textarea
          bind:value={batchText}
          placeholder="粘贴课文、词表或一段文字，自动取其中的汉字（去重、只收 70,226 字库内的字）…"
        ></textarea>
        <div class="batch-row">
          <button onclick={addBatch} disabled={!batchText.trim() || loadingEntries}>解析并加入</button>
          <span>{batchInfo}</span>
        </div>
      </div>

      {#if worksheetOpen}
        <div class="modal" role="dialog" aria-modal="true" aria-label="字帖预览">
          <div class="modal-bar">
            <strong>{active.name} · 字帖</strong>

            <label>
              格型
              <select bind:value={gridType}>
                <option value="tian">田字格</option>
                <option value="mi">米字格</option>
                <option value="blank">空白</option>
              </select>
            </label>

            <label>
              列
              <input
                type="number"
                min="2"
                max="6"
                value={cols}
                onchange={(event) => (cols = clamp(Number(event.currentTarget.value), 2, 6))}
              />
            </label>
            <label>
              行
              <input
                type="number"
                min="4"
                max="12"
                value={rows}
                onchange={(event) => (rows = clamp(Number(event.currentTarget.value), 4, 12))}
              />
            </label>

            <label><input type="checkbox" bind:checked={trace} /> 描红</label>
            <label><input type="checkbox" bind:checked={showPinyin} /> 拼音</label>
            <label><input type="checkbox" bind:checked={showTitle} /> 页眉</label>

            <button class="print" onclick={doPrint}>打印 / 存 PDF</button>
            <button onclick={() => (worksheetOpen = false)}>关闭</button>
          </div>

          {#if printError}<p class="print-error">{printError}</p>{/if}

          <div class="preview">
            <div class="print-area">
              {#each pages as page, pageIndex}
                <section class="sheet" style={`--cell:${cellSize}mm`}>
                  {#if showTitle}
                    <header class="sheet-head">
                      <h1>{active.name}</h1>
                      <span>姓名：________　日期：________</span>
                    </header>
                  {/if}

                  <div class="grid" style={`grid-template-columns: repeat(${cols}, var(--cell));`}>
                    {#each page as char}
                      <div class="cell {gridType}">
                        {#if char}
                          {#if trace}
                            <span class="trace" style={`font-family:${familyOf(char)}`}>{char}</span>
                          {/if}
                          {#if showPinyin}
                            <span class="py">{charMap.get(char)?.pinyin ?? ""}</span>
                          {/if}
                        {/if}
                      </div>
                    {/each}
                  </div>

                  <footer class="sheet-foot">
                    {pageIndex + 1} / {pages.length}
                  </footer>
                </section>
              {/each}
            </div>
          </div>
        </div>
      {/if}
    {:else}
      <div class="empty-work">
        <div class="empty-mark" aria-hidden="true"><Glyph ch="字" cp={0x5b57} size={64} /></div>
        <h2>还没有字表</h2>
        <p>新建一个字表开始备课，或先去查字页把字逐个「加入备课」。</p>
        <button class="empty-cta" onclick={createLesson}>新建字表</button>
      </div>
    {/if}
  </section>
</div>

<style>
  .prep {
    display: grid;
    grid-template-columns: 260px minmax(0, 1fr);
    height: 100%;
    min-height: 0;
  }

  .side {
    display: flex;
    flex-direction: column;
    min-height: 0;
    padding: 16px 12px;
    border-right: 1px solid var(--line);
    background: var(--paper-2);
  }

  .side-head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 0 6px 10px;
  }

  .side-head h2 {
    margin: 0;
    font-size: 13px;
    font-weight: 600;
    letter-spacing: 0.08em;
    color: var(--muted);
  }

  .side-head button {
    height: 28px;
    padding: 0 9px;
    border: 1px solid var(--line);
    border-radius: 7px;
    background: var(--paper);
    color: var(--ink);
    font-size: 11px;
  }

  .side-empty {
    margin: 12px 6px;
    color: var(--muted);
    font-size: 12px;
    line-height: 1.7;
  }

  .lesson-list {
    display: flex;
    flex-direction: column;
    gap: 3px;
    overflow-y: auto;
  }

  .lesson-list button {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    width: 100%;
    padding: 9px 10px;
    border: 1px solid transparent;
    border-radius: 8px;
    background: transparent;
    color: var(--ink);
    font-size: 13px;
    text-align: left;
  }

  .lesson-list button:hover {
    background: var(--hover);
  }

  .lesson-list button.active {
    border-color: color-mix(in srgb, var(--green) 30%, transparent);
    background: var(--green-soft);
    color: var(--green);
  }

  .lesson-list small {
    color: var(--muted);
    font-size: 10px;
    white-space: nowrap;
  }

  .work {
    min-width: 0;
    min-height: 0;
    padding: 22px 26px 30px;
    overflow-y: auto;
  }

  .work-head {
    display: flex;
    align-items: center;
    gap: 12px;
  }

  .name {
    flex: 1;
    min-width: 0;
    padding: 4px 0;
    border: 0;
    border-bottom: 1px solid transparent;
    background: transparent;
    color: var(--ink);
    font-size: 24px;
    font-weight: 600;
  }

  .name:focus {
    outline: 0;
    border-bottom-color: var(--green);
  }

  .actions {
    display: flex;
    gap: 8px;
  }

  .actions button,
  .batch-row button {
    height: 32px;
    padding: 0 12px;
    border: 1px solid var(--line);
    border-radius: 7px;
    background: var(--paper-2);
    color: var(--ink);
    font-size: 12px;
  }

  .actions button:not(:disabled):hover,
  .batch-row button:not(:disabled):hover {
    background: var(--hover);
  }

  .actions button:disabled,
  .batch-row button:disabled {
    opacity: 0.4;
  }

  .actions .danger {
    color: var(--vermilion);
  }

  .note {
    width: 100%;
    min-height: 46px;
    margin-top: 12px;
    padding: 8px 10px;
    border: 1px solid var(--line);
    border-radius: 8px;
    background: var(--paper);
    color: var(--ink);
    font-size: 12px;
    line-height: 1.6;
    resize: vertical;
  }

  .work-meta {
    margin: 8px 0 16px;
    color: var(--muted);
    font-size: 11px;
  }

  .loading {
    margin-left: 6px;
    color: var(--vermilion);
  }

  .chars {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    min-height: 70px;
  }

  .char {
    position: relative;
    width: 62px;
    border: 1px solid var(--line);
    border-radius: 9px;
    background: var(--paper-2);
  }

  .char-main {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 3px;
    width: 100%;
    padding: 7px 0 5px;
    border: 0;
    background: transparent;
    color: var(--ink);
  }

  .char-main span {
    max-width: 56px;
    overflow: hidden;
    color: var(--muted);
    font-size: 9px;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .char-actions {
    display: flex;
    border-top: 1px solid var(--line);
  }

  .char-actions button {
    flex: 1;
    height: 20px;
    border: 0;
    border-right: 1px solid var(--line);
    background: transparent;
    color: var(--muted);
    font-size: 10px;
    line-height: 1;
  }

  .char-actions button:last-child {
    border-right: 0;
  }

  .char-actions button:not(:disabled):hover {
    background: var(--hover);
    color: var(--ink);
  }

  .char-actions button:disabled {
    opacity: 0.25;
  }

  .empty {
    width: 100%;
    margin: 20px 0;
    color: var(--muted);
    font-size: 13px;
    line-height: 1.8;
    text-align: center;
  }

  .batch {
    margin-top: 26px;
    padding-top: 18px;
    border-top: 1px solid var(--line);
  }

  .batch h3 {
    margin: 0 0 8px;
    color: var(--muted);
    font-size: 11px;
    font-weight: 600;
    letter-spacing: 0.1em;
  }

  .batch textarea {
    width: 100%;
    min-height: 92px;
    padding: 10px;
    border: 1px solid var(--line);
    border-radius: 8px;
    background: var(--paper);
    color: var(--ink);
    font-size: 12px;
    line-height: 1.7;
    resize: vertical;
  }

  .batch-row {
    display: flex;
    align-items: center;
    gap: 12px;
    margin-top: 8px;
  }

  .batch-row span {
    color: var(--muted);
    font-size: 11px;
  }

  .empty-work {
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 6px;
    height: 100%;
    padding: 32px;
    color: var(--muted);
    text-align: center;
  }

  .empty-mark {
    display: grid;
    place-items: center;
    width: 108px;
    height: 108px;
    margin-bottom: 10px;
    border: 1px dashed var(--line);
    border-radius: 18px;
    background: var(--paper-2);
    color: color-mix(in srgb, var(--ink) 24%, transparent);
  }

  .empty-work h2 {
    margin: 0;
    color: var(--ink);
    font-size: 17px;
    font-weight: 600;
    letter-spacing: 0.02em;
  }

  .empty-work p {
    max-width: 34ch;
    margin: 0;
    font-size: 13px;
    line-height: 1.8;
  }

  .empty-cta {
    height: 34px;
    margin-top: 14px;
    padding: 0 20px;
    border: 0;
    border-radius: 8px;
    background: var(--green);
    color: var(--paper-2);
    font-size: 13px;
  }

  .empty-cta:hover {
    background: color-mix(in srgb, var(--green) 86%, #000);
  }

  .modal {
    position: fixed;
    inset: 0;
    z-index: 50;
    display: flex;
    flex-direction: column;
    background: #e8e5da;
  }

  .modal-bar {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 12px;
    padding: 10px 16px;
    border-bottom: 1px solid #c9c4b5;
    background: #f7f5ee;
    color: #222824;
    font-size: 12px;
  }

  .modal-bar strong {
    margin-right: auto;
    font-size: 13px;
  }

  .modal-bar label {
    display: flex;
    align-items: center;
    gap: 5px;
    color: #5e635b;
    white-space: nowrap;
  }

  .modal-bar select,
  .modal-bar input[type="number"] {
    height: 26px;
    padding: 0 6px;
    border: 1px solid #cfc9b8;
    border-radius: 6px;
    background: #fffdf7;
    color: #222824;
    font-size: 12px;
  }

  .modal-bar input[type="number"] {
    width: 48px;
  }

  .modal-bar input[type="checkbox"] {
    accent-color: #2f6f4e;
  }

  .modal-bar button {
    height: 30px;
    padding: 0 10px;
    border: 1px solid #cfc9b8;
    border-radius: 7px;
    background: #fffdf7;
    color: #222824;
    font-size: 12px;
  }

  .modal-bar button.print {
    border-color: #2f6f4e;
    background: #2f6f4e;
    color: #fff;
  }

  .print-error {
    margin: 8px 16px 0;
    padding: 8px 10px;
    border-radius: 7px;
    background: #f7e3de;
    color: #8b2f20;
    font-size: 12px;
  }

  .preview {
    flex: 1;
    padding: 24px;
    overflow: auto;
    zoom: 0.58;
  }

  .print-area {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 18px;
  }

  .sheet {
    display: flex;
    flex-direction: column;
    width: 210mm;
    height: 297mm;
    padding: 12mm;
    overflow: hidden;
    background: #fff;
    color: #222824;
    box-sizing: border-box;
    box-shadow: 0 3px 14px rgb(0 0 0 / 12%);
  }

  .sheet-head {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: 12px;
    padding-bottom: 5mm;
  }

  .sheet-head h1 {
    margin: 0;
    font-family: var(--font-glyph);
    font-size: 18pt;
    font-weight: 500;
  }

  .sheet-head span {
    color: #6f746b;
    font-size: 9pt;
  }

  .grid {
    display: grid;
    gap: 3mm;
    justify-content: center;
    margin-top: 2mm;
  }

  .cell {
    position: relative;
    width: var(--cell);
    height: var(--cell);
    overflow: hidden;
    border: 0.25mm solid #b9b3a2;
    background-color: #fff;
    box-sizing: border-box;
  }

  .cell.tian::before,
  .cell.mi::before,
  .cell.tian::after,
  .cell.mi::after {
    position: absolute;
    content: "";
    pointer-events: none;
  }

  .cell.tian::before,
  .cell.mi::before {
    top: 0;
    bottom: 0;
    left: 50%;
    border-left: 0.2mm dashed #d8d2c2;
  }

  .cell.tian::after,
  .cell.mi::after {
    top: 50%;
    right: 0;
    left: 0;
    border-top: 0.2mm dashed #d8d2c2;
  }

  .cell.mi {
    background-image:
      linear-gradient(
        to bottom right,
        transparent calc(50% - 0.1mm),
        #d8d2c2 calc(50% - 0.1mm),
        #d8d2c2 calc(50% + 0.1mm),
        transparent calc(50% + 0.1mm)
      ),
      linear-gradient(
        to top right,
        transparent calc(50% - 0.1mm),
        #d8d2c2 calc(50% - 0.1mm),
        #d8d2c2 calc(50% + 0.1mm),
        transparent calc(50% + 0.1mm)
      );
  }

  .trace {
    position: absolute;
    top: 50%;
    left: 50%;
    color: #cec9bb;
    font-size: calc(var(--cell) * 0.78);
    line-height: 1;
    transform: translate(-50%, -50%);
  }

  .py {
    position: absolute;
    right: 1mm;
    bottom: 0.8mm;
    left: 1mm;
    overflow: hidden;
    color: #8a8578;
    font-size: 2.2mm;
    line-height: 1;
    text-align: center;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .sheet-foot {
    margin-top: auto;
    padding-top: 4mm;
    color: #8a8578;
    font-size: 2.4mm;
    text-align: center;
  }

  @page {
    size: A4;
    margin: 0;
  }

  @media print {
    :global(html),
    :global(body) {
      height: auto;
      overflow: visible;
      background: #fff;
    }

    :global(.app) {
      display: block;
      height: auto;
      overflow: visible;
    }

    :global(body *) {
      visibility: hidden;
    }

    .print-area,
    .print-area * {
      visibility: visible;
    }

    .print-area {
      position: absolute;
      top: 0;
      left: 0;
      display: block;
    }

    .preview {
      padding: 0;
      overflow: visible;
      zoom: 1;
    }

    .sheet {
      margin: 0;
      box-shadow: none;
      page-break-after: always;
      break-after: page;
    }

    .sheet:last-child {
      page-break-after: auto;
      break-after: auto;
    }
  }

  @media (max-width: 980px) {
    .prep {
      grid-template-columns: 210px minmax(0, 1fr);
    }

    .work {
      padding: 18px 16px 24px;
    }
  }
</style>
