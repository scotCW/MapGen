mod data;
mod migrations;
mod presets;
mod projects;
mod storage;

use std::sync::Arc;
use tauri_plugin_sql::{Migration, MigrationKind};

/// The app's own pages: `tauri://localhost` (macOS, Linux),
/// `http(s)://tauri.localhost` (Windows), and the Vite dev server in debug builds.
fn is_app_url(url: &tauri::Url) -> bool {
    match (url.scheme(), url.host_str()) {
        ("tauri", Some("localhost")) => true,
        ("http" | "https", Some("tauri.localhost")) => true,
        ("http", Some("localhost")) => cfg!(debug_assertions) && url.port() == Some(1420),
        _ => false,
    }
}

pub fn run() {
    let migrations = vec![Migration {
        version: 1,
        description: "initial_schema",
        // LF-normalised so the checksum sqlx stores doesn't depend on how git
        // checked the file out (see migrations.rs).
        sql: migrations::initial_sql(),
        kind: MigrationKind::Up,
    }];

    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(
            tauri_plugin_sql::Builder::default()
                .add_migrations("sqlite:catalog.db", migrations)
                .build(),
        )
        .manage(Arc::new(data::DownloadState::default()))
        .setup(|app| {
            storage::init_directories(app.handle())
                .map_err(|e| format!("Storage init failed: {e}"))?;
            // Before the frontend opens catalog.db (which runs migrations).
            migrations::repair_catalog(app.handle());

            // The main window is declared in tauri.conf.json with
            // "create": false and built here, so it can refuse to navigate
            // anywhere but the app's own pages: a remote page loaded into it
            // would otherwise get the app's IPC commands.
            let config = app
                .config()
                .app
                .windows
                .iter()
                .find(|w| w.label == "main")
                .cloned()
                .ok_or("no \"main\" window in tauri.conf.json")?;
            tauri::WebviewWindowBuilder::from_config(app.handle(), &config)?
                .on_navigation(is_app_url)
                .build()?;
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            storage::get_data_dir,
            storage::get_settings,
            storage::set_setting,
            projects::list_projects,
            projects::create_project,
            projects::fork_project,
            projects::rename_project,
            projects::delete_project,
            projects::get_project,
            projects::save_format_settings,
            projects::save_layer_settings,
            projects::save_area_settings,
            projects::save_map_elements,
            projects::save_state_selection,
            projects::save_notes,
            projects::save_export,
            projects::get_export_history,
            projects::reveal_in_finder,
            projects::save_snapshot,
            projects::list_snapshots,
            projects::restore_snapshot,
            projects::delete_snapshot,
            projects::export_huntmap,
            projects::import_huntmap,
            presets::save_preset,
            presets::list_presets,
            presets::apply_preset,
            presets::delete_preset,
            storage::write_app_log,
            storage::read_app_log,
            data::list_downloaded_layers,
            data::start_download,
            data::get_download_progress,
            data::cancel_download,
            data::delete_layer_data,
            data::read_layer_data,
            data::get_data_disk_usage,
        ])
        .run(tauri::generate_context!())
        .expect("error while running Hunting Map Generator");
}

#[cfg(test)]
mod tests {
    use super::is_app_url;

    #[test]
    fn only_the_apps_own_pages_may_load() {
        let ok = |s: &str| is_app_url(&s.parse().unwrap());
        assert!(ok("tauri://localhost/index.html"));
        assert!(ok("http://tauri.localhost/"));
        assert!(!ok("https://example.com/"));
        assert!(!ok("https://tauri.localhost.evil.com/"));
        assert!(!ok("file:///etc/passwd"));
        assert!(!ok("data:text/html,hi"));
    }
}
