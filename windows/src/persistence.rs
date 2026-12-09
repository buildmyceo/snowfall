use crate::models::{AccessoryStyle, HatStyle, ScarfStyle, Snowman, SnowmanStyle};
use crate::settings::{FpsMode, LayerMode, SnowSettings};
use std::fs;
use std::path::Path;

#[derive(Debug, Clone, Default)]
pub struct AppState {
    pub settings: SnowSettings,
    pub snowmen: Vec<Snowman>,
}

/// Simple zero-dependency structured key=value + snowman serialization.
/// Keeps `%APPDATA%\Snowfall\state.dat` clean, readable, and dependency-free.
pub fn serialize_state(state: &AppState) -> String {
    let mut out = String::new();
    let s = &state.settings;
    out.push_str(&format!("is_snowing={}\n", s.is_snowing));
    out.push_str(&format!("layer_mode={}\n", s.layer_mode.as_str()));
    out.push_str(&format!("intensity={:.4}\n", s.intensity));
    out.push_str(&format!("wind_strength={:.4}\n", s.wind_strength));
    out.push_str(&format!("auto_gusts={}\n", s.auto_gusts));
    out.push_str(&format!("accumulate_on_ground={}\n", s.accumulate_on_ground));
    out.push_str(&format!("accumulate_on_windows={}\n", s.accumulate_on_windows));
    out.push_str(&format!("show_icicles={}\n", s.show_icicles));
    out.push_str(&format!("cursor_interaction={}\n", s.cursor_interaction));
    out.push_str(&format!("respect_taskbar={}\n", s.respect_taskbar));
    out.push_str(&format!("bottom_only_in_fullscreen={}\n", s.bottom_only_in_fullscreen));
    out.push_str(&format!("enable_bulldozer={}\n", s.enable_bulldozer));
    out.push_str(&format!("auto_plow_snow={}\n", s.auto_plow_snow));
    out.push_str(&format!("plow_height_limit={:.4}\n", s.plow_height_limit));
    out.push_str(&format!("fps_mode={}\n", s.fps_mode.as_str()));
    out.push_str(&format!("launch_at_startup={}\n", s.launch_at_startup));
    out.push_str(&format!("default_hat={}\n", s.default_hat.as_str()));
    out.push_str(&format!("default_scarf={}\n", s.default_scarf.as_str()));
    out.push_str(&format!("default_accessory={}\n", s.default_accessory.as_str()));

    for sm in &state.snowmen {
        out.push_str(&format!(
            "snowman={:.3},{:.3},{:.3},{:.3},{:.3},{},{},{}\n",
            sm.x,
            sm.y,
            sm.base_radius,
            sm.mid_radius,
            sm.head_radius,
            sm.style.hat.as_str(),
            sm.style.scarf.as_str(),
            sm.style.accessory.as_str()
        ));
    }
    out
}

pub fn deserialize_state(raw: &str) -> AppState {
    let mut state = AppState::default();
    for line in raw.lines() {
        let line = line.trim();
        if line.is_empty() {
            continue;
        }
        let Some((k, v)) = line.split_once('=') else {
            continue;
        };
        match k {
            "is_snowing" => state.settings.is_snowing = v == "true",
            "layer_mode" => state.settings.layer_mode = LayerMode::from_str_lossy(v),
            "intensity" => {
                if let Ok(x) = v.parse::<f64>() {
                    state.settings.intensity = x.clamp(0.05, 1.5);
                }
            }
            "wind_strength" => {
                if let Ok(x) = v.parse::<f64>() {
                    state.settings.wind_strength = x.clamp(-1.0, 1.0);
                }
            }
            "auto_gusts" => state.settings.auto_gusts = v == "true",
            "accumulate_on_ground" => state.settings.accumulate_on_ground = v == "true",
            "accumulate_on_windows" => state.settings.accumulate_on_windows = v == "true",
            "show_icicles" => state.settings.show_icicles = v == "true",
            "cursor_interaction" => state.settings.cursor_interaction = v == "true",
            "respect_taskbar" => state.settings.respect_taskbar = v == "true",
            "bottom_only_in_fullscreen" => state.settings.bottom_only_in_fullscreen = v == "true",
            "enable_bulldozer" => state.settings.enable_bulldozer = v == "true",
            "auto_plow_snow" => state.settings.auto_plow_snow = v == "true",
            "plow_height_limit" => {
                if let Ok(x) = v.parse::<f64>() {
                    state.settings.plow_height_limit = x.clamp(10.0, 64.0);
                }
            }
            "fps_mode" => state.settings.fps_mode = FpsMode::from_str_lossy(v),
            "launch_at_startup" => state.settings.launch_at_startup = v == "true",
            "default_hat" => state.settings.default_hat = HatStyle::from_str_lossy(v),
            "default_scarf" => state.settings.default_scarf = ScarfStyle::from_str_lossy(v),
            "default_accessory" => state.settings.default_accessory = AccessoryStyle::from_str_lossy(v),
            "snowman" => {
                let parts: Vec<&str> = v.split(',').collect();
                if parts.len() == 8 {
                    if let (Ok(x), Ok(y), Ok(br), Ok(mr), Ok(hr)) = (
                        parts[0].parse::<f64>(),
                        parts[1].parse::<f64>(),
                        parts[2].parse::<f64>(),
                        parts[3].parse::<f64>(),
                        parts[4].parse::<f64>(),
                    ) {
                        state.snowmen.push(Snowman::new(
                            x,
                            y,
                            br,
                            mr,
                            hr,
                            SnowmanStyle {
                                hat: HatStyle::from_str_lossy(parts[5]),
                                scarf: ScarfStyle::from_str_lossy(parts[6]),
                                accessory: AccessoryStyle::from_str_lossy(parts[7]),
                            },
                            None,
                            0.0,
                        ));
                    }
                }
            }
            _ => {}
        }
    }
    state
}

pub fn load_from_path(path: &Path) -> AppState {
    match fs::read_to_string(path) {
        Ok(content) => deserialize_state(&content),
        Err(_) => AppState::default(),
    }
}

pub fn save_to_path(path: &Path, state: &AppState) {
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let _ = fs::write(path, serialize_state(state));
}
