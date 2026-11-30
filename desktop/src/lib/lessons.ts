import { invoke } from "@tauri-apps/api/core";
import { isTauri } from "./platform";
import type { Lesson } from "./types";

const LOCAL_KEY = "zimiao.lessons";

export function newLesson(name = "我的字表"): Lesson {
  const now = new Date().toISOString();
  const id =
    typeof crypto !== "undefined" && "randomUUID" in crypto
      ? crypto.randomUUID()
      : `lesson-${Date.now()}`;
  return { id, name, note: "", chars: [], createdAt: now, updatedAt: now };
}

export async function loadLessons(): Promise<Lesson[]> {
  if (isTauri()) {
    return invoke<Lesson[]>("load_lessons");
  }

  const raw = localStorage.getItem(LOCAL_KEY);
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw) as Lesson[];
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

export async function saveLessons(lessons: Lesson[]): Promise<void> {
  if (isTauri()) {
    await invoke("save_lessons", { lessons });
    return;
  }
  localStorage.setItem(LOCAL_KEY, JSON.stringify(lessons));
}

export async function printWorksheet(): Promise<void> {
  if (isTauri()) {
    await invoke("print_main");
    return;
  }
  window.print();
}
