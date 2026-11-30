<script lang="ts">
  import { onMount, tick } from "svelte";
  import type { Manifest } from "../types";
  import type { Theme } from "../theme";

  let {
    theme,
    manifest,
    onchange,
    onclose,
  }: {
    theme: Theme;
    manifest: Manifest | null;
    onchange: (theme: Theme) => void;
    onclose: () => void;
  } = $props();

  const THEMES: { value: Theme; label: string }[] = [
    { value: "system", label: "跟随系统" },
    { value: "light", label: "浅色" },
    { value: "dark", label: "深色" },
  ];

  let dialogEl = $state<HTMLDivElement | null>(null);

  onMount(() => {
    const previous = document.activeElement as HTMLElement | null;
    tick().then(() => dialogEl?.focus());
    return () => {
      if (previous && document.contains(previous)) previous.focus();
    };
  });

  function trapFocus(event: KeyboardEvent) {
    if (event.key !== "Tab" || !dialogEl) return;
    const nodes = [
      ...dialogEl.querySelectorAll<HTMLElement>(
        'button:not([disabled]), [href], input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])',
      ),
    ];
    if (nodes.length === 0) return;
    const first = nodes[0];
    const last = nodes[nodes.length - 1];
    if (event.shiftKey && document.activeElement === first) {
      event.preventDefault();
      last.focus();
    } else if (!event.shiftKey && document.activeElement === last) {
      event.preventDefault();
      first.focus();
    }
  }
</script>

<div
  class="overlay"
  role="presentation"
  onclick={(event) => {
    if (event.target === event.currentTarget) onclose();
  }}
>
  <div
    class="dialog"
    role="dialog"
    aria-modal="true"
    aria-label="设置"
    tabindex="-1"
    bind:this={dialogEl}
    onkeydown={trapFocus}
  >
    <header>
      <h2>设置</h2>
      <button onclick={onclose} aria-label="关闭设置">×</button>
    </header>

    <section>
      <h3>主题</h3>
      <div class="segmented">
        {#each THEMES as item (item.value)}
          <button
            class:active={theme === item.value}
            aria-pressed={theme === item.value}
            onclick={() => onchange(item.value)}
          >{item.label}</button>
        {/each}
      </div>
      <p class="hint">「跟随系统」由 macOS / Linux / Windows 的深浅色决定。</p>
    </section>

    <section>
      <h3>版本</h3>
      <dl>
        <dt>字苗桌面版</dt>
        <dd>{manifest?.appVersion ?? "—"}</dd>
        <dt>数据</dt>
        <dd>{manifest?.dataVersion ?? "—"} · schema {manifest?.schemaVersion ?? "—"}</dd>
        <dt>字库</dt>
        <dd>{manifest?.counts?.tier3?.toLocaleString() ?? "—"} 字可查</dd>
      </dl>
    </section>

    <section>
      <h3>离线</h3>
      <p>
        默认不联网、不申请权限；字库、字义、简繁和字体都在本地。只有你主动
        「检查更新」时才会访问网络（更新通道尚未接入）。
      </p>
    </section>

    <section>
      <h3>许可</h3>
      <p>
        笔画数据 Arphic Public License；字义与 Unihan 数据 LGPL；霞鹜文楷、
        遍黑体 SIL OFL 1.1。全文随包放在数据目录的 <code>licenses/</code>。
      </p>
    </section>
  </div>
</div>

<style>
  .overlay {
    position: fixed;
    inset: 0;
    z-index: 90;
    display: flex;
    align-items: center;
    justify-content: center;
    padding: 24px;
    background: rgb(20 24 21 / 38%);
    backdrop-filter: blur(3px);
  }

  .dialog {
    width: min(520px, 92vw);
    max-height: 84vh;
    overflow-y: auto;
    padding: 20px 22px 22px;
    border: 1px solid var(--line);
    border-radius: 14px;
    background: var(--paper-2);
    color: var(--ink);
    box-shadow: 0 22px 70px rgb(0 0 0 / 22%);
  }

  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding-bottom: 10px;
    border-bottom: 1px solid var(--line);
  }

  header h2 {
    margin: 0;
    font-size: 18px;
    font-weight: 600;
  }

  header button {
    width: 30px;
    height: 30px;
    border: 0;
    border-radius: 50%;
    background: transparent;
    color: var(--muted);
    font-size: 22px;
    line-height: 1;
  }

  header button:hover {
    background: var(--hover);
    color: var(--ink);
  }

  section {
    padding-top: 16px;
  }

  section h3 {
    margin: 0 0 8px;
    color: var(--muted);
    font-size: 11px;
    font-weight: 600;
    letter-spacing: 0.1em;
  }

  .segmented {
    display: inline-flex;
    gap: 2px;
    padding: 3px;
    border: 1px solid var(--line);
    border-radius: 9px;
    background: var(--paper);
  }

  .segmented button {
    height: 28px;
    padding: 0 12px;
    border: 0;
    border-radius: 6px;
    background: transparent;
    color: var(--muted);
    font-size: 12px;
  }

  .segmented button.active {
    background: var(--green-soft);
    color: var(--green);
  }

  .hint,
  section p {
    margin: 8px 0 0;
    color: var(--muted);
    font-size: 12px;
    line-height: 1.75;
  }

  code {
    padding: 1px 4px;
    border-radius: 4px;
    background: var(--hover);
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 11px;
  }

  dl {
    display: grid;
    grid-template-columns: 100px minmax(0, 1fr);
    gap: 5px 12px;
    margin: 0;
    font-size: 12px;
  }

  dt {
    color: var(--muted);
  }

  dd {
    margin: 0;
    color: var(--ink);
  }
</style>
