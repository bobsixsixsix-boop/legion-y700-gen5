//! The game performance sampler (pure Rust + libc, in-process with y700-hud-overlay --sampler).
//!
//! Upgrades (2026-12-01):
//!   - Bulletproof FPS: skips MangoHud pre-first-frame bogus rows (fps < 0.5 / ft > 2000 ms), skips incomplete
//!     unterminated tail lines, ranks valid real-FPS CSVs above newer 0-FPS splash/helper CSVs, penetrates
//!     FEX/Proton/Wine process trees via 8-level comm + cmdline (.exe) matching + private-dir active-CSV fallback,
//!     holds valid game FPS across brief 2.5 s hitches (zero FPS <-> HZ flicker), and falls back to kernel
//!     idle_refresh_state compositor FPS (fps_src=kern) for non-MangoHud GPU apps/emulators/Moonlight.
//!   - Extra metrics: frametime (ft ms), rolling 1% Low FPS (fps_1p), 24-point frametime sparkline (ft_hist),
//!     RAM/ZRAM usage (/proc/meminfo), and dual-cluster CPU clocks (cpu_big_mhz / cpu_lit_mhz).
//!   - Post-game session summary via sessions::SessionTracker (~/.local/state/y700-hud-sessions.jsonl + notification).
use crate::sessions::{stats_from_frametimes, SampleMetrics, SessionTracker};
use std::collections::{HashMap, HashSet, VecDeque};
use std::ffi::OsStr;
use std::fs::{self, File};
use std::io::{Read, Seek, SeekFrom};
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::FileExt;
use std::path::{Path, PathBuf};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

const RENDER: &[u8] = b"/dev/dri/renderD128";
const RESCAN_S: f64 = 30.0;
const DEEP_S: f64 = 300.0;
const SLOW_S: f64 = 5.0;
const CAP_S: f64 = 30.0;
const FPS_MISS_S: f64 = 2.0;
const FPS_CANDIDATES: usize = 4;
const FPS_HOLD_S: f64 = 2.5;
const YOUNG_S: f64 = 60.0;
const FT_WIN_CAP: usize = 120; // ~60 s rolling window at 0.5 s for 1% Low FPS
const FT_HIST_CAP: usize = 24; // 24-point sparkline
const B: &str = "/sys/class/power_supply/qcom-battmgr-bat";
const U: &str = "/sys/class/power_supply/qcom-battmgr-usb";
const GPUF: &str = "/sys/class/devfreq/3d00000.gpu/cur_freq";
pub const RS: &str = "/sys/module/msm/parameters/idle_refresh_state";

/// One sample, in the order of the .kv cache file.
#[derive(Clone, Default, Debug)]
pub struct Kv {
    pub fps: String,
    pub fps_src: String,
    pub ft: String,
    pub fps_1p: String,
    pub ft_hist: String,
    pub hz: String,
    pub cpu: String,
    pub cpu_mhz: String,
    pub cpu_big_mhz: String,
    pub cpu_lit_mhz: String,
    pub cpu_c: String,
    pub gpu: String,
    pub gpu_mhz: String,
    pub gpu_c: String,
    pub mem_gb: String,
    pub mem_tot_gb: String,
    pub mem_pct: String,
    pub swap_gb: String,
    pub skin_c: String,
    pub thr: String,
    pub sys_w: String,
    pub bat_w: String,
    pub on: String,
    pub in_w: String,
    pub in_v: String,
    pub in_a: String,
    pub adapter: String,
    pub bat_pct: String,
    pub net_rx: String,
    pub net_tx: String,
}

impl Kv {
    pub fn pairs(&self) -> [(&'static str, &str); 30] {
        [
            ("fps", &self.fps), ("fps_src", &self.fps_src), ("ft", &self.ft), ("fps_1p", &self.fps_1p),
            ("ft_hist", &self.ft_hist), ("hz", &self.hz), ("cpu", &self.cpu), ("cpu_mhz", &self.cpu_mhz),
            ("cpu_big_mhz", &self.cpu_big_mhz), ("cpu_lit_mhz", &self.cpu_lit_mhz), ("cpu_c", &self.cpu_c),
            ("gpu", &self.gpu), ("gpu_mhz", &self.gpu_mhz), ("gpu_c", &self.gpu_c), ("mem_gb", &self.mem_gb),
            ("mem_tot_gb", &self.mem_tot_gb), ("mem_pct", &self.mem_pct), ("swap_gb", &self.swap_gb),
            ("skin_c", &self.skin_c), ("thr", &self.thr), ("sys_w", &self.sys_w), ("bat_w", &self.bat_w),
            ("on", &self.on), ("in_w", &self.in_w), ("in_v", &self.in_v), ("in_a", &self.in_a),
            ("adapter", &self.adapter), ("bat_pct", &self.bat_pct), ("net_rx", &self.net_rx), ("net_tx", &self.net_tx),
        ]
    }
}

fn now_wall() -> f64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs_f64()).unwrap_or(0.0)
}

fn mtime(path: &Path) -> Option<f64> {
    let m = fs::metadata(path).ok()?.modified().ok()?;
    Some(m.duration_since(UNIX_EPOCH).map(|d| d.as_secs_f64()).unwrap_or(0.0))
}

fn file_size(path: &Path) -> u64 {
    fs::metadata(path).map(|m| m.len()).unwrap_or(0)
}

fn fresh(path: &Path, now: f64, max_age: f64) -> bool {
    mtime(path).map_or(false, |t| now - t <= max_age)
}

/// Read up to the last 2048 bytes of a file and return complete newline-terminated lines (dropping a half-written tail).
fn tail_complete_lines(path: &Path) -> Vec<String> {
    let Ok(mut f) = File::open(path) else { return vec![] };
    let Ok(n) = f.seek(SeekFrom::End(0)) else { return vec![] };
    let start = n.saturating_sub(2048);
    if f.seek(SeekFrom::Start(start)).is_err() {
        return vec![];
    }
    let mut b = Vec::with_capacity(2048);
    if f.read_to_end(&mut b).is_err() || b.is_empty() {
        return vec![];
    }
    let ends_nl = b.ends_with(b"\n");
    let text = String::from_utf8_lossy(&b);
    let mut lines: Vec<&str> = text.split('\n').collect();
    if start > 0 && !lines.is_empty() {
        lines.remove(0); // first chunk after seek may be mid-line
    }
    if ends_nl {
        lines.pop(); // trailing empty element after final \n
    } else {
        // Drop potentially truncated in-progress write if there are earlier complete lines
        if lines.len() > 1 {
            lines.pop();
        }
    }
    lines.into_iter().map(|s| s.trim().to_string()).filter(|s| !s.is_empty()).collect()
}

/// Parse the latest valid (fps, frametime_ms) from the tail of a MangoHud CSV or Gallium HUD dump.
/// Rejects MangoHud's bogus pre-first-frame rows (fps < 0.5 or frametime > 2000 ms).
pub fn parse_log_tail(csv: bool, path: &Path) -> Option<(f64, f64)> {
    let lines = tail_complete_lines(path);
    for line in lines.iter().rev().take(6) {
        if csv {
            let mut it = line.split(',');
            let (Some(a), Some(b)) = (it.next(), it.next()) else { continue };
            let (Ok(fps), Ok(ft)) = (a.parse::<f64>(), b.parse::<f64>()) else { continue };
            if fps.is_finite() && fps >= 0.5 && fps <= 1000.0 && ft.is_finite() && ft >= 0.5 && ft <= 2000.0 {
                return Some((fps, ft));
            }
        } else {
            let Ok(fps) = line.parse::<f64>() else { continue };
            if fps.is_finite() && fps >= 0.5 && fps <= 1000.0 {
                return Some((fps, 1000.0 / fps));
            }
        }
    }
    None
}

fn field(txt: &str, key: &str) -> Option<String> {
    let i = txt.find(key)?;
    txt[i + key.len()..].split_whitespace().next().map(str::to_string)
}

fn strip_invalid_tail(b: &[u8]) -> &[u8] {
    let (mut pos, mut end) = (0, 0);
    for ch in b.utf8_chunks() {
        pos += ch.valid().len();
        if !ch.valid().is_empty() {
            end = pos;
        }
        pos += ch.invalid().len();
    }
    &b[..end]
}

fn ppid(stat: &[u8]) -> Option<i32> {
    let i = stat.iter().rposition(|&b| b == b')')?;
    let rest = std::str::from_utf8(&stat[i + 1..]).ok()?;
    rest.split_whitespace().nth(1)?.parse().ok()
}

/// Extract candidate game stems from /proc/<pid>/cmdline (penetrating FEXInterpreter / wine / proton wrappers).
pub fn cmdline_stems(raw: &[u8]) -> Vec<String> {
    let mut out = Vec::new();
    for arg in raw.split(|&b| b == 0) {
        let Ok(s) = std::str::from_utf8(arg) else { continue };
        let s = s.trim();
        if s.is_empty() || s.starts_with('-') {
            continue;
        }
        let base = s.rsplit(|c| c == '/' || c == '\\').next().unwrap_or("");
        if base.len() < 2 {
            continue;
        }
        let low = base.to_ascii_lowercase();
        if low.ends_with(".exe") {
            let stem = &base[..base.len() - 4];
            if !stem.is_empty() && !is_wrapper_name(&stem.to_ascii_lowercase()) {
                out.push(stem.to_string());
            }
        } else if !is_wrapper_name(&low) && out.is_empty() {
            let stem = base.rsplit_once('.').map_or(base, |(a, _)| a);
            if stem.len() >= 2 {
                out.push(stem.to_string());
            }
        }
    }
    out
}

fn is_wrapper_name(low: &str) -> bool {
    matches!(
        low,
        "sh" | "bash" | "python" | "python3" | "proton" | "reaper" | "srt-bwrap" | "pressure-vessel"
            | "fexinterpreter" | "fexloader" | "wine" | "wine64" | "wine-preloader" | "wine64-preloader"
            | "wineserver" | "start" | "conhost" | "explorer" | "services" | "winedevice" | "plugplay"
            | "svchost" | "rpcss" | "tabtip" | "steam" | "steam-launch-wrapper" | "env"
    )
}

fn starts_with_ignore_ascii_case(hay: &str, needle: &str) -> bool {
    hay.len() >= needle.len() && hay.as_bytes()[..needle.len()].eq_ignore_ascii_case(needle.as_bytes())
}

/// Pick the best freshly-written MangoHud CSV in `dir`.
/// Prefers matching `bases` (prefix match), and ALWAYS ranks valid real-FPS CSVs above 0-FPS splash/helper CSVs.
pub fn best_active_csv(dir: &Path, bases: &[String], now: f64) -> Option<(PathBuf, f64, f64)> {
    let mut matched: Vec<(bool, u64, f64, PathBuf, f64, f64)> = Vec::new();
    let mut any_valid: Vec<(u64, f64, PathBuf, f64, f64)> = Vec::new();
    for e in fs::read_dir(dir).ok()?.flatten() {
        let name = e.file_name();
        let Some(ns) = name.to_str() else { continue };
        if !ns.ends_with(".csv") || ns.starts_with('.') {
            continue;
        }
        let p = e.path();
        let Some(mt) = mtime(&p) else { continue };
        if now - mt > 3.5 {
            continue;
        }
        let Some((fps, ft)) = parse_log_tail(true, &p) else { continue };
        let sz = file_size(&p);
        let is_match = bases.iter().any(|b| !b.is_empty() && starts_with_ignore_ascii_case(ns, b));
        if is_match {
            matched.push((true, sz, mt, p.clone(), fps, ft));
        }
        if now - mt <= 3.0 {
            any_valid.push((sz, mt, p, fps, ft));
        }
    }
    if !matched.is_empty() {
        // Prefer larger established log (avoids newly spawned tiny helper), tie-break by newest mtime
        matched.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| b.2.total_cmp(&a.2)));
        let (_, _, _, p, fps, ft) = matched.remove(0);
        return Some((p, fps, ft));
    }
    if !any_valid.is_empty() {
        any_valid.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| b.1.total_cmp(&a.1)));
        let (_, _, p, fps, ft) = any_valid.remove(0);
        return Some((p, fps, ft));
    }
    None
}

/// Parse MemTotal, MemAvailable, SwapTotal, SwapFree (all in KiB) from /proc/meminfo.
pub fn parse_meminfo(txt: &str) -> Option<(f64, f64, i64, f64)> {
    let (mut mt, mut ma, mut st, mut sf) = (0u64, 0u64, 0u64, 0u64);
    for line in txt.lines() {
        let mut it = line.split_whitespace();
        let (Some(k), Some(v)) = (it.next(), it.next()) else { continue };
        let Ok(n) = v.parse::<u64>() else { continue };
        match k {
            "MemTotal:" => mt = n,
            "MemAvailable:" => ma = n,
            "SwapTotal:" => st = n,
            "SwapFree:" => sf = n,
            _ => {}
        }
    }
    if mt == 0 {
        return None;
    }
    let used_kib = mt.saturating_sub(ma);
    let swap_kib = st.saturating_sub(sf);
    let used_gb = used_kib as f64 / 1_048_576.0;
    let tot_gb = mt as f64 / 1_048_576.0;
    let pct = ((used_kib as f64 * 100.0) / mt as f64).round() as i64;
    let swap_gb = swap_kib as f64 / 1_048_576.0;
    Some((used_gb, tot_gb, pct, swap_gb))
}

fn fmt_g6(v: f64) -> String {
    if v == 0.0 {
        return if v.is_sign_negative() { "-0".into() } else { "0".into() };
    }
    if !v.is_finite() {
        return format!("{v}");
    }
    let strip = |s: String| if s.contains('.') { s.trim_end_matches('0').trim_end_matches('.').to_string() } else { s };
    let s = format!("{:.5e}", v);
    let (mant, e) = s.split_once('e').unwrap_or((&s, "0"));
    let e: i32 = e.parse().unwrap_or(0);
    if !(-4..6).contains(&e) {
        format!("{}e{}{:02}", strip(mant.to_string()), if e < 0 { '-' } else { '+' }, e.abs())
    } else {
        strip(format!("{:.*}", (5 - e).max(0) as usize, v))
    }
}

fn fmax(v: impl Iterator<Item = f64>) -> f64 {
    v.fold(None, |m: Option<f64>, x| Some(m.map_or(x, |m| m.max(x)))).unwrap_or(0.0)
}

enum Src {
    Found(bool, PathBuf, String), // (csv?, log path, fallback name)
    Miss(f64),
}

struct HeldFps {
    mono: f64,
    path: PathBuf,
    is_csv: bool,
    fallback_name: String,
    fps: f64,
    ft: f64,
}

pub struct Sampler {
    t0: Instant,
    known: HashSet<i32>,
    fds: HashMap<(i32, String), (String, String)>,
    last_full: f64,
    last_deep: f64,
    nfd: HashMap<i32, u64>,
    born: HashMap<i32, f64>,
    reps: Option<HashMap<String, Vec<(i32, String, String)>>>,
    ok: HashMap<String, i64>,
    ok_usb_type: String,
    last_pid: Option<String>,
    prev: Option<(f64, u64, u64, HashMap<String, (i32, u64)>)>,
    h: HashMap<String, File>,
    skin: (f64, f64),
    cap: (i64, f64),
    net: Option<(String, u64, u64, f64)>,
    fps_src: HashMap<i32, Src>,
    held_fps: Option<HeldFps>,
    ft_win: VecDeque<f64>,
    ft_hist: VecDeque<u16>,
    last_fps_mono: f64,
    sessions: SessionTracker,
    cpu_z: Vec<String>,
    gpu_z: Vec<String>,
    skin_z: Vec<String>,
    cool: Vec<String>,
    pol: Vec<(u32, String)>, // (policy_id, scaling_cur_freq path)
    logs: PathBuf,
    cache: Option<PathBuf>,
    pub line: String,
    pub hz_vote: Option<String>,
}

impl Sampler {
    pub fn new(write_cache: bool) -> Self {
        let rt = std::env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from).unwrap_or_else(|| "/tmp".into());
        let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| "/".into());
        let session_store = write_cache.then(|| home.join(".local/state/y700-hud-sessions.jsonl"));
        let mut s = Sampler {
            t0: Instant::now(),
            known: HashSet::new(),
            fds: HashMap::new(),
            last_full: -1e9,
            last_deep: -1e9,
            nfd: HashMap::new(),
            born: HashMap::new(),
            reps: None,
            ok: HashMap::new(),
            ok_usb_type: String::new(),
            last_pid: None,
            prev: None,
            h: HashMap::new(),
            skin: (0.0, -1e9),
            cap: (-1, -1e9),
            net: None,
            fps_src: HashMap::new(),
            held_fps: None,
            ft_win: VecDeque::with_capacity(FT_WIN_CAP),
            ft_hist: VecDeque::with_capacity(FT_HIST_CAP),
            last_fps_mono: -1e9,
            sessions: SessionTracker::new(session_store, write_cache),
            cpu_z: vec![],
            gpu_z: vec![],
            skin_z: vec![],
            cool: vec![],
            pol: vec![],
            logs: home.join(".cache/y700-hud"),
            cache: write_cache.then(|| rt.join("y700-hud.txt")),
            line: String::new(),
            hz_vote: None,
        };
        let t = Path::new("/sys/class/thermal");
        for e in fs::read_dir(t).into_iter().flatten().flatten() {
            let n = e.file_name().to_string_lossy().into_owned();
            let ty = fs::read_to_string(e.path().join("type")).unwrap_or_default();
            let ty = ty.trim();
            let p = |f: &str| e.path().join(f).to_string_lossy().into_owned();
            if n.starts_with("thermal_zone") {
                if ty.starts_with("cpu-") {
                    s.cpu_z.push(p("temp"));
                } else if ty.starts_with("gpuss-") {
                    s.gpu_z.push(p("temp"));
                } else if ty == "skin-thermal" {
                    s.skin_z.push(p("temp"));
                }
            } else if n.starts_with("cooling_device") && (ty.starts_with("cpufreq") || ty.starts_with("devfreq")) {
                s.cool.push(p("cur_state"));
            }
        }
        for e in fs::read_dir("/sys/devices/system/cpu/cpufreq").into_iter().flatten().flatten() {
            let name = e.file_name().to_string_lossy().into_owned();
            let f = e.path().join("scaling_cur_freq");
            if let Some(id) = name.strip_prefix("policy").and_then(|x| x.parse::<u32>().ok()) {
                if f.exists() {
                    s.pol.push((id, f.to_string_lossy().into_owned()));
                }
            }
        }
        s.pol.sort_by_key(|(id, _)| *id);
        s.cleanup_logs();
        s
    }

    fn mono(&self) -> f64 {
        self.t0.elapsed().as_secs_f64()
    }

    pub fn force_rescan(&mut self, deep: bool) {
        self.last_full = -1e9;
        if deep {
            self.last_deep = -1e9;
        }
    }

    pub fn pv(&mut self, path: &str, size: usize) -> Option<String> {
        if !self.h.contains_key(path) {
            let f = File::open(path).ok()?;
            self.h.insert(path.to_string(), f);
        }
        let mut buf = vec![0u8; size];
        match self.h[path].read_at(&mut buf, 0) {
            Ok(n) => Some(String::from_utf8_lossy(&buf[..n]).into_owned()),
            Err(_) => {
                self.h.remove(path);
                None
            }
        }
    }

    fn iv(&mut self, path: &str, default: i64, hold: bool) -> i64 {
        let v = self.pv(path, 4096).and_then(|s| s.split_whitespace().next().and_then(|t| t.parse::<i64>().ok()));
        match v {
            Some(v) => {
                if hold {
                    self.ok.insert(path.to_string(), v);
                }
                v
            }
            None if hold => *self.ok.get(path).unwrap_or(&default),
            None => default,
        }
    }

    fn net(&mut self, mono: f64) -> Option<(f64, f64)> {
        let cur = self.pv("/proc/net/route", 8192).and_then(|t| default_dev(&t)).and_then(|d| {
            let rx = self.iv(&format!("/sys/class/net/{d}/statistics/rx_bytes"), -1, false);
            let tx = self.iv(&format!("/sys/class/net/{d}/statistics/tx_bytes"), -1, false);
            (rx >= 0 && tx >= 0).then_some((d, rx as u64, tx as u64, mono))
        });
        let rate = match (&self.net, &cur) {
            (Some((d0, r0, t0, m0)), Some((d, r, t, m))) if d0 == d && r >= r0 && t >= t0 && m > m0 => {
                Some(((r - r0) as f64 / (m - m0), (t - t0) as f64 / (m - m0)))
            }
            _ => None,
        };
        self.net = cur;
        rate
    }

    // ---- GPU clients
    fn scan_pid(&mut self, pid: i32, n: Option<u64>) {
        let d = format!("/proc/{pid}/fd");
        let n = match n {
            Some(n) => n,
            None => match fs::metadata(&d) {
                Ok(m) => m.len(),
                Err(_) => return,
            },
        };
        self.nfd.insert(pid, n);
        let Ok(rd) = fs::read_dir(&d) else { return };
        for e in rd.flatten() {
            let fd = e.file_name().to_string_lossy().into_owned();
            let key = (pid, fd);
            if self.fds.contains_key(&key) {
                continue;
            }
            match fs::read_link(e.path()) {
                Ok(t) if t.as_os_str().as_bytes() == RENDER => {}
                _ => continue,
            }
            let path = format!("/proc/{pid}/fdinfo/{}", key.1);
            let txt = fs::read(&path).map(|b| String::from_utf8_lossy(&b).into_owned()).unwrap_or_default();
            if let Some(c) = field(&txt, "drm-client-id:") {
                self.fds.insert(key, (path, c));
                self.reps = None;
            }
        }
    }

    fn proc_fd_count(pid: i32) -> Option<u64> {
        fs::metadata(format!("/proc/{pid}/fd")).ok().map(|m| m.len())
    }

    fn refresh_fds(&mut self, now: f64) {
        let born: Vec<(i32, f64)> = self.born.iter().map(|(p, t)| (*p, *t)).collect();
        for (p, t) in born {
            let n = if now - t > YOUNG_S { None } else { Self::proc_fd_count(p) };
            match n {
                None => {
                    self.born.remove(&p);
                }
                Some(n) => {
                    if self.nfd.get(&p) != Some(&n) {
                        self.scan_pid(p, Some(n));
                    }
                }
            }
        }
        let full = now - self.last_full >= RESCAN_S;
        let lp = self.pv("/proc/loadavg", 128).and_then(|s| s.split_whitespace().last().map(str::to_string));
        if !full && lp.is_some() && lp == self.last_pid {
            return;
        }
        let Ok(rd) = fs::read_dir("/proc") else { return };
        let pids: HashSet<i32> = rd
            .flatten()
            .filter_map(|e| {
                let n = e.file_name();
                let b = n.as_bytes();
                if !b.is_empty() && b.iter().all(u8::is_ascii_digit) { std::str::from_utf8(b).ok()?.parse().ok() } else { None }
            })
            .collect();
        self.last_pid = lp;
        let first = self.known.is_empty();
        let new: Vec<i32> = pids.difference(&self.known).copied().collect();
        for p in new {
            self.scan_pid(p, None);
            if !first {
                self.born.entry(p).or_insert(now);
            }
        }
        if full {
            self.last_full = now;
            let deep = now - self.last_deep >= DEEP_S;
            if deep {
                self.last_deep = now;
            }
            let both: Vec<i32> = pids.intersection(&self.known).copied().collect();
            for p in both {
                let Some(n) = Self::proc_fd_count(p) else { continue };
                if deep || self.nfd.get(&p) != Some(&n) {
                    self.scan_pid(p, Some(n));
                }
            }
        }
        self.known = pids;
        let known = &self.known;
        self.nfd.retain(|p, _| known.contains(p));
        let gone: Vec<(i32, String)> = self.fds.keys().filter(|k| !self.known.contains(&k.0)).cloned().collect();
        for k in &gone {
            if let Some((path, _)) = self.fds.remove(k) {
                self.h.remove(&path);
            }
        }
        if !gone.is_empty() {
            self.reps = None;
        }
    }

    fn gpu_ns(&mut self) -> HashMap<String, (i32, u64)> {
        let mut reps = match self.reps.take() {
            Some(r) => r,
            None => {
                let mut r: HashMap<String, Vec<(i32, String, String)>> = HashMap::new();
                for ((pid, fd), (path, c)) in &self.fds {
                    r.entry(c.clone()).or_default().push((*pid, fd.clone(), path.clone()));
                }
                for v in r.values_mut() {
                    v.sort();
                }
                r
            }
        };
        let mut out = HashMap::new();
        let clients: Vec<String> = reps.keys().cloned().collect();
        for c in clients {
            let holders = reps.get_mut(&c).unwrap();
            let mut hit = None;
            while let Some((pid, fd, path)) = holders.first().cloned() {
                if let Some(t) = self.pv(&path, 4096) {
                    if field(&t, "drm-client-id:").as_deref() == Some(c.as_str()) {
                        hit = Some((pid, t));
                        break;
                    }
                }
                holders.remove(0);
                self.fds.remove(&(pid, fd));
                self.h.remove(&path);
                self.known.remove(&pid);
                self.last_pid = None;
            }
            match hit {
                None => {
                    reps.remove(&c);
                }
                Some((pid, t)) => {
                    if let Some(ns) = field(&t, "drm-engine-gpu:").and_then(|s| s.parse::<u64>().ok()) {
                        out.insert(c, (pid, ns));
                    }
                }
            }
        }
        self.reps = Some(reps);
        out
    }

    // ---- FPS detection
    fn collect_bases(top: i32) -> (Vec<String>, Option<PathBuf>, String) {
        let mut bases = Vec::new();
        let mut gl_file = None;
        let mut fallback = String::new();
        let (mut p, mut depth) = (Some(top), 0);
        while let Some(pp) = p {
            if pp == 0 || pp == 1 || depth >= 8 {
                break;
            }
            if let Ok(raw) = fs::read(format!("/proc/{pp}/comm")) {
                let comm = strip_invalid_tail(raw.trim_ascii());
                if let Ok(cs) = std::str::from_utf8(comm) {
                    let base = cs.rsplit_once('.').map_or(cs, |(a, _)| a);
                    if !base.is_empty() && !is_wrapper_name(&base.to_ascii_lowercase()) {
                        if fallback.is_empty() {
                            fallback = base.to_string();
                        }
                        if !bases.iter().any(|x| x == base) {
                            bases.push(base.to_string());
                        }
                    }
                }
            }
            if let Ok(cmd) = fs::read(format!("/proc/{pp}/cmdline")) {
                for stem in cmdline_stems(&cmd) {
                    if fallback.is_empty() {
                        fallback = stem.clone();
                    }
                    if !bases.iter().any(|x| x == &stem) {
                        bases.push(stem);
                    }
                }
            }
            if gl_file.is_none() {
                if let Ok(env) = fs::read(format!("/proc/{pp}/environ")) {
                    for kv in env.split(|&b| b == 0) {
                        if let Some(d) = kv.strip_prefix(b"GALLIUM_HUD_DUMP_DIR=") {
                            if !d.is_empty() {
                                gl_file = Some(Path::new(OsStr::from_bytes(d)).join("fps"));
                            }
                            break;
                        }
                    }
                }
            }
            p = fs::read(format!("/proc/{pp}/stat")).ok().and_then(|st| ppid(&st));
            depth += 1;
        }
        (bases, gl_file, fallback)
    }

    fn find_game_fps(&mut self, cands: &[i32], now: f64, mono: f64) -> Option<(PathBuf, bool, String, f64, f64)> {
        // 1. Check cached active sources first (preserve across minor candidate shuffling)
        let mut tried_cands = Vec::new();
        for &pid in cands {
            if let Some(Src::Found(csv, p, fb)) = self.fps_src.get(&pid) {
                if fresh(p, now, 3.5) {
                    if let Some((fps, ft)) = parse_log_tail(*csv, p) {
                        return Some((p.clone(), *csv, fb.clone(), fps, ft));
                    }
                }
            }
            tried_cands.push(pid);
        }
        // 2. Check last held log directly (survives a 1-tick GPU idle pause or top-4 reshuffle!)
        if let Some(h) = &self.held_fps {
            if fresh(&h.path, now, 3.5) {
                if let Some((fps, ft)) = parse_log_tail(h.is_csv, &h.path) {
                    return Some((h.path.clone(), h.is_csv, h.fallback_name.clone(), fps, ft));
                }
            }
        }
        // 3. Search candidate process trees (8 levels, comm + cmdline + Gallium env)
        let mut all_bases = Vec::new();
        let mut first_fb = String::new();
        for pid in tried_cands {
            if matches!(self.fps_src.get(&pid), Some(Src::Miss(t)) if mono - t < FPS_MISS_S) {
                continue;
            }
            let (bases, gl_file, fb) = Self::collect_bases(pid);
            if first_fb.is_empty() && !fb.is_empty() {
                first_fb = fb.clone();
            }
            if let Some(gl) = gl_file {
                if fresh(&gl, now, 3.5) {
                    if let Some((fps, ft)) = parse_log_tail(false, &gl) {
                        self.fps_src.insert(pid, Src::Found(false, gl.clone(), fb.clone()));
                        return Some((gl, false, fb, fps, ft));
                    }
                }
            }
            for b in bases {
                if !all_bases.iter().any(|x| x == &b) {
                    all_bases.push(b);
                }
            }
            self.fps_src.insert(pid, Src::Miss(mono));
        }
        // 4. Smart MangoHud CSV search (matched prefix preferred, valid-FPS active CSV fallback)
        if !cands.is_empty() {
            if let Some((p, fps, ft)) = best_active_csv(&self.logs, &all_bases, now) {
                if let Some(&top) = cands.first() {
                    self.fps_src.insert(top, Src::Found(true, p.clone(), first_fb.clone()));
                }
                return Some((p, true, first_fb, fps, ft));
            }
        } else if let Some((p, fps, ft)) = best_active_csv(&self.logs, &[], now) {
            // Even if renderD128 delta momentarily paused, a freshly written valid MangoHud CSV is a live game
            return Some((p, true, String::new(), fps, ft));
        }
        None
    }

    fn push_ft(&mut self, ft_ms: f64, mono: f64) {
        self.last_fps_mono = mono;
        if self.ft_win.len() == FT_WIN_CAP {
            self.ft_win.pop_front();
        }
        self.ft_win.push_back(ft_ms);
        if self.ft_hist.len() == FT_HIST_CAP {
            self.ft_hist.pop_front();
        }
        let tenths = (ft_ms * 10.0).round().clamp(1.0, 9999.0) as u16;
        self.ft_hist.push_back(tenths);
    }

    fn format_ft_hist(&self) -> String {
        let mut s = String::with_capacity(self.ft_hist.len() * 4);
        for (i, v) in self.ft_hist.iter().enumerate() {
            if i > 0 {
                s.push(',');
            }
            s.push_str(&v.to_string());
        }
        s
    }

    // ---- one sample
    pub fn sample(&mut self) -> Kv {
        let now = now_wall();
        let mono = self.mono();
        self.refresh_fds(mono);
        let (total, idle) = self
            .pv("/proc/stat", 256)
            .and_then(|s| {
                let v: Vec<u64> = s.split('\n').next()?.split_whitespace().skip(1).map(|x| x.parse().ok()).collect::<Option<_>>()?;
                (v.len() >= 5).then(|| (v.iter().sum::<u64>(), v[3] + v[4]))
            })
            .unwrap_or((0, 0));
        let g = self.gpu_ns();
        let (mut cpu, mut busy) = (0i64, 0i64);
        let mut cands = Vec::new();
        if let Some((pw, pt, pi, pg)) = self.prev.take() {
            let dt_ns = ((mono - pw) * 1e9).max(1.0);
            let d = total as f64 - pt as f64;
            cpu = if d > 0.0 { (100.0 * (d - (idle as f64 - pi as f64)) / d) as i64 } else { 0 };
            let (mut tot, mut perpid) = (0f64, Vec::<(i32, f64)>::new());
            for (c, (pid, ns)) in &g {
                let Some((_, pns)) = pg.get(c) else { continue };
                if ns <= pns {
                    continue;
                }
                let dd = (ns - pns) as f64;
                tot += dd;
                match perpid.iter_mut().find(|(p, _)| p == pid) {
                    Some(e) => e.1 += dd,
                    None => perpid.push((*pid, dd)),
                }
            }
            busy = ((tot * 100.0 / dt_ns) as i64).min(100);
            if !perpid.is_empty() {
                perpid.sort_by(|a, b| b.1.total_cmp(&a.1));
                cands = perpid.iter().take(FPS_CANDIDATES).map(|x| x.0).collect();
            }
        }
        self.prev = Some((mono, total, idle, g));
        self.fps_src.retain(|pid, _| self.known.contains(pid));

        // Read idle_refresh_state once (used for both panel Hz and kernel-FPS fallback)
        let rs_txt = self.pv(RS, 4096);
        let hz = self.hz_vote.take().or_else(|| rs_txt.as_deref().and_then(hz_of)).unwrap_or_default();

        // Game FPS detection (MangoHud / Gallium -> hold grace -> kernel compositor fallback)
        let mut fps_val: Option<(f64, f64)> = None;
        let mut fps_src = String::new();
        let mut active_game_log: Option<(PathBuf, bool, String)> = None;
        if let Some((path, is_csv, fb, f, ft)) = self.find_game_fps(&cands, now, mono) {
            self.held_fps = Some(HeldFps {
                mono,
                path: path.clone(),
                is_csv,
                fallback_name: fb.clone(),
                fps: f,
                ft,
            });
            fps_val = Some((f, ft));
            fps_src = "game".into();
            active_game_log = Some((path, is_csv, fb));
        } else if let Some(h) = &self.held_fps {
            if mono - h.mono <= FPS_HOLD_S && fresh(&h.path, now, 4.0) {
                fps_val = Some((h.fps, h.ft));
                fps_src = "game".into();
                active_game_log = Some((h.path.clone(), h.is_csv, h.fallback_name.clone()));
            } else {
                self.held_fps = None;
            }
        }
        // Fallback for non-MangoHud GPU games / emulators / Moonlight streaming:
        // only when GPU is genuinely working (>= 15%) and display commits are active (idle_ms < 250).
        if fps_val.is_none() && busy >= 15 {
            if let Some(txt) = rs_txt.as_deref() {
                let kfps = num_of(txt, " fps ").and_then(|s| s.parse::<f64>().ok()).unwrap_or(0.0);
                let idle_ms = num_of(txt, " idle_ms ").and_then(|s| s.parse::<u64>().ok()).unwrap_or(999);
                if kfps >= 5.0 && idle_ms < 250 {
                    fps_val = Some((kfps, 1000.0 / kfps));
                    fps_src = "kern".into();
                }
            }
        }

        if let Some((_, ft_ms)) = fps_val {
            self.push_ft(ft_ms, mono);
        } else if mono - self.last_fps_mono > 3.0 {
            self.ft_win.clear();
            self.ft_hist.clear();
        }
        let fps = fps_val.map(|(f, _)| format!("{}", f.round() as i64)).unwrap_or_default();
        let ft = fps_val.map(|(_, ft_ms)| format!("{ft_ms:.1}")).unwrap_or_default();
        let fps_1p = if fps_val.is_some() && self.ft_win.len() >= 4 {
            let slice: Vec<f64> = self.ft_win.iter().copied().collect();
            stats_from_frametimes(&slice).map(|(_, low1, _)| format!("{}", low1.round() as i64)).unwrap_or_default()
        } else {
            String::new()
        };
        let ft_hist = if fps_val.is_some() { self.format_ft_hist() } else { String::new() };

        // CPU clusters (policy0 = Performance Oryon-M, policy6 = Prime Oryon-L)
        let pol = std::mem::take(&mut self.pol);
        let (mut mhz, mut lit_mhz, mut big_mhz) = (0i64, 0i64, 0i64);
        for (id, p) in &pol {
            let f = self.iv(p, 0, false) / 1000;
            mhz = mhz.max(f);
            if *id == 0 {
                lit_mhz = f;
            } else {
                big_mhz = big_mhz.max(f);
            }
        }
        self.pol = pol;

        // Temperatures & throttling
        let cz = std::mem::take(&mut self.cpu_z);
        let ct = fmax(cz.iter().map(|p| self.iv(p, 0, false) as f64 / 1000.0).collect::<Vec<_>>().into_iter());
        self.cpu_z = cz;
        let gz = std::mem::take(&mut self.gpu_z);
        let gt = fmax(gz.iter().map(|p| self.iv(p, 0, false) as f64 / 1000.0).collect::<Vec<_>>().into_iter());
        self.gpu_z = gz;
        if mono - self.skin.1 >= SLOW_S {
            let sz = std::mem::take(&mut self.skin_z);
            let v = fmax(sz.iter().map(|p| self.iv(p, 0, true) as f64 / 1000.0).collect::<Vec<_>>().into_iter());
            self.skin_z = sz;
            self.skin = (v, mono);
        }
        let skin = self.skin.0;

        // Memory (RAM + ZRAM)
        let mem = self.pv("/proc/meminfo", 2048).and_then(|t| parse_meminfo(&t));
        let (mem_gb_v, mem_gb, mem_tot_gb, mem_pct, swap_gb) = match mem {
            Some((u, tot, pct, sw)) => (u, format!("{u:.1}"), format!("{tot:.1}"), pct.to_string(), format!("{sw:.1}")),
            None => (0.0, String::new(), String::new(), String::new(), String::new()),
        };

        // Battery, charger, power
        if mono - self.cap.1 >= CAP_S {
            let c = self.iv(&format!("{B}/capacity"), -1, true);
            self.cap = (if (0..=100).contains(&c) { c } else { self.cap.0 }, mono);
        }
        let cap = self.cap.0;
        let bat = if cap >= 0 { format!("BAT {cap}% | ") } else { String::new() };
        let cool = std::mem::take(&mut self.cool);
        let thr = cool.iter().any(|p| self.iv(p, 0, false) > 0);
        self.cool = cool;
        let gf = self.iv(GPUF, 0, true) as f64 / 1e6;
        let bi = self.iv(&format!("{B}/current_now"), 0, true) as f64;
        let bv = self.iv(&format!("{B}/voltage_now"), 0, true) as f64;
        let on = self.iv(&format!("{U}/online"), 0, true);
        let (mut ui, mut uv, mut adap) = (0f64, 0f64, String::new());
        if on == 1 {
            ui = self.iv(&format!("{U}/current_now"), 0, true) as f64;
            uv = self.iv(&format!("{U}/voltage_now"), 0, true) as f64;
            let t = match self.pv(&format!("{U}/usb_type"), 4096) {
                Some(t) => t,
                None => self.ok_usb_type.clone(),
            };
            self.ok_usb_type = t.clone();
            adap = bracketed(&t).unwrap_or_default();
        }
        let net = self.net(mono);
        let bp = (bi / 1000.0) * (bv / 1000.0);
        let pump = on == 1 && ui <= 0.0 && bp / 1e6 > 0.5;
        let inw = ui / 1000.0 * uv / 1000.0 / 1e6;
        let (inv, ina) = (uv / 1e6, ui / 1e6);
        let lab = adapter_label(&adap, inv, pump);
        let vin = format!(" {inv:.1}V") + &if lab.is_empty() { String::new() } else { format!(" {lab}") };
        let pwt = if pump {
            format!("chg {:.1}W{vin} (charge pump: input not measured)", bp / 1e6)
        } else if on == 1 && bp / 1e6 > 0.5 {
            format!("in {inw:.1}W{vin} (batt {:+.1}W)", bp / 1e6)
        } else if on == 1 {
            format!("{:.1}W (charger{vin})", inw - bp / 1e6)
        } else {
            format!("{:.1}W batt", -bp / 1e6)
        };
        let (sysw, batw) = if on == 1 {
            ((ui / 1000.0 * uv / 1000.0 - bp) / 1e6, fmt_g6(bp / 1e6))
        } else {
            (-bp / 1e6, String::new())
        };

        // Feed active game session tracker (post-game summary)
        if let (Some((path, is_csv, fb)), Some((_, ft_ms))) = (active_game_log, fps_val) {
            self.sessions.record(
                mono,
                &path,
                is_csv,
                &fb,
                SampleMetrics {
                    ft_ms,
                    skin_c: skin,
                    cpu_c: ct,
                    gpu_c: gt,
                    mem_gb: mem_gb_v,
                    sys_w: (!pump).then_some(sysw),
                },
            );
        } else {
            self.sessions.tick_idle(mono);
        }

        let head = if !fps.is_empty() {
            let low = if !fps_1p.is_empty() { format!(" (1%L {fps_1p})") } else { String::new() };
            format!("{fps} FPS{low} | ")
        } else if !hz.is_empty() {
            format!("{hz}Hz | ")
        } else {
            String::new()
        };
        let mems = if !mem_gb.is_empty() { format!(" | RAM {mem_gb}/{mem_tot_gb}G") } else { String::new() };
        let nets = net.map_or(String::new(), |(r, t)| format!(" | NET ↓{} ↑{}", speed(r), speed(t)));
        let line = format!(
            "{head}CPU {cpu}% {mhz}MHz {}C | GPU {busy}% {}MHz {}C{mems} | SKIN {}C{}{nets} | {bat}{pwt}",
            ct as i64, gf as i64, gt as i64, skin as i64, if thr { " THR" } else { "" }
        );
        let on1 = on == 1;
        let unknown = |s: String| if pump { String::new() } else { s };
        let kv = Kv {
            fps,
            fps_src,
            ft,
            fps_1p,
            ft_hist,
            hz,
            cpu: cpu.to_string(),
            cpu_mhz: mhz.to_string(),
            cpu_big_mhz: big_mhz.to_string(),
            cpu_lit_mhz: lit_mhz.to_string(),
            cpu_c: (ct as i64).to_string(),
            gpu: busy.to_string(),
            gpu_mhz: (gf as i64).to_string(),
            gpu_c: (gt as i64).to_string(),
            mem_gb,
            mem_tot_gb,
            mem_pct,
            swap_gb,
            skin_c: (skin as i64).to_string(),
            thr: if thr { "1" } else { "0" }.to_string(),
            sys_w: unknown(format!("{sysw:.1}")),
            bat_w: batw,
            on: on.to_string(),
            in_w: unknown(format!("{:.1}", if on1 { inw } else { 0.0 })),
            in_v: format!("{:.2}", if on1 { inv } else { 0.0 }),
            in_a: unknown(format!("{:.2}", if on1 { ina } else { 0.0 })),
            adapter: if on1 { lab } else { String::new() },
            bat_pct: if cap >= 0 { cap.to_string() } else { String::new() },
            net_rx: net.map_or(String::new(), |n| format!("{:.0}", n.0)),
            net_tx: net.map_or(String::new(), |n| format!("{:.0}", n.1)),
        };
        self.write(&line, &kv);
        self.line = line;
        kv
    }

    pub fn prime(&mut self) {
        let (cache, line, vote) = (self.cache.take(), std::mem::take(&mut self.line), self.hz_vote.take());
        self.sample();
        (self.cache, self.line, self.hz_vote) = (cache, line, vote);
    }

    fn write(&self, line: &str, kv: &Kv) {
        let Some(cache) = &self.cache else { return };
        let c = cache.as_os_str().as_bytes();
        let with = |suffix: &str| PathBuf::from(OsStr::from_bytes(&[c, suffix.as_bytes()].concat()));
        let body: String = kv.pairs().iter().map(|(k, v)| format!("{k}={v}\n")).collect();
        let _ = fs::write(with(".rs.tmp"), format!("{line}\n"))
            .and_then(|_| fs::write(with(".kv.rs.tmp"), body))
            .and_then(|_| fs::rename(with(".rs.tmp"), cache))
            .and_then(|_| fs::rename(with(".kv.rs.tmp"), with(".kv")));
    }

    fn cleanup_logs(&self) {
        let now = now_wall();
        let gl = self.logs.join("gl");
        let _ = fs::create_dir_all(&gl);
        let old = |p: &Path| mtime(p).map_or(false, |t| now - t > 3.0 * 3600.0);
        for e in fs::read_dir(&self.logs).into_iter().flatten().flatten() {
            let n = e.file_name();
            let nb = n.as_bytes();
            if !nb.starts_with(b".") && nb.ends_with(b".csv") && old(&e.path()) {
                let _ = fs::remove_file(e.path());
            }
        }
        fn recent(d: &Path, now: f64) -> bool {
            for e in fs::read_dir(d).into_iter().flatten().flatten() {
                let p = e.path();
                if mtime(&p).map_or(false, |t| now - t <= 3.0 * 3600.0) {
                    return true;
                }
                if e.file_type().map_or(false, |t| t.is_dir()) && recent(&p, now) {
                    return true;
                }
            }
            false
        }
        for e in fs::read_dir(&gl).into_iter().flatten().flatten() {
            let n = e.file_name();
            let nb = n.as_bytes();
            if nb.starts_with(b".") || !e.file_type().map_or(false, |t| t.is_dir()) {
                continue;
            }
            if !nb.is_empty() && nb.iter().all(u8::is_ascii_digit) && Path::new("/proc").join(&n).is_dir() {
                continue;
            }
            if !recent(&e.path(), now) {
                let _ = fs::remove_dir_all(e.path());
            }
        }
    }
}

fn adapter_label(t: &str, volts: f64, pump: bool) -> String {
    match t {
        _ if pump => "PPS".into(),
        "PD_PPS" => "PPS".into(),
        "PD" | "PD_DRP" => "PD".into(),
        "SDP" if volts > 6.0 => "PD".into(),
        "Unknown" => String::new(),
        a => a.into(),
    }
}

fn bracketed(t: &str) -> Option<String> {
    let mut from = 0;
    while let Some(i) = t[from..].find('[') {
        let s = from + i + 1;
        let j = t[s..].find(']')?;
        if j > 0 {
            return Some(t[s..s + j].to_string());
        }
        from = s;
    }
    None
}

fn default_dev(t: &str) -> Option<String> {
    t.lines()
        .skip(1)
        .filter_map(|l| {
            let f: Vec<&str> = l.split_whitespace().collect();
            let flags = u32::from_str_radix(f.get(3)?, 16).ok()?;
            let ok = f.len() >= 8 && f[1] == "00000000" && f[7] == "00000000" && f[0] != "*" && (flags & 0x0201) == 1;
            ok.then(|| (f[6].parse::<i64>().map_or(u32::MAX, |m| m as u32), f[0]))
        })
        .min()
        .map(|(_, d)| d.to_string())
}

fn speed(b: f64) -> String {
    let (k, m) = (b / 1024.0, b / 1048576.0);
    if k < 999.5 {
        format!("{k:.0}K")
    } else if m < 9.95 {
        format!("{m:.1}M")
    } else {
        format!("{m:.0}M")
    }
}

pub fn hz_of(s: &str) -> Option<String> {
    num_of(s, " hz ")
}

pub fn num_of(s: &str, key: &str) -> Option<String> {
    let mut from = 0;
    while let Some(i) = s[from..].find(key) {
        let st = from + i + key.len();
        let n = s[st..].bytes().take_while(u8::is_ascii_digit).count();
        if n > 0 {
            return Some(s[st..st + n].to_string());
        }
        from = st;
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn g6() {
        assert_eq!(fmt_g6(12.3456789), "12.3457");
        assert_eq!(fmt_g6(-0.4995), "-0.4995");
        assert_eq!(fmt_g6(0.0), "0");
        assert_eq!(fmt_g6(14.2), "14.2");
    }

    #[test]
    fn cut_comm() {
        let b = b"Steam\xe6\xb8\xb8\xe6\x88\x8f\xe5\x90\xaf\xe5";
        assert_eq!(strip_invalid_tail(b), "Steam游戏启".as_bytes());
        assert_eq!(strip_invalid_tail(b"vkcube"), b"vkcube");
    }

    #[test]
    fn parsers() {
        assert_eq!(ppid(b"1234 (Example Game.e) S 1200 1 1"), Some(1200));
        assert_eq!(bracketed("SDP [PD_PPS] DCP"), Some("PD_PPS".into()));
        assert_eq!(adapter_label("SDP", 9.3, true), "PPS");
        assert_eq!(adapter_label("SDP", 8.7, false), "PD");
        assert_eq!(hz_of("policy 2 live 3400 hz 120 idle_ms 1"), Some("120".into()));
        assert_eq!(num_of("policy 3 live 6800 hz 60 idle_ms 417 stretch 9", " idle_ms "), Some("417".into()));
        assert_eq!(field("drm-client-id:\t237\ndrm-engine-gpu:\t5 ns\n", "drm-engine-gpu:"), Some("5".into()));
    }

    #[test]
    fn cmdline_proton_fex() {
        let raw = b"/usr/bin/FEXInterpreter\0/opt/wine/bin/wine64-preloader\0Z:\\home\\user\\DemoGame-Win64-Shipping.exe\0-dx11\0";
        assert_eq!(cmdline_stems(raw), vec!["DemoGame-Win64-Shipping"]);
    }

    #[test]
    fn meminfo_parse() {
        let txt = "MemTotal:       15497760 kB\nMemFree:         2000000 kB\nMemAvailable:    7256000 kB\nSwapTotal:      15496192 kB\nSwapFree:       13410000 kB\n";
        let (u, tot, pct, sw) = parse_meminfo(txt).unwrap();
        assert!((tot - 14.78).abs() < 0.1, "tot={tot}");
        assert!((u - 7.86).abs() < 0.1, "u={u}");
        assert!((pct - 53).abs() <= 1, "pct={pct}");
        assert!((sw - 1.99).abs() < 0.1, "sw={sw}");
    }

    #[test]
    fn csv_bogus_and_partial_lines() {
        let dir = std::env::temp_dir().join("y700-hud-csv-test");
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        // Real game CSV with a half-written trailing line
        let real = dir.join("DemoGame-Win64-Shipping_2026-12-01_03-41-24.csv");
        fs::write(
            &real,
            "os,cpu,gpu\nSteam,x,Adreno\nfps,frametime,cpu_load\n0.000513,1.94e+06,39\n45.5682,21.9451,31.7\n43.57",
        )
        .unwrap();
        // Newer secondary CSV stuck at bogus 0.000498533 (0 FPS)
        let bogus = dir.join("DemoGame-Win64-Shipping_2026-12-01_03-42-21.csv");
        fs::write(&bogus, "fps,frametime,cpu_load\n0.000498533,2.00588e+06,48.6\n").unwrap();

        assert!(parse_log_tail(true, &bogus).is_none(), "bogus 0.000498 CSV must be rejected");
        let (fps, ft) = parse_log_tail(true, &real).expect("real CSV must skip partial tail and parse 45.56");
        assert!((fps - 45.5682).abs() < 0.01 && (ft - 21.9451).abs() < 0.01);

        let now = now_wall();
        let (picked, pfps, _) = best_active_csv(&dir, &["DemoGame-Win64-".into()], now).unwrap();
        assert_eq!(picked, real, "must pick real valid-FPS CSV over newer bogus 0-FPS CSV");
        assert!((pfps - 45.5682).abs() < 0.01);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn network() {
        let h = "Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\t\tMTU\tWindow\tIRTT\n";
        let r = |dev: &str, dst: &str, flags: &str, metric: &str, mask: &str| {
            format!("{dev}\t{dst}\t0100A8C0\t{flags}\t0\t0\t{metric}\t{mask}\t0\t0\t0\n")
        };
        let t = h.to_string()
            + &r("wlan1", "00000000", "0003", "700", "00000000")
            + &r("wlan0", "00000000", "0003", "600", "00000000");
        assert_eq!(default_dev(&t), Some("wlan0".into()));
        assert_eq!(speed(0.0), "0K");
        assert_eq!(speed(999.5 * 1024.0), "1.0M");
    }
}
