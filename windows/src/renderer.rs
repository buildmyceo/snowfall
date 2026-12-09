use crate::canvas::{PixelCanvas, Rgba};
use crate::models::{AccessoryStyle, HatStyle, MiniTruckColor, ScarfStyle, Snowman};
use crate::settings::{LayerMode, SnowSettings};
use crate::simulation::SnowSimulation;

pub fn render_simulation(canvas: &mut PixelCanvas, sim: &SnowSimulation, settings: &SnowSettings) {
    canvas.clear();
    if canvas.width == 0 || canvas.height == 0 {
        return;
    }

    let flake_alpha = sim.falling_snow_alpha as f32;
    let quiet_fullscreen = sim.is_quiet_fullscreen(settings);

    // 1. Far snowflakes
    if flake_alpha > 0.005 {
        for f in &sim.snowflakes {
            if f.depth <= 0.55 {
                draw_flake(canvas, f.x as f32, f.y as f32, f.radius as f32, f.rotation as f32, f.opacity as f32 * flake_alpha, f.kind);
            }
        }
    }

    // 2. Terrain (ground snowbank + visible window caps + hanging icicles)
    render_terrain(canvas, sim, settings, quiet_fullscreen);

    // 3. Bulldozer (behind snowmen)
    if sim.has_snow_plow && settings.enable_bulldozer && sim.bulldozer.is_on_screen() {
        render_bulldozer(canvas, sim);
    }

    // 4. Snowballs & snap preview
    for b in &sim.snowballs {
        if quiet_fullscreen && b.attached_window_id.is_some() {
            continue;
        }
        canvas.fill_snow_sphere(
            b.x as f32,
            b.y as f32,
            (b.radius * b.squash_x) as f32,
            (b.radius * b.squash_y) as f32,
            0.0,
            1.0,
            false,
        );
        let mut cur_y = b.y + b.radius * 0.78;
        for &cr in &b.stacked_children {
            let cy = cur_y + cr * 0.72;
            canvas.fill_snow_sphere(
                b.x as f32,
                cy as f32,
                (cr * b.squash_x) as f32,
                (cr * b.squash_y) as f32,
                0.0,
                1.0,
                false,
            );
            cur_y = cy + cr * 0.76;
        }
    }

    if let Some(ref preview) = sim.snap_preview {
        canvas.fill_snow_sphere(preview.x as f32, preview.y as f32, preview.radius as f32, preview.radius as f32, 0.0, 0.95, true);
    }

    // 5. Snowmen
    for sm in &sim.snowmen {
        if quiet_fullscreen && sm.attached_window_id.is_some() {
            continue;
        }
        render_snowman(canvas, sm);
    }

    // 6. Rope Mini-Truck on window tops
    if settings.enable_bulldozer && sim.mini_truck.is_active() {
        render_mini_rope_truck(canvas, sim);
    }

    // 7. Splats & foreground snowflakes + burst particles
    for sp in &sim.splats {
        if quiet_fullscreen && sp.attached_window_id.is_some() {
            continue;
        }
        let fade = (1.0 - ((sp.age - (sp.max_age - 1.5)).max(0.0) / 1.5)) as f32;
        canvas.fill_circle(sp.x as f32, sp.y as f32, (sp.radius * 0.85) as f32, Rgba::white(fade.max(0.0) * 0.85));
        canvas.fill_circle(sp.x as f32 - 5.0, sp.y as f32 + 4.0, (sp.radius * 0.45) as f32, Rgba::white(fade.max(0.0) * 0.78));
        canvas.fill_circle(sp.x as f32 + 6.0, sp.y as f32 - 3.0, (sp.radius * 0.4) as f32, Rgba::white(fade.max(0.0) * 0.78));
    }

    if flake_alpha > 0.005 {
        for f in &sim.snowflakes {
            if f.depth > 0.55 {
                draw_flake(canvas, f.x as f32, f.y as f32, f.radius as f32, f.rotation as f32, f.opacity as f32 * flake_alpha, f.kind);
            }
        }
    }

    for p in &sim.burst_particles {
        let life_frac = (p.age / p.max_age.max(0.01)) as f32;
        let alpha = if p.lands_on_ground {
            (1.0 - ((life_frac - 0.85).max(0.0) / 0.15)).max(0.0) * 0.96
        } else {
            (1.0 - life_frac * life_frac).max(0.0)
        };
        if p.is_sparkle {
            canvas.draw_6point_flake(p.x as f32, p.y as f32, (p.radius * 1.25) as f32, (p.age * 3.0) as f32, Rgba::new(0.88, 0.96, 1.0, alpha));
        } else {
            canvas.fill_circle(p.x as f32, p.y as f32, p.radius as f32, Rgba::white(alpha));
        }
    }

    // 8. Slingshot preview
    if let Some(ref aim) = sim.throw_aim {
        let pull = (aim.start.x - aim.current.x).hypot(aim.start.y - aim.current.y);
        if pull >= 12.0 {
            for step in 1..=10 {
                let t = step as f64 * 0.06;
                let px = aim.start.x + aim.velocity.x * t;
                let py = aim.start.y + aim.velocity.y * t - 0.5 * 760.0 * t * t;
                let r = (5.2 - step as f64 * 0.3).max(2.2) as f32;
                let a = (0.85 - step as f64 * 0.06).max(0.1) as f32;
                canvas.fill_circle(px as f32, py as f32, r, Rgba::white(a));
            }
        }
    }
}

fn draw_flake(canvas: &mut PixelCanvas, x: f32, y: f32, radius: f32, rotation: f32, opacity: f32, kind: u8) {
    match kind {
        1 => canvas.draw_6point_flake(x, y, radius, rotation, Rgba::white(opacity)),
        2 => canvas.fill_radial_glow(x, y, radius * 1.35, Rgba::white(opacity * 0.85)),
        _ => canvas.fill_circle(x, y, radius, Rgba::white(opacity)),
    }
}

fn render_terrain(canvas: &mut PixelCanvas, sim: &SnowSimulation, settings: &SnowSettings, quiet_fullscreen: bool) {
    let base_y = sim.ground_base_y as f32;
    let w = canvas.width;

    // Ground snowbank rendered cleanly column-by-column using bilinear terrain sampling
    for px in 0..w {
        let h = sim.ground_height(px as f64 + 0.5) as f32;
        if h > 0.25 {
            canvas.draw_terrain_column(px, base_y, base_y + h, false);
        }
    }

    if settings.layer_mode == LayerMode::OverWindows && settings.accumulate_on_windows && !quiet_fullscreen {
        for &wid in &sim.ordered_window_ids {
            let Some(ledge) = sim.window_ledges.get(&wid) else {
                continue;
            };
            if ledge.heights.len() < 2 {
                continue;
            }
            let top_y = ledge.frame.max_y() as f32;
            let min_x = ledge.frame.min_x();

            for &(smin, smax) in &ledge.visible_spans {
                let x0 = (smin.floor().max(0.0) as usize).min(w);
                let x1 = (smax.ceil().min(w as f64) as usize).min(w);
                for px in x0..x1 {
                    let wx = px as f64 + 0.5;
                    let rel = ((wx - min_x) / ledge.step).clamp(0.0, (ledge.heights.len() - 1) as f64);
                    let i0 = rel.floor() as usize;
                    let i1 = (i0 + 1).min(ledge.heights.len() - 1);
                    let frac = (rel - i0 as f64) as f32;
                    let h = ledge.heights[i0] * (1.0 - frac) + ledge.heights[i1] * frac;
                    if h > 0.25 {
                        canvas.draw_terrain_column(px, top_y - 1.5, top_y + h, true);
                    }
                }
            }

            if settings.show_icicles {
                for i in 0..ledge.heights.len().saturating_sub(1) {
                    let h0 = ledge.heights[i];
                    if h0 > 3.5 && i < ledge.icicle_lengths.len() {
                        let seed = ledge.icicle_lengths[i];
                        if seed > 0.1 {
                            let icicle_h = (h0 * 1.45 * seed).min(20.0);
                            if icicle_h > 3.0 {
                                let x0 = (min_x + (i as f64) * ledge.step) as f32;
                                let mid_x = (x0 + 2.0) as f64;
                                if ledge.visible_spans.iter().any(|&(a, b)| mid_x >= a && mid_x <= b) {
                                    let iw = ledge.step as f32 * (0.45 + seed * 0.35);
                                    canvas.fill_triangle(
                                        (x0, top_y - 0.5),
                                        (x0 + iw, top_y - 0.5),
                                        (x0 + iw * 0.5, top_y - 0.5 - icicle_h),
                                        Rgba::new(0.84, 0.94, 1.0, 0.85),
                                    );
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

fn render_snowman(canvas: &mut PixelCanvas, sm: &Snowman) {
    let bounce = (sm.bounce_phase.sin() * sm.bounce_amplitude) as f32;
    let sq_x = 1.0 - bounce * 0.35;
    let sq_y = 1.0 + bounce * 0.35;
    let x = sm.x as f32;
    let y = sm.y as f32;
    let br = sm.base_radius as f32;
    let mr = sm.mid_radius as f32;
    let hr = sm.head_radius as f32;

    let base_cy = y + br * 0.88 * sq_y;
    let mid_cy = base_cy + (br + mr) * 0.74 * sq_y;
    let head_cy = mid_cy + (mr + hr) * 0.76 * sq_y;
    let blush = ((sm.blush_timer / 1.6).min(1.0)) as f32;

    // Twig arms behind torso
    let twig_col = Rgba::new(0.36, 0.22, 0.12, 1.0);
    let wave = (sm.wave_phase.sin() * (0.14 + sm.wave_boost * 0.42)) as f32;
    let l_end_x = x - mr * 1.95;
    let l_end_y = mid_cy + mr * (0.28 + wave);
    canvas.draw_capsule_line(x - mr * 0.82, mid_cy + mr * 0.15, l_end_x, l_end_y, (mr * 0.15).max(2.2), twig_col);
    let r_end_x = x + mr * 1.95;
    let r_end_y = mid_cy + mr * (0.28 - wave * 0.5);
    canvas.draw_capsule_line(x + mr * 0.82, mid_cy + mr * 0.15, r_end_x, r_end_y, (mr * 0.15).max(2.2), twig_col);

    // 3 snow spheres
    canvas.fill_snow_sphere(x, base_cy, br * sq_x, br * sq_y, 0.0, 1.0, false);
    canvas.fill_snow_sphere(x, mid_cy, mr * sq_x, mr * sq_y, 0.0, 1.0, false);
    canvas.fill_snow_sphere(x, head_cy, hr * sq_x, hr * sq_y, blush, 1.0, false);

    // Coal buttons
    let coal = Rgba::new(0.11, 0.12, 0.16, 1.0);
    canvas.fill_circle(x, mid_cy + mr * 0.34, (mr * 0.11).max(2.0), coal);
    canvas.fill_circle(x, mid_cy, (mr * 0.11).max(2.0), coal);
    canvas.fill_circle(x, mid_cy - mr * 0.34, (mr * 0.11).max(2.0), coal);

    // Scarf
    if sm.style.scarf != ScarfStyle::None {
        let scarf_col = match sm.style.scarf {
            ScarfStyle::None => Rgba::white(0.0),
            ScarfStyle::Crimson => Rgba::new(0.88, 0.16, 0.22, 1.0),
            ScarfStyle::Glacier => Rgba::new(0.16, 0.56, 0.94, 1.0),
            ScarfStyle::Evergreen => Rgba::new(0.14, 0.62, 0.34, 1.0),
            ScarfStyle::Gold => Rgba::new(0.95, 0.68, 0.16, 1.0),
        };
        let neck_y = mid_cy + mr * 0.72;
        let tail_sway = (sm.scarf_phase.sin() * 3.8) as f32;
        canvas.draw_capsule_line(
            x + hr * 0.38,
            neck_y - hr * 0.06,
            x + hr * (0.98 + tail_sway * 0.04),
            neck_y - hr * 1.12 + tail_sway * 0.35,
            (hr * 0.34).max(3.5),
            scarf_col,
        );
        canvas.fill_rounded_rect(x, neck_y, hr * 1.92, hr * 0.44, hr * 0.20, 0.0, scarf_col);
    }

    // Rosy cheeks + Eyes + Mouth
    let cheek_a = (0.36 + blush * 0.45).min(0.85);
    canvas.fill_circle(x - hr * 0.48, head_cy - hr * 0.08, hr * 0.16, Rgba::new(1.0, 0.45, 0.52, cheek_a));
    canvas.fill_circle(x + hr * 0.48, head_cy - hr * 0.08, hr * 0.16, Rgba::new(1.0, 0.45, 0.52, cheek_a));

    let eye_y = head_cy + hr * 0.20 + sm.look_offset_y as f32;
    let ex_off = sm.look_offset_x as f32;
    let eye_r = (hr * 0.13).max(1.8);
    if sm.is_blinking {
        canvas.draw_capsule_line(x - hr * 0.36 - eye_r, eye_y, x - hr * 0.36 + eye_r, eye_y, 1.8, coal);
        canvas.draw_capsule_line(x + hr * 0.36 - eye_r, eye_y, x + hr * 0.36 + eye_r, eye_y, 1.8, coal);
    } else {
        canvas.fill_circle(x - hr * 0.36 + ex_off, eye_y, eye_r, coal);
        canvas.fill_circle(x + hr * 0.36 + ex_off, eye_y, eye_r, coal);
    }

    // Smile dots
    for &dot_x in &[-0.28f32, -0.14, 0.0, 0.14, 0.28] {
        let arc_y = -0.34 - (0.30 * 0.30 - dot_x * dot_x).max(0.0).sqrt() * 0.25;
        canvas.fill_circle(x + hr * dot_x, head_cy + hr * arc_y, (hr * 0.065).max(1.2), coal);
    }

    // Orange Carrot Nose
    canvas.fill_triangle(
        (x, head_cy + hr * 0.08),
        (x, head_cy - hr * 0.10),
        (x + hr * 0.72, head_cy - hr * 0.03),
        Rgba::new(0.98, 0.48, 0.12, 1.0),
    );

    // Accessories
    match sm.style.accessory {
        AccessoryStyle::Classic => {}
        AccessoryStyle::Sunglasses => {
            let frame_col = Rgba::new(0.08, 0.09, 0.12, 0.96);
            canvas.fill_rounded_rect(x - hr * 0.35, head_cy + hr * 0.20, hr * 0.56, hr * 0.34, 2.5, 0.0, frame_col);
            canvas.fill_rounded_rect(x + hr * 0.35, head_cy + hr * 0.20, hr * 0.56, hr * 0.34, 2.5, 0.0, frame_col);
            canvas.draw_capsule_line(x - hr * 0.08, head_cy + hr * 0.22, x + hr * 0.08, head_cy + hr * 0.22, 2.2, frame_col);
        }
        AccessoryStyle::Pipe => {
            canvas.draw_capsule_line(x - hr * 0.18, head_cy - hr * 0.34, x - hr * 0.76, head_cy - hr * 0.46, 2.4, twig_col);
            canvas.fill_rounded_rect(x - hr * 0.78, head_cy - hr * 0.36, hr * 0.24, hr * 0.28, 2.0, 0.0, twig_col);
        }
        AccessoryStyle::CandyCane => {
            canvas.draw_capsule_line(r_end_x, r_end_y - mr * 0.45, r_end_x, r_end_y + mr * 0.42, 3.2, Rgba::new(0.92, 0.14, 0.18, 1.0));
            canvas.fill_circle(r_end_x + 3.0, r_end_y + mr * 0.44, 3.2, Rgba::white(0.98));
        }
        AccessoryStyle::Bowtie => {
            let bt = Rgba::new(0.88, 0.14, 0.24, 1.0);
            let neck = mid_cy + mr * 0.72;
            canvas.fill_triangle((x, neck), (x - hr * 0.46, neck + hr * 0.22), (x - hr * 0.46, neck - hr * 0.22), bt);
            canvas.fill_triangle((x, neck), (x + hr * 0.46, neck + hr * 0.22), (x + hr * 0.46, neck - hr * 0.22), bt);
            canvas.fill_circle(x, neck, hr * 0.13, Rgba::new(0.98, 0.76, 0.20, 1.0));
        }
    }

    // Hats
    let crown_base_y = head_cy + hr * 0.78;
    match sm.style.hat {
        HatStyle::None => {}
        HatStyle::TopHat => {
            let dark = Rgba::new(0.11, 0.12, 0.16, 1.0);
            canvas.fill_rounded_rect(x, crown_base_y, hr * 1.95, hr * 0.28, 2.5, 0.0, dark);
            canvas.fill_rounded_rect(x, crown_base_y + hr * 0.65, hr * 1.24, hr * 1.15, 3.5, 0.0, dark);
            canvas.fill_rounded_rect(x, crown_base_y + hr * 0.24, hr * 1.26, hr * 0.22, 1.0, 0.0, Rgba::new(0.84, 0.16, 0.22, 1.0));
            canvas.fill_rounded_rect(x, crown_base_y + hr * 0.24, hr * 0.24, hr * 0.24, 1.0, 0.0, Rgba::new(0.96, 0.78, 0.24, 1.0));
        }
        HatStyle::SantaHat => {
            canvas.fill_triangle(
                (x - hr * 0.92, crown_base_y),
                (x + hr * 0.92, crown_base_y),
                (x + hr * 0.28, crown_base_y + hr * 1.45),
                Rgba::new(0.88, 0.14, 0.18, 1.0),
            );
            canvas.fill_rounded_rect(x, crown_base_y, hr * 1.98, hr * 0.36, 4.0, 0.0, Rgba::white(0.99));
            canvas.fill_circle(x + hr * 0.30, crown_base_y + hr * 1.44, hr * 0.26, Rgba::white(0.99));
        }
        HatStyle::Beanie => {
            canvas.fill_ellipse(x, crown_base_y + hr * 0.30, hr * 0.92, hr * 0.72, 0.0, Rgba::new(0.86, 0.30, 0.14, 1.0));
            canvas.fill_rounded_rect(x, crown_base_y + hr * 0.04, hr * 1.90, hr * 0.34, 4.0, 0.0, Rgba::new(0.70, 0.22, 0.10, 1.0));
            canvas.fill_circle(x, crown_base_y + hr * 1.05, hr * 0.24, Rgba::new(0.96, 0.56, 0.22, 1.0));
        }
        HatStyle::Crown => {
            let gold = Rgba::new(0.96, 0.76, 0.18, 1.0);
            let h = hr * 0.90;
            let base = crown_base_y - 2.0;
            canvas.fill_rounded_rect(x, base + h * 0.22, hr * 1.44, h * 0.44, 2.0, 0.0, gold);
            canvas.fill_triangle((x - hr * 0.72, base + h * 0.4), (x - hr * 0.24, base + h * 0.4), (x - hr * 0.62, base + h), gold);
            canvas.fill_triangle((x - hr * 0.32, base + h * 0.4), (x + hr * 0.32, base + h * 0.4), (x, base + h * 1.1), gold);
            canvas.fill_triangle((x + hr * 0.24, base + h * 0.4), (x + hr * 0.72, base + h * 0.4), (x + hr * 0.62, base + h), gold);
            canvas.fill_circle(x, base + h * 0.24, hr * 0.12, Rgba::new(0.90, 0.14, 0.28, 1.0));
        }
        HatStyle::Earmuffs => {
            let band = Rgba::new(0.18, 0.22, 0.32, 1.0);
            canvas.draw_capsule_line(x - hr * 0.92, head_cy + hr * 0.18, x - hr * 0.48, head_cy + hr * 0.98, 3.2, band);
            canvas.draw_capsule_line(x - hr * 0.48, head_cy + hr * 0.98, x + hr * 0.48, head_cy + hr * 0.98, 3.2, band);
            canvas.draw_capsule_line(x + hr * 0.48, head_cy + hr * 0.98, x + hr * 0.92, head_cy + hr * 0.18, 3.2, band);
            let cuff = Rgba::new(0.30, 0.62, 0.98, 1.0);
            canvas.fill_circle(x - hr * 0.96, head_cy + hr * 0.10, hr * 0.34, cuff);
            canvas.fill_circle(x + hr * 0.96, head_cy + hr * 0.10, hr * 0.34, cuff);
        }
    }
}

fn render_bulldozer(canvas: &mut PixelCanvas, sim: &SnowSimulation) {
    let b = &sim.bulldozer;
    let cx = b.x as f32;
    let dir = b.direction as f32;
    let ground_under = sim.ground_height(b.x);
    let cy = (sim.ground_base_y + ground_under.min(5.0) + b.sprite_height * 0.345 + b.bob_offset) as f32;
    let w = b.sprite_width as f32;
    let h = b.sprite_height as f32;
    let pitch = b.pitch_angle as f32;

    let paint = Rgba::new(0.92, 0.14, 0.20, 1.0);
    let dark = Rgba::new(0.10, 0.15, 0.24, 1.0);
    let glass = Rgba::new(0.14, 0.26, 0.40, 0.94);

    // Body + Cab + Nose
    canvas.fill_rounded_rect(cx - dir * w * 0.08, cy - h * 0.02, w * 0.56, h * 0.28, 7.0, pitch, paint);
    canvas.fill_rounded_rect(cx - dir * w * 0.03, cy + h * 0.16, w * 0.28, h * 0.26, 6.0, pitch, paint);
    canvas.fill_rounded_rect(cx - dir * w * 0.02, cy + h * 0.17, w * 0.21, h * 0.18, 4.0, pitch, glass);

    // Front bucket / blade + collected snow heap
    let blade_cx = cx + dir * w * 0.34;
    let blade_cy = cy - h * 0.12;
    canvas.fill_rounded_rect(blade_cx, blade_cy, w * 0.20, h * 0.24, 4.0, pitch, dark);
    canvas.draw_capsule_line(cx + dir * w * 0.05, cy - h * 0.04, blade_cx - dir * 5.0, blade_cy, 5.5, paint);

    if b.scoop_snow_amount > 0.04 {
        let s = (0.35 + 0.65 * b.scoop_snow_amount) as f32;
        canvas.fill_ellipse(blade_cx + dir * w * 0.04, blade_cy + h * 0.08, w * 0.15 * s, h * 0.11 * s, 0.0, Rgba::white(0.98));
    }

    // Two wheels
    let r1 = w * 0.165;
    let r2 = w * 0.135;
    let rw_x = cx - dir * w * 0.24;
    let rw_y = cy - h * 0.18;
    let fw_x = cx - dir * w * 0.01;
    let fw_y = cy - h * 0.20;
    draw_truck_wheel(canvas, rw_x, rw_y, r1, b.wheel_rotation as f32, paint, dark);
    draw_truck_wheel(canvas, fw_x, fw_y, r2, b.wheel_rotation as f32 * 1.15, paint, dark);

    // Flashing beacon
    let pulse = (b.beacon_phase.sin().max(0.0) * 0.85) as f32;
    if pulse > 0.05 {
        canvas.fill_radial_glow(cx + dir * w * 0.02, cy + h * 0.32, w * 0.16, Rgba::new(1.0, 0.35, 0.20, pulse));
    }
}

fn render_mini_rope_truck(canvas: &mut PixelCanvas, sim: &SnowSimulation) {
    let m = &sim.mini_truck;
    let w = m.sprite_width as f32;
    let h = m.sprite_height as f32;
    let dir = m.direction as f32;
    let cx = m.x as f32;
    let cy = (m.y + h as f64 * 0.367 + m.bob_offset) as f32;

    let paint = match m.color {
        MiniTruckColor::CrimsonRed => Rgba::new(0.96, 0.14, 0.28, 1.0),
        MiniTruckColor::SunnyYellow => Rgba::new(1.0, 0.78, 0.14, 1.0),
    };
    let dark = Rgba::new(0.10, 0.15, 0.24, 1.0);
    let glass = Rgba::new(0.14, 0.26, 0.40, 0.94);

    // 1. Braided rope stretching from top of screen down to roof hook
    let hook_x = cx - dir * w * 0.07;
    let hook_y = cy + h * 0.305;
    let anchor_x = m.rope_anchor_x as f32;
    let anchor_y = canvas.height as f32 + 4.0;
    canvas.draw_capsule_line(anchor_x, anchor_y, hook_x, hook_y, 3.6, Rgba::new(0.55, 0.39, 0.22, 0.98));
    canvas.draw_capsule_line(anchor_x, anchor_y, hook_x, hook_y, 1.6, Rgba::new(0.82, 0.66, 0.42, 0.95));

    let dx = anchor_x - hook_x;
    let dy = (anchor_y - hook_y).max(4.0);
    let tilt = (-dx).atan2(dy) * 0.35;

    // 2. Paintable body & cab
    canvas.fill_rounded_rect(cx - dir * w * 0.08, cy - h * 0.04, w * 0.56, h * 0.26, 5.0, tilt, paint);
    canvas.fill_rounded_rect(cx - dir * w * 0.02, cy + h * 0.14, w * 0.29, h * 0.26, 4.0, tilt, paint);
    canvas.fill_rounded_rect(cx - dir * w * 0.01, cy + h * 0.15, w * 0.22, h * 0.18, 3.0, tilt, glass);

    // Blade + collected scoop heap
    let blade_cx = cx + dir * w * 0.33;
    let blade_cy = cy - h * 0.14;
    canvas.fill_rounded_rect(blade_cx, blade_cy, w * 0.18, h * 0.22, 3.0, tilt, dark);
    if m.scoop_snow_amount > 0.04 {
        let s = (0.36 + 0.74 * m.scoop_snow_amount) as f32;
        canvas.fill_ellipse(blade_cx + dir * w * 0.04, blade_cy + h * 0.08, w * 0.18 * s, h * 0.14 * s, tilt, Rgba::white(0.98));
    }

    // 3. Wheels
    let rw_x = cx - dir * w * 0.258;
    let rw_y = m.y as f32 + h * 0.148;
    let fw_x = cx - dir * w * 0.023;
    let fw_y = m.y as f32 + h * 0.125;
    draw_truck_wheel(canvas, rw_x, rw_y, w * 0.142, m.wheel_rotation as f32, paint, dark);
    draw_truck_wheel(canvas, fw_x, fw_y, w * 0.122, m.wheel_rotation as f32 * 1.15, paint, dark);

    // 4. Beacon glow
    let pulse = (m.beacon_phase.sin().max(0.0) * 0.78) as f32;
    if pulse > 0.05 {
        canvas.fill_radial_glow(cx + dir * w * 0.015, cy + h * 0.31, w * 0.12, Rgba::new(1.0, 0.85, 0.25, pulse));
    }
}

fn draw_truck_wheel(canvas: &mut PixelCanvas, cx: f32, cy: f32, r: f32, rot: f32, rim: Rgba, tire: Rgba) {
    canvas.fill_circle(cx, cy, r, tire);
    canvas.fill_circle(cx, cy, r * 0.52, rim);
    canvas.fill_circle(cx, cy, r * 0.18, tire);
    for k in 0..3 {
        let a = rot + (k as f32) * (std::f32::consts::PI / 3.0);
        let dx = a.cos() * r * 0.45;
        let dy = a.sin() * r * 0.45;
        canvas.draw_capsule_line(cx - dx, cy - dy, cx + dx, cy + dy, 1.5, tire);
    }
}
