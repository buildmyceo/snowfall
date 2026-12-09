use crate::models::{Rect, Size, TrackedWindow};

#[derive(Debug, Clone)]
pub struct RawWindow {
    pub window_id: u64,
    pub rect: Rect, // screen-local coords, y=0 at bottom
}

/// Subtract `occluders` from `[base_min, base_max]`, returning remaining visible intervals.
pub fn subtract_union(base_min: f64, base_max: f64, occluders: &[(f64, f64)]) -> Vec<(f64, f64)> {
    if base_max <= base_min {
        return Vec::new();
    }
    let mut intervals = vec![(base_min, base_max)];
    for &(occ_min, occ_max) in occluders {
        if occ_max <= occ_min {
            continue;
        }
        let mut next = Vec::with_capacity(intervals.len());
        for (a, b) in intervals {
            if occ_max <= a || occ_min >= b {
                next.push((a, b));
            } else {
                if occ_min > a {
                    next.push((a, occ_min));
                }
                if occ_max < b {
                    next.push((occ_max, b));
                }
            }
        }
        intervals = next;
        if intervals.is_empty() {
            break;
        }
    }
    intervals.into_iter().filter(|(a, b)| b - a >= 18.0).collect()
}

/// Computes visible top edges of front-to-back windows sorted by occlusion.
pub fn compute_visible_ledges(
    windows_front_to_back: &[RawWindow],
    screen_size: Size,
    max_allowed_top_y: f64,
) -> Vec<TrackedWindow> {
    let mut results = Vec::new();

    for (idx, win) in windows_front_to_back.iter().enumerate() {
        let r = win.rect;
        if r.width < 90.0 || r.height < 60.0 {
            continue;
        }
        if r.max_y() < 30.0 || r.max_y() > max_allowed_top_y {
            continue;
        }
        if r.max_x() < 20.0 || r.min_x() > screen_size.width - 20.0 {
            continue;
        }

        let top_y = r.max_y();
        let clamped_min_x = r.min_x().max(0.0);
        let clamped_max_x = r.max_x().min(screen_size.width);
        if clamped_max_x - clamped_min_x < 24.0 {
            continue;
        }

        let mut occluders = Vec::new();
        for above in &windows_front_to_back[..idx] {
            let ar = above.rect;
            if ar.max_y() >= top_y - 2.0 && ar.min_y() <= top_y + 10.0 {
                occluders.push((ar.min_x(), ar.max_x()));
            }
        }

        let visible_spans = subtract_union(clamped_min_x, clamped_max_x, &occluders);
        if !visible_spans.is_empty() {
            results.push(TrackedWindow {
                window_id: win.window_id,
                rect: r,
                visible_top_spans: visible_spans,
            });
        }
    }

    results
}

/// Detects whether any normal app window fills essentially the whole monitor.
pub fn is_full_screen_covering(
    windows_front_to_back: &[RawWindow],
    screen_size: Size,
    work_area_local: Rect,
) -> bool {
    for w in windows_front_to_back {
        let r = w.rect;
        let covers_screen = r.width >= screen_size.width - 12.0
            && r.height >= screen_size.height - 12.0
            && r.min_x() <= 8.0
            && r.min_y() <= 8.0;
        let covers_work_area = r.width >= screen_size.width - 12.0
            && r.height >= work_area_local.height - 2.0
            && r.min_y() <= work_area_local.min_y() + 2.0
            && r.max_y() >= screen_size.height - 8.0;
        if covers_screen || covers_work_area {
            return true;
        }
    }
    false
}
