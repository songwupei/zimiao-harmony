import { invoke } from "@tauri-apps/api/core";
import type { Tier } from "./types";

export type FontKey = "base" | "extA" | "extB";

const FILES: Record<FontKey, string> = {
  base: "fonts/LXGW-base.woff2",
  extA: "fonts/LXGW-extA.woff2",
  extB: "fonts/Plangothic-ExtB.woff2",
};

const FAMILY: Record<FontKey, string> = {
  base: "Zimiao LXGW",
  extA: "Zimiao LXGW ExtA",
  extB: "Zimiao Plangothic ExtB",
};

const CSS_FAMILY: Record<FontKey, string> = {
  base: '"Zimiao LXGW"',
  extA: '"Zimiao LXGW ExtA"',
  extB: '"Zimiao Plangothic ExtB"',
};

const pending = new Map<FontKey, Promise<void>>();

function isTauri(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

function toArrayBuffer(data: ArrayBuffer | ArrayBufferView | number[]): ArrayBuffer {
  if (data instanceof ArrayBuffer) return data;
  if (ArrayBuffer.isView(data)) {
    return data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength) as ArrayBuffer;
  }
  return new Uint8Array(data).buffer;
}

async function readBytes(path: string): Promise<ArrayBuffer> {
  if (isTauri()) {
    const data = await invoke<ArrayBuffer | ArrayBufferView | number[]>(
      "read_resource_bytes",
      { path },
    );
    return toArrayBuffer(data);
  }

  const response = await fetch(`/dev-fonts/${path.replace(/^fonts\//, "")}`);
  if (!response.ok) {
    throw new Error(`读不到字体 ${path}（HTTP ${response.status}）`);
  }
  return response.arrayBuffer();
}

/** 字体只在首次用到时传输/注册；失败会清掉缓存，下次可重试。 */
export function loadFont(key: FontKey): Promise<void> {
  let job = pending.get(key);
  if (!job) {
    job = readBytes(FILES[key])
      .then(async (buffer) => {
        const face = new FontFace(FAMILY[key], buffer);
        await face.load();
        document.fonts.add(face);
      })
      .catch((error) => {
        pending.delete(key);
        throw error;
      });
    pending.set(key, job);
  }
  return job;
}

/** 默认档只带 base；扩展档再加 Ext A；全量档再加 Ext B。 */
export async function ensureFontsForTier(tier: Tier): Promise<void> {
  const keys: FontKey[] = ["base"];
  if (tier >= 2) keys.push("extA");
  if (tier >= 3) keys.push("extB");
  await Promise.all(keys.map((key) => loadFont(key)));
}

/** 按码位选字形字体：Ext A（U+3400–4DBF）和 Ext B（U+20000+）分开。 */
export function fontFamilyFor(cp: number): string {
  if (cp >= 0x3400 && cp <= 0x4dbf) return CSS_FAMILY.extA;
  if (cp >= 0x20000) return CSS_FAMILY.extB;
  return CSS_FAMILY.base;
}
