use crate::models::{AccessoryStyle, HatStyle, ScarfStyle};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LayerMode {
    OverWindows,
    BehindWindows,
}

impl LayerMode {
    pub fn as_str(self) -> &'static str {
        match self {
            LayerMode::OverWindows => "over",
            LayerMode::BehindWindows => "behind",
        }
    }

    pub fn from_str_lossy(s: &str) -> Self {
        match s {
            "behind" => LayerMode::BehindWindows,
            _ => LayerMode::OverWindows,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FpsMode {
    Eco30,
    Smooth60,
    ProMotion120,
}

impl FpsMode {
    pub fn fps(self) -> u32 {
        match self {
            FpsMode::Eco30 => 30,
            FpsMode::Smooth60 => 60,
            FpsMode::ProMotion120 => 120,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            FpsMode::Eco30 => "eco30",
            FpsMode::Smooth60 => "smooth60",
            FpsMode::ProMotion120 => "proMotion120",
        }
    }

    pub fn from_str_lossy(s: &str) -> Self {
        match s {
            "eco30" => FpsMode::Eco30,
            "proMotion120" => FpsMode::ProMotion120,
            _ => FpsMode::Smooth60,
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct SnowSettings {
    pub is_snowing: bool,
    pub layer_mode: LayerMode,
    pub intensity: f64,
    pub wind_strength: f64,
    pub auto_gusts: bool,
    pub accumulate_on_ground: bool,
    pub accumulate_on_windows: bool,
    pub show_icicles: bool,
    pub cursor_interaction: bool,
    pub respect_taskbar: bool,
    pub bottom_only_in_fullscreen: bool,
    pub enable_bulldozer: bool,
    pub auto_plow_snow: bool,
    pub plow_height_limit: f64,
    pub fps_mode: FpsMode,
    pub launch_at_startup: bool,
    pub default_hat: HatStyle,
    pub default_scarf: ScarfStyle,
    pub default_accessory: AccessoryStyle,
}

impl Default for SnowSettings {
    fn default() -> Self {
        Self {
            is_snowing: true,
            layer_mode: LayerMode::OverWindows,
            intensity: 0.85,
            wind_strength: 0.18,
            auto_gusts: true,
            accumulate_on_ground: true,
            accumulate_on_windows: true,
            show_icicles: true,
            cursor_interaction: true,
            respect_taskbar: true,
            bottom_only_in_fullscreen: true,
            enable_bulldozer: true,
            auto_plow_snow: true,
            plow_height_limit: 34.0,
            fps_mode: FpsMode::Smooth60,
            launch_at_startup: false,
            default_hat: HatStyle::TopHat,
            default_scarf: ScarfStyle::Crimson,
            default_accessory: AccessoryStyle::Classic,
        }
    }
}
