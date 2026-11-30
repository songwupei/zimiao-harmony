/** Tauri 运行时判定；浏览器预览时走 Vite 中间件。 */
export function isTauri(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}
