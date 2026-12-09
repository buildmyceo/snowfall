use crate::models::*;
use crate::settings::{LayerMode, SnowSettings};
use std::collections::{HashMap, HashSet};
use std::f64::consts::PI;

struct Rng {
    state: u64,
}

impl Rng {
    fn new(seed: u64) -> Self {
        Self { state: seed | 1 }
    }

    fn next_u64(&mut self) -> u64 {
        let mut x = self.state;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.state = x;
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }

    fn f64_01(&mut self) -> f64 {
        ((self.next_u64() >> 11) as f64) / ((1u64 << 53) as f64)
    }

    fn range(&mut self, lo: f64, hi: f64) -> f64 {
        lo + (hi - lo) * self.f64_01()
    }

    fn int_range(&mut self, lo: i32, hi: i32) -> i32 {
        if hi <= lo {
            return lo;
        }
        let span = (hi - lo + 1) as u64;
        lo + (self.next_u64() % span) as i32
    }

    fn chance(&mut self, one_in: u64) -> bool {
        self.next_u64() % one_in == 0
    }
}

pub struct SnowSimulation {
    pub screen_size: Size,
    pub ground_base_y: f64,
    pub ground_step: f64,
    pub max_ground_height: f64,
    pub max_ledge_height: f64,
    pub break_impact_speed: f64,

    pub ground_heights: Vec<f32>,
    pub snowflakes: Vec<Snowflake>,
    pub window_ledges: HashMap<u64, WindowSnowLedge>,
    pub ordered_window_ids: Vec<u64>,
    pub snowballs: Vec<Snowball>,
    pub snowmen: Vec<Snowman>,
    pub splats: Vec<SnowSplat>,
    pub burst_particles: Vec<BurstParticle>,

    pub snap_preview: Option<SnapPreview>,
    pub throw_aim: Option<ThrowAimPreview>,

    pub is_screen_fullscreen: bool,
    pub falling_snow_alpha: f64,
    pub has_snow_plow: bool,
    pub bulldozer: SnowBulldozer,
    pub mini_truck: MiniRopeTruck,

    pub current_cursor_point: Option<Pt>,
    prev_cursor_point: Option<Pt>,
    cursor_velocity: Pt,

    elapsed_time: f64,
    gust_offset: f64,
    gust_target: f64,
    gust_timer: f64,

    dragged_snowman_id: Option<u64>,
    dragged_snowball_id: Option<u64>,
    drag_offset: Pt,
    last_drag_point: Pt,
    last_drag_velocity: Pt,
    snowmen_dirty: bool,

    rng: Rng,
}

impl SnowSimulation {
    pub fn new(screen_size: Size, ground_base_y: f64, initial_snowmen: Vec<Snowman>, has_snow_plow: bool) -> Self {
        let mut sim = Self {
            screen_size,
            ground_base_y,
            ground_step: 4.0,
            max_ground_height: 68.0,
            max_ledge_height: 32.0,
            break_impact_speed: 400.0,
            ground_heights: Vec::new(),
            snowflakes: Vec::new(),
            window_ledges: HashMap::new(),
            ordered_window_ids: Vec::new(),
            snowballs: Vec::new(),
            snowmen: initial_snowmen,
            splats: Vec::new(),
            burst_particles: Vec::new(),
            snap_preview: None,
            throw_aim: None,
            is_screen_fullscreen: false,
            falling_snow_alpha: 1.0,
            has_snow_plow,
            bulldozer: SnowBulldozer::default(),
            mini_truck: MiniRopeTruck::default(),
            current_cursor_point: None,
            prev_cursor_point: None,
            cursor_velocity: Pt::ZERO,
            elapsed_time: 0.0,
            gust_offset: 0.0,
            gust_target: 0.0,
            gust_timer: 3.0,
            dragged_snowman_id: None,
            dragged_snowball_id: None,
            drag_offset: Pt::ZERO,
            last_drag_point: Pt::ZERO,
            last_drag_velocity: Pt::ZERO,
            snowmen_dirty: false,
            rng: Rng::new(0x5E0F_A11C_CAFE_BEEF),
        };
        sim.rebuild_ground_grid(true);
        sim.seed_initial_snowflakes(260);
        sim
    }

    pub fn is_dragging(&self) -> bool {
        self.dragged_snowman_id.is_some() || self.dragged_snowball_id.is_some()
    }

    pub fn take_snowmen_dirty(&mut self) -> bool {
        let was = self.snowmen_dirty;
        self.snowmen_dirty = false;
        was
    }

    pub fn is_quiet_fullscreen(&self, settings: &SnowSettings) -> bool {
        self.is_screen_fullscreen && settings.bottom_only_in_fullscreen
    }

    pub fn update_screen_geometry(&mut self, size: Size, ground_base_y: f64) {
        let old_count = self.ground_heights.len();
        self.screen_size = size;
        self.ground_base_y = ground_base_y;
        let target_count = ((size.width / self.ground_step).ceil() as usize + 1).max(2);
        if target_count != old_count {
            let mut next = vec![0.0f32; target_count];
            for i in 0..old_count.min(target_count) {
                next[i] = self.ground_heights[i];
            }
            self.ground_heights = next;
        }
        for sm in &mut self.snowmen {
            sm.x = sm.x.clamp(30.0, (size.width - 30.0).max(30.0));
            if sm.attached_window_id.is_none() {
                sm.y = sm.y.max(ground_base_y);
            }
        }
    }

    fn rebuild_ground_grid(&mut self, seed_starter: bool) {
        let count = ((self.screen_size.width / self.ground_step).ceil() as usize + 1).max(2);
        self.ground_heights = vec![0.0f32; count];
        if seed_starter {
            for i in 0..count {
                let t = i as f64 / (count.saturating_sub(1)).max(1) as f64;
                let h = 20.0 + (t * PI * 5.0).sin() * 4.5 + (t * PI * 11.0).cos() * 2.2;
                self.ground_heights[i] = h.max(10.0) as f32;
            }
        }
    }

    fn seed_initial_snowflakes(&mut self, count: usize) {
        self.snowflakes.clear();
        self.snowflakes.reserve(count);
        for _ in 0..count {
            let f = self.make_snowflake(false);
            self.snowflakes.push(f);
        }
    }

    fn make_snowflake(&mut self, spawn_at_top: bool) -> Snowflake {
        let depth = self.rng.f64_01().powf(1.25);
        let is_bokeh = depth > 0.88 && self.rng.chance(3);
        let is_crystal = !is_bokeh && self.rng.chance(3);
        let base_radius = if is_bokeh {
            self.rng.range(4.2, 6.8)
        } else {
            1.4 + depth * 3.1
        };
        let x = self.rng.range(-20.0, self.screen_size.width + 20.0);
        let y = if spawn_at_top {
            self.screen_size.height + self.rng.range(6.0, 60.0)
        } else {
            self.rng.range(self.ground_base_y + 10.0, (self.screen_size.height - 2.0).max(20.0))
        };
        Snowflake {
            x,
            y,
            vx: self.rng.range(-8.0, 8.0),
            vy: -(28.0 + depth * 64.0),
            radius: base_radius,
            depth,
            flutter_phase: self.rng.range(0.0, PI * 2.0),
            flutter_speed: self.rng.range(1.2, 3.1),
            flutter_amp: 10.0 + (1.0 - depth) * 14.0,
            rotation: self.rng.range(0.0, PI * 2.0),
            spin_speed: self.rng.range(-1.6, 1.6),
            opacity: if is_bokeh {
                self.rng.range(0.28, 0.52)
            } else {
                0.45 + depth * 0.52
            },
            kind: if is_crystal { 1 } else if is_bokeh { 2 } else { 0 },
        }
    }

    // MARK: - Window Ledges & Shake Shedding

    pub fn sync_tracked_windows(
        &mut self,
        tracked: &[TrackedWindow],
        allow_accumulation: bool,
        poll_dt: f64,
        is_fresh_poll: bool,
    ) {
        if !allow_accumulation {
            if !self.window_ledges.is_empty() {
                let ledges: Vec<WindowSnowLedge> = self.window_ledges.values().cloned().collect();
                for ledge in ledges {
                    self.shed_ledge_snow(&ledge, 0.75);
                }
                self.window_ledges.clear();
                self.ordered_window_ids.clear();
                self.detach_all_window_entities();
            }
            return;
        }

        let safe_poll_dt = poll_dt.clamp(0.006, 0.12);
        let incoming_ids: HashSet<u64> = tracked.iter().map(|w| w.window_id).collect();
        self.ordered_window_ids = tracked.iter().map(|w| w.window_id).collect();

        for win in tracked {
            if let Some(mut existing) = self.window_ledges.remove(&win.window_id) {
                if is_fresh_poll {
                    let dx = win.rect.min_x() - existing.frame.min_x();
                    let dy = win.rect.max_y() - existing.frame.max_y();
                    let vx = dx / safe_poll_dt;
                    let vy = dy / safe_poll_dt;
                    let speed = vx.hypot(vy);
                    let moved = dx.abs() > 0.25 || dy.abs() > 0.25;

                    let reversed_x = (vx * existing.prev_vx) < -9000.0;
                    let reversed_y = (vy * existing.prev_vy) < -9000.0;
                    let reversal_boost = if reversed_x || reversed_y { 0.70 } else { 0.0 };
                    let speed_signal = ((speed - 150.0) / 420.0).max(0.0);
                    let impulse = (speed_signal + reversal_boost).min(1.5);

                    if impulse > existing.shake_energy {
                        existing.shake_energy += (impulse - existing.shake_energy) * (safe_poll_dt * 22.0).min(1.0);
                    } else {
                        existing.shake_energy *= (1.0 - safe_poll_dt * 4.5).max(0.0);
                    }
                    existing.prev_vx = vx;
                    existing.prev_vy = vy;

                    if existing.shake_energy > 0.06 {
                        self.apply_window_shake(&mut existing, win.rect, &win.visible_top_spans, vx, vy, safe_poll_dt);
                    }
                    if moved {
                        self.translate_window_attachments(win.window_id, win.rect);
                    }
                }

                let target_count = ((win.rect.width / existing.step).ceil() as usize + 1).max(2);
                if target_count != existing.heights.len() {
                    let mut next_h = vec![0.0f32; target_count];
                    let mut next_i = vec![0.0f32; target_count];
                    for i in 0..existing.heights.len().min(target_count) {
                        next_h[i] = existing.heights[i];
                        next_i[i] = existing.icicle_lengths[i];
                    }
                    existing.heights = next_h;
                    existing.icicle_lengths = next_i;
                }

                existing.frame = win.rect;
                existing.visible_spans = win.visible_top_spans.clone();
                existing.missing_frames = 0;
                self.window_ledges.insert(win.window_id, existing);
            } else {
                let step = 6.0;
                let count = ((win.rect.width / step).ceil() as usize + 1).max(2);
                let mut icicles = vec![0.0f32; count];
                for (i, val) in icicles.iter_mut().enumerate() {
                    let wave = (i as f64 * 0.72).sin() + (i as f64 * 1.41).cos();
                    if wave > 0.45 {
                        *val = self.rng.range(0.35, 1.0) as f32;
                    }
                }
                self.window_ledges.insert(
                    win.window_id,
                    WindowSnowLedge {
                        window_id: win.window_id,
                        frame: win.rect,
                        visible_spans: win.visible_top_spans.clone(),
                        heights: vec![0.0f32; count],
                        icicle_lengths: icicles,
                        step,
                        missing_frames: 0,
                        prev_vx: 0.0,
                        prev_vy: 0.0,
                        shake_energy: 0.0,
                        shed_carry: 0.0,
                    },
                );
            }
        }

        let missing_ids: Vec<u64> = self
            .window_ledges
            .keys()
            .filter(|id| !incoming_ids.contains(id))
            .copied()
            .collect();

        for id in missing_ids {
            if let Some(mut ledge) = self.window_ledges.remove(&id) {
                ledge.missing_frames += 1;
                if ledge.missing_frames >= 2 {
                    self.shed_ledge_snow(&ledge, 1.0);
                    self.detach_window_entities(id);
                } else {
                    self.window_ledges.insert(id, ledge);
                }
            }
        }
    }

    fn apply_window_shake(
        &mut self,
        ledge: &mut WindowSnowLedge,
        new_frame: Rect,
        visible_spans: &[(f64, f64)],
        vx: f64,
        vy: f64,
        poll_dt: f64,
    ) {
        if ledge.heights.len() >= 3 {
            let mut sloshed = ledge.heights.clone();
            let k = 0.12f32;
            for i in 1..(ledge.heights.len() - 1) {
                let avg = (ledge.heights[i - 1] + ledge.heights[i + 1]) * 0.5;
                sloshed[i] = ledge.heights[i] + (avg - ledge.heights[i]) * k;
            }
            ledge.heights = sloshed;
        }

        let shed_rate = ((ledge.shake_energy * poll_dt * 2.35) as f32).min(0.28);
        let mut samples: Vec<(f64, f64)> = Vec::new();
        let mut total_drop: f32 = 0.0;

        for i in 0..ledge.heights.len() {
            if ledge.heights[i] <= 0.35 {
                continue;
            }
            let wx = new_frame.min_x() + (i as f64) * ledge.step;
            if !visible_spans.iter().any(|&(a, b)| wx >= a && wx <= b) {
                continue;
            }
            let cur = ledge.heights[i];
            let drop = cur * shed_rate;
            ledge.heights[i] = (cur - drop).max(0.0);
            if drop > 0.01 {
                total_drop += drop;
                samples.push((wx, new_frame.max_y() + ledge.heights[i] as f64 + 1.0));
            }
        }

        for sm in &mut self.snowmen {
            if sm.attached_window_id == Some(ledge.window_id) && !sm.is_being_dragged {
                sm.bounce_amplitude = sm.bounce_amplitude.max((ledge.shake_energy * 0.14).min(0.18));
                sm.wave_boost = sm.wave_boost.max((ledge.shake_energy * 0.55).min(0.75));
            }
        }

        if total_drop <= 0.01 || samples.is_empty() {
            return;
        }

        ledge.shed_carry += total_drop as f64;
        let threshold = 0.85;
        let spawn_count = ((ledge.shed_carry / threshold).floor() as usize).min(22);
        if spawn_count == 0 {
            return;
        }
        ledge.shed_carry -= (spawn_count as f64) * threshold;

        let throw_vx = (vx * 0.30).clamp(-240.0, 240.0);
        let throw_vy = (vy * 0.18).clamp(-45.0, 80.0);
        let amount_per_flake = ((total_drop * 0.38) / spawn_count as f32).min(1.8);

        for k in 0..spawn_count {
            let max_jitter = (samples.len() / spawn_count.max(1)).max(0) as i32;
            let idx = (((k * samples.len()) / spawn_count) + self.rng.int_range(0, max_jitter) as usize)
                .min(samples.len() - 1);
            let (sx, sy) = samples[idx];
            self.burst_particles.push(BurstParticle {
                x: sx + self.rng.range(-10.0, 10.0),
                y: sy + self.rng.range(-2.0, 6.0),
                vx: throw_vx + self.rng.range(-165.0, 165.0),
                vy: throw_vy + self.rng.range(-25.0, 90.0),
                radius: self.rng.range(1.9, 4.6),
                age: 0.0,
                max_age: 8.0,
                is_sparkle: false,
                gravity_scale: self.rng.range(0.45, 1.05),
                lands_on_ground: true,
                deposit_amount: amount_per_flake,
                flutter_phase: self.rng.range(0.0, PI * 2.0),
                flutter_amp: self.rng.range(20.0, 48.0),
                wind_sensitivity: self.rng.range(0.25, 0.75),
                spread_on_land: true,
            });
        }
    }

    fn translate_window_attachments(&mut self, window_id: u64, new_frame: Rect) {
        for sm in &mut self.snowmen {
            if sm.attached_window_id == Some(window_id) && !sm.is_being_dragged {
                let offset = sm.attached_window_offset_x.clamp(18.0, (new_frame.width - 18.0).max(18.0));
                sm.attached_window_offset_x = offset;
                sm.x = new_frame.min_x() + offset;
                sm.y = new_frame.max_y();
            }
        }
        for sb in &mut self.snowballs {
            if sb.attached_window_id == Some(window_id) && !sb.is_being_dragged && !sb.is_thrown {
                sb.x = new_frame.min_x() + sb.attached_window_offset_x;
                sb.y = new_frame.max_y() + sb.radius * 0.85;
            }
        }
        for sp in &mut self.splats {
            if sp.attached_window_id == Some(window_id) {
                sp.x = new_frame.min_x() + sp.window_offset_x;
                sp.y = new_frame.max_y() + sp.window_offset_y;
            }
        }
    }

    fn detach_all_window_entities(&mut self) {
        for sm in &mut self.snowmen {
            sm.attached_window_id = None;
        }
        for sb in &mut self.snowballs {
            sb.attached_window_id = None;
        }
        for sp in &mut self.splats {
            sp.attached_window_id = None;
        }
    }

    fn detach_window_entities(&mut self, window_id: u64) {
        for sm in &mut self.snowmen {
            if sm.attached_window_id == Some(window_id) {
                sm.attached_window_id = None;
            }
        }
        for sb in &mut self.snowballs {
            if sb.attached_window_id == Some(window_id) {
                sb.attached_window_id = None;
            }
        }
        for sp in &mut self.splats {
            if sp.attached_window_id == Some(window_id) {
                sp.attached_window_id = None;
            }
        }
    }

    fn shed_ledge_snow(&mut self, ledge: &WindowSnowLedge, burst_scale: f64) {
        let mut i = 0;
        while i < ledge.heights.len() {
            let h = ledge.heights[i] as f64;
            if h > 1.0 {
                let wx = ledge.frame.min_x() + (i as f64) * ledge.step;
                let wy = ledge.frame.max_y() + h * 0.5;
                let count = ((h / 4.5) * burst_scale).max(1.0) as usize;
                let per_flake = ((h * 0.35 * burst_scale) as f32) / count.max(1) as f32;
                for _ in 0..count {
                    self.burst_particles.push(BurstParticle {
                        x: wx + self.rng.range(-8.0, 8.0),
                        y: wy + self.rng.range(-2.0, 5.0),
                        vx: self.rng.range(-115.0, 115.0),
                        vy: self.rng.range(-35.0, 55.0),
                        radius: self.rng.range(2.0, 4.4),
                        age: 0.0,
                        max_age: 8.0,
                        is_sparkle: false,
                        gravity_scale: self.rng.range(0.48, 0.95),
                        lands_on_ground: true,
                        deposit_amount: per_flake,
                        flutter_phase: self.rng.range(0.0, PI * 2.0),
                        flutter_amp: self.rng.range(18.0, 42.0),
                        wind_sensitivity: self.rng.range(0.25, 0.70),
                        spread_on_land: true,
                    });
                }
            }
            i += 2;
        }
    }

    // MARK: - Step Simulation

    pub fn step(&mut self, raw_dt: f64, settings: &SnowSettings) {
        let dt = raw_dt.clamp(0.001, 0.05);
        self.elapsed_time += dt;

        if let (Some(cur), Some(prev)) = (self.current_cursor_point, self.prev_cursor_point) {
            self.cursor_velocity = Pt::new((cur.x - prev.x) / dt, (cur.y - prev.y) / dt);
        } else {
            self.cursor_velocity = Pt::ZERO;
        }
        self.prev_cursor_point = self.current_cursor_point;

        if settings.auto_gusts {
            self.gust_timer -= dt;
            if self.gust_timer <= 0.0 {
                self.gust_timer = self.rng.range(3.5, 9.0);
                self.gust_target = self.rng.range(-0.45, 0.55);
            }
            self.gust_offset += (self.gust_target - self.gust_offset) * (dt * 0.65).min(1.0);
        } else {
            self.gust_offset += (0.0 - self.gust_offset) * (dt * 1.5).min(1.0);
        }
        let effective_wind = (settings.wind_strength + self.gust_offset) * 140.0;
        let quiet_fullscreen = self.is_quiet_fullscreen(settings);

        if quiet_fullscreen {
            self.falling_snow_alpha = (self.falling_snow_alpha - dt * 3.5).max(0.0);
        } else {
            self.falling_snow_alpha = (self.falling_snow_alpha + dt * 2.8).min(1.0);
        }

        let should_spawn = settings.is_snowing && !quiet_fullscreen;
        let target_count = if should_spawn {
            (430.0 * settings.intensity) as usize
        } else {
            0
        };

        if self.snowflakes.len() < target_count {
            let spawn_per_frame = (target_count - self.snowflakes.len()).min(10);
            for _ in 0..spawn_per_frame {
                let f = self.make_snowflake(true);
                self.snowflakes.push(f);
            }
        } else if quiet_fullscreen && self.falling_snow_alpha <= 0.01 && !self.snowflakes.is_empty() {
            self.snowflakes.clear();
        } else if should_spawn && self.snowflakes.len() > target_count + 25 {
            let trim = (self.snowflakes.len() - target_count).min(8);
            self.snowflakes.truncate(self.snowflakes.len() - trim);
        }

        self.update_snowflakes(dt, effective_wind, settings, should_spawn);
        self.update_terrain(dt, settings);
        self.update_bulldozer(dt, settings);
        self.update_mini_truck(dt, settings);
        self.update_snowballs(dt, effective_wind, settings);
        self.update_snowmen(dt, effective_wind, settings);
        self.update_particles_and_splats(dt, effective_wind, settings);
    }

    // MARK: - Red Snowplow Truck

    pub fn trigger_bulldozer_plow(&mut self) {
        if !self.has_snow_plow {
            return;
        }
        if self.bulldozer.phase == PlowPhase::IdleOffscreen {
            self.bulldozer.x = -self.bulldozer.sprite_width * 0.65;
            self.bulldozer.direction = 1.0;
            self.bulldozer.phase = PlowPhase::DrivingAcross;
            self.bulldozer.scoop_snow_amount = 0.0;
        }
    }

    fn update_bulldozer(&mut self, dt: f64, settings: &SnowSettings) {
        if !self.has_snow_plow {
            return;
        }
        if !settings.enable_bulldozer {
            self.bulldozer.phase = PlowPhase::IdleOffscreen;
            self.bulldozer.scoop_snow_amount = 0.0;
            return;
        }

        self.bulldozer.beacon_phase += dt * 7.5;
        let start_x = -self.bulldozer.sprite_width * 0.65;
        let exit_x = self.screen_size.width + self.bulldozer.sprite_width * 0.75;

        match self.bulldozer.phase {
            PlowPhase::IdleOffscreen => {
                self.bulldozer.x = start_x;
                self.bulldozer.direction = 1.0;
                self.bulldozer.scoop_snow_amount = 0.0;
                self.bulldozer.bob_offset = 0.0;
                self.bulldozer.pitch_angle = 0.0;
                self.bulldozer.auto_cooldown = (self.bulldozer.auto_cooldown - dt).max(0.0);

                if settings.auto_plow_snow
                    && settings.accumulate_on_ground
                    && self.bulldozer.auto_cooldown <= 0.0
                    && !self.ground_heights.is_empty()
                {
                    let mut sum = 0.0;
                    let mut peak = 0.0f32;
                    for &h in &self.ground_heights {
                        sum += h as f64;
                        if h > peak {
                            peak = h;
                        }
                    }
                    let avg = sum / self.ground_heights.len().max(1) as f64;
                    let limit = settings.plow_height_limit;
                    if avg >= limit || (peak as f64) >= limit + 8.0 {
                        self.trigger_bulldozer_plow();
                    }
                }
            }
            PlowPhase::DrivingAcross => {
                let progress = ((self.bulldozer.x - start_x) / 110.0).clamp(0.0, 1.0);
                let base_speed = 95.0 + 75.0 * (progress * (2.0 - progress));
                let dx = base_speed * dt;
                self.bulldozer.x += dx;
                self.bulldozer.direction = 1.0;
                self.bulldozer.wheel_rotation -= dx / 18.0;
                self.bulldozer.bob_offset = (self.bulldozer.wheel_rotation * 2.6).sin() * 1.25;

                let blade_x = self.bulldozer.blade_world_x();
                let mut target_pitch = 0.0;
                if blade_x >= -10.0 && blade_x <= self.screen_size.width + 24.0 {
                    let scooped = self.plow_ground_snow(blade_x, 3.5);
                    if scooped > 0.04 {
                        self.bulldozer.scoop_snow_amount =
                            (self.bulldozer.scoop_snow_amount + (scooped as f64) * 0.0075).min(1.0);
                        target_pitch = -((scooped as f64) * 0.0025).min(0.045);

                        let spray_count = ((scooped * 0.55) as usize).clamp(1, 5);
                        for s_idx in 0..spray_count {
                            let bx = (blade_x + self.rng.range(2.0, 14.0))
                                .clamp(2.0, (self.screen_size.width - 2.0).max(2.0));
                            self.burst_particles.push(BurstParticle::simple(
                                bx,
                                self.ground_base_y + self.rng.range(10.0, 26.0),
                                self.rng.range(75.0, 195.0),
                                self.rng.range(85.0, 210.0),
                                self.rng.range(2.2, 5.2),
                                self.rng.range(0.45, 0.95),
                                s_idx == 0 && self.rng.chance(3),
                                0.95,
                            ));
                        }
                    }
                    if self.rng.chance(4) && self.bulldozer.x > 40.0 && self.bulldozer.x < self.screen_size.width - 20.0 {
                        self.burst_particles.push(BurstParticle::simple(
                            self.bulldozer.x - 32.0,
                            self.ground_base_y + 5.0,
                            self.rng.range(-45.0, -12.0),
                            self.rng.range(18.0, 48.0),
                            self.rng.range(1.6, 2.8),
                            0.45,
                            false,
                            0.5,
                        ));
                    }
                }
                self.bulldozer.pitch_angle += (target_pitch - self.bulldozer.pitch_angle) * (dt * 8.0).min(1.0);

                if self.bulldozer.x >= exit_x {
                    self.bulldozer.x = start_x;
                    self.bulldozer.phase = PlowPhase::IdleOffscreen;
                    self.bulldozer.scoop_snow_amount = 0.0;
                    self.bulldozer.bob_offset = 0.0;
                    self.bulldozer.pitch_angle = 0.0;
                    self.bulldozer.auto_cooldown = 12.0;
                }
            }
        }
    }

    fn plow_ground_snow(&mut self, blade_x: f64, target_floor: f32) -> f32 {
        if self.ground_heights.is_empty() {
            return 0.0;
        }
        let max_idx = self.ground_heights.len() - 1;
        let clear_min = (((blade_x - 18.0) / self.ground_step).floor() as isize).clamp(0, max_idx as isize) as usize;
        let clear_max = (((blade_x + 6.0) / self.ground_step).ceil() as isize).clamp(0, max_idx as isize) as usize;
        if clear_min > clear_max {
            return 0.0;
        }

        let mut total_scooped = 0.0f32;
        for idx in clear_min..=clear_max {
            let wx = (idx as f64) * self.ground_step;
            let protected = self.snowmen.iter().any(|sm| {
                sm.attached_window_id.is_none() && (wx - sm.x).abs() < sm.base_radius * 0.85
            });
            if protected {
                continue;
            }
            let cur = self.ground_heights[idx];
            if cur > target_floor {
                let take = (cur - target_floor) * 0.90;
                self.ground_heights[idx] = (cur - take).max(target_floor);
                total_scooped += take;
            }
        }

        if total_scooped > 0.1 {
            let wave_center = ((blade_x + 18.0) / self.ground_step).round() as isize;
            let wave_push = total_scooped * 0.22;
            for offset in -2..=2isize {
                let w_idx = wave_center + offset;
                if w_idx < 0 || w_idx > max_idx as isize {
                    continue;
                }
                let ui = w_idx as usize;
                let wx = (ui as f64) * self.ground_step;
                let protected = self.snowmen.iter().any(|sm| {
                    sm.attached_window_id.is_none() && (wx - sm.x).abs() < sm.base_radius * 0.85
                });
                if protected {
                    continue;
                }
                let weight = (1.0 - (offset.abs() as f64) / 3.0) as f32;
                self.ground_heights[ui] = (self.ground_heights[ui] + wave_push * weight * 0.42)
                    .min(self.max_ground_height as f32);
            }
        }

        total_scooped
    }

    // MARK: - Colorful Rope Mini-Truck (Collects Window Snow -> Falls Down)

    pub fn trigger_mini_truck_plow(&mut self, min_peak_snow: f64, min_avg_snow: f64) -> bool {
        if self.mini_truck.phase != MiniTruckPhase::Idle {
            return false;
        }
        let Some((wid, span_min_x, span_max_x)) = self.find_snowiest_window_span(min_peak_snow, min_avg_snow) else {
            return false;
        };

        let start_x = (span_min_x + 10.0).min(span_max_x - 18.0);
        self.mini_truck.color = self.mini_truck.color.next();
        self.mini_truck.target_window_id = Some(wid);
        self.mini_truck.span_min_x = span_min_x;
        self.mini_truck.span_max_x = span_max_x;
        self.mini_truck.x = start_x;
        self.mini_truck.rope_anchor_x = start_x;
        self.mini_truck.y = self.screen_size.height + 42.0;
        self.mini_truck.direction = 1.0;
        self.mini_truck.scoop_snow_amount = 0.0;
        self.mini_truck.carried_snow_volume = 0.0;
        self.mini_truck.bob_offset = 0.0;
        self.mini_truck.phase = MiniTruckPhase::Lowering;
        true
    }

    fn find_snowiest_window_span(&self, min_peak: f64, min_avg: f64) -> Option<(u64, f64, f64)> {
        let mut best: Option<(u64, f64, f64, f64)> = None;
        for &wid in &self.ordered_window_ids {
            let Some(ledge) = self.window_ledges.get(&wid) else {
                continue;
            };
            if ledge.heights.is_empty() {
                continue;
            }
            for &(smin, smax) in &ledge.visible_spans {
                if smax - smin < 72.0 {
                    continue;
                }
                let start_idx = (((smin - ledge.frame.min_x()) / ledge.step).floor() as isize)
                    .clamp(0, ledge.heights.len() as isize - 1) as usize;
                let end_idx = (((smax - ledge.frame.min_x()) / ledge.step).ceil() as isize)
                    .clamp(0, ledge.heights.len() as isize - 1) as usize;
                if start_idx > end_idx {
                    continue;
                }
                let mut sum = 0.0;
                let mut peak = 0.0;
                let count = end_idx - start_idx + 1;
                for &val in &ledge.heights[start_idx..=end_idx] {
                    let h = val as f64;
                    sum += h;
                    if h > peak {
                        peak = h;
                    }
                }
                let avg = sum / count.max(1) as f64;
                if peak >= min_peak || avg >= min_avg {
                    let score = peak + avg;
                    if best.map_or(true, |b| score > b.3) {
                        best = Some((wid, smin, smax, score));
                    }
                }
            }
        }
        best.map(|(w, a, b, _)| (w, a, b))
    }

    fn update_mini_truck(&mut self, dt: f64, settings: &SnowSettings) {
        let can_run = settings.enable_bulldozer
            && settings.layer_mode == LayerMode::OverWindows
            && settings.accumulate_on_windows
            && !self.is_quiet_fullscreen(settings);

        if !can_run && self.mini_truck.phase == MiniTruckPhase::Idle {
            return;
        }
        if !settings.enable_bulldozer {
            self.mini_truck.phase = MiniTruckPhase::Idle;
            self.mini_truck.target_window_id = None;
            return;
        }

        self.mini_truck.beacon_phase += dt * 9.0;

        match self.mini_truck.phase {
            MiniTruckPhase::Idle => {
                self.mini_truck.auto_cooldown = (self.mini_truck.auto_cooldown - dt).max(0.0);
                if settings.auto_plow_snow && can_run && self.mini_truck.auto_cooldown <= 0.0 {
                    let peak_limit = (settings.plow_height_limit * 0.50).max(12.0);
                    let avg_limit = peak_limit * 0.72;
                    let _ = self.trigger_mini_truck_plow(peak_limit, avg_limit);
                }
            }
            MiniTruckPhase::Lowering => {
                let wid = match (can_run, self.mini_truck.target_window_id) {
                    (true, Some(w)) => w,
                    _ => {
                        self.mini_truck.phase = MiniTruckPhase::HoistingUp;
                        return;
                    }
                };
                let Some(ledge) = self.window_ledges.get(&wid).cloned() else {
                    self.mini_truck.phase = MiniTruckPhase::HoistingUp;
                    return;
                };
                let target_y = ledge.frame.max_y();
                let span = ledge
                    .visible_spans
                    .iter()
                    .copied()
                    .find(|(a, b)| b - a >= 60.0)
                    .unwrap_or((ledge.frame.min_x(), ledge.frame.max_x()));
                self.mini_truck.span_min_x = span.0;
                self.mini_truck.span_max_x = span.1;

                let base_target_x = (span.0 + 10.0).min(span.1 - 18.0);
                let dist_to_top = (self.mini_truck.y - target_y).max(0.0);
                let speed = (dist_to_top * 3.5).max(145.0);
                self.mini_truck.y = (self.mini_truck.y - speed * dt).max(target_y);
                self.mini_truck.x = base_target_x + (self.elapsed_time * 5.0).sin() * (dist_to_top * 0.03).min(4.0);
                self.mini_truck.rope_anchor_x += (self.mini_truck.x - self.mini_truck.rope_anchor_x) * (dt * 6.0).min(1.0);

                if self.mini_truck.y <= target_y + 0.5 {
                    self.mini_truck.y = target_y;
                    self.mini_truck.x = base_target_x;
                    self.mini_truck.scoop_snow_amount = 0.0;
                    self.mini_truck.carried_snow_volume = 0.0;
                    self.mini_truck.phase = MiniTruckPhase::ClearingWindow;
                    self.spawn_burst(Pt::new(self.mini_truck.x, target_y + 6.0), 8, 60.0, false);
                }
            }
            MiniTruckPhase::ClearingWindow => {
                let wid = match (can_run, self.mini_truck.target_window_id) {
                    (true, Some(w)) => w,
                    _ => {
                        if self.mini_truck.carried_snow_volume > 0.05 {
                            self.spawn_window_collected_snow_fall(
                                self.mini_truck.blade_world_x(),
                                self.mini_truck.y,
                                self.mini_truck.carried_snow_volume as f32,
                                -40.0..=55.0,
                                true,
                            );
                        }
                        self.mini_truck.carried_snow_volume = 0.0;
                        self.mini_truck.scoop_snow_amount = 0.0;
                        self.mini_truck.phase = MiniTruckPhase::HoistingUp;
                        return;
                    }
                };
                let Some(mut ledge) = self.window_ledges.remove(&wid) else {
                    if self.mini_truck.carried_snow_volume > 0.05 {
                        self.spawn_window_collected_snow_fall(
                            self.mini_truck.blade_world_x(),
                            self.mini_truck.y,
                            self.mini_truck.carried_snow_volume as f32,
                            -40.0..=55.0,
                            true,
                        );
                    }
                    self.mini_truck.carried_snow_volume = 0.0;
                    self.mini_truck.scoop_snow_amount = 0.0;
                    self.mini_truck.phase = MiniTruckPhase::HoistingUp;
                    return;
                };

                let top_y = ledge.frame.max_y();
                self.mini_truck.y = top_y;
                let active_span = ledge
                    .visible_spans
                    .iter()
                    .copied()
                    .find(|(a, b)| self.mini_truck.x >= a - 24.0 && self.mini_truck.x <= b + 24.0)
                    .or_else(|| ledge.visible_spans.first().copied());

                let Some(span) = active_span else {
                    self.window_ledges.insert(wid, ledge);
                    if self.mini_truck.carried_snow_volume > 0.05 {
                        self.spawn_window_collected_snow_fall(
                            self.mini_truck.blade_world_x(),
                            top_y,
                            self.mini_truck.carried_snow_volume as f32,
                            -40.0..=55.0,
                            true,
                        );
                    }
                    self.mini_truck.carried_snow_volume = 0.0;
                    self.mini_truck.scoop_snow_amount = 0.0;
                    self.mini_truck.phase = MiniTruckPhase::HoistingUp;
                    return;
                };

                self.mini_truck.span_min_x = span.0;
                self.mini_truck.span_max_x = span.1;

                let speed = 115.0;
                let dx = speed * dt;
                self.mini_truck.x += dx;
                self.mini_truck.direction = 1.0;
                self.mini_truck.wheel_rotation -= dx / 10.0;
                self.mini_truck.bob_offset = (self.mini_truck.wheel_rotation * 2.4).sin() * 0.85;
                self.mini_truck.rope_anchor_x += (self.mini_truck.x - self.mini_truck.rope_anchor_x) * (dt * 6.5).min(1.0);

                let blade_x = self.mini_truck.blade_world_x();
                let (scooped, edge_overflow) = self.plow_window_ledge_snow(&mut ledge, blade_x, span, 0.35);

                let blade_capacity = 16.0;
                let direct_collect = (scooped as f64) * 0.42 + (edge_overflow as f64);
                if direct_collect > 0.005 {
                    self.mini_truck.carried_snow_volume += direct_collect;
                    if self.mini_truck.carried_snow_volume > blade_capacity + 0.8 {
                        let spill = self.mini_truck.carried_snow_volume - blade_capacity;
                        self.mini_truck.carried_snow_volume = blade_capacity;
                        self.spawn_window_collected_snow_fall(
                            blade_x + 6.0,
                            top_y + 5.0,
                            spill as f32,
                            25.0..=105.0,
                            false,
                        );
                    }
                }
                self.mini_truck.scoop_snow_amount = (self.mini_truck.carried_snow_volume / blade_capacity).min(1.0);

                let end_x = (span.1 - 16.0).min(ledge.frame.max_x() - 16.0);
                if self.mini_truck.x >= end_x {
                    let remaining_wave =
                        self.clear_window_ledge_span_range(&mut ledge, span.0.max(blade_x - 24.0), span.1, 0.35);
                    let dump_volume = self.mini_truck.carried_snow_volume + remaining_wave as f64;
                    self.mini_truck.carried_snow_volume = 0.0;
                    self.mini_truck.scoop_snow_amount = 0.0;
                    self.mini_truck.bob_offset = if dump_volume > 0.2 { 1.5 } else { 0.0 };

                    if dump_volume > 0.04 {
                        self.spawn_window_collected_snow_fall(
                            blade_x + 6.0,
                            top_y + 6.0,
                            dump_volume as f32,
                            30.0..=130.0,
                            true,
                        );
                    }
                    self.mini_truck.phase = MiniTruckPhase::HoistingUp;
                }

                self.window_ledges.insert(wid, ledge);
            }
            MiniTruckPhase::HoistingUp => {
                let speed = 235.0;
                self.mini_truck.y += speed * dt;
                self.mini_truck.bob_offset = 0.0;
                self.mini_truck.rope_anchor_x += (self.mini_truck.x - self.mini_truck.rope_anchor_x) * (dt * 7.0).min(1.0);
                self.mini_truck.scoop_snow_amount = 0.0;
                self.mini_truck.carried_snow_volume = 0.0;

                if self.mini_truck.y >= self.screen_size.height + 54.0 {
                    self.mini_truck.phase = MiniTruckPhase::Idle;
                    self.mini_truck.target_window_id = None;
                    self.mini_truck.auto_cooldown = 14.0;
                }
            }
        }
    }

    fn is_protected_by_window_snowman(&self, ledge: &WindowSnowLedge, wx: f64) -> bool {
        self.snowmen.iter().any(|sm| {
            sm.attached_window_id == Some(ledge.window_id) && (wx - sm.x).abs() < sm.base_radius * 0.85
        })
    }

    fn plow_window_ledge_snow(
        &self,
        ledge: &mut WindowSnowLedge,
        blade_x: f64,
        span: (f64, f64),
        target_floor: f32,
    ) -> (f32, f32) {
        if ledge.heights.is_empty() {
            return (0.0, 0.0);
        }
        let max_len = ledge.heights.len() as isize - 1;
        let frame_min_x = ledge.frame.min_x();
        let span_start = (((span.0 - frame_min_x) / ledge.step).floor() as isize).clamp(0, max_len);
        let span_end = (((span.1 - frame_min_x) / ledge.step).ceil() as isize).clamp(0, max_len);

        let left_reach = if blade_x - span.0 <= 38.0 { span.0 } else { blade_x - 16.0 };
        let min_idx = (((left_reach - frame_min_x) / ledge.step).floor() as isize).clamp(span_start, span_end);
        let max_idx = (((blade_x + 3.0 - frame_min_x) / ledge.step).ceil() as isize).clamp(span_start, span_end);
        if min_idx > max_idx {
            return (0.0, 0.0);
        }

        let mut total_scooped = 0.0f32;
        for idx in min_idx..=max_idx {
            let ui = idx as usize;
            let wx = frame_min_x + (ui as f64) * ledge.step;
            if self.is_protected_by_window_snowman(ledge, wx) {
                continue;
            }
            let cur = ledge.heights[ui];
            if cur > target_floor {
                let take = (cur - target_floor) * 0.92;
                ledge.heights[ui] = (cur - take).max(target_floor);
                total_scooped += take;
            }
        }

        let mut edge_overflow = 0.0f32;
        if total_scooped > 0.005 {
            let wave_vol = total_scooped * 0.58;
            let wave_center = ((blade_x + 14.0 - frame_min_x) / ledge.step).round() as isize;
            let offsets = [-1isize, 0, 1, 2];
            let weights = [0.55f32, 1.0, 0.85, 0.45];
            let weight_sum: f32 = weights.iter().sum();
            let wave_cap = (self.max_ledge_height.min(26.0)) as f32;

            for (&off, &wt) in offsets.iter().zip(weights.iter()) {
                let add = wave_vol * (wt / weight_sum);
                let w_idx = wave_center + off;
                if w_idx < span_start || w_idx > span_end {
                    edge_overflow += add;
                    continue;
                }
                let ui = w_idx as usize;
                let wx = frame_min_x + (ui as f64) * ledge.step;
                if self.is_protected_by_window_snowman(ledge, wx) {
                    edge_overflow += add;
                    continue;
                }
                let next_h = ledge.heights[ui] + add;
                if next_h > wave_cap {
                    edge_overflow += next_h - wave_cap;
                    ledge.heights[ui] = wave_cap;
                } else {
                    ledge.heights[ui] = next_h;
                }
            }
        }

        (total_scooped, edge_overflow)
    }

    fn clear_window_ledge_span_range(
        &self,
        ledge: &mut WindowSnowLedge,
        from_x: f64,
        to_x: f64,
        target_floor: f32,
    ) -> f32 {
        if ledge.heights.is_empty() {
            return 0.0;
        }
        let max_len = ledge.heights.len() as isize - 1;
        let frame_min_x = ledge.frame.min_x();
        let min_idx = (((from_x - frame_min_x) / ledge.step).floor() as isize).clamp(0, max_len);
        let max_idx = (((to_x - frame_min_x) / ledge.step).ceil() as isize).clamp(0, max_len);
        if min_idx > max_idx {
            return 0.0;
        }

        let mut cleared = 0.0f32;
        for idx in min_idx..=max_idx {
            let ui = idx as usize;
            let wx = frame_min_x + (ui as f64) * ledge.step;
            if self.is_protected_by_window_snowman(ledge, wx) {
                continue;
            }
            let cur = ledge.heights[ui];
            if cur > target_floor {
                cleared += cur - target_floor;
                ledge.heights[ui] = target_floor;
            }
        }
        cleared
    }

    fn spawn_window_collected_snow_fall(
        &mut self,
        raw_x: f64,
        top_y: f64,
        volume: f32,
        forward_vx: std::ops::RangeInclusive<f64>,
        is_edge_dump: bool,
    ) {
        if volume <= 0.02 {
            return;
        }
        let screen_max_x = (self.screen_size.width - 10.0).max(20.0);
        let spawn_base_x = raw_x.clamp(10.0, screen_max_x);
        let vx_range = if raw_x >= self.screen_size.width - 28.0 {
            -55.0..=12.0
        } else {
            forward_vx
        };

        let desired_count = if is_edge_dump {
            ((volume as f64 * 1.1).ceil() as usize).clamp(8, 48)
        } else {
            ((volume as f64 * 1.6).ceil() as usize).clamp(2, 8)
        };
        let sparkle_reserve = if is_edge_dump { (desired_count / 8).max(2) } else { 0 };
        let clump_count = (desired_count.saturating_sub(sparkle_reserve)).max(1);
        let amount_per_clump = (volume * 0.48) / clump_count as f32;

        for k in 0..desired_count {
            let is_sparkle = k >= clump_count;
            let radius = if is_sparkle {
                self.rng.range(1.6, 2.8)
            } else if is_edge_dump {
                self.rng.range(3.0, 6.8)
            } else {
                self.rng.range(2.5, 5.2)
            };
            let vx = self.rng.range(*vx_range.start(), *vx_range.end()) + self.rng.range(-18.0, 18.0);
            let vy = if is_edge_dump {
                self.rng.range(-35.0, 55.0)
            } else {
                self.rng.range(-35.0, 20.0)
            };
            self.burst_particles.push(BurstParticle {
                x: (spawn_base_x + self.rng.range(-8.0, 10.0)).clamp(6.0, screen_max_x),
                y: top_y + self.rng.range(2.0, 14.0),
                vx,
                vy,
                radius,
                age: 0.0,
                max_age: if is_sparkle { self.rng.range(0.6, 1.2) } else { 8.0 },
                is_sparkle,
                gravity_scale: if is_sparkle { 0.65 } else { self.rng.range(1.05, 1.38) },
                lands_on_ground: !is_sparkle,
                deposit_amount: if is_sparkle { 0.0 } else { amount_per_clump },
                flutter_phase: 0.0,
                flutter_amp: 0.0,
                wind_sensitivity: 0.0,
                spread_on_land: false,
            });
        }
    }

    // MARK: - Snowflakes, Terrain, Snowballs & Snowmen

    fn update_snowflakes(&mut self, dt: f64, effective_wind: f64, settings: &SnowSettings, spawn_replacements: bool) {
        let cursor = if settings.cursor_interaction {
            self.current_cursor_point
        } else {
            None
        };
        let cursor_speed = self.cursor_velocity.x.hypot(self.cursor_velocity.y);
        let allow_win_land = settings.layer_mode == LayerMode::OverWindows && settings.accumulate_on_windows;

        let mut i = self.snowflakes.len();
        while i > 0 {
            i -= 1;
            let mut f = self.snowflakes[i].clone();
            f.flutter_phase += f.flutter_speed * dt;
            f.rotation += f.spin_speed * dt;

            let wind_effect = effective_wind * (0.45 + f.depth * 0.75);
            let flutter = f.flutter_phase.sin() * f.flutter_amp;

            if let Some(c) = cursor {
                let dx = f.x - c.x;
                let dy = f.y - c.y;
                let dist_sq = dx * dx + dy * dy;
                let influence = 95.0;
                if dist_sq < influence * influence && dist_sq > 1.0 {
                    let dist = dist_sq.sqrt();
                    let strength = 1.0 - dist / influence;
                    let push = (75.0 + cursor_speed * 0.12).min(220.0) * strength;
                    f.vx += (dx / dist) * push * dt * 4.0;
                    f.vy += (dy / dist) * push * dt * 2.5;
                }
            }

            let target_vy = -(28.0 + f.depth * 64.0);
            f.vx *= (1.0 - dt * 2.5).max(0.0);
            f.vy += (target_vy - f.vy) * (dt * 2.2).min(1.0);

            f.x += (wind_effect + flutter + f.vx) * dt;
            f.y += f.vy * dt;

            if f.x < -50.0 {
                f.x += self.screen_size.width + 90.0;
            }
            if f.x > self.screen_size.width + 50.0 {
                f.x -= self.screen_size.width + 90.0;
            }

            let mut landed = false;
            if allow_win_land && f.depth > 0.22 && f.vy < 0.0 {
                for &wid in &self.ordered_window_ids {
                    if let Some(ledge) = self.window_ledges.get_mut(&wid) {
                        let top_y = ledge.frame.max_y();
                        if f.y <= top_y + 3.0 && f.y >= top_y - 12.0 {
                            if ledge.visible_spans.iter().any(|&(a, b)| f.x >= a && f.x <= b) {
                                let max_h = self.max_ledge_height as f32;
                                Self::deposit_on_ledge(ledge, f.x, (0.65 + f.radius * 0.22) as f32, max_h);
                                landed = true;
                                break;
                            }
                        }
                    }
                }
            }

            if !landed {
                let gh = if settings.accumulate_on_ground {
                    self.ground_height(f.x)
                } else {
                    0.0
                };
                if f.y <= self.ground_base_y + gh {
                    if settings.accumulate_on_ground && f.depth > 0.15 {
                        self.deposit_on_ground(f.x, (0.58 + f.radius * 0.18) as f32, 3);
                    }
                    landed = true;
                }
            }

            if landed {
                if spawn_replacements {
                    self.snowflakes[i] = self.make_snowflake(true);
                } else {
                    self.snowflakes.swap_remove(i);
                }
            } else {
                self.snowflakes[i] = f;
            }
        }
    }

    fn update_terrain(&mut self, dt: f64, settings: &SnowSettings) {
        if !settings.accumulate_on_ground {
            let melt = (dt * 8.0) as f32;
            for h in &mut self.ground_heights {
                *h = (*h - melt).max(0.0);
            }
        } else if self.ground_heights.len() >= 3 {
            let mut copy = self.ground_heights.clone();
            let k = (dt * 7.5).min(0.28) as f32;
            for i in 1..(self.ground_heights.len() - 1) {
                let avg = (self.ground_heights[i - 1] + self.ground_heights[i + 1]) * 0.5;
                copy[i] = self.ground_heights[i] + (avg - self.ground_heights[i]) * k;
            }
            self.ground_heights = copy;
        }

        let ledge_k = (dt * 8.5).min(0.30) as f32;
        for ledge in self.window_ledges.values_mut() {
            if ledge.heights.len() >= 3 {
                let mut copy = ledge.heights.clone();
                for i in 1..(ledge.heights.len() - 1) {
                    let avg = (ledge.heights[i - 1] + ledge.heights[i + 1]) * 0.5;
                    copy[i] = ledge.heights[i] + (avg - ledge.heights[i]) * ledge_k;
                    let wx = ledge.frame.min_x() + (i as f64) * ledge.step;
                    let is_visible = ledge.visible_spans.iter().any(|&(a, b)| wx >= a - 2.0 && wx <= b + 2.0);
                    if !is_visible {
                        copy[i] *= 0.85;
                    }
                }
                ledge.heights = copy;
            }
        }
    }

    fn update_snowballs(&mut self, dt: f64, effective_wind: f64, settings: &SnowSettings) {
        let mut i = self.snowballs.len();
        while i > 0 {
            i -= 1;
            let mut b = self.snowballs[i].clone();

            b.squash_x += (1.0 - b.squash_x) * (dt * 11.0).min(1.0);
            b.squash_y += (1.0 - b.squash_y) * (dt * 11.0).min(1.0);

            if b.is_being_dragged {
                self.snowballs[i] = b;
                continue;
            }

            if b.is_thrown {
                b.vy -= 760.0 * dt;
                b.vx += effective_wind * 0.18 * dt;
                b.x += b.vx * dt;
                b.y += b.vy * dt;
                b.rotation += (b.vx / b.radius.max(8.0)) * dt;

                if let Some(hit_idx) = self.check_ball_hits_snowman(&b) {
                    let sm = &mut self.snowmen[hit_idx];
                    sm.blush_timer = 1.6;
                    sm.bounce_amplitude = 0.28;
                    sm.wave_boost = 0.9;
                    let win_id = sm.attached_window_id;
                    let offset_x = if let Some(wid) = win_id {
                        self.window_ledges.get(&wid).map_or(0.0, |l| b.x - l.frame.min_x())
                    } else {
                        0.0
                    };
                    let offset_y = if let Some(wid) = win_id {
                        self.window_ledges.get(&wid).map_or(0.0, |l| b.y - l.frame.max_y())
                    } else {
                        0.0
                    };
                    self.splats.push(SnowSplat {
                        x: b.x,
                        y: b.y,
                        radius: (b.radius * 1.45).max(16.0),
                        rotation: self.rng.range(0.0, PI * 2.0),
                        age: 0.0,
                        max_age: 6.5,
                        attached_window_id: win_id,
                        window_offset_x: offset_x,
                        window_offset_y: offset_y,
                    });
                    self.spawn_burst(Pt::new(b.x, b.y), 24, 175.0, true);
                    self.snowballs.remove(i);
                    continue;
                }

                let allow_win = settings.layer_mode == LayerMode::OverWindows && !self.is_quiet_fullscreen(settings);
                let (surf_y, surf_wid) = self.find_surface_y(b.x, b.y, b.attached_window_id, allow_win);
                if b.y - b.radius * 0.8 <= surf_y && b.vy < 0.0 {
                    if b.vx.hypot(b.vy) >= self.break_impact_speed {
                        let hill_peak = (b.radius * 0.65) as f32;
                        let spread_r = (b.radius * 2.6).max(34.0);
                        self.deposit_smooth_snow_hill(b.x, surf_wid, hill_peak, spread_r);
                        self.spawn_burst(Pt::new(b.x, surf_y + 4.0), 26, 175.0, true);
                        self.snowballs.remove(i);
                        continue;
                    }
                    b.y = surf_y + b.radius * 0.82;
                    if settings.accumulate_on_ground && surf_wid.is_none() {
                        self.deposit_on_ground(b.x, (b.radius * 0.25) as f32, 3);
                    }
                    if b.vy.abs() > 140.0 {
                        b.vy = -b.vy * 0.22;
                        b.vx *= 0.45;
                        b.squash_x = 1.28;
                        b.squash_y = 0.74;
                        self.spawn_burst(Pt::new(b.x, surf_y + 3.0), 10, 90.0, false);
                    } else {
                        b.vx = 0.0;
                        b.vy = 0.0;
                        b.is_thrown = false;
                        b.attached_window_id = surf_wid;
                        if let Some(wid) = surf_wid {
                            if let Some(ledge) = self.window_ledges.get(&wid) {
                                b.attached_window_offset_x = b.x - ledge.frame.min_x();
                            }
                        }
                    }
                }

                if b.x < -80.0 || b.x > self.screen_size.width + 80.0 || b.y < -120.0 {
                    self.snowballs.remove(i);
                    continue;
                }
            } else {
                let allow_win = settings.layer_mode == LayerMode::OverWindows && !self.is_quiet_fullscreen(settings);
                let (surf_y, surf_wid) = self.find_surface_y(b.x, b.y, b.attached_window_id, allow_win);
                let rest_y = surf_y + b.radius * 0.85;

                if b.y > rest_y + 1.0 || b.vy > 0.0 {
                    b.vy -= 760.0 * dt;
                    b.y += b.vy * dt;
                    if b.y <= rest_y {
                        let impact = b.vy.abs();
                        if impact >= self.break_impact_speed {
                            let hill_peak = (b.radius * 0.72 + b.stacked_children.len() as f64 * 6.0) as f32;
                            let spread_r = (b.radius * 2.7).max(38.0);
                            self.deposit_smooth_snow_hill(b.x, surf_wid, hill_peak, spread_r);
                            self.spawn_burst(Pt::new(b.x, surf_y + 5.0), 30, 185.0, true);
                            self.snowballs.remove(i);
                            continue;
                        }
                        b.y = rest_y;
                        b.vy = 0.0;
                        b.attached_window_id = surf_wid;
                        if let Some(wid) = surf_wid {
                            if let Some(ledge) = self.window_ledges.get(&wid) {
                                b.attached_window_offset_x = b.x - ledge.frame.min_x();
                            }
                        }
                        if impact > 90.0 {
                            b.squash_x = 1.24;
                            b.squash_y = 0.78;
                            self.spawn_burst(Pt::new(b.x, surf_y + 3.0), 8, 85.0, false);
                        }
                    }
                } else {
                    b.y = rest_y;
                    b.vy = 0.0;
                }
            }

            self.snowballs[i] = b;
        }
    }

    fn check_ball_hits_snowman(&self, ball: &Snowball) -> Option<usize> {
        for (idx, sm) in self.snowmen.iter().enumerate() {
            if sm.hit_test(Pt::new(ball.x, ball.y)) {
                return Some(idx);
            }
        }
        None
    }

    fn update_snowmen(&mut self, dt: f64, effective_wind: f64, settings: &SnowSettings) {
        let mut did_break = false;
        let mut i = self.snowmen.len();
        while i > 0 {
            i -= 1;
            let mut sm = self.snowmen[i].clone();

            sm.bounce_phase += dt * 7.8;
            sm.bounce_amplitude *= (1.0 - dt * 2.6).max(0.0);

            sm.wave_boost *= (1.0 - dt * 0.9).max(0.0);
            sm.wave_phase += dt * (2.6 + sm.wave_boost * 5.0);

            let wind_factor = (effective_wind.abs() / 120.0).min(1.6);
            sm.scarf_phase += dt * (3.2 + wind_factor * 5.5);

            if sm.blush_timer > 0.0 {
                sm.blush_timer = (sm.blush_timer - dt).max(0.0);
            }

            sm.blink_timer -= dt;
            if sm.is_blinking {
                if sm.blink_timer <= 0.0 {
                    sm.is_blinking = false;
                    sm.blink_timer = self.rng.range(2.6, 5.8);
                }
            } else if sm.blink_timer <= 0.0 {
                sm.is_blinking = true;
                sm.blink_timer = 0.14;
            }

            if let Some(c) = self.current_cursor_point {
                let dx = c.x - sm.x;
                let dy = c.y - sm.head_center_y();
                let dist = dx.hypot(dy);
                if dist > 1.0 {
                    let norm = (dist / 160.0).min(1.0);
                    let tx = (dx / dist) * norm * 2.2;
                    let ty = (dy / dist) * norm * 1.6;
                    sm.look_offset_x += (tx - sm.look_offset_x) * (dt * 8.0).min(1.0);
                    sm.look_offset_y += (ty - sm.look_offset_y) * (dt * 8.0).min(1.0);
                }
                if sm.hit_test(c) && self.cursor_velocity.x.hypot(self.cursor_velocity.y) > 120.0 {
                    sm.wave_boost = (sm.wave_boost + 0.35).min(1.0);
                }
            } else {
                sm.look_offset_x *= (1.0 - dt * 4.0).max(0.0);
                sm.look_offset_y *= (1.0 - dt * 4.0).max(0.0);
            }

            if !sm.is_being_dragged {
                let allow_win = settings.layer_mode == LayerMode::OverWindows && !self.is_quiet_fullscreen(settings);
                let (surf_y, surf_wid) = self.find_surface_y(sm.x, sm.y, sm.attached_window_id, allow_win);
                if sm.y > surf_y + 1.0 || sm.vy > 0.0 {
                    sm.vy -= 780.0 * dt;
                    sm.y += sm.vy * dt;
                    if sm.y <= surf_y {
                        let impact = sm.vy.abs();
                        let was_falling = sm.vy < 0.0;
                        if was_falling && impact >= self.break_impact_speed {
                            let hill_peak = ((sm.base_radius + sm.mid_radius * 0.65) * 0.80) as f32;
                            let spread_r = (sm.base_radius * 2.8).max(50.0);
                            self.deposit_smooth_snow_hill(sm.x, surf_wid, hill_peak, spread_r);
                            self.spawn_burst(Pt::new(sm.x, surf_y + 10.0), 48, 225.0, true);
                            self.snowmen.remove(i);
                            did_break = true;
                            continue;
                        }
                        sm.y = surf_y;
                        sm.vy = 0.0;
                        sm.attached_window_id = surf_wid;
                        if let Some(wid) = surf_wid {
                            if let Some(ledge) = self.window_ledges.get(&wid) {
                                sm.attached_window_offset_x = sm.x - ledge.frame.min_x();
                            }
                        }
                        if impact > 80.0 {
                            sm.bounce_amplitude = (impact / 900.0).min(0.32);
                            self.spawn_burst(Pt::new(sm.x, sm.y + 4.0), 10, 95.0, false);
                        }
                    }
                } else {
                    sm.y = surf_y;
                    sm.vy = 0.0;
                }
            }

            self.snowmen[i] = sm;
        }

        if did_break {
            self.snowmen_dirty = true;
        }
    }

    fn deposit_smooth_snow_hill(&mut self, x: f64, window_id: Option<u64>, peak_increase: f32, spread_radius: f64) {
        if let Some(wid) = window_id {
            if let Some(ledge) = self.window_ledges.get_mut(&wid) {
                if !ledge.heights.is_empty() {
                    let max_idx = ledge.heights.len() as isize - 1;
                    let center = ((x - ledge.frame.min_x()) / ledge.step).round() as isize;
                    let idx_radius = ((spread_radius / ledge.step).ceil() as isize).max(3);
                    for off in -idx_radius..=idx_radius {
                        let idx = center + off;
                        if idx < 0 || idx > max_idx {
                            continue;
                        }
                        let dist = (off.abs() as f64) * ledge.step;
                        let t = (dist / spread_radius.max(1.0)).min(1.0);
                        let weight = (0.5 * (1.0 + (PI * t).cos())) as f32;
                        let ui = idx as usize;
                        ledge.heights[ui] = (ledge.heights[ui] + peak_increase * weight).min(self.max_ledge_height as f32);
                    }
                    return;
                }
            }
        }
        if !self.ground_heights.is_empty() {
            let max_idx = self.ground_heights.len() as isize - 1;
            let center = (x / self.ground_step).round() as isize;
            let idx_radius = ((spread_radius / self.ground_step).ceil() as isize).max(4);
            for off in -idx_radius..=idx_radius {
                let idx = center + off;
                if idx < 0 || idx > max_idx {
                    continue;
                }
                let dist = (off.abs() as f64) * self.ground_step;
                let t = (dist / spread_radius.max(1.0)).min(1.0);
                let weight = (0.5 * (1.0 + (PI * t).cos())) as f32;
                let ui = idx as usize;
                self.ground_heights[ui] = (self.ground_heights[ui] + peak_increase * weight)
                    .min(self.max_ground_height as f32);
            }
        }
    }

    fn update_particles_and_splats(&mut self, dt: f64, effective_wind: f64, settings: &SnowSettings) {
        let max_x = (self.screen_size.width - 4.0).max(20.0);
        let mut i = self.burst_particles.len();
        while i > 0 {
            i -= 1;
            let mut p = self.burst_particles[i].clone();
            p.age += dt;
            if p.age >= p.max_age {
                self.burst_particles.swap_remove(i);
                continue;
            }

            p.vy -= 360.0 * p.gravity_scale * dt;
            if p.flutter_amp > 0.0 {
                p.vy = p.vy.max(-420.0);
                p.flutter_phase += dt * (2.8 + p.gravity_scale * 1.4);
            }
            let flutter_vx = if p.flutter_amp > 0.0 {
                p.flutter_phase.sin() * p.flutter_amp
            } else {
                0.0
            };
            let wind_vx = effective_wind * p.wind_sensitivity;
            p.x += (p.vx + flutter_vx + wind_vx) * dt;
            p.y += p.vy * dt;
            let drag = if p.flutter_amp > 0.0 {
                1.15
            } else if p.lands_on_ground {
                1.35
            } else {
                1.8
            };
            p.vx *= (1.0 - dt * drag).max(0.0);

            if p.lands_on_ground {
                if p.x < 4.0 {
                    p.x = 4.0;
                    p.vx = p.vx.abs() * 0.35;
                } else if p.x > max_x {
                    p.x = max_x;
                    p.vx = -p.vx.abs() * 0.35;
                }
                let ground_top = self.ground_base_y
                    + if settings.accumulate_on_ground {
                        self.ground_height(p.x)
                    } else {
                        0.0
                    };
                if p.y <= ground_top {
                    if settings.accumulate_on_ground && p.deposit_amount > 0.0 {
                        let spread = if p.spread_on_land { 6 } else { 3 };
                        self.deposit_on_ground(p.x, p.deposit_amount, spread);
                    }
                    let should_splash = p.radius >= 3.8 && self.burst_particles.len() < 260;
                    let splash_x = p.x;
                    self.burst_particles.swap_remove(i);
                    if should_splash {
                        self.burst_particles.push(BurstParticle::simple(
                            splash_x,
                            ground_top + 1.5,
                            self.rng.range(-32.0, 32.0),
                            self.rng.range(18.0, 46.0),
                            self.rng.range(1.4, 2.4),
                            0.28,
                            false,
                            0.85,
                        ));
                    }
                    continue;
                }
            }

            self.burst_particles[i] = p;
        }

        let mut s = self.splats.len();
        while s > 0 {
            s -= 1;
            self.splats[s].age += dt;
            if self.splats[s].age >= self.splats[s].max_age {
                self.splats.swap_remove(s);
            }
        }
    }

    // MARK: - Surface & Terrain Helpers

    pub fn ground_height(&self, x: f64) -> f64 {
        if self.ground_heights.is_empty() {
            return 0.0;
        }
        let max_idx = (self.ground_heights.len() - 1) as f64;
        let idx_f = (x / self.ground_step).clamp(0.0, max_idx);
        let i0 = idx_f.floor() as usize;
        let i1 = (i0 + 1).min(self.ground_heights.len() - 1);
        let frac = (idx_f - i0 as f64) as f32;
        (self.ground_heights[i0] * (1.0 - frac) + self.ground_heights[i1] * frac) as f64
    }

    fn deposit_on_ground(&mut self, x: f64, amount: f32, spread: isize) {
        if self.ground_heights.is_empty() {
            return;
        }
        let max_idx = self.ground_heights.len() as isize - 1;
        let center = (x / self.ground_step).round() as isize;
        let scaled = amount * (4.0 / (spread + 1) as f32);
        for off in -spread..=spread {
            let idx = center + off;
            if idx < 0 || idx > max_idx {
                continue;
            }
            let wt = (1.0 - (off.abs() as f64) / (spread + 1) as f64) as f32;
            let ui = idx as usize;
            self.ground_heights[ui] = (self.ground_heights[ui] + scaled * wt).min(self.max_ground_height as f32);
        }
    }

    fn scoop_from_ground(&mut self, x: f64, radius: f64, amount: f32) -> f32 {
        if self.ground_heights.is_empty() {
            return 0.0;
        }
        let max_idx = self.ground_heights.len() as isize - 1;
        let center = (x / self.ground_step).round() as isize;
        let spread = ((radius / self.ground_step).ceil() as isize).max(2);
        let mut scooped = 0.0f32;
        for off in -spread..=spread {
            let idx = center + off;
            if idx < 0 || idx > max_idx {
                continue;
            }
            let wt = (1.0 - (off.abs() as f64) / (spread + 1) as f64) as f32;
            let ui = idx as usize;
            let take = self.ground_heights[ui].min(amount * wt);
            self.ground_heights[ui] -= take;
            scooped += take;
        }
        scooped
    }

    fn ledge_height(ledge: &WindowSnowLedge, x: f64) -> f64 {
        if ledge.heights.is_empty() {
            return 0.0;
        }
        let rel = (x - ledge.frame.min_x()) / ledge.step;
        let max_idx = (ledge.heights.len() - 1) as f64;
        let clamped = rel.clamp(0.0, max_idx);
        let i0 = clamped.floor() as usize;
        let i1 = (i0 + 1).min(ledge.heights.len() - 1);
        let frac = (clamped - i0 as f64) as f32;
        (ledge.heights[i0] * (1.0 - frac) + ledge.heights[i1] * frac) as f64
    }

    fn deposit_on_ledge(ledge: &mut WindowSnowLedge, x: f64, amount: f32, max_h: f32) {
        if ledge.heights.is_empty() {
            return;
        }
        let max_idx = ledge.heights.len() as isize - 1;
        let center = ((x - ledge.frame.min_x()) / ledge.step).round() as isize;
        let spread = 2isize;
        for off in -spread..=spread {
            let idx = center + off;
            if idx < 0 || idx > max_idx {
                continue;
            }
            let wt = (1.0 - (off.abs() as f64) / (spread + 1) as f64) as f32;
            let ui = idx as usize;
            ledge.heights[ui] = (ledge.heights[ui] + amount * wt).min(max_h);
        }
    }

    fn is_point_on_snow(&self, pt: Pt, settings: &SnowSettings) -> bool {
        let ground_top = self.ground_base_y + if settings.accumulate_on_ground { self.ground_height(pt.x) } else { 0.0 };
        if pt.y >= self.ground_base_y - 10.0 && pt.y <= ground_top + 28.0 {
            return true;
        }
        if settings.layer_mode == LayerMode::OverWindows && settings.accumulate_on_windows && !self.is_quiet_fullscreen(settings) {
            for &wid in &self.ordered_window_ids {
                if let Some(ledge) = self.window_ledges.get(&wid) {
                    let top_y = ledge.frame.max_y();
                    let lh = Self::ledge_height(ledge, pt.x);
                    if lh > 0.4
                        && pt.x >= ledge.frame.min_x() - 8.0
                        && pt.x <= ledge.frame.max_x() + 8.0
                        && pt.y >= top_y - 14.0
                        && pt.y <= top_y + lh + 26.0
                    {
                        if ledge.visible_spans.iter().any(|&(a, b)| pt.x >= a - 10.0 && pt.x <= b + 10.0) {
                            return true;
                        }
                    }
                }
            }
        }
        false
    }

    fn find_surface_y(&self, x: f64, current_bottom_y: f64, attached_window_id: Option<u64>, allow_windows: bool) -> (f64, Option<u64>) {
        if allow_windows {
            if let Some(wid) = attached_window_id {
                if let Some(ledge) = self.window_ledges.get(&wid) {
                    if x >= ledge.frame.min_x() + 10.0 && x <= ledge.frame.max_x() - 10.0 {
                        let top_y = ledge.frame.max_y();
                        if (current_bottom_y - top_y).abs() < 36.0 {
                            return (top_y, Some(wid));
                        }
                    }
                }
            }
            for &wid in &self.ordered_window_ids {
                if let Some(ledge) = self.window_ledges.get(&wid) {
                    let top_y = ledge.frame.max_y();
                    if current_bottom_y >= top_y - 18.0
                        && ledge.visible_spans.iter().any(|&(a, b)| x >= a + 10.0 && x <= b - 10.0)
                    {
                        return (top_y, Some(wid));
                    }
                }
            }
        }
        (self.ground_base_y, None)
    }

    // MARK: - Pointer Interaction (Zero-UI Snowman Building)

    pub fn can_interact(&self, pt: Pt, settings: &SnowSettings) -> bool {
        if self.hit_test_snowman(pt, settings).is_some() || self.hit_test_snowball(pt, settings).is_some() {
            return true;
        }
        let ground_top = self.ground_base_y + if settings.accumulate_on_ground { self.ground_height(pt.x) } else { 0.0 };
        if pt.y <= ground_top + 26.0 && pt.y >= self.ground_base_y - 6.0 {
            return true;
        }
        if settings.layer_mode == LayerMode::OverWindows && settings.accumulate_on_windows && !self.is_quiet_fullscreen(settings) {
            for &wid in &self.ordered_window_ids {
                if let Some(ledge) = self.window_ledges.get(&wid) {
                    let top_y = ledge.frame.max_y();
                    if pt.x >= ledge.frame.min_x() && pt.x <= ledge.frame.max_x() && pt.y >= top_y - 10.0 && pt.y <= top_y + 24.0 {
                        if Self::ledge_height(ledge, pt.x) > 0.8 {
                            return true;
                        }
                    }
                }
            }
        }
        false
    }

    pub fn hit_test_snowman(&self, pt: Pt, settings: &SnowSettings) -> Option<usize> {
        let hide_win = self.is_quiet_fullscreen(settings);
        for (i, sm) in self.snowmen.iter().enumerate().rev() {
            if hide_win && sm.attached_window_id.is_some() {
                continue;
            }
            if sm.hit_test(pt) {
                return Some(i);
            }
        }
        None
    }

    pub fn hit_test_snowball(&self, pt: Pt, settings: &SnowSettings) -> Option<usize> {
        let hide_win = self.is_quiet_fullscreen(settings);
        for (i, sb) in self.snowballs.iter().enumerate().rev() {
            if hide_win && sb.attached_window_id.is_some() {
                continue;
            }
            let r = (sb.radius * 1.35).max(16.0);
            if pt.x >= sb.x - r && pt.x <= sb.x + r && pt.y >= sb.y - r && pt.y <= sb.top_center_y() + r {
                return Some(i);
            }
        }
        None
    }

    pub fn pointer_down(&mut self, pt: Pt, settings: &SnowSettings, option_held: bool) {
        self.last_drag_point = pt;
        self.last_drag_velocity = Pt::ZERO;
        self.dragged_snowman_id = None;
        self.dragged_snowball_id = None;
        self.snap_preview = None;
        self.throw_aim = None;

        if let Some(idx) = self.hit_test_snowman(pt, settings) {
            self.snowmen[idx].is_being_dragged = true;
            self.snowmen[idx].attached_window_id = None;
            self.dragged_snowman_id = Some(self.snowmen[idx].id);
            self.drag_offset = Pt::new(pt.x - self.snowmen[idx].x, pt.y - self.snowmen[idx].y);
            self.snowmen[idx].bounce_amplitude = 0.22;
            return;
        }

        if let Some(idx) = self.hit_test_snowball(pt, settings) {
            if option_held {
                self.throw_aim = Some(ThrowAimPreview {
                    start: pt,
                    current: pt,
                    velocity: Pt::ZERO,
                });
                return;
            }
            self.snowballs[idx].is_being_dragged = true;
            self.snowballs[idx].is_thrown = false;
            self.snowballs[idx].attached_window_id = None;
            self.dragged_snowball_id = Some(self.snowballs[idx].id);
            self.drag_offset = Pt::new(pt.x - self.snowballs[idx].x, pt.y - self.snowballs[idx].y);
            self.update_snap_preview_for_ball_idx(idx, settings);
            return;
        }

        if self.is_point_on_snow(pt, settings) {
            let scooped = self.scoop_from_ground(pt.x, 18.0, 2.5);
            let ball = Snowball {
                id: next_entity_id(),
                x: pt.x,
                y: pt.y.max(self.ground_base_y + 10.0),
                vx: 0.0,
                vy: 0.0,
                radius: 10.0 + (scooped as f64).min(4.0),
                rotation: 0.0,
                is_being_dragged: true,
                is_thrown: false,
                squash_x: 1.0,
                squash_y: 1.0,
                stacked_children: Vec::new(),
                attached_window_id: None,
                attached_window_offset_x: 0.0,
            };
            let id = ball.id;
            self.snowballs.push(ball);
            self.dragged_snowball_id = Some(id);
            self.drag_offset = Pt::ZERO;
            let idx = self.snowballs.len() - 1;
            self.update_snap_preview_for_ball_idx(idx, settings);
        }
    }

    pub fn pointer_dragged(&mut self, pt: Pt, settings: &SnowSettings) {
        let dx = pt.x - self.last_drag_point.x;
        let dy = pt.y - self.last_drag_point.y;
        self.last_drag_velocity = Pt::new(dx * 60.0, dy * 60.0);
        self.last_drag_point = pt;

        if let Some(mut aim) = self.throw_aim.clone() {
            aim.current = pt;
            let pull_x = (aim.start.x - pt.x) * 4.8;
            let pull_y = (aim.start.y - pt.y) * 4.8;
            let speed = pull_x.hypot(pull_y);
            let max_s = 1350.0;
            if speed > max_s {
                let s = max_s / speed;
                aim.velocity = Pt::new(pull_x * s, pull_y * s);
            } else {
                aim.velocity = Pt::new(pull_x, pull_y);
            }
            self.throw_aim = Some(aim);
            return;
        }

        if let Some(sm_id) = self.dragged_snowman_id {
            if let Some(sm) = self.snowmen.iter_mut().find(|s| s.id == sm_id) {
                sm.x = (pt.x - self.drag_offset.x).clamp(24.0, (self.screen_size.width - 24.0).max(24.0));
                sm.y = (pt.y - self.drag_offset.y).max(self.ground_base_y);
                sm.vy = 0.0;
                sm.wave_boost = 0.8;
            }
            return;
        }

        if let Some(sb_id) = self.dragged_snowball_id {
            let Some(idx) = self.snowballs.iter().position(|b| b.id == sb_id) else {
                return;
            };
            self.snowballs[idx].x = pt.x - self.drag_offset.x;
            self.snowballs[idx].y = (pt.y - self.drag_offset.y).max(self.ground_base_y + self.snowballs[idx].radius * 0.5);
            let ball_pt = Pt::new(self.snowballs[idx].x, self.snowballs[idx].y);
            let dist = dx.hypot(dy);
            let r = self.snowballs[idx].radius;
            self.snowballs[idx].rotation -= dx / r.max(8.0);

            if self.snowballs[idx].stacked_children.is_empty() && dist > 1.0 && self.is_point_on_snow(ball_pt, settings) {
                let growth = dist * 0.14;
                self.snowballs[idx].radius = (r + growth).min(38.0);
                let _ = self.scoop_from_ground(ball_pt.x, 12.0, (growth * 0.25) as f32);
                if self.rng.chance(3) {
                    self.spawn_burst(
                        Pt::new(ball_pt.x, ball_pt.y - self.snowballs[idx].radius * 0.5),
                        2,
                        45.0,
                        false,
                    );
                }
            }
            self.update_snap_preview_for_ball_idx(idx, settings);
        }
    }

    pub fn pointer_up(&mut self, pt: Pt, settings: &SnowSettings) {
        if let Some(aim) = self.throw_aim.take() {
            if let Some(idx) = self.hit_test_snowball(aim.start, settings) {
                if aim.start.x.hypot(aim.start.y) >= 0.0 {
                    let pull_dist = (aim.start.x - pt.x).hypot(aim.start.y - pt.y);
                    if pull_dist > 14.0 {
                        self.snowballs[idx].is_being_dragged = false;
                        self.snowballs[idx].is_thrown = true;
                        self.snowballs[idx].attached_window_id = None;
                        self.snowballs[idx].vx = aim.velocity.x;
                        self.snowballs[idx].vy = aim.velocity.y;
                        let bx = self.snowballs[idx].x;
                        let by = self.snowballs[idx].y;
                        self.spawn_burst(Pt::new(bx, by), 8, 95.0, false);
                    }
                }
            }
            return;
        }

        if let Some(sm_id) = self.dragged_snowman_id.take() {
            if let Some(idx) = self.snowmen.iter().position(|s| s.id == sm_id) {
                self.snowmen[idx].is_being_dragged = false;
                let allow_win = settings.layer_mode == LayerMode::OverWindows && !self.is_quiet_fullscreen(settings);
                let (surf_y, surf_wid) = self.find_surface_y(
                    self.snowmen[idx].x,
                    self.snowmen[idx].y + 18.0,
                    None,
                    allow_win,
                );
                if (self.snowmen[idx].y - surf_y).abs() < 28.0 {
                    self.snowmen[idx].y = surf_y;
                    self.snowmen[idx].attached_window_id = surf_wid;
                    if let Some(wid) = surf_wid {
                        if let Some(ledge) = self.window_ledges.get(&wid) {
                            self.snowmen[idx].attached_window_offset_x = self.snowmen[idx].x - ledge.frame.min_x();
                        }
                    }
                    self.snowmen[idx].bounce_amplitude = 0.2;
                } else {
                    self.snowmen[idx].vy = self.last_drag_velocity.y.clamp(-120.0, 260.0);
                }
                self.snowmen_dirty = true;
            }
            self.dragged_snowball_id = None;
            self.snap_preview = None;
            return;
        }

        let Some(sb_id) = self.dragged_snowball_id.take() else {
            self.snap_preview = None;
            return;
        };

        let Some(dragged_idx) = self.snowballs.iter().position(|b| b.id == sb_id) else {
            self.snap_preview = None;
            return;
        };

        self.snowballs[dragged_idx].is_being_dragged = false;

        if let Some(preview) = self.snap_preview.take() {
            if let Some(target_idx) = self.snowballs.iter().position(|b| b.id == preview.target_ball_id) {
                if target_idx != dragged_idx {
                    let dragged = self.snowballs[dragged_idx].clone();
                    let target = &mut self.snowballs[target_idx];
                    if dragged.stacked_children.is_empty() && target.tier_count() < 3 {
                        target.stacked_children.push(dragged.radius);
                        target.squash_x = 1.18;
                        target.squash_y = 0.84;
                        let tier_count = target.tier_count();
                        let top_cy = target.top_center_y();
                        let tx = target.x;

                        if tier_count >= 3 {
                            let target_copy = target.clone();
                            let lo = dragged_idx.min(target_idx);
                            let hi = dragged_idx.max(target_idx);
                            self.snowballs.remove(hi);
                            self.snowballs.remove(lo);
                            self.promote_to_snowman(&target_copy, settings);
                        } else {
                            self.snowballs.remove(dragged_idx);
                            self.spawn_burst(Pt::new(tx, top_cy), 14, 110.0, true);
                        }
                        return;
                    }
                }
            }
        }

        self.snowballs[dragged_idx].vx = self.last_drag_velocity.x.clamp(-240.0, 240.0);
        self.snowballs[dragged_idx].vy = self.last_drag_velocity.y.clamp(-40.0, 220.0);
    }

    fn promote_to_snowman(&mut self, stacked: &Snowball, settings: &SnowSettings) {
        let mut all_r = vec![stacked.radius];
        all_r.extend_from_slice(&stacked.stacked_children);
        all_r.sort_by(|a, b| b.partial_cmp(a).unwrap_or(std::cmp::Ordering::Equal));

        let base_r = all_r[0].clamp(20.0, 38.0);
        let mid_r = (*all_r.get(1).unwrap_or(&(base_r * 0.72))).min(base_r * 0.86).clamp(15.0, 30.0);
        let head_r = (*all_r.get(2).unwrap_or(&(mid_r * 0.72))).min(mid_r * 0.85).clamp(11.0, 23.0);

        let allow_win = settings.layer_mode == LayerMode::OverWindows && !self.is_quiet_fullscreen(settings);
        let (surf_y, surf_wid) = self.find_surface_y(stacked.x, stacked.y, stacked.attached_window_id, allow_win);
        let offset_x = surf_wid
            .and_then(|w| self.window_ledges.get(&w))
            .map_or(0.0, |l| stacked.x - l.frame.min_x());

        let sm = Snowman::new(
            stacked.x,
            surf_y,
            base_r,
            mid_r,
            head_r,
            SnowmanStyle {
                hat: settings.default_hat,
                scarf: settings.default_scarf,
                accessory: settings.default_accessory,
            },
            surf_wid,
            offset_x,
        );
        let burst_y = sm.head_center_y();
        self.snowmen.push(sm);
        self.snowmen_dirty = true;
        self.spawn_burst(Pt::new(stacked.x, burst_y), 36, 175.0, true);
    }

    fn update_snap_preview_for_ball_idx(&mut self, dragged_idx: usize, settings: &SnowSettings) {
        let ball = &self.snowballs[dragged_idx];
        if !ball.stacked_children.is_empty() {
            self.snap_preview = None;
            return;
        }
        let hide_win = self.is_quiet_fullscreen(settings);
        let mut best: Option<SnapPreview> = None;
        let mut best_dist = f64::INFINITY;

        for (i, other) in self.snowballs.iter().enumerate() {
            if i == dragged_idx || other.tier_count() >= 3 || other.is_being_dragged || other.is_thrown {
                continue;
            }
            if hide_win && other.attached_window_id.is_some() {
                continue;
            }
            let socket_y = other.top_center_y() + ball.radius * 0.72;
            let d = (ball.x - other.x).hypot(ball.y - socket_y);
            let snap_thresh = other.radius + ball.radius + 32.0;
            if d <= snap_thresh && d < best_dist {
                best_dist = d;
                best = Some(SnapPreview {
                    target_ball_id: other.id,
                    x: other.x,
                    y: socket_y,
                    radius: ball.radius,
                });
            }
        }
        self.snap_preview = best;
    }

    // MARK: - Actions

    pub fn spawn_quick_snowman(&mut self, pt: Pt, settings: &SnowSettings) {
        let allow_win = settings.layer_mode == LayerMode::OverWindows && !self.is_quiet_fullscreen(settings);
        let x = pt.x.clamp(30.0, (self.screen_size.width - 30.0).max(30.0));
        let (surf_y, surf_wid) = self.find_surface_y(x, pt.y + 40.0, None, allow_win);
        let offset_x = surf_wid
            .and_then(|w| self.window_ledges.get(&w))
            .map_or(0.0, |l| x - l.frame.min_x());

        let sm = Snowman::new(
            x,
            surf_y,
            26.0,
            19.5,
            14.2,
            SnowmanStyle {
                hat: settings.default_hat,
                scarf: settings.default_scarf,
                accessory: settings.default_accessory,
            },
            surf_wid,
            offset_x,
        );
        let burst_y = sm.mid_center_y();
        self.snowmen.push(sm);
        self.snowmen_dirty = true;
        self.spawn_burst(Pt::new(x, burst_y), 32, 165.0, true);
    }

    pub fn trigger_wind_gust(&mut self, direction: f64) {
        self.gust_target = direction * 0.9;
        self.gust_timer = 2.5;
        for f in &mut self.snowflakes {
            f.vx += direction * self.rng.range(90.0, 220.0);
            f.vy += self.rng.range(-20.0, 45.0);
        }
        let wids: Vec<u64> = self.window_ledges.keys().copied().collect();
        for wid in wids {
            if let Some(mut ledge) = self.window_ledges.remove(&wid) {
                for i in 0..ledge.heights.len() {
                    if ledge.heights[i] > 2.0 {
                        let drop = ledge.heights[i] * 0.45;
                        ledge.heights[i] -= drop;
                        if self.rng.chance(4) {
                            let wx = ledge.frame.min_x() + (i as f64) * ledge.step;
                            let wy = ledge.frame.max_y() + ledge.heights[i] as f64;
                            self.burst_particles.push(BurstParticle {
                                x: wx,
                                y: wy,
                                vx: direction * self.rng.range(90.0, 190.0),
                                vy: self.rng.range(-20.0, 40.0),
                                radius: self.rng.range(2.0, 4.2),
                                age: 0.0,
                                max_age: 6.0,
                                is_sparkle: false,
                                gravity_scale: 0.55,
                                lands_on_ground: true,
                                deposit_amount: drop * 0.35,
                                flutter_phase: self.rng.range(0.0, PI * 2.0),
                                flutter_amp: self.rng.range(18.0, 38.0),
                                wind_sensitivity: 0.65,
                                spread_on_land: true,
                            });
                        }
                    }
                }
                self.window_ledges.insert(wid, ledge);
            }
        }
        for sm in &mut self.snowmen {
            sm.wave_boost = 1.0;
            sm.scarf_phase += 0.8;
        }
    }

    pub fn melt_all_snow(&mut self) {
        self.ground_heights.fill(0.0);
        for ledge in self.window_ledges.values_mut() {
            ledge.heights.fill(0.0);
        }
        self.splats.clear();
        self.snowballs.clear();
    }

    pub fn clear_snowmen(&mut self) {
        let centers: Vec<Pt> = self.snowmen.iter().map(|s| Pt::new(s.x, s.mid_center_y())).collect();
        for c in centers {
            self.spawn_burst(c, 22, 150.0, true);
        }
        self.snowmen.clear();
        self.snowballs.clear();
        self.snowmen_dirty = true;
    }

    pub fn randomize_snowman_style(&mut self, index: usize) {
        if index >= self.snowmen.len() {
            return;
        }
        let h_i = self.rng.int_range(1, HatStyle::ALL.len() as i32 - 1) as usize;
        let s_i = self.rng.int_range(1, ScarfStyle::ALL.len() as i32 - 1) as usize;
        let a_i = self.rng.int_range(0, AccessoryStyle::ALL.len() as i32 - 1) as usize;
        let sm = &mut self.snowmen[index];
        sm.style.hat = HatStyle::ALL[h_i];
        sm.style.scarf = ScarfStyle::ALL[s_i];
        sm.style.accessory = AccessoryStyle::ALL[a_i];
        sm.bounce_amplitude = 0.22;
        sm.wave_boost = 0.8;
        let cx = sm.x;
        let cy = sm.head_center_y();
        self.snowmen_dirty = true;
        self.spawn_burst(Pt::new(cx, cy), 14, 105.0, true);
    }

    pub fn spawn_burst(&mut self, point: Pt, count: usize, speed: f64, include_sparkles: bool) {
        for k in 0..count {
            let angle = self.rng.range(0.0, PI * 2.0);
            let spd = self.rng.range(speed * 0.3, speed);
            self.burst_particles.push(BurstParticle::simple(
                point.x,
                point.y,
                angle.cos() * spd,
                angle.sin() * spd + speed * 0.22,
                self.rng.range(2.0, 4.8),
                self.rng.range(0.45, 0.95),
                include_sparkles && (k % 3 == 0),
                0.9,
            ));
        }
    }
}
