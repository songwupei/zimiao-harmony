export type Theme = "system" | "light" | "dark";

const KEY = "zimiao.theme";

export function loadTheme(): Theme {
  try {
    const value = localStorage.getItem(KEY);
    return value === "light" || value === "dark" ? value : "system";
  } catch {
    return "system";
  }
}

export function applyTheme(theme: Theme): void {
  const root = document.documentElement;
  if (theme === "system") root.removeAttribute("data-theme");
  else root.dataset.theme = theme;

  try {
    localStorage.setItem(KEY, theme);
  } catch {
    /* 隐私模式/只读环境就不持久化 */
  }
}
