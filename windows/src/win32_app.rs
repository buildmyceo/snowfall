use crate::canvas::PixelCanvas;
use crate::models::{AccessoryStyle, HatStyle, Pt, Rect, ScarfStyle, Size};
use crate::persistence::{load_from_path, save_to_path, AppState};
use crate::renderer::render_simulation;
use crate::settings::{LayerMode, SnowSettings};
use crate::simulation::SnowSimulation;
use crate::win32_ffi::*;
use crate::window_geometry::{compute_visible_ledges, is_full_screen_covering, RawWindow};
use std::collections::HashMap;
use std::ffi::c_void;
use std::mem::{size_of, zeroed};
use std::path::PathBuf;
use std::ptr::null_mut;

const WM_TRAY_ICON: u32 = WM_APP + 1;
const TRAY_ID: u32 = 1001;
const TIMER_FRAME: usize = 1;

const GWLP_USERDATA: i32 = -21;

const HK_QUICK_SNOWMAN: i32 = 1;
const HK_PLOW: i32 = 2;
const HK_TOGGLE_SNOW: i32 = 3;
const HK_WIND_GUST: i32 = 4;

// Context/Tray Menu Command IDs
const CMD_TOGGLE_SNOW: usize = 101;
const CMD_LAYER_OVER: usize = 102;
const CMD_LAYER_BEHIND: usize = 103;
const CMD_QUICK_SNOWMAN: usize = 104;
const CMD_SEND_TRUCKS: usize = 105;
const CMD_WIND_GUST: usize = 106;
const CMD_MELT_SNOW: usize = 107;
const CMD_CLEAR_SNOWMEN: usize = 108;
const CMD_TOGGLE_BOTTOM_FULLSCREEN: usize = 109;
const CMD_TOGGLE_WIN_SNOW: usize = 110;
const CMD_TOGGLE_ICICLES: usize = 111;
const CMD_TOGGLE_TASKBAR: usize = 112;
const CMD_TOGGLE_AUTO_TRUCK: usize = 113;
const CMD_TOGGLE_STARTUP: usize = 114;
const CMD_QUIT: usize = 199;

// Snowman right-click menu base IDs
const CMD_SM_RANDOM: usize = 200;
const CMD_SM_DELETE: usize = 201;
const CMD_SM_HAT_BASE: usize = 300;
const CMD_SM_SCARF_BASE: usize = 400;
const CMD_SM_ACC_BASE: usize = 500;

struct SurfaceBuffer {
    hdc: HDC,
    hbmp: HBITMAP,
    bits: *mut u32,
    width: usize,
    height: usize,
}

impl SurfaceBuffer {
    unsafe fn new(width: usize, height: usize) -> Option<Self> {
        let screen_dc = GetDC(null_mut());
        let hdc = CreateCompatibleDC(screen_dc);
        ReleaseDC(null_mut(), screen_dc);
        if hdc.is_null() {
            return None;
        }
        let bmi = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: width as i32,
                biHeight: -(height as i32), // top-down DIB matching PixelCanvas row 0
                biPlanes: 1,
                biBitCount: 32,
                biCompression: BI_RGB,
                biSizeImage: 0,
                biXPelsPerMeter: 0,
                biYPelsPerMeter: 0,
                biClrUsed: 0,
                biClrImportant: 0,
            },
            bmiColors: [0],
        };
        let mut raw_bits: *mut c_void = null_mut();
        let hbmp = CreateDIBSection(hdc, &bmi, DIB_RGB_COLORS, &mut raw_bits, null_mut(), 0);
        if hbmp.is_null() || raw_bits.is_null() {
            DeleteDC(hdc);
            return None;
        }
        SelectObject(hdc, hbmp as HGDIOBJ);
        Some(Self {
            hdc,
            hbmp,
            bits: raw_bits as *mut u32,
            width,
            height,
        })
    }

    unsafe fn present(&self, hwnd: HWND, canvas: &PixelCanvas) {
        let count = self.width.min(canvas.width) * self.height.min(canvas.height);
        if !self.bits.is_null() && count > 0 {
            std::ptr::copy_nonoverlapping(canvas.pixels.as_ptr(), self.bits, count);
        }
        let dst_pt = POINT { x: 0, y: 0 };
        let src_pt = POINT { x: 0, y: 0 };
        let size = SIZE {
            cx: self.width as i32,
            cy: self.height as i32,
        };
        let blend = BLENDFUNCTION {
            BlendOp: AC_SRC_OVER,
            BlendFlags: 0,
            SourceConstantAlpha: 255,
            AlphaFormat: AC_SRC_ALPHA,
        };
        UpdateLayeredWindow(hwnd, null_mut(), &dst_pt, &size, self.hdc, &src_pt, 0, &blend, ULW_ALPHA);
    }
}

impl Drop for SurfaceBuffer {
    fn drop(&mut self) {
        unsafe {
            if !self.hbmp.is_null() {
                DeleteObject(self.hbmp as HGDIOBJ);
            }
            if !self.hdc.is_null() {
                DeleteDC(self.hdc);
            }
        }
    }
}

struct WindowTrackerWin32 {
    own_pid: u32,
    last_poll_ms: u64,
    last_poll_dt: f64,
    poll_generation: u64,
    active_motion_until_ms: u64,
    previous_frames: HashMap<u64, Rect>,
    cached_raws: Vec<RawWindow>,
}

impl WindowTrackerWin32 {
    fn new(own_pid: u32) -> Self {
        Self {
            own_pid,
            last_poll_ms: 0,
            last_poll_dt: 0.016,
            poll_generation: 0,
            active_motion_until_ms: 0,
            previous_frames: HashMap::new(),
            cached_raws: Vec::new(),
        }
    }

    unsafe fn sample(&mut self, now_ms: u64, screen_h: f64) -> (&[RawWindow], bool, f64) {
        let mouse_down = (GetAsyncKeyState(VK_LBUTTON) as u16 & 0x8000) != 0;
        let interval = if mouse_down || now_ms < self.active_motion_until_ms {
            10
        } else {
            55
        };

        if self.last_poll_ms != 0 && now_ms.saturating_sub(self.last_poll_ms) < interval {
            return (&self.cached_raws, false, self.last_poll_dt);
        }

        let elapsed_ms = if self.last_poll_ms == 0 { 16 } else { now_ms.saturating_sub(self.last_poll_ms) };
        self.last_poll_dt = (elapsed_ms as f64 / 1000.0).clamp(0.006, 0.12);
        self.last_poll_ms = now_ms;
        self.poll_generation = self.poll_generation.wrapping_add(1);

        struct EnumCtx {
            own_pid: u32,
            screen_h: f64,
            out: Vec<RawWindow>,
        }

        unsafe extern "system" fn enum_proc(hwnd: HWND, lparam: LPARAM) -> BOOL {
            let ctx = &mut *(lparam as *mut EnumCtx);
            if IsWindowVisible(hwnd) == 0 || IsIconic(hwnd) != 0 {
                return 1;
            }
            let mut pid: u32 = 0;
            GetWindowThreadProcessId(hwnd, &mut pid);
            if pid == ctx.own_pid || pid == 0 {
                return 1;
            }
            let mut cloaked: u32 = 0;
            let hr = DwmGetWindowAttribute(
                hwnd,
                DWMWA_CLOAKED,
                &mut cloaked as *mut u32 as *mut c_void,
                size_of::<u32>() as u32,
            );
            if hr == 0 && cloaked != 0 {
                return 1;
            }

            let mut class_buf = [0u16; 64];
            let clen = GetClassNameW(hwnd, class_buf.as_mut_ptr(), class_buf.len() as i32);
            if clen > 0 {
                let cname = String::from_utf16_lossy(&class_buf[..clen as usize]);
                if cname == "Shell_TrayWnd"
                    || cname == "Shell_SecondaryTrayWnd"
                    || cname == "Progman"
                    || cname == "WorkerW"
                    || cname == "Windows.UI.Core.CoreWindow"
                    || cname == "ForegroundStaging"
                    || cname == "DummyDWMListenerWindow"
                    || cname == "EdgeUiInputTopWndClass"
                {
                    return 1;
                }
            }

            let mut wr = RECT::default();
            if DwmGetWindowAttribute(
                hwnd,
                DWMWA_EXTENDED_FRAME_BOUNDS,
                &mut wr as *mut RECT as *mut c_void,
                size_of::<RECT>() as u32,
            ) != 0
            {
                if GetWindowRect(hwnd, &mut wr) == 0 {
                    return 1;
                }
            }

            let w = (wr.right - wr.left) as f64;
            let h = (wr.bottom - wr.top) as f64;
            if w <= 1.0 || h <= 1.0 {
                return 1;
            }
            let local_bottom = ctx.screen_h - wr.bottom as f64;
            ctx.out.push(RawWindow {
                window_id: hwnd as usize as u64,
                rect: Rect::new(wr.left as f64, local_bottom, w, h),
            });
            1
        }

        let mut ctx = EnumCtx {
            own_pid: self.own_pid,
            screen_h,
            out: Vec::with_capacity(32),
        };
        EnumWindows(enum_proc, &mut ctx as *mut EnumCtx as LPARAM);

        let mut next_frames = HashMap::with_capacity(ctx.out.len());
        let mut any_changed = false;
        for w in &ctx.out {
            next_frames.insert(w.window_id, w.rect);
            match self.previous_frames.get(&w.window_id) {
                Some(prev) => {
                    if (prev.x - w.rect.x).abs() > 0.35
                        || (prev.max_y() - w.rect.max_y()).abs() > 0.35
                        || (prev.width - w.rect.width).abs() > 0.35
                        || (prev.height - w.rect.height).abs() > 0.35
                    {
                        any_changed = true;
                    }
                }
                None => any_changed = true,
            }
        }
        if any_changed {
            self.active_motion_until_ms = now_ms + 550;
        }
        self.previous_frames = next_frames;
        self.cached_raws = ctx.out;
        (&self.cached_raws, true, self.last_poll_dt)
    }
}

struct AppRuntime {
    hwnd: HWND,
    tray_icon: HICON,
    screen_w: usize,
    screen_h: usize,
    settings: SnowSettings,
    state_path: PathBuf,
    sim: SnowSimulation,
    canvas: PixelCanvas,
    surface: SurfaceBuffer,
    tracker: WindowTrackerWin32,
    last_tick_ms: u64,
    was_interactive_hover: bool,
}

impl AppRuntime {
    unsafe fn sync_hit_testing(&mut self) {
        let mut cur = POINT::default();
        if GetCursorPos(&mut cur) == 0 {
            return;
        }
        let local = Pt::new(cur.x as f64, self.screen_h as f64 - cur.y as f64);
        self.sim.current_cursor_point = Some(local);
        let interactive = self.sim.is_dragging() || self.sim.can_interact(local, &self.settings);

        let ex = GetWindowLongW(self.hwnd, GWL_EXSTYLE) as u32;
        if interactive {
            if (ex & WS_EX_TRANSPARENT) != 0 {
                SetWindowLongW(self.hwnd, GWL_EXSTYLE, (ex & !WS_EX_TRANSPARENT) as i32);
            }
            if !self.was_interactive_hover {
                SetCursor(LoadCursorW(null_mut(), IDC_HAND));
                self.was_interactive_hover = true;
            }
        } else {
            if (ex & WS_EX_TRANSPARENT) == 0 {
                SetWindowLongW(self.hwnd, GWL_EXSTYLE, (ex | WS_EX_TRANSPARENT) as i32);
            }
            if self.was_interactive_hover {
                SetCursor(LoadCursorW(null_mut(), IDC_ARROW));
                self.was_interactive_hover = false;
            }
        }
    }

    unsafe fn apply_layer_mode(&self) {
        let after = match self.settings.layer_mode {
            LayerMode::OverWindows => HWND_TOPMOST,
            LayerMode::BehindWindows => HWND_BOTTOM,
        };
        SetWindowPos(self.hwnd, after, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }

    unsafe fn work_area_bottom_margin(screen_h: usize, respect_taskbar: bool) -> (f64, Rect) {
        let mut wa = RECT::default();
        if respect_taskbar && SystemParametersInfoW(SPI_GETWORKAREA, 0, &mut wa as *mut RECT as *mut c_void, 0) != 0 {
            let bottom_gap = (screen_h as i32 - wa.bottom).max(0) as f64;
            let local_wa = Rect::new(
                wa.left as f64,
                bottom_gap,
                (wa.right - wa.left) as f64,
                (wa.bottom - wa.top) as f64,
            );
            (bottom_gap, local_wa)
        } else {
            (0.0, Rect::new(0.0, 0.0, 1920.0, screen_h as f64))
        }
    }

    fn save_state(&self) {
        let st = AppState {
            settings: self.settings.clone(),
            snowmen: self.sim.snowmen.clone(),
        };
        save_to_path(&self.state_path, &st);
    }

    unsafe fn on_timer(&mut self) {
        let now_ms = GetTickCount64();
        let dt = ((now_ms.saturating_sub(self.last_tick_ms)) as f64 / 1000.0).clamp(0.005, 0.05);
        self.last_tick_ms = now_ms;

        let (base_y, wa_rect) = Self::work_area_bottom_margin(self.screen_h, self.settings.respect_taskbar);
        if (self.sim.ground_base_y - base_y).abs() > 0.5 {
            self.sim.update_screen_geometry(Size::new(self.screen_w as f64, self.screen_h as f64), base_y);
        }

        self.sync_hit_testing();

        let (raws, is_fresh, poll_dt) = self.tracker.sample(now_ms, self.screen_h as f64);
        let screen_sz = Size::new(self.screen_w as f64, self.screen_h as f64);
        let fs = is_full_screen_covering(raws, screen_sz, wa_rect);
        self.sim.is_screen_fullscreen = fs;

        let allow_ledges = self.settings.layer_mode == LayerMode::OverWindows
            && self.settings.accumulate_on_windows
            && !self.sim.is_quiet_fullscreen(&self.settings);

        if allow_ledges {
            let max_top = self.screen_h as f64 - 10.0;
            let ledges = compute_visible_ledges(raws, screen_sz, max_top);
            self.sim.sync_tracked_windows(&ledges, true, poll_dt, is_fresh);
        } else {
            self.sim.sync_tracked_windows(&[], false, poll_dt, is_fresh);
        }

        self.sim.step(dt, &self.settings);
        if self.sim.take_snowmen_dirty() {
            self.save_state();
        }

        render_simulation(&mut self.canvas, &self.sim, &self.settings);
        self.surface.present(self.hwnd, &self.canvas);
    }

    unsafe fn show_tray_menu(&mut self) {
        let menu = CreatePopupMenu();
        if menu.is_null() {
            return;
        }

        let append = |m: HMENU, flags: u32, id: usize, label: &str| {
            let w = wide(label);
            AppendMenuW(m, flags, id, w.as_ptr());
        };

        append(
            menu,
            MF_STRING | if self.settings.is_snowing { MF_CHECKED } else { 0 },
            CMD_TOGGLE_SNOW,
            "Snowfall Enabled\tCtrl+Alt+F",
        );
        append(menu, MF_SEPARATOR, 0, "");
        append(
            menu,
            MF_STRING | if self.settings.layer_mode == LayerMode::OverWindows { MF_CHECKED } else { 0 },
            CMD_LAYER_OVER,
            "Over Everything (Windows + Desktop)",
        );
        append(
            menu,
            MF_STRING | if self.settings.layer_mode == LayerMode::BehindWindows { MF_CHECKED } else { 0 },
            CMD_LAYER_BEHIND,
            "Behind Windows (Desktop Only)",
        );
        append(menu, MF_SEPARATOR, 0, "");
        append(menu, MF_STRING, CMD_QUICK_SNOWMAN, "Drop Snowman\tCtrl+Alt+S");
        append(menu, MF_STRING, CMD_SEND_TRUCKS, "Send Snowplow & Rope Truck\tCtrl+Alt+P");
        append(menu, MF_STRING, CMD_WIND_GUST, "Trigger Wind Gust\tCtrl+Alt+G");
        append(menu, MF_STRING, CMD_MELT_SNOW, "Melt Accumulated Snow");
        append(menu, MF_STRING, CMD_CLEAR_SNOWMEN, "Clear Snowmen");
        append(menu, MF_SEPARATOR, 0, "");
        append(
            menu,
            MF_STRING | if !self.settings.bottom_only_in_fullscreen { MF_CHECKED } else { 0 },
            CMD_TOGGLE_BOTTOM_FULLSCREEN,
            "Snow in Full Screen",
        );
        append(
            menu,
            MF_STRING | if self.settings.accumulate_on_windows { MF_CHECKED } else { 0 },
            CMD_TOGGLE_WIN_SNOW,
            "Window-Top Snow & Shake Shed",
        );
        append(
            menu,
            MF_STRING | if self.settings.show_icicles { MF_CHECKED } else { 0 },
            CMD_TOGGLE_ICICLES,
            "Hanging Icicles",
        );
        append(
            menu,
            MF_STRING | if self.settings.respect_taskbar { MF_CHECKED } else { 0 },
            CMD_TOGGLE_TASKBAR,
            "Keep Snow Above Taskbar",
        );
        append(
            menu,
            MF_STRING | if self.settings.auto_plow_snow { MF_CHECKED } else { 0 },
            CMD_TOGGLE_AUTO_TRUCK,
            "Auto Snowplow & Mini-Truck",
        );
        append(
            menu,
            MF_STRING | if self.settings.launch_at_startup { MF_CHECKED } else { 0 },
            CMD_TOGGLE_STARTUP,
            "Start with Windows",
        );
        append(menu, MF_SEPARATOR, 0, "");
        append(menu, MF_STRING, CMD_QUIT, "Quit Snowfall");

        let mut pt = POINT::default();
        GetCursorPos(&mut pt);
        SetForegroundWindow(self.hwnd);
        let chosen = TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_NONOTIFY | TPM_RETURNCMD, pt.x, pt.y, 0, self.hwnd, null_mut()) as usize;
        DestroyMenu(menu);

        if chosen != 0 {
            self.handle_command(chosen);
        }
    }

    unsafe fn show_snowman_menu(&mut self, sm_idx: usize, sx: i32, sy: i32) {
        if sm_idx >= self.sim.snowmen.len() {
            return;
        }
        let cur_style = self.sim.snowmen[sm_idx].style;
        let root = CreatePopupMenu();
        let hat_sub = CreatePopupMenu();
        let scarf_sub = CreatePopupMenu();
        let acc_sub = CreatePopupMenu();

        for (i, hat) in HatStyle::ALL.iter().enumerate() {
            let w = wide(hat.display_name());
            AppendMenuW(hat_sub, MF_STRING | if cur_style.hat == *hat { MF_CHECKED } else { 0 }, CMD_SM_HAT_BASE + i, w.as_ptr());
        }
        for (i, scarf) in ScarfStyle::ALL.iter().enumerate() {
            let w = wide(scarf.display_name());
            AppendMenuW(scarf_sub, MF_STRING | if cur_style.scarf == *scarf { MF_CHECKED } else { 0 }, CMD_SM_SCARF_BASE + i, w.as_ptr());
        }
        for (i, acc) in AccessoryStyle::ALL.iter().enumerate() {
            let w = wide(acc.display_name());
            AppendMenuW(acc_sub, MF_STRING | if cur_style.accessory == *acc { MF_CHECKED } else { 0 }, CMD_SM_ACC_BASE + i, w.as_ptr());
        }

        AppendMenuW(root, MF_POPUP, hat_sub as usize, wide("Hat").as_ptr());
        AppendMenuW(root, MF_POPUP, scarf_sub as usize, wide("Scarf").as_ptr());
        AppendMenuW(root, MF_POPUP, acc_sub as usize, wide("Accessory").as_ptr());
        AppendMenuW(root, MF_SEPARATOR, 0, wide("").as_ptr());
        AppendMenuW(root, MF_STRING, CMD_SM_RANDOM, wide("Randomize Look").as_ptr());
        AppendMenuW(root, MF_STRING, CMD_SM_DELETE, wide("Remove Snowman").as_ptr());

        SetForegroundWindow(self.hwnd);
        let cmd = TrackPopupMenu(root, TPM_RIGHTBUTTON | TPM_NONOTIFY | TPM_RETURNCMD, sx, sy, 0, self.hwnd, null_mut()) as usize;
        DestroyMenu(root);

        if cmd == CMD_SM_RANDOM {
            self.sim.randomize_snowman_style(sm_idx);
            self.save_state();
        } else if cmd == CMD_SM_DELETE {
            if sm_idx < self.sim.snowmen.len() {
                let cx = self.sim.snowmen[sm_idx].x;
                let cy = self.sim.snowmen[sm_idx].mid_center_y();
                self.sim.spawn_burst(Pt::new(cx, cy), 32, 170.0, true);
                self.sim.snowmen.remove(sm_idx);
                self.save_state();
            }
        } else if (CMD_SM_HAT_BASE..CMD_SM_SCARF_BASE).contains(&cmd) {
            let i = cmd - CMD_SM_HAT_BASE;
            if i < HatStyle::ALL.len() && sm_idx < self.sim.snowmen.len() {
                self.sim.snowmen[sm_idx].style.hat = HatStyle::ALL[i];
                self.sim.snowmen[sm_idx].bounce_amplitude = 0.20;
                self.save_state();
            }
        } else if (CMD_SM_SCARF_BASE..CMD_SM_ACC_BASE).contains(&cmd) {
            let i = cmd - CMD_SM_SCARF_BASE;
            if i < ScarfStyle::ALL.len() && sm_idx < self.sim.snowmen.len() {
                self.sim.snowmen[sm_idx].style.scarf = ScarfStyle::ALL[i];
                self.sim.snowmen[sm_idx].bounce_amplitude = 0.20;
                self.save_state();
            }
        } else if cmd >= CMD_SM_ACC_BASE {
            let i = cmd - CMD_SM_ACC_BASE;
            if i < AccessoryStyle::ALL.len() && sm_idx < self.sim.snowmen.len() {
                self.sim.snowmen[sm_idx].style.accessory = AccessoryStyle::ALL[i];
                self.sim.snowmen[sm_idx].bounce_amplitude = 0.20;
                self.save_state();
            }
        }
    }

    unsafe fn handle_command(&mut self, cmd: usize) {
        match cmd {
            CMD_TOGGLE_SNOW => {
                self.settings.is_snowing = !self.settings.is_snowing;
                self.save_state();
            }
            CMD_LAYER_OVER => {
                self.settings.layer_mode = LayerMode::OverWindows;
                self.apply_layer_mode();
                self.save_state();
            }
            CMD_LAYER_BEHIND => {
                self.settings.layer_mode = LayerMode::BehindWindows;
                self.apply_layer_mode();
                self.save_state();
            }
            CMD_QUICK_SNOWMAN => {
                let pt = self.sim.current_cursor_point.unwrap_or(Pt::new(self.screen_w as f64 * 0.5, 40.0));
                self.sim.spawn_quick_snowman(pt, &self.settings);
                self.save_state();
            }
            CMD_SEND_TRUCKS => {
                self.settings.enable_bulldozer = true;
                self.sim.trigger_bulldozer_plow();
                let _ = self.sim.trigger_mini_truck_plow(0.5, 0.2);
                self.save_state();
            }
            CMD_WIND_GUST => {
                self.sim.trigger_wind_gust(1.0);
            }
            CMD_MELT_SNOW => self.sim.melt_all_snow(),
            CMD_CLEAR_SNOWMEN => {
                self.sim.clear_snowmen();
                self.save_state();
            }
            CMD_TOGGLE_BOTTOM_FULLSCREEN => {
                self.settings.bottom_only_in_fullscreen = !self.settings.bottom_only_in_fullscreen;
                self.save_state();
            }
            CMD_TOGGLE_WIN_SNOW => {
                self.settings.accumulate_on_windows = !self.settings.accumulate_on_windows;
                self.save_state();
            }
            CMD_TOGGLE_ICICLES => {
                self.settings.show_icicles = !self.settings.show_icicles;
                self.save_state();
            }
            CMD_TOGGLE_TASKBAR => {
                self.settings.respect_taskbar = !self.settings.respect_taskbar;
                self.save_state();
            }
            CMD_TOGGLE_AUTO_TRUCK => {
                self.settings.auto_plow_snow = !self.settings.auto_plow_snow;
                self.save_state();
            }
            CMD_TOGGLE_STARTUP => {
                self.settings.launch_at_startup = !self.settings.launch_at_startup;
                set_windows_startup(self.settings.launch_at_startup);
                self.save_state();
            }
            CMD_QUIT => {
                self.save_state();
                PostQuitMessage(0);
            }
            _ => {}
        }
    }
}

unsafe fn set_windows_startup(enable: bool) {
    let subkey = wide("Software\\Microsoft\\Windows\\CurrentVersion\\Run");
    let value_name = wide("Snowfall");
    let mut hkey: HKEY = null_mut();
    if RegOpenKeyExW(HKEY_CURRENT_USER, subkey.as_ptr(), 0, KEY_SET_VALUE | KEY_QUERY_VALUE, &mut hkey) != 0 {
        return;
    }
    if enable {
        let mut path_buf = [0u16; 1024];
        let len = GetModuleFileNameW(null_mut(), path_buf.as_mut_ptr(), path_buf.len() as u32);
        if len > 0 {
            let exe = String::from_utf16_lossy(&path_buf[..len as usize]);
            let quoted = wide(&format!("\"{}\"", exe));
            let bytes = (quoted.len() * 2) as u32;
            RegSetValueExW(hkey, value_name.as_ptr(), 0, REG_SZ, quoted.as_ptr() as *const u8, bytes);
        }
    } else {
        RegDeleteValueW(hkey, value_name.as_ptr());
    }
    RegCloseKey(hkey);
}

/// Builds a crisp 32x32 procedural icy-blue/white snowflake tray icon in memory.
unsafe fn create_procedural_snowflake_icon() -> HICON {
    let w = 32usize;
    let h = 32usize;
    let mut bgra = vec![0u32; w * h];
    for py in 0..h {
        for px in 0..w {
            let x = (px as f32 + 0.5) - 16.0;
            let y = (py as f32 + 0.5) - 16.0;
            let r = x.hypot(y);
            // Soft winter badge + 6-point snowflake
            let mut pr = 0.0f32;
            let mut pg = 0.0f32;
            let mut pb = 0.0f32;
            let mut pa = 0.0f32;

            let bg_cov = (15.0 - r).clamp(0.0, 1.0);
            if bg_cov > 0.01 {
                pr = 0.14;
                pg = 0.45;
                pb = 0.86;
                pa = bg_cov;
            }
            for k in 0..3 {
                let ang = (k as f32) * (std::f32::consts::PI / 3.0);
                let dx = ang.cos();
                let dy = ang.sin();
                let proj = (x * dx + y * dy).clamp(-10.5, 10.5);
                let perp = (x - dx * proj).hypot(y - dy * proj);
                let fc = (1.35 - perp).clamp(0.0, 1.0);
                if fc > 0.01 {
                    pr = pr * (1.0 - fc) + fc;
                    pg = pg * (1.0 - fc) + fc;
                    pb = pb * (1.0 - fc) + fc;
                    pa = pa.max(fc);
                }
            }
            let a = (pa * 255.0).clamp(0.0, 255.0) as u32;
            let ur = (pr * a as f32).clamp(0.0, 255.0) as u32;
            let ug = (pg * a as f32).clamp(0.0, 255.0) as u32;
            let ub = (pb * a as f32).clamp(0.0, 255.0) as u32;
            bgra[py * w + px] = (a << 24) | (ur << 16) | (ug << 8) | ub;
        }
    }
    let hbm_color = CreateBitmap(w as i32, h as i32, 1, 32, bgra.as_ptr() as *const c_void);
    let mask_bytes = vec![0u8; (w * h) / 8];
    let hbm_mask = CreateBitmap(w as i32, h as i32, 1, 1, mask_bytes.as_ptr() as *const c_void);
    let ii = ICONINFO {
        fIcon: 1,
        xHotspot: 0,
        yHotspot: 0,
        hbmMask: hbm_mask,
        hbmColor: hbm_color,
    };
    let icon = CreateIconIndirect(&ii);
    DeleteObject(hbm_color as HGDIOBJ);
    DeleteObject(hbm_mask as HGDIOBJ);
    icon
}

unsafe extern "system" fn wnd_proc(hwnd: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    let ptr = GetWindowLongPtrW(hwnd, GWLP_USERDATA) as *mut AppRuntime;
    if !ptr.is_null() {
        let app = &mut *ptr;
        match msg {
            WM_TIMER => {
                app.on_timer();
                return 0;
            }
            WM_MOUSEMOVE => {
                let lx = (lparam & 0xFFFF) as i16 as f64;
                let ly = ((lparam >> 16) & 0xFFFF) as i16 as f64;
                let pt = Pt::new(lx, app.screen_h as f64 - ly);
                app.sim.current_cursor_point = Some(pt);
                if app.sim.is_dragging() {
                    app.sim.pointer_dragged(pt, &app.settings);
                }
                return 0;
            }
            WM_LBUTTONDOWN => {
                let lx = (lparam & 0xFFFF) as i16 as f64;
                let ly = ((lparam >> 16) & 0xFFFF) as i16 as f64;
                let pt = Pt::new(lx, app.screen_h as f64 - ly);
                let alt_down = (GetAsyncKeyState(VK_MENU) as u16 & 0x8000) != 0;
                app.sim.pointer_down(pt, &app.settings, alt_down);
                SetCapture(hwnd);
                return 0;
            }
            WM_LBUTTONUP => {
                ReleaseCapture();
                let lx = (lparam & 0xFFFF) as i16 as f64;
                let ly = ((lparam >> 16) & 0xFFFF) as i16 as f64;
                let pt = Pt::new(lx, app.screen_h as f64 - ly);
                app.sim.pointer_up(pt, &app.settings);
                return 0;
            }
            WM_RBUTTONUP => {
                let lx = (lparam & 0xFFFF) as i16;
                let ly = ((lparam >> 16) & 0xFFFF) as i16;
                let pt = Pt::new(lx as f64, app.screen_h as f64 - ly as f64);
                if let Some(sm_idx) = app.sim.hit_test_snowman(pt, &app.settings) {
                    app.show_snowman_menu(sm_idx, lx as i32, ly as i32);
                } else {
                    app.show_tray_menu();
                }
                return 0;
            }
            WM_HOTKEY => {
                match wparam as i32 {
                    HK_QUICK_SNOWMAN => app.handle_command(CMD_QUICK_SNOWMAN),
                    HK_PLOW => app.handle_command(CMD_SEND_TRUCKS),
                    HK_TOGGLE_SNOW => app.handle_command(CMD_TOGGLE_SNOW),
                    HK_WIND_GUST => app.handle_command(CMD_WIND_GUST),
                    _ => {}
                }
                return 0;
            }
            WM_TRAY_ICON => {
                let ev = (lparam & 0xFFFF) as u32;
                if ev == WM_RBUTTONUP || ev == WM_LBUTTONUP {
                    app.show_tray_menu();
                }
                return 0;
            }
            WM_COMMAND => {
                app.handle_command(wparam & 0xFFFF);
                return 0;
            }
            WM_CLOSE | WM_DESTROY => {
                SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
                KillTimer(hwnd, TIMER_FRAME);
                UnregisterHotKey(hwnd, HK_QUICK_SNOWMAN);
                UnregisterHotKey(hwnd, HK_PLOW);
                UnregisterHotKey(hwnd, HK_TOGGLE_SNOW);
                UnregisterHotKey(hwnd, HK_WIND_GUST);
                let mut nid: NOTIFYICONDATAW = zeroed();
                nid.cbSize = size_of::<NOTIFYICONDATAW>() as u32;
                nid.hWnd = hwnd;
                nid.uID = TRAY_ID;
                Shell_NotifyIconW(NIM_DELETE, &nid);
                PostQuitMessage(0);
                return 0;
            }
            _ => {}
        }
    }
    DefWindowProcW(hwnd, msg, wparam, lparam)
}

fn state_file_path() -> PathBuf {
    let base = std::env::var_os("APPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."));
    base.join("Snowfall").join("state.dat")
}

pub fn run_windows_app() {
    unsafe {
        let _ = SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        let hinst = GetModuleHandleW(null_mut());
        let cls_name = wide("SnowfallOverlayWindow");
        let wnd_title = wide("Snowfall");

        let tray_icon = create_procedural_snowflake_icon();
        let wc = WNDCLASSEXW {
            cbSize: size_of::<WNDCLASSEXW>() as u32,
            style: 0,
            lpfnWndProc: Some(wnd_proc),
            cbClsExtra: 0,
            cbWndExtra: 0,
            hInstance: hinst,
            hIcon: tray_icon,
            hCursor: LoadCursorW(null_mut(), IDC_ARROW),
            hbrBackground: null_mut(),
            lpszMenuName: null_mut(),
            lpszClassName: cls_name.as_ptr(),
            hIconSm: tray_icon,
        };
        RegisterClassExW(&wc);

        let screen_w = GetSystemMetrics(SM_CXSCREEN).max(640) as usize;
        let screen_h = GetSystemMetrics(SM_CYSCREEN).max(480) as usize;

        let state_path = state_file_path();
        let loaded = load_from_path(&state_path);
        let initial_ex = WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE
            | if loaded.settings.layer_mode == LayerMode::OverWindows {
                WS_EX_TOPMOST
            } else {
                0
            };

        let hwnd = CreateWindowExW(
            initial_ex,
            cls_name.as_ptr(),
            wnd_title.as_ptr(),
            WS_POPUP | WS_VISIBLE,
            0,
            0,
            screen_w as i32,
            screen_h as i32,
            null_mut(),
            null_mut(),
            hinst,
            null_mut(),
        );
        if hwnd.is_null() {
            return;
        }

        let (base_y, _) = AppRuntime::work_area_bottom_margin(screen_h, loaded.settings.respect_taskbar);
        let sim = SnowSimulation::new(Size::new(screen_w as f64, screen_h as f64), base_y, loaded.snowmen, true);
        let canvas = PixelCanvas::new(screen_w, screen_h);
        let Some(surface) = SurfaceBuffer::new(screen_w, screen_h) else {
            DestroyWindow(hwnd);
            return;
        };

        let mut runtime = Box::new(AppRuntime {
            hwnd,
            tray_icon,
            screen_w,
            screen_h,
            settings: loaded.settings,
            state_path,
            sim,
            canvas,
            surface,
            tracker: WindowTrackerWin32::new(GetCurrentProcessId()),
            last_tick_ms: GetTickCount64(),
            was_interactive_hover: false,
        });

        runtime.apply_layer_mode();
        let raw_ptr = Box::into_raw(runtime);
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, raw_ptr as isize);

        // Register System Tray icon
        let mut nid: NOTIFYICONDATAW = zeroed();
        nid.cbSize = size_of::<NOTIFYICONDATAW>() as u32;
        nid.hWnd = hwnd;
        nid.uID = TRAY_ID;
        nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
        nid.uCallbackMessage = WM_TRAY_ICON;
        nid.hIcon = (*raw_ptr).tray_icon;
        let tip = wide("Snowfall - Desktop Snow & Snowmen");
        let n = tip.len().min(nid.szTip.len());
        nid.szTip[..n].copy_from_slice(&tip[..n]);
        Shell_NotifyIconW(NIM_ADD, &nid);

        // Global Hotkeys (Ctrl + Alt + S/P/F/G)
        RegisterHotKey(hwnd, HK_QUICK_SNOWMAN, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, b'S' as u32);
        RegisterHotKey(hwnd, HK_PLOW, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, b'P' as u32);
        RegisterHotKey(hwnd, HK_TOGGLE_SNOW, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, b'F' as u32);
        RegisterHotKey(hwnd, HK_WIND_GUST, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, b'G' as u32);

        SetTimer(hwnd, TIMER_FRAME, 16, null_mut());

        let mut msg: MSG = zeroed();
        while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }

        let owned = Box::from_raw(raw_ptr);
        if !owned.tray_icon.is_null() {
            DestroyIcon(owned.tray_icon);
        }
    }
}
