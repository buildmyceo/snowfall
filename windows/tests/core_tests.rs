use snowfall_win_core::canvas::PixelCanvas;
use snowfall_win_core::models::{HatStyle, MiniTruckPhase, PlowPhase, Pt, Rect, ScarfStyle, Size, TrackedWindow};
use snowfall_win_core::persistence::{deserialize_state, serialize_state, AppState};
use snowfall_win_core::renderer::render_simulation;
use snowfall_win_core::settings::{LayerMode, SnowSettings};
use snowfall_win_core::simulation::SnowSimulation;
use snowfall_win_core::window_geometry::{compute_visible_ledges, is_full_screen_covering, RawWindow};

#[test]
fn direct_snow_picking_and_three_ball_snowman() {
    let settings = SnowSettings::default();
    let mut sim = SnowSimulation::new(Size::new(1280.0, 800.0), 0.0, Vec::new(), false);

    sim.pointer_down(Pt::new(200.0, 14.0), &settings, false);
    for x in (210..=330).step_by(12) {
        sim.pointer_dragged(Pt::new(x as f64, 14.0), &settings);
    }
    sim.pointer_up(Pt::new(330.0, 14.0), &settings);

    sim.pointer_down(Pt::new(500.0, 14.0), &settings, false);
    for x in (510..=590).step_by(12) {
        sim.pointer_dragged(Pt::new(x as f64, 14.0), &settings);
    }
    sim.pointer_dragged(Pt::new(330.0, 52.0), &settings);
    sim.pointer_up(Pt::new(330.0, 52.0), &settings);
    assert_eq!(sim.snowballs.len(), 1);
    assert_eq!(sim.snowballs[0].tier_count(), 2);

    sim.pointer_down(Pt::new(700.0, 14.0), &settings, false);
    sim.pointer_dragged(Pt::new(330.0, 86.0), &settings);
    sim.pointer_up(Pt::new(330.0, 86.0), &settings);

    assert_eq!(sim.snowmen.len(), 1);
    assert!(sim.snowballs.is_empty());
}

#[test]
fn dropping_snowman_from_height_breaks_and_adds_ground_snow() {
    let mut settings = SnowSettings::default();
    settings.is_snowing = false;
    let mut sim = SnowSimulation::new(Size::new(1280.0, 800.0), 0.0, Vec::new(), false);
    sim.spawn_quick_snowman(Pt::new(400.0, 20.0), &settings);
    let ground_before = sim.ground_height(400.0);

    sim.pointer_down(Pt::new(400.0, 40.0), &settings, false);
    sim.pointer_dragged(Pt::new(400.0, 460.0), &settings);
    sim.pointer_up(Pt::new(400.0, 460.0), &settings);

    for _ in 0..80 {
        sim.step(0.02, &settings);
    }
    assert!(sim.snowmen.is_empty());
    assert!(sim.ground_height(400.0) > ground_before + 6.0);
}

#[test]
fn bulldozer_plows_ground_and_protects_snowmen() {
    let mut settings = SnowSettings::default();
    settings.is_snowing = false;
    settings.plow_height_limit = 16.0;
    let mut sim = SnowSimulation::new(Size::new(900.0, 600.0), 0.0, Vec::new(), true);
    sim.spawn_quick_snowman(Pt::new(450.0, 10.0), &settings);
    sim.bulldozer.auto_cooldown = 0.0;
    sim.step(0.02, &settings);
    assert_eq!(sim.bulldozer.phase, PlowPhase::DrivingAcross);

    for _ in 0..500 {
        sim.step(0.025, &settings);
        if sim.bulldozer.phase == PlowPhase::IdleOffscreen {
            break;
        }
    }
    assert_eq!(sim.bulldozer.phase, PlowPhase::IdleOffscreen);
    assert_eq!(sim.snowmen.len(), 1);
    assert!(sim.ground_height(200.0) < 12.0);
}

#[test]
fn mini_truck_collects_window_snow_and_drops_to_ground() {
    let mut settings = SnowSettings::default();
    settings.is_snowing = false;
    settings.auto_plow_snow = false;
    let mut sim = SnowSimulation::new(Size::new(900.0, 600.0), 0.0, Vec::new(), true);
    let win = TrackedWindow {
        window_id: 77,
        rect: Rect::new(150.0, 120.0, 420.0, 320.0),
        visible_top_spans: vec![(150.0, 570.0)],
    };
    sim.sync_tracked_windows(&[win], true, 0.016, true);

    for &dx in &[220.0, 320.0, 420.0] {
        sim.pointer_down(Pt::new(dx, 10.0), &settings, false);
        sim.pointer_dragged(Pt::new(dx, 480.0), &settings);
        sim.pointer_up(Pt::new(dx, 480.0), &settings);
        for _ in 0..45 {
            sim.step(0.02, &settings);
        }
    }

    let ground_before: f32 = sim.ground_heights.iter().sum();
    assert!(sim.trigger_mini_truck_plow(1.0, 0.2));

    let mut max_scoop = 0.0f64;
    let mut saw_fall_clump = false;
    for _ in 0..600 {
        sim.step(0.025, &settings);
        if sim.mini_truck.phase == MiniTruckPhase::ClearingWindow {
            max_scoop = max_scoop.max(sim.mini_truck.scoop_snow_amount);
        }
        if sim.burst_particles.iter().any(|p| p.lands_on_ground && p.deposit_amount > 0.0) {
            saw_fall_clump = true;
        }
    }
    let ground_after: f32 = sim.ground_heights.iter().sum();
    assert!(max_scoop > 0.25);
    assert!(saw_fall_clump);
    assert!(ground_after > ground_before + 5.0);
}

#[test]
fn window_shake_sheds_and_spreads_to_ground() {
    let mut settings = SnowSettings::default();
    settings.is_snowing = false;
    let mut sim = SnowSimulation::new(Size::new(1000.0, 700.0), 0.0, Vec::new(), false);
    let base = Rect::new(220.0, 140.0, 380.0, 320.0);
    sim.sync_tracked_windows(
        &[TrackedWindow {
            window_id: 91,
            rect: base,
            visible_top_spans: vec![(220.0, 600.0)],
        }],
        true,
        0.016,
        true,
    );
    for &dx in &[290.0, 390.0, 490.0] {
        sim.pointer_down(Pt::new(dx, 10.0), &settings, false);
        sim.pointer_dragged(Pt::new(dx, 500.0), &settings);
        sim.pointer_up(Pt::new(dx, 500.0), &settings);
        for _ in 0..45 {
            sim.step(0.02, &settings);
        }
    }

    let before_ledge: f32 = sim.window_ledges.get(&91).unwrap().heights.iter().sum();
    let ground_before: f32 = sim.ground_heights.iter().sum();

    let mut max_spread = 0.0f64;
    for dx in [22.0, -26.0, 28.0, -24.0, 24.0, -22.0, 18.0, -16.0] {
        let f = Rect::new(base.x + dx, base.y, base.width, base.height);
        sim.sync_tracked_windows(
            &[TrackedWindow {
                window_id: 91,
                rect: f,
                visible_top_spans: vec![(f.min_x(), f.max_x())],
            }],
            true,
            0.016,
            true,
        );
        sim.step(0.016, &settings);
        let falling: Vec<_> = sim.burst_particles.iter().filter(|p| p.lands_on_ground && p.spread_on_land).collect();
        if falling.len() >= 4 {
            let min_x = falling.iter().map(|p| p.x).fold(f64::INFINITY, f64::min);
            let max_x = falling.iter().map(|p| p.x).fold(f64::NEG_INFINITY, f64::max);
            max_spread = max_spread.max(max_x - min_x);
        }
    }
    let after_ledge: f32 = sim.window_ledges.get(&91).unwrap().heights.iter().sum();
    assert!(after_ledge < before_ledge * 0.85);
    assert!(max_spread > 140.0);

    for _ in 0..240 {
        sim.step(0.02, &settings);
    }
    let ground_after: f32 = sim.ground_heights.iter().sum();
    assert!(ground_after > ground_before + 3.0);
}

#[test]
fn fullscreen_occlusion_and_persistence_and_renderer_work() {
    let front = RawWindow {
        window_id: 1,
        rect: Rect::new(400.0, 100.0, 250.0, 350.0),
    };
    let back = RawWindow {
        window_id: 2,
        rect: Rect::new(200.0, 100.0, 700.0, 350.0),
    };
    let ledges = compute_visible_ledges(&[front.clone(), back.clone()], Size::new(1440.0, 900.0), 870.0);
    assert_eq!(ledges.len(), 2);
    assert_eq!(ledges[1].visible_top_spans.len(), 2);

    // Maximized normal window above the Windows taskbar should still keep snow falling
    assert!(!is_full_screen_covering(
        &[RawWindow {
            window_id: 8,
            rect: Rect::new(0.0, 48.0, 1920.0, 1032.0),
        }],
        Size::new(1920.0, 1080.0),
        Rect::new(0.0, 48.0, 1920.0, 1032.0),
    ));

    // True full-screen window covering entire screen & taskbar
    assert!(is_full_screen_covering(
        &[RawWindow {
            window_id: 9,
            rect: Rect::new(0.0, 0.0, 1920.0, 1080.0),
        }],
        Size::new(1920.0, 1080.0),
        Rect::new(0.0, 48.0, 1920.0, 1032.0),
    ));

    let mut state = AppState::default();
    state.settings.layer_mode = LayerMode::OverWindows;
    state.settings.default_hat = HatStyle::SantaHat;
    state.settings.default_scarf = ScarfStyle::Glacier;
    let raw = serialize_state(&state);
    let parsed = deserialize_state(&raw);
    assert_eq!(parsed.settings.default_hat, HatStyle::SantaHat);
    assert_eq!(parsed.settings.default_scarf, ScarfStyle::Glacier);

    let mut sim = SnowSimulation::new(Size::new(320.0, 200.0), 0.0, Vec::new(), true);
    sim.spawn_quick_snowman(Pt::new(160.0, 20.0), &state.settings);
    sim.trigger_bulldozer_plow();
    sim.step(0.016, &state.settings);
    let mut canvas = PixelCanvas::new(320, 200);
    render_simulation(&mut canvas, &sim, &state.settings);
    assert!(canvas.pixels.iter().any(|&p| p != 0));
}
