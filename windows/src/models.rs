use std::sync::atomic::{AtomicU64, Ordering};

static NEXT_ID: AtomicU64 = AtomicU64::new(1);

pub fn next_entity_id() -> u64 {
    NEXT_ID.fetch_add(1, Ordering::Relaxed)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HatStyle {
    None,
    TopHat,
    SantaHat,
    Beanie,
    Crown,
    Earmuffs,
}

impl HatStyle {
    pub const ALL: [HatStyle; 6] = [
        HatStyle::None,
        HatStyle::TopHat,
        HatStyle::SantaHat,
        HatStyle::Beanie,
        HatStyle::Crown,
        HatStyle::Earmuffs,
    ];

    pub fn as_str(&self) -> &'static str {
        match self {
            HatStyle::None => "none",
            HatStyle::TopHat => "topHat",
            HatStyle::SantaHat => "santaHat",
            HatStyle::Beanie => "beanie",
            HatStyle::Crown => "crown",
            HatStyle::Earmuffs => "earmuffs",
        }
    }

    pub fn from_str_lossy(s: &str) -> Self {
        match s {
            "none" => HatStyle::None,
            "topHat" => HatStyle::TopHat,
            "santaHat" => HatStyle::SantaHat,
            "beanie" => HatStyle::Beanie,
            "crown" => HatStyle::Crown,
            "earmuffs" => HatStyle::Earmuffs,
            _ => HatStyle::TopHat,
        }
    }

    pub fn display_name(&self) -> &'static str {
        match self {
            HatStyle::None => "No Hat",
            HatStyle::TopHat => "Top Hat",
            HatStyle::SantaHat => "Santa Hat",
            HatStyle::Beanie => "Winter Beanie",
            HatStyle::Crown => "Royal Crown",
            HatStyle::Earmuffs => "Headphones",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScarfStyle {
    None,
    Crimson,
    Glacier,
    Evergreen,
    Gold,
}

impl ScarfStyle {
    pub const ALL: [ScarfStyle; 5] = [
        ScarfStyle::None,
        ScarfStyle::Crimson,
        ScarfStyle::Glacier,
        ScarfStyle::Evergreen,
        ScarfStyle::Gold,
    ];

    pub fn as_str(&self) -> &'static str {
        match self {
            ScarfStyle::None => "none",
            ScarfStyle::Crimson => "crimson",
            ScarfStyle::Glacier => "glacier",
            ScarfStyle::Evergreen => "evergreen",
            ScarfStyle::Gold => "gold",
        }
    }

    pub fn from_str_lossy(s: &str) -> Self {
        match s {
            "none" => ScarfStyle::None,
            "crimson" => ScarfStyle::Crimson,
            "glacier" => ScarfStyle::Glacier,
            "evergreen" => ScarfStyle::Evergreen,
            "gold" => ScarfStyle::Gold,
            _ => ScarfStyle::Crimson,
        }
    }

    pub fn display_name(&self) -> &'static str {
        match self {
            ScarfStyle::None => "None",
            ScarfStyle::Crimson => "Crimson Scarf",
            ScarfStyle::Glacier => "Glacier Blue Scarf",
            ScarfStyle::Evergreen => "Evergreen Scarf",
            ScarfStyle::Gold => "Golden Scarf",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AccessoryStyle {
    Classic,
    Sunglasses,
    Pipe,
    CandyCane,
    Bowtie,
}

impl AccessoryStyle {
    pub const ALL: [AccessoryStyle; 5] = [
        AccessoryStyle::Classic,
        AccessoryStyle::Sunglasses,
        AccessoryStyle::Pipe,
        AccessoryStyle::CandyCane,
        AccessoryStyle::Bowtie,
    ];

    pub fn as_str(&self) -> &'static str {
        match self {
            AccessoryStyle::Classic => "classic",
            AccessoryStyle::Sunglasses => "sunglasses",
            AccessoryStyle::Pipe => "pipe",
            AccessoryStyle::CandyCane => "candyCane",
            AccessoryStyle::Bowtie => "bowtie",
        }
    }

    pub fn from_str_lossy(s: &str) -> Self {
        match s {
            "classic" => AccessoryStyle::Classic,
            "sunglasses" => AccessoryStyle::Sunglasses,
            "pipe" => AccessoryStyle::Pipe,
            "candyCane" => AccessoryStyle::CandyCane,
            "bowtie" => AccessoryStyle::Bowtie,
            _ => AccessoryStyle::Classic,
        }
    }

    pub fn display_name(&self) -> &'static str {
        match self {
            AccessoryStyle::Classic => "Classic Carrot",
            AccessoryStyle::Sunglasses => "Sunglasses",
            AccessoryStyle::Pipe => "Winter Pipe",
            AccessoryStyle::CandyCane => "Candy Cane",
            AccessoryStyle::Bowtie => "Festive Bowtie",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct SnowmanStyle {
    pub hat: HatStyle,
    pub scarf: ScarfStyle,
    pub accessory: AccessoryStyle,
}

impl Default for SnowmanStyle {
    fn default() -> Self {
        Self {
            hat: HatStyle::TopHat,
            scarf: ScarfStyle::Crimson,
            accessory: AccessoryStyle::Classic,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct Pt {
    pub x: f64,
    pub y: f64,
}

impl Pt {
    pub const ZERO: Self = Self { x: 0.0, y: 0.0 };
    pub fn new(x: f64, y: f64) -> Self {
        Self { x, y }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl Rect {
    pub fn new(x: f64, y: f64, width: f64, height: f64) -> Self {
        Self { x, y, width, height }
    }
    pub fn min_x(&self) -> f64 {
        self.x
    }
    pub fn max_x(&self) -> f64 {
        self.x + self.width
    }
    pub fn min_y(&self) -> f64 {
        self.y
    }
    pub fn max_y(&self) -> f64 {
        self.y + self.height
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct Size {
    pub width: f64,
    pub height: f64,
}

impl Size {
    pub fn new(width: f64, height: f64) -> Self {
        Self { width, height }
    }
}

#[derive(Debug, Clone)]
pub struct Snowball {
    pub id: u64,
    pub x: f64,
    pub y: f64,
    pub vx: f64,
    pub vy: f64,
    pub radius: f64,
    pub rotation: f64,
    pub is_being_dragged: bool,
    pub is_thrown: bool,
    pub squash_x: f64,
    pub squash_y: f64,
    pub stacked_children: Vec<f64>,
    pub attached_window_id: Option<u64>,
    pub attached_window_offset_x: f64,
}

impl Snowball {
    pub fn new(x: f64, y: f64, radius: f64) -> Self {
        Self {
            id: next_entity_id(),
            x,
            y,
            vx: 0.0,
            vy: 0.0,
            radius,
            rotation: 0.0,
            is_being_dragged: false,
            is_thrown: false,
            squash_x: 1.0,
            squash_y: 1.0,
            stacked_children: Vec::new(),
            attached_window_id: None,
            attached_window_offset_x: 0.0,
        }
    }

    pub fn top_center_y(&self) -> f64 {
        let mut cy = self.y + self.radius * 0.78;
        for &child_r in &self.stacked_children {
            cy += child_r * 1.48;
        }
        cy
    }

    pub fn tier_count(&self) -> usize {
        1 + self.stacked_children.len()
    }
}

#[derive(Debug, Clone)]
pub struct Snowman {
    pub id: u64,
    pub x: f64,
    pub y: f64, // bottom contact Y
    pub vy: f64,
    pub base_radius: f64,
    pub mid_radius: f64,
    pub head_radius: f64,
    pub style: SnowmanStyle,
    pub attached_window_id: Option<u64>,
    pub attached_window_offset_x: f64,
    pub is_being_dragged: bool,
    pub bounce_phase: f64,
    pub bounce_amplitude: f64,
    pub wave_phase: f64,
    pub wave_boost: f64,
    pub scarf_phase: f64,
    pub blink_timer: f64,
    pub is_blinking: bool,
    pub blush_timer: f64,
    pub look_offset_x: f64,
    pub look_offset_y: f64,
}

impl Snowman {
    pub fn new(
        x: f64,
        y: f64,
        base_radius: f64,
        mid_radius: f64,
        head_radius: f64,
        style: SnowmanStyle,
        attached_window_id: Option<u64>,
        attached_window_offset_x: f64,
    ) -> Self {
        Self {
            id: next_entity_id(),
            x,
            y,
            vy: 0.0,
            base_radius,
            mid_radius,
            head_radius,
            style,
            attached_window_id,
            attached_window_offset_x,
            is_being_dragged: false,
            bounce_phase: 0.0,
            bounce_amplitude: 0.14,
            wave_phase: 0.0,
            wave_boost: 0.45,
            scarf_phase: 0.0,
            blink_timer: 3.5,
            is_blinking: false,
            blush_timer: 0.0,
            look_offset_x: 0.0,
            look_offset_y: 0.0,
        }
    }

    pub fn base_center_y(&self) -> f64 {
        self.y + self.base_radius * 0.88
    }

    pub fn mid_center_y(&self) -> f64 {
        self.base_center_y() + (self.base_radius + self.mid_radius) * 0.74
    }

    pub fn head_center_y(&self) -> f64 {
        self.mid_center_y() + (self.mid_radius + self.head_radius) * 0.76
    }

    pub fn total_height(&self) -> f64 {
        (self.head_center_y() + self.head_radius * 1.45) - self.y
    }

    pub fn hit_test(&self, pt: Pt) -> bool {
        let min_x = self.x - self.base_radius * 1.35;
        let max_x = self.x + self.base_radius * 1.35;
        let min_y = self.y - 6.0;
        let max_y = self.head_center_y() + self.head_radius * 1.65;
        pt.x >= min_x && pt.x <= max_x && pt.y >= min_y && pt.y <= max_y
    }
}

#[derive(Debug, Clone)]
pub struct SnowSplat {
    pub x: f64,
    pub y: f64,
    pub radius: f64,
    pub rotation: f64,
    pub age: f64,
    pub max_age: f64,
    pub attached_window_id: Option<u64>,
    pub window_offset_x: f64,
    pub window_offset_y: f64,
}

#[derive(Debug, Clone)]
pub struct Snowflake {
    pub x: f64,
    pub y: f64,
    pub vx: f64,
    pub vy: f64,
    pub radius: f64,
    pub depth: f64,
    pub flutter_phase: f64,
    pub flutter_speed: f64,
    pub flutter_amp: f64,
    pub rotation: f64,
    pub spin_speed: f64,
    pub opacity: f64,
    pub kind: u8, // 0 = soft puff, 1 = crystal star, 2 = bokeh
}

#[derive(Debug, Clone)]
pub struct BurstParticle {
    pub x: f64,
    pub y: f64,
    pub vx: f64,
    pub vy: f64,
    pub radius: f64,
    pub age: f64,
    pub max_age: f64,
    pub is_sparkle: bool,
    pub gravity_scale: f64,
    pub lands_on_ground: bool,
    pub deposit_amount: f32,
    pub flutter_phase: f64,
    pub flutter_amp: f64,
    pub wind_sensitivity: f64,
    pub spread_on_land: bool,
}

impl BurstParticle {
    pub fn simple(x: f64, y: f64, vx: f64, vy: f64, radius: f64, max_age: f64, is_sparkle: bool, gravity_scale: f64) -> Self {
        Self {
            x,
            y,
            vx,
            vy,
            radius,
            age: 0.0,
            max_age,
            is_sparkle,
            gravity_scale,
            lands_on_ground: false,
            deposit_amount: 0.0,
            flutter_phase: 0.0,
            flutter_amp: 0.0,
            wind_sensitivity: 0.0,
            spread_on_land: false,
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct TrackedWindow {
    pub window_id: u64,
    pub rect: Rect, // screen-local bottom-left Cocoa-style coords
    pub visible_top_spans: Vec<(f64, f64)>,
}

#[derive(Debug, Clone)]
pub struct WindowSnowLedge {
    pub window_id: u64,
    pub frame: Rect,
    pub visible_spans: Vec<(f64, f64)>,
    pub heights: Vec<f32>,
    pub icicle_lengths: Vec<f32>,
    pub step: f64,
    pub missing_frames: i32,
    pub prev_vx: f64,
    pub prev_vy: f64,
    pub shake_energy: f64,
    pub shed_carry: f64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PlowPhase {
    IdleOffscreen,
    DrivingAcross,
}

#[derive(Debug, Clone)]
pub struct SnowBulldozer {
    pub x: f64,
    pub direction: f64,
    pub phase: PlowPhase,
    pub wheel_rotation: f64,
    pub scoop_snow_amount: f64,
    pub beacon_phase: f64,
    pub auto_cooldown: f64,
    pub bob_offset: f64,
    pub pitch_angle: f64,
    pub sprite_width: f64,
    pub sprite_height: f64,
}

impl Default for SnowBulldozer {
    fn default() -> Self {
        Self {
            x: -80.0,
            direction: 1.0,
            phase: PlowPhase::IdleOffscreen,
            wheel_rotation: 0.0,
            scoop_snow_amount: 0.0,
            beacon_phase: 0.0,
            auto_cooldown: 6.0,
            bob_offset: 0.0,
            pitch_angle: 0.0,
            sprite_width: 122.0,
            sprite_height: 122.0,
        }
    }
}

impl SnowBulldozer {
    pub fn is_on_screen(&self) -> bool {
        self.phase != PlowPhase::IdleOffscreen
    }

    pub fn blade_world_x(&self) -> f64 {
        self.x + self.direction * (self.sprite_width * 0.36)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MiniTruckPhase {
    Idle,
    Lowering,
    ClearingWindow,
    HoistingUp,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MiniTruckColor {
    CrimsonRed,
    SunnyYellow,
}

impl MiniTruckColor {
    pub fn next(self) -> Self {
        match self {
            MiniTruckColor::CrimsonRed => MiniTruckColor::SunnyYellow,
            MiniTruckColor::SunnyYellow => MiniTruckColor::CrimsonRed,
        }
    }
}

#[derive(Debug, Clone)]
pub struct MiniRopeTruck {
    pub x: f64,
    pub y: f64,
    pub direction: f64,
    pub phase: MiniTruckPhase,
    pub target_window_id: Option<u64>,
    pub span_min_x: f64,
    pub span_max_x: f64,
    pub wheel_rotation: f64,
    pub scoop_snow_amount: f64,
    pub carried_snow_volume: f64,
    pub beacon_phase: f64,
    pub rope_anchor_x: f64,
    pub color: MiniTruckColor,
    pub auto_cooldown: f64,
    pub bob_offset: f64,
    pub sprite_width: f64,
    pub sprite_height: f64,
}

impl Default for MiniRopeTruck {
    fn default() -> Self {
        Self {
            x: 200.0,
            y: 950.0,
            direction: 1.0,
            phase: MiniTruckPhase::Idle,
            target_window_id: None,
            span_min_x: 0.0,
            span_max_x: 0.0,
            wheel_rotation: 0.0,
            scoop_snow_amount: 0.0,
            carried_snow_volume: 0.0,
            beacon_phase: 0.0,
            rope_anchor_x: 200.0,
            color: MiniTruckColor::CrimsonRed,
            auto_cooldown: 8.0,
            bob_offset: 0.0,
            sprite_width: 68.0,
            sprite_height: 68.0,
        }
    }
}

impl MiniRopeTruck {
    pub fn is_active(&self) -> bool {
        self.phase != MiniTruckPhase::Idle
    }

    pub fn blade_world_x(&self) -> f64 {
        self.x + self.direction * (self.sprite_width * 0.36)
    }
}

#[derive(Debug, Clone)]
pub struct SnapPreview {
    pub target_ball_id: u64,
    pub x: f64,
    pub y: f64,
    pub radius: f64,
}

#[derive(Debug, Clone)]
pub struct ThrowAimPreview {
    pub start: Pt,
    pub current: Pt,
    pub velocity: Pt,
}
