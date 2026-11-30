use std::path::PathBuf;
use tauri::Manager;

const ALLOWED_PREFIXES: [&str; 2] = ["data/", "fonts/"];

fn validate(path: &str) -> Result<(), String> {
    if !ALLOWED_PREFIXES
        .iter()
        .any(|prefix| path.starts_with(prefix))
        || path.contains("..")
    {
        return Err("非法资源路径".to_string());
    }
    Ok(())
}

fn candidates(app: &tauri::AppHandle, path: &str) -> Vec<PathBuf> {
    let mut out: Vec<PathBuf> = Vec::new();

    if let Ok(resource_dir) = app.path().resource_dir() {
        out.push(resource_dir.join(path));
        out.push(resource_dir.join("resources").join(path));
    }

    // 开发时资源不一定被复制到 target/debug；直接从 src-tauri 读。
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    out.push(manifest_dir.join("resources").join(path));
    out.push(manifest_dir.join(path));

    // 开发期没跑 `npm run data` / `npm run fonts` 时的兜底：
    // index/dict/variants 在 rawfile/strokes/，lexicon/licenses 在顶层。
    if let Some(rest) = path.strip_prefix("data/") {
        let raw = manifest_dir.join("../entry/src/main/resources/rawfile");
        out.push(raw.join(rest));
        out.push(raw.join("strokes").join(rest));
    }

    out
}

fn read_bytes(app: &tauri::AppHandle, path: &str) -> Result<Vec<u8>, String> {
    validate(path)?;

    #[cfg(debug_assertions)]
    eprintln!("[resource] {path}");

    for candidate in candidates(app, path) {
        if candidate.is_file() {
            return std::fs::read(&candidate)
                .map_err(|error| format!("读取 {} 失败：{error}", candidate.display()));
        }
    }

    Err(format!(
        "找不到资源 {path}；先在 desktop 目录跑 `npm run data`（字体再跑 `npm run fonts`）"
    ))
}

/// 文本资源（JSON / 许可）。
#[tauri::command]
pub fn read_resource(app: tauri::AppHandle, path: String) -> Result<String, String> {
    let bytes = read_bytes(&app, &path)?;
    String::from_utf8(bytes).map_err(|error| format!("{path} 不是 UTF-8：{error}"))
}

/// 二进制资源（WOFF2 字体）。`Response::new(Vec<u8>)` 走 raw 分支，前端拿 ArrayBuffer。
#[tauri::command]
pub fn read_resource_bytes(
    app: tauri::AppHandle,
    path: String,
) -> Result<tauri::ipc::Response, String> {
    Ok(tauri::ipc::Response::new(read_bytes(&app, &path)?))
}
