//! Game session recorder and post-game summary notifier.
//!
//! Tracks each active MangoHud / Gallium HUD game session directly inside y700-hud-overlay (zero extra daemon),
//! persists the last 30 completed sessions to ~/.local/state/y700-hud-sessions.jsonl, and sends one concise desktop
//! notification when a session (>= 30 s, >= 20 valid samples) ends.
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

const MAX_SESSIONS: usize = 30;
const MIN_DURATION_S: f64 = 30.0;
const MIN_SAMPLES: u32 = 20;
const END_IDLE_S: f64 = 8.0;
const MAX_FT_KEEP: usize = 20_000;

#[derive(Clone, Debug)]
pub struct SessionSummary {
    pub ts: i64,
    pub name: String,
    pub dur_s: u64,
    pub avg_fps: f64,
    pub low1_fps: f64,
    pub avg_ft_ms: f64,
    pub avg_w: Option<f64>,
    pub peak_skin_c: i64,
    pub peak_cpu_c: i64,
    pub peak_gpu_c: i64,
    pub peak_mem_gb: f64,
}

impl SessionSummary {
    pub fn to_json_line(&self) -> String {
        let name = json_escape(&self.name);
        let avg_w = match self.avg_w {
            Some(w) => format!("{w:.2}"),
            None => "null".into(),
        };
        format!(
            "{{\"ts\":{},\"name\":\"{}\",\"dur_s\":{},\"avg_fps\":{:.1},\"low1_fps\":{:.1},\"avg_ft_ms\":{:.1},\"avg_w\":{},\"peak_skin_c\":{},\"peak_cpu_c\":{},\"peak_gpu_c\":{},\"peak_mem_gb\":{:.1}}}",
            self.ts, name, self.dur_s, self.avg_fps, self.low1_fps, self.avg_ft_ms,
            avg_w, self.peak_skin_c, self.peak_cpu_c, self.peak_gpu_c, self.peak_mem_gb
        )
    }

    pub fn format_duration(dur_s: u64) -> String {
        let h = dur_s / 3600;
        let m = (dur_s % 3600) / 60;
        let s = dur_s % 60;
        if h > 0 {
            format!("{h}h{m:02}m")
        } else if m > 0 {
            format!("{m}m{s:02}s")
        } else {
            format!("{s}s")
        }
    }

    pub fn notify_title(&self) -> String {
        format!("游戏战绩 · {} ({})", self.name, Self::format_duration(self.dur_s))
    }

    pub fn notify_body(&self) -> String {
        let pwr = match self.avg_w {
            Some(w) => format!(" · 均功耗 {w:.1}W"),
            None => String::new(),
        };
        format!(
            "均帧 {:.0} FPS · 1% Low {:.0} FPS{pwr}\n峰值 机身{}°C / CPU {}°C / GPU {}°C · 内存 {:.1}G",
            self.avg_fps.round(),
            self.low1_fps.round(),
            self.peak_skin_c,
            self.peak_cpu_c,
            self.peak_gpu_c,
            self.peak_mem_gb,
        )
    }
}

fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {}
            c => out.push(c),
        }
    }
    out
}

/// Clean human-readable game name from a MangoHud CSV path or Gallium process name.
pub fn clean_game_name(path: &Path, fallback: &str) -> String {
    let raw = path.file_stem().and_then(|s| s.to_str()).unwrap_or(fallback);
    // Strip MangoHud timestamp suffix: _YYYY-MM-DD_HH-MM-SS
    let trimmed = if let Some(idx) = find_timestamp_suffix(raw) {
        &raw[..idx]
    } else if raw == "fps" && !fallback.is_empty() {
        fallback
    } else {
        raw
    };
    let mut s = trimmed.to_string();
    for suffix in [
        "-Win64-Shipping",
        "-Win32-Shipping",
        "-Linux-Shipping",
        "-Shipping",
        ".x86_64",
        ".exe",
        ".bin",
    ] {
        if let Some(stripped) = s.strip_suffix(suffix) {
            if !stripped.is_empty() {
                s = stripped.to_string();
            }
        }
    }
    let s = s.trim_matches(|c| c == '_' || c == '-' || c == ' ').to_string();
    if s.is_empty() { "Game".into() } else { s }
}

fn find_timestamp_suffix(s: &str) -> Option<usize> {
    // Match "_2026-12-01_03-41-24" (20 bytes)
    let b = s.as_bytes();
    if b.len() < 20 {
        return None;
    }
    let i = b.len() - 20;
    let t = &b[i..];
    let ok = t[0] == b'_'
        && t[1..5].iter().all(u8::is_ascii_digit)
        && t[5] == b'-'
        && t[6..8].iter().all(u8::is_ascii_digit)
        && t[8] == b'-'
        && t[9..11].iter().all(u8::is_ascii_digit)
        && t[11] == b'_'
        && t[12..14].iter().all(u8::is_ascii_digit)
        && t[14] == b'-'
        && t[15..17].iter().all(u8::is_ascii_digit)
        && t[17] == b'-'
        && t[18..20].iter().all(u8::is_ascii_digit);
    ok.then_some(i)
}

/// Compute mean FPS and 1% Low FPS (1000 / mean of slowest 1% frametimes) from frametimes in ms.
pub fn stats_from_frametimes(fts: &[f64]) -> Option<(f64, f64, f64)> {
    let mut valid: Vec<f64> = fts.iter().copied().filter(|&v| v.is_finite() && v >= 0.5 && v <= 2000.0).collect();
    if valid.is_empty() {
        return None;
    }
    let avg_ft = valid.iter().sum::<f64>() / valid.len() as f64;
    let avg_fps = (1000.0 / avg_ft).min(999.0);
    valid.sort_by(|a, b| b.total_cmp(a)); // slowest frametimes first
    let k = ((valid.len() as f64 * 0.01).ceil() as usize).max(1).min(valid.len());
    let worst_ft = valid[..k].iter().sum::<f64>() / k as f64;
    let low1_fps = (1000.0 / worst_ft).min(avg_fps);
    Some((avg_fps, low1_fps, avg_ft))
}

/// Parse all valid frametimes from a finished MangoHud CSV (col 0 = fps, col 1 = frametime_ms).
pub fn csv_frametimes(path: &Path) -> Vec<f64> {
    let Ok(txt) = fs::read_to_string(path) else { return vec![] };
    let mut out = Vec::new();
    for line in txt.lines() {
        let mut it = line.split(',');
        let (Some(a), Some(b)) = (it.next(), it.next()) else { continue };
        let (Ok(fps), Ok(ft)) = (a.trim().parse::<f64>(), b.trim().parse::<f64>()) else { continue };
        if fps.is_finite() && fps >= 0.5 && fps <= 1000.0 && ft.is_finite() && ft >= 0.5 && ft <= 2000.0 {
            out.push(ft);
        }
    }
    out
}

pub struct SampleMetrics {
    pub ft_ms: f64,
    pub skin_c: f64,
    pub cpu_c: f64,
    pub gpu_c: f64,
    pub mem_gb: f64,
    pub sys_w: Option<f64>,
}

struct Active {
    name: String,
    log_path: PathBuf,
    is_csv: bool,
    start_mono: f64,
    last_active_mono: f64,
    samples: u32,
    fts: Vec<f64>,
    peak_skin_c: f64,
    peak_cpu_c: f64,
    peak_gpu_c: f64,
    peak_mem_gb: f64,
    pwr_sum: f64,
    pwr_n: u32,
}

pub struct SessionTracker {
    active: Option<Active>,
    store_path: Option<PathBuf>,
    notify: bool,
}

impl SessionTracker {
    pub fn new(store_path: Option<PathBuf>, notify: bool) -> Self {
        SessionTracker { active: None, store_path, notify }
    }

    pub fn record(&mut self, mono: f64, log_path: &Path, is_csv: bool, fallback_name: &str, m: SampleMetrics) {
        let same = self.active.as_ref().map_or(false, |a| a.log_path == log_path);
        if !same {
            self.finish_active();
            self.active = Some(Active {
                name: clean_game_name(log_path, fallback_name),
                log_path: log_path.to_path_buf(),
                is_csv,
                start_mono: mono,
                last_active_mono: mono,
                samples: 0,
                fts: Vec::with_capacity(256),
                peak_skin_c: m.skin_c,
                peak_cpu_c: m.cpu_c,
                peak_gpu_c: m.gpu_c,
                peak_mem_gb: m.mem_gb,
                pwr_sum: 0.0,
                pwr_n: 0,
            });
        }
        if let Some(a) = &mut self.active {
            a.last_active_mono = mono;
            a.samples += 1;
            if a.fts.len() < MAX_FT_KEEP {
                a.fts.push(m.ft_ms);
            }
            a.peak_skin_c = a.peak_skin_c.max(m.skin_c);
            a.peak_cpu_c = a.peak_cpu_c.max(m.cpu_c);
            a.peak_gpu_c = a.peak_gpu_c.max(m.gpu_c);
            a.peak_mem_gb = a.peak_mem_gb.max(m.mem_gb);
            if let Some(w) = m.sys_w {
                if w.is_finite() && w > 0.2 && w < 80.0 {
                    a.pwr_sum += w;
                    a.pwr_n += 1;
                }
            }
        }
    }

    pub fn tick_idle(&mut self, mono: f64) -> Option<SessionSummary> {
        let should_end = self.active.as_ref().map_or(false, |a| mono - a.last_active_mono >= END_IDLE_S);
        if should_end {
            return self.finish_active();
        }
        None
    }

    pub fn finish_active(&mut self) -> Option<SessionSummary> {
        let a = self.active.take()?;
        let dur_s = (a.last_active_mono - a.start_mono).max(0.0);
        if dur_s < MIN_DURATION_S || a.samples < MIN_SAMPLES {
            return None;
        }
        let csv_fts = if a.is_csv { csv_frametimes(&a.log_path) } else { vec![] };
        let fts = if csv_fts.len() >= MIN_SAMPLES as usize { &csv_fts } else { &a.fts };
        let (avg_fps, low1_fps, avg_ft_ms) = stats_from_frametimes(fts)?;
        let ts = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0);
        let summary = SessionSummary {
            ts,
            name: a.name,
            dur_s: dur_s.round() as u64,
            avg_fps,
            low1_fps,
            avg_ft_ms,
            avg_w: (a.pwr_n > 0).then(|| a.pwr_sum / a.pwr_n as f64),
            peak_skin_c: a.peak_skin_c.round() as i64,
            peak_cpu_c: a.peak_cpu_c.round() as i64,
            peak_gpu_c: a.peak_gpu_c.round() as i64,
            peak_mem_gb: a.peak_mem_gb,
        };
        if let Some(store) = &self.store_path {
            append_session(store, &summary);
        }
        if self.notify {
            send_notification(&summary);
        }
        Some(summary)
    }
}

fn append_session(path: &Path, s: &SessionSummary) {
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let mut lines: Vec<String> = fs::read_to_string(path)
        .unwrap_or_default()
        .lines()
        .filter(|l| !l.trim().is_empty())
        .map(str::to_string)
        .collect();
    lines.push(s.to_json_line());
    if lines.len() > MAX_SESSIONS {
        lines.drain(..lines.len() - MAX_SESSIONS);
    }
    let body = lines.join("\n") + "\n";
    let tmp = path.with_extension("jsonl.tmp");
    if fs::write(&tmp, body).is_ok() {
        let _ = fs::rename(&tmp, path);
    }
}

fn send_notification(s: &SessionSummary) {
    let _ = Command::new("notify-send")
        .args(["-a", "游戏战绩", "-i", "applications-games", "-t", "9000", &s.notify_title(), &s.notify_body()])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn clean_names() {
        assert_eq!(
            clean_game_name(Path::new("/x/DemoGame-Win64-Shipping_2026-12-01_03-41-24.csv"), ""),
            "DemoGame"
        );
        assert_eq!(clean_game_name(Path::new("/x/Game_2026-12-01_04-02-52.csv"), ""), "Game");
        assert_eq!(clean_game_name(Path::new("/x/gl/123/fps"), "SampleGame.exe"), "SampleGame");
    }

    #[test]
    fn frametime_stats() {
        // 99 frames at 16.666 ms (60 fps) + 1 stutter frame at 50 ms (20 fps)
        let mut fts = vec![16.6667; 99];
        fts.push(50.0);
        let (avg, low1, _) = stats_from_frametimes(&fts).unwrap();
        assert!((avg - 58.8).abs() < 0.5, "avg={avg}");
        assert!((low1 - 20.0).abs() < 0.5, "low1={low1}");
    }

    #[test]
    fn session_lifecycle() {
        let tmp = std::env::temp_dir().join("y700-hud-sessions-test.jsonl");
        let _ = fs::remove_file(&tmp);
        let mut tr = SessionTracker::new(Some(tmp.clone()), false);
        let p = Path::new("/tmp/SampleGame_2026-12-01_04-00-00.csv");
        for i in 0..80 {
            tr.record(
                i as f64 * 0.5,
                p,
                false,
                "SampleGame",
                SampleMetrics {
                    ft_ms: if i == 10 { 33.3 } else { 16.67 },
                    skin_c: 42.0,
                    cpu_c: 68.0,
                    gpu_c: 61.0,
                    mem_gb: 9.4,
                    sys_w: Some(7.5),
                },
            );
        }
        assert!(tr.tick_idle(45.0).is_none()); // only 5.5 s after 39.5 s
        let s = tr.tick_idle(48.0).expect("session should finish after 8 s idle");
        assert_eq!(s.name, "SampleGame");
        assert!(s.dur_s >= 39 && s.dur_s <= 40);
        assert!((s.avg_fps - 59.3).abs() < 1.0);
        assert!((s.low1_fps - 30.0).abs() < 1.0);
        assert_eq!(s.peak_skin_c, 42);
        let saved = fs::read_to_string(&tmp).unwrap();
        assert!(saved.contains("\"name\":\"SampleGame\""));
        let _ = fs::remove_file(&tmp);
    }
}
