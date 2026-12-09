/// High-speed 32-bit premultiplied BGRA pixel canvas for Win32 UpdateLayeredWindow.
/// Coordinate convention for draw calls matches SnowSimulation:
/// `x` = left-to-right (0..width), `sim_y` = bottom-to-top (0..height).
pub struct PixelCanvas {
    pub width: usize,
    pub height: usize,
    /// Little-endian BGRA premultiplied pixels (`B | G<<8 | R<<16 | A<<24`).
    pub pixels: Vec<u32>,
}

#[derive(Debug, Clone, Copy)]
pub struct Rgba {
    pub r: f32,
    pub g: f32,
    pub b: f32,
    pub a: f32,
}

impl Rgba {
    pub const fn new(r: f32, g: f32, b: f32, a: f32) -> Self {
        Self { r, g, b, a }
    }
    pub const fn white(a: f32) -> Self {
        Self { r: 1.0, g: 1.0, b: 1.0, a }
    }
}

impl PixelCanvas {
    pub fn new(width: usize, height: usize) -> Self {
        Self {
            width,
            height,
            pixels: vec![0; width.saturating_mul(height)],
        }
    }

    pub fn resize(&mut self, width: usize, height: usize) {
        if self.width != width || self.height != height {
            self.width = width;
            self.height = height;
            self.pixels.resize(width.saturating_mul(height), 0);
        }
    }

    pub fn clear(&mut self) {
        self.pixels.fill(0);
    }

    #[inline(always)]
    fn sim_to_screen_y(&self, sim_y: f32) -> f32 {
        (self.height as f32) - sim_y
    }

    #[inline(always)]
    fn blend_pixel(&mut self, px: usize, py: usize, r: f32, g: f32, b: f32, a: f32) {
        if a <= 0.002 {
            return;
        }
        let a = a.min(1.0);
        let idx = py * self.width + px;
        let dst = self.pixels[idx];
        let src_r = r * a;
        let src_g = g * a;
        let src_b = b * a;

        if a >= 0.996 {
            let ua = 255u32;
            let ur = (src_r * 255.0 + 0.5).clamp(0.0, 255.0) as u32;
            let ug = (src_g * 255.0 + 0.5).clamp(0.0, 255.0) as u32;
            let ub = (src_b * 255.0 + 0.5).clamp(0.0, 255.0) as u32;
            self.pixels[idx] = (ua << 24) | (ur << 16) | (ug << 8) | ub;
            return;
        }

        let inv_a = 1.0 - a;
        let db = (dst & 0xFF) as f32 * (1.0 / 255.0);
        let dg = ((dst >> 8) & 0xFF) as f32 * (1.0 / 255.0);
        let dr = ((dst >> 16) & 0xFF) as f32 * (1.0 / 255.0);
        let da = ((dst >> 24) & 0xFF) as f32 * (1.0 / 255.0);

        let ob = ((src_b + db * inv_a) * 255.0 + 0.5).clamp(0.0, 255.0) as u32;
        let og = ((src_g + dg * inv_a) * 255.0 + 0.5).clamp(0.0, 255.0) as u32;
        let or = ((src_r + dr * inv_a) * 255.0 + 0.5).clamp(0.0, 255.0) as u32;
        let oa = ((a + da * inv_a) * 255.0 + 0.5).clamp(0.0, 255.0) as u32;

        self.pixels[idx] = (oa << 24) | (or << 16) | (og << 8) | ob;
    }

    pub fn fill_circle(&mut self, cx: f32, sim_y: f32, radius: f32, color: Rgba) {
        if radius <= 0.1 || color.a <= 0.002 || self.width == 0 || self.height == 0 {
            return;
        }
        let cy = self.sim_to_screen_y(sim_y);
        let x0 = ((cx - radius - 1.5).floor().max(0.0)) as isize;
        let x1 = ((cx + radius + 1.5).ceil().min((self.width - 1) as f32)) as isize;
        let y0 = ((cy - radius - 1.5).floor().max(0.0)) as isize;
        let y1 = ((cy + radius + 1.5).ceil().min((self.height - 1) as f32)) as isize;
        if x0 > x1 || y0 > y1 {
            return;
        }

        for py in y0..=y1 {
            let dy = (py as f32 + 0.5) - cy;
            for px in x0..=x1 {
                let dx = (px as f32 + 0.5) - cx;
                let d = (dx * dx + dy * dy).sqrt();
                let cov = (radius + 0.65 - d).clamp(0.0, 1.0);
                if cov > 0.002 {
                    self.blend_pixel(px as usize, py as usize, color.r, color.g, color.b, color.a * cov);
                }
            }
        }
    }

    pub fn fill_radial_glow(&mut self, cx: f32, sim_y: f32, radius: f32, color: Rgba) {
        if radius <= 0.5 || color.a <= 0.002 || self.width == 0 || self.height == 0 {
            return;
        }
        let cy = self.sim_to_screen_y(sim_y);
        let x0 = ((cx - radius).floor().max(0.0)) as isize;
        let x1 = ((cx + radius).ceil().min((self.width - 1) as f32)) as isize;
        let y0 = ((cy - radius).floor().max(0.0)) as isize;
        let y1 = ((cy + radius).ceil().min((self.height - 1) as f32)) as isize;
        let inv_r = 1.0 / radius;

        for py in y0..=y1 {
            let dy = (py as f32 + 0.5) - cy;
            for px in x0..=x1 {
                let dx = (px as f32 + 0.5) - cx;
                let t = ((dx * dx + dy * dy).sqrt() * inv_r).clamp(0.0, 1.0);
                let falloff = (1.0 - t) * (1.0 - t);
                if falloff > 0.003 {
                    self.blend_pixel(px as usize, py as usize, color.r, color.g, color.b, color.a * falloff);
                }
            }
        }
    }

    pub fn fill_ellipse(&mut self, cx: f32, sim_y: f32, rx: f32, ry: f32, rot: f32, color: Rgba) {
        if rx <= 0.2 || ry <= 0.2 || color.a <= 0.002 || self.width == 0 || self.height == 0 {
            return;
        }
        let cy = self.sim_to_screen_y(sim_y);
        let extent = rx.max(ry) + 1.5;
        let x0 = ((cx - extent).floor().max(0.0)) as isize;
        let x1 = ((cx + extent).ceil().min((self.width - 1) as f32)) as isize;
        let y0 = ((cy - extent).floor().max(0.0)) as isize;
        let y1 = ((cy + extent).ceil().min((self.height - 1) as f32)) as isize;
        let (sin_r, cos_r) = (-rot).sin_cos();

        for py in y0..=y1 {
            let dy = (py as f32 + 0.5) - cy;
            for px in x0..=x1 {
                let dx = (px as f32 + 0.5) - cx;
                let lx = dx * cos_r - dy * sin_r;
                let ly = dx * sin_r + dy * cos_r;
                let nx = lx / rx;
                let ny = ly / ry;
                let norm_d = (nx * nx + ny * ny).sqrt();
                let px_dist = (norm_d - 1.0) * rx.min(ry);
                let cov = (0.65 - px_dist).clamp(0.0, 1.0);
                if cov > 0.002 {
                    self.blend_pixel(px as usize, py as usize, color.r, color.g, color.b, color.a * cov);
                }
            }
        }
    }

    /// 3D shaded snow sphere matching Metal's snowball fragment look.
    pub fn fill_snow_sphere(&mut self, cx: f32, sim_y: f32, rx: f32, ry: f32, blush: f32, opacity: f32, is_preview: bool) {
        if rx <= 1.0 || ry <= 1.0 || opacity <= 0.002 || self.width == 0 || self.height == 0 {
            return;
        }
        let cy = self.sim_to_screen_y(sim_y);
        let extent = rx.max(ry) + 2.0;
        let x0 = ((cx - extent).floor().max(0.0)) as isize;
        let x1 = ((cx + extent).ceil().min((self.width - 1) as f32)) as isize;
        let y0 = ((cy - extent).floor().max(0.0)) as isize;
        let y1 = ((cy + extent).ceil().min((self.height - 1) as f32)) as isize;

        for py in y0..=y1 {
            let dy = (py as f32 + 0.5) - cy;
            for px in x0..=x1 {
                let dx = (px as f32 + 0.5) - cx;
                let nx = dx / rx;
                let ny = dy / ry;
                let dist = (nx * nx + ny * ny).sqrt();
                let edge_px = (dist - 1.0) * rx.min(ry);
                if edge_px > 1.0 {
                    continue;
                }

                if is_preview {
                    // Pulsing dashed snap target ring
                    let ring = 1.0 - (edge_px.abs() * 0.5).clamp(0.0, 1.0);
                    let angle = dy.atan2(dx);
                    let dash = if (angle * 8.0).sin() > 0.0 { 1.0 } else { 0.25 };
                    let alpha = (ring * 0.72 * dash + if dist < 1.0 { 0.14 } else { 0.0 }) * opacity;
                    self.blend_pixel(px as usize, py as usize, 0.78, 0.94, 1.0, alpha);
                    continue;
                }

                let cov = (0.75 - edge_px).clamp(0.0, 1.0);
                if cov <= 0.002 {
                    continue;
                }

                // Soft sphere lighting: upper-left bright, bottom-right icy cool shadow
                // Note screen ny is +down, so -ny is upward!
                let light = ((-nx * 0.42 - ny * 0.58) * 0.5 + 0.5).clamp(0.0, 1.0);
                let mut r = 0.84 + light * 0.16;
                let mut g = 0.90 + light * 0.10;
                let mut b = 0.97 + light * 0.03;

                // Subtle icy rim outline on bottom edge
                if edge_px > -1.3 {
                    r *= 0.86;
                    g *= 0.91;
                    b *= 0.98;
                }

                if blush > 0.01 {
                    let center_fade = (1.0 - dist * 0.5).clamp(0.0, 1.0);
                    let amt = blush * 0.28 * center_fade;
                    r = r * (1.0 - amt) + 1.0 * amt;
                    g = g * (1.0 - amt) + 0.55 * amt;
                    b = b * (1.0 - amt) + 0.62 * amt;
                }

                self.blend_pixel(px as usize, py as usize, r, g, b, opacity * cov);
            }
        }
    }

    pub fn draw_capsule_line(&mut self, x0: f32, sim_y0: f32, x1: f32, sim_y1: f32, thickness: f32, color: Rgba) {
        if thickness <= 0.1 || color.a <= 0.002 || self.width == 0 || self.height == 0 {
            return;
        }
        let sy0 = self.sim_to_screen_y(sim_y0);
        let sy1 = self.sim_to_screen_y(sim_y1);
        let half = thickness * 0.5;
        let pad = half + 1.5;

        let min_x = (x0.min(x1) - pad).floor().max(0.0) as isize;
        let max_x = (x0.max(x1) + pad).ceil().min((self.width - 1) as f32) as isize;
        let min_y = (sy0.min(sy1) - pad).floor().max(0.0) as isize;
        let max_y = (sy0.max(sy1) + pad).ceil().min((self.height - 1) as f32) as isize;

        let vx = x1 - x0;
        let vy = sy1 - sy0;
        let len_sq = vx * vx + vy * vy;

        for py in min_y..=max_y {
            let cy = py as f32 + 0.5;
            for px in min_x..=max_x {
                let cx = px as f32 + 0.5;
                let t = if len_sq > 1e-5 {
                    (((cx - x0) * vx + (cy - sy0) * vy) / len_sq).clamp(0.0, 1.0)
                } else {
                    0.0
                };
                let proj_x = x0 + vx * t;
                let proj_y = sy0 + vy * t;
                let d = ((cx - proj_x).powi(2) + (cy - proj_y).powi(2)).sqrt();
                let cov = (half + 0.65 - d).clamp(0.0, 1.0);
                if cov > 0.002 {
                    self.blend_pixel(px as usize, py as usize, color.r, color.g, color.b, color.a * cov);
                }
            }
        }
    }

    pub fn fill_rounded_rect(&mut self, cx: f32, sim_y: f32, w: f32, h: f32, corner_r: f32, angle: f32, color: Rgba) {
        if w <= 0.2 || h <= 0.2 || color.a <= 0.002 || self.width == 0 || self.height == 0 {
            return;
        }
        let cy = self.sim_to_screen_y(sim_y);
        let half_w = w * 0.5;
        let half_h = h * 0.5;
        let cr = corner_r.min(half_w).min(half_h).max(0.0);
        let bound = half_w.hypot(half_h) + 1.5;

        let x0 = ((cx - bound).floor().max(0.0)) as isize;
        let x1 = ((cx + bound).ceil().min((self.width - 1) as f32)) as isize;
        let y0 = ((cy - bound).floor().max(0.0)) as isize;
        let y1 = ((cy + bound).ceil().min((self.height - 1) as f32)) as isize;
        let (sin_a, cos_a) = (-angle).sin_cos();

        let bx = half_w - cr;
        let by = half_h - cr;

        for py in y0..=y1 {
            let dy = (py as f32 + 0.5) - cy;
            for px in x0..=x1 {
                let dx = (px as f32 + 0.5) - cx;
                let lx = (dx * cos_a - dy * sin_a).abs();
                let ly = (dx * sin_a + dy * cos_a).abs();
                let qx = (lx - bx).max(0.0);
                let qy = (ly - by).max(0.0);
                let d = qx.hypot(qy) + (lx - bx).max(ly - by).min(0.0) - cr;
                let cov = (0.65 - d).clamp(0.0, 1.0);
                if cov > 0.002 {
                    self.blend_pixel(px as usize, py as usize, color.r, color.g, color.b, color.a * cov);
                }
            }
        }
    }

    pub fn fill_triangle(&mut self, p0: (f32, f32), p1: (f32, f32), p2: (f32, f32), color: Rgba) {
        if color.a <= 0.002 || self.width == 0 || self.height == 0 {
            return;
        }
        let q0 = (p0.0, self.sim_to_screen_y(p0.1));
        let q1 = (p1.0, self.sim_to_screen_y(p1.1));
        let q2 = (p2.0, self.sim_to_screen_y(p2.1));

        let min_x = q0.0.min(q1.0).min(q2.0).floor().max(0.0) as isize;
        let max_x = q0.0.max(q1.0).max(q2.0).ceil().min((self.width - 1) as f32) as isize;
        let min_y = q0.1.min(q1.1).min(q2.1).floor().max(0.0) as isize;
        let max_y = q0.1.max(q1.1).max(q2.1).ceil().min((self.height - 1) as f32) as isize;

        let area = edge_fn(q0, q1, q2);
        if area.abs() < 1e-4 {
            return;
        }
        let sign = if area > 0.0 { 1.0 } else { -1.0 };

        for py in min_y..=max_y {
            let cy = py as f32 + 0.5;
            for px in min_x..=max_x {
                let cx = px as f32 + 0.5;
                let e0 = edge_fn(q0, q1, (cx, cy)) * sign;
                let e1 = edge_fn(q1, q2, (cx, cy)) * sign;
                let e2 = edge_fn(q2, q0, (cx, cy)) * sign;
                let l0 = ((q1.0 - q0.0).hypot(q1.1 - q0.1)).max(1.0);
                let l1 = ((q2.0 - q1.0).hypot(q2.1 - q1.1)).max(1.0);
                let l2 = ((q0.0 - q2.0).hypot(q0.1 - q2.1)).max(1.0);
                let min_d = (e0 / l0).min(e1 / l1).min(e2 / l2);
                let cov = (min_d + 0.65).clamp(0.0, 1.0);
                if cov > 0.002 {
                    self.blend_pixel(px as usize, py as usize, color.r, color.g, color.b, color.a * cov);
                }
            }
        }
    }

    pub fn draw_6point_flake(&mut self, cx: f32, sim_y: f32, radius: f32, rotation: f32, color: Rgba) {
        if radius <= 1.2 {
            self.fill_circle(cx, sim_y, radius.max(0.8), color);
            return;
        }
        let thick = (radius * 0.28).max(0.95);
        for k in 0..3 {
            let ang = rotation + (k as f32) * (std::f32::consts::PI / 3.0);
            let dx = ang.cos() * radius;
            let dy = ang.sin() * radius;
            self.draw_capsule_line(cx - dx, sim_y - dy, cx + dx, sim_y + dy, thick, color);
        }
    }

    /// Draws smoothed snow terrain column-by-column cleanly over `[min_x, max_x]`.
    pub fn draw_terrain_column(&mut self, px: usize, bottom_sim_y: f32, top_sim_y: f32, is_window: bool) {
        if px >= self.width || self.height == 0 || top_sim_y <= bottom_sim_y + 0.2 {
            return;
        }
        let y_top_f = self.sim_to_screen_y(top_sim_y);
        let y_bot_f = self.sim_to_screen_y(bottom_sim_y);
        let y0 = (y_top_f - 1.0).floor().max(0.0) as isize;
        let y1 = y_bot_f.ceil().min((self.height - 1) as f32) as isize;
        if y0 > y1 {
            return;
        }
        let h_tot = (top_sim_y - bottom_sim_y).max(1.0);

        for py in y0..=y1 {
            let fy = py as f32 + 0.5;
            let top_cov = (fy - (y_top_f - 0.5)).clamp(0.0, 1.0);
            let bot_cov = ((y_bot_f + 0.5) - fy).clamp(0.0, 1.0);
            let cov = top_cov.min(bot_cov);
            if cov <= 0.002 {
                continue;
            }
            let frac_from_top = ((fy - y_top_f) / h_tot).clamp(0.0, 1.0);
            // Bright crisp snow crest near top, subtle glacial shadow lower inside bank
            let (r, g, b, a) = if is_window {
                let shade = frac_from_top;
                (
                    1.0 - shade * 0.09,
                    1.0 - shade * 0.05,
                    1.0 - shade * 0.01,
                    0.96,
                )
            } else {
                let shade = frac_from_top.powf(0.8);
                (
                    1.0 - shade * 0.14,
                    1.0 - shade * 0.08,
                    1.0 - shade * 0.02,
                    0.97,
                )
            };
            self.blend_pixel(px, py as usize, r, g, b, a * cov);
        }
    }
}

#[inline(always)]
fn edge_fn(a: (f32, f32), b: (f32, f32), c: (f32, f32)) -> f32 {
    (c.0 - a.0) * (b.1 - a.1) - (c.1 - a.1) * (b.0 - a.0)
}
