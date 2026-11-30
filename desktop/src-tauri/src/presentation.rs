use tauri::{AppHandle, Manager, PhysicalPosition, WebviewUrl, WebviewWindowBuilder};

fn encode_char(value: &str) -> String {
    value
        .as_bytes()
        .iter()
        .map(|byte| format!("%{byte:02X}"))
        .collect()
}

/// 打开独立的演示窗口；有第二块屏时优先投到非主屏。
#[tauri::command]
pub fn open_presentation(app: AppHandle, char: String, tier: u8) -> Result<(), String> {
    if let Some(existing) = app.get_webview_window("present") {
        let _ = existing.close();
    }

    let url = format!(
        "index.html?present=1&char={}&tier={}",
        encode_char(&char),
        tier
    );

    let window = WebviewWindowBuilder::new(&app, "present", WebviewUrl::App(url.into()))
        .title("字苗 · 演示")
        .inner_size(1200.0, 800.0)
        .fullscreen(true)
        .decorations(false)
        .resizable(true)
        .build()
        .map_err(|error| format!("打开演示窗口失败：{error}"))?;

    // Linux/Wayland 下 builder 的 fullscreen 不一定生效，建完再显式设一次。
    let _ = window.set_fullscreen(true);

    if let Ok(monitors) = window.available_monitors() {
        if monitors.len() > 1 {
            let primary = window.primary_monitor().ok().flatten();
            let primary_pos = primary.as_ref().map(|monitor| monitor.position().clone());

            if let Some(target) = monitors.iter().find(|monitor| {
                primary_pos
                    .as_ref()
                    .map_or(true, |pos| pos.x != monitor.position().x || pos.y != monitor.position().y)
            }) {
                let pos = target.position();
                let _ = window.set_fullscreen_on_monitor(PhysicalPosition::new(
                    pos.x as f64,
                    pos.y as f64,
                ));
            }
        }
    }

    Ok(())
}
