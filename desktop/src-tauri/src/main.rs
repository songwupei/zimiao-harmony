#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod lessons;
mod presentation;
mod print;
mod resources;

fn main() {
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![
            resources::read_resource,
            resources::read_resource_bytes,
            presentation::open_presentation,
            lessons::load_lessons,
            lessons::save_lessons,
            print::print_main
        ])
        .run(tauri::generate_context!())
        .expect("字苗启动失败");
}