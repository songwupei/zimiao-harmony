use serde::{Deserialize, Serialize};
use std::fs;
use std::path::PathBuf;
use tauri::Manager;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Lesson {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub note: String,
    #[serde(default)]
    pub chars: Vec<String>,
    pub created_at: String,
    pub updated_at: String,
}

fn file_path(app: &tauri::AppHandle) -> Result<PathBuf, String> {
    app.path()
        .app_data_dir()
        .map(|dir| dir.join("lessons.json"))
        .map_err(|error| format!("找不到应用数据目录：{error}"))
}

#[tauri::command]
pub fn load_lessons(app: tauri::AppHandle) -> Result<Vec<Lesson>, String> {
    let path = file_path(&app)?;
    if !path.exists() {
        return Ok(Vec::new());
    }

    let text = fs::read_to_string(&path)
        .map_err(|error| format!("读取 {} 失败：{error}", path.display()))?;
    serde_json::from_str(&text).map_err(|error| format!("字表文件损坏：{error}"))
}

#[tauri::command]
pub fn save_lessons(app: tauri::AppHandle, lessons: Vec<Lesson>) -> Result<(), String> {
    let path = file_path(&app)?;
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)
            .map_err(|error| format!("创建 {} 失败：{error}", parent.display()))?;
    }

    let json = serde_json::to_string_pretty(&lessons)
        .map_err(|error| format!("序列化字表失败：{error}"))?;

    if path.exists() {
        let backup = path.with_extension("json.bak");
        let _ = fs::copy(&path, backup);
    }

    let temp = path.with_extension("json.tmp");
    fs::write(&temp, json).map_err(|error| format!("写 {} 失败：{error}", temp.display()))?;
    fs::rename(&temp, &path).map_err(|error| format!("替换 {} 失败：{error}", path.display()))
}
