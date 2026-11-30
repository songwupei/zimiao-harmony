use tauri::Manager;

/// 打印主窗口。前端在调用前把字帖放进打印区，CSS `@media print` 只留字帖。
#[tauri::command]
pub fn print_main(app: tauri::AppHandle) -> Result<(), String> {
    let window = app
        .get_webview_window("main")
        .ok_or_else(|| "找不到主窗口".to_string())?;
    window.print().map_err(|error| format!("打印失败：{error}"))
}
