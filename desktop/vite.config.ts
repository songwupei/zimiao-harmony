import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { defineConfig, type Plugin } from "vite";
import { svelte } from "@sveltejs/vite-plugin-svelte";

const host = process.env.TAURI_DEV_HOST;
const ROOT = fileURLToPath(new URL(".", import.meta.url));

/** 浏览器里跑 `npm run dev` 时，用 /dev-data、/dev-fonts 代理 src-tauri/resources。 */
function devAssetsPlugin(): Plugin {
  const roots: Record<string, string> = {
    "/dev-data": resolve(ROOT, "src-tauri/resources/data"),
    "/dev-fonts": resolve(ROOT, "src-tauri/resources/fonts"),
  };

  return {
    name: "zimiao-dev-assets",
    apply: "serve",
    configureServer(server) {
      for (const [prefix, root] of Object.entries(roots)) {
        server.middlewares.use(prefix, async (req, res, next) => {
          const rel = decodeURIComponent((req.url ?? "").split("?")[0]).replace(/^\/+/, "");
          if (!rel || rel.includes("..")) {
            next();
            return;
          }
          try {
            const body = await readFile(resolve(root, rel));
            res.setHeader(
              "Content-Type",
              rel.endsWith(".woff2") ? "font/woff2" : "application/json; charset=utf-8",
            );
            res.end(body);
          } catch {
            next();
          }
        });
      }
    },
  };
}

// Tauri 开发服务器：端口固定，HMR 走 1421（多设备调试时用 TAURI_DEV_HOST）。
export default defineConfig({
  plugins: [svelte(), devAssetsPlugin()],
  clearScreen: false,
  server: {
    port: 1420,
    strictPort: true,
    host: host || false,
    hmr: host
      ? {
          protocol: "ws",
          host,
          port: 1421,
        }
      : undefined,
    watch: {
      ignored: ["**/src-tauri/**"],
    },
  },
  envPrefix: ["VITE_", "TAURI_ENV_*"],
  build: {
    target: "es2020",
    sourcemap: !!process.env.TAURI_ENV_DEBUG,
  },
});
