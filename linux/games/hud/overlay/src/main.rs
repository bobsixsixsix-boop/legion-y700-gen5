//! y700-hud-overlay: headless game performance sampler (FPS, 1% Low, frametime, CPU, GPU, RAM, temps, power, net).
//!
//! Writes $XDG_RUNTIME_DIR/y700-hud.txt(.kv) which y700-shellbar (StatusBar HudLine, Desktop HudWidget, Fullscreen
//! HudPill) and KDE Desktop Mode's `y700-shellbar --hud-pill` display. Pure Rust + libc only (~4 MB RSS).
//!
//!   y700-hud-overlay [--sampler]  daemon loop (y700-hud-overlay.service; started/stopped by y700-hud-toggle)
//!   y700-hud-overlay --line       one sample over a 1 s window, status line on stdout (no cache files)
//!   y700-hud-overlay --once       the same with key=value pairs
//!   y700-hud-overlay --bench N    CPU per sample benchmark
mod sampler;
mod sessions;

use sampler::{hz_of, num_of, Sampler, RS};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::process::ExitCode;
use std::time::{Duration, Instant};

const IDLE_MS: u64 = 6000;
const FAST_MS: u64 = 500;
const QUIET: u8 = 2;
const HELD_HZ: u32 = 60;
const OWN_MS: u64 = 400;

fn majority(t: &mut Vec<(u32, u32)>) -> Option<u32> {
    let mut best: Option<(u32, u32)> = None;
    for &(hz, n) in t.iter() {
        if best.map_or(true, |(_, bn)| n > bn) {
            best = Some((hz, n));
        }
    }
    t.clear();
    best.map(|b| b.0)
}

fn vote(t: &mut Vec<(u32, u32)>, hz: u32) {
    match t.iter_mut().find(|e| e.0 == hz) {
        Some(e) => e.1 += 1,
        None => t.push((hz, 1)),
    }
}

struct Pace {
    fast: bool,
    used: bool,
    quiet: u8,
}

impl Pace {
    fn new() -> Self {
        Pace { fast: true, used: false, quiet: 0 }
    }

    fn poll(&mut self, hz: u32, idle: Duration, policy3: bool, since: Duration) -> bool {
        if !policy3 {
            (self.fast, self.used, self.quiet) = (false, false, 0);
            return false;
        }
        let up = hz > HELD_HZ || idle + Duration::from_millis(OWN_MS) < since;
        self.used |= up;
        if up && !self.fast {
            self.fast = true;
            return true;
        }
        false
    }

    fn after(&mut self, game: bool) -> u64 {
        if self.used {
            self.quiet = 0;
        } else if self.fast {
            self.quiet += 1;
            if self.quiet >= QUIET {
                (self.fast, self.quiet) = (false, 0);
            }
        }
        self.used = false;
        if game || self.fast { FAST_MS } else { IDLE_MS }
    }
}

fn screen_on(s: &mut Sampler) -> bool {
    let dpms = dpms_paths();
    dpms.iter().any(|p| s.pv(p, 64).map_or(false, |v| v.starts_with("On"))) || dpms.is_empty()
}

fn dpms_paths() -> Vec<String> {
    let mut dpms = vec![];
    for e in std::fs::read_dir("/sys/class/drm").into_iter().flatten().flatten() {
        let (d, st) = (e.path().join("dpms"), e.path().join("status"));
        if d.exists() && std::fs::read_to_string(&st).map_or(false, |s| s.trim() == "connected") {
            dpms.push(d.to_string_lossy().into_owned());
        }
    }
    dpms
}

fn run_sampler() -> ExitCode {
    let mut s = Sampler::new(true);
    s.prime();
    // Cold-start snapshot so restarting the service while the screen is asleep still leaves a valid .kv cache.
    if !screen_on(&mut s) {
        let _ = catch_unwind(AssertUnwindSafe(|| s.sample()));
    }
    let mut votes: Vec<(u32, u32)> = vec![];
    let mut pace = Pace::new();
    let mut wrote = Instant::now();
    let mut screen = true;
    let mut next = Instant::now() + Duration::from_millis(600);
    loop {
        if !screen_on(&mut s) {
            screen = false;
            std::thread::sleep(Duration::from_secs(2));
            continue;
        }
        if !screen {
            screen = true;
            s.prime();
            votes.clear();
            pace = Pace::new();
            next = Instant::now() + Duration::from_millis(FAST_MS);
        }
        let st = s.pv(RS, 4096);
        let hz = st.as_deref().and_then(hz_of).and_then(|h| h.parse::<u32>().ok());
        let idle = st.as_deref().and_then(|t| num_of(t, " idle_ms ")).and_then(|v| v.parse::<u64>().ok());
        let p3 = hz.is_some() && idle.is_some() && st.as_deref().map_or(false, |t| t.starts_with("policy 3 "));
        let now = Instant::now();
        let idle = Duration::from_millis(idle.unwrap_or(0));
        if pace.poll(hz.unwrap_or(0), idle, p3, now.saturating_duration_since(wrote)) {
            votes.clear();
            next = now;
        }
        if let Some(hz) = hz {
            vote(&mut votes, hz);
        }
        if now >= next {
            s.hz_vote = majority(&mut votes).map(|h| h.to_string());
            let game = match catch_unwind(AssertUnwindSafe(|| s.sample())) {
                Ok(kv) => !kv.fps.is_empty(),
                Err(_) => {
                    eprintln!("sample failed: panic");
                    false
                }
            };
            wrote = Instant::now();
            next = now + Duration::from_millis(pace.after(game));
        }
        let left = next.saturating_duration_since(Instant::now());
        std::thread::sleep(left.clamp(Duration::from_millis(1), Duration::from_millis(200)));
    }
}

fn cpu_us() -> (f64, f64) {
    let mut r: libc::rusage = unsafe { std::mem::zeroed() };
    unsafe { libc::getrusage(libc::RUSAGE_SELF, &mut r) };
    let t = |v: libc::timeval| v.tv_sec as f64 + v.tv_usec as f64 / 1e6;
    (t(r.ru_utime), t(r.ru_stime))
}

fn cli(args: &[String]) -> Option<ExitCode> {
    let mode = args.get(1)?.as_str();
    if !["--line", "--once", "--bench"].contains(&mode) {
        return None;
    }
    let mut s = Sampler::new(false);
    s.sample();
    std::thread::sleep(Duration::from_secs(1));
    let kv = s.sample();
    if mode != "--line" {
        for (k, v) in kv.pairs() {
            println!("{k}={v}");
        }
    }
    println!("{}", s.line);
    if mode == "--bench" {
        let n: usize = args.get(2).and_then(|a| a.parse().ok()).unwrap_or(200);
        let (u0, k0) = cpu_us();
        for _ in 0..n {
            s.sample();
        }
        let (u1, k1) = cpu_us();
        println!(
            "incremental sample: {:.3} ms CPU each ({n} samples): user {:.3}, kernel {:.3}",
            (u1 - u0 + k1 - k0) / n as f64 * 1e3,
            (u1 - u0) / n as f64 * 1e3,
            (k1 - k0) / n as f64 * 1e3
        );
        for deep in [false, true] {
            let (u0, k0) = cpu_us();
            for _ in 0..10 {
                s.force_rescan(deep);
                s.sample();
            }
            let (u1, k1) = cpu_us();
            println!(
                "sample with a {} rescan: {:.2} ms CPU each: user {:.2}, kernel {:.2}",
                if deep { "deep" } else { "fd-count" },
                (u1 - u0 + k1 - k0) / 10.0 * 1e3,
                (u1 - u0) / 10.0 * 1e3,
                (k1 - k0) / 10.0 * 1e3
            );
        }
    }
    Some(ExitCode::SUCCESS)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn majority_vote() {
        let mut t = vec![(120, 2), (60, 5), (30, 5)];
        assert_eq!(majority(&mut t), Some(60));
        assert!(t.is_empty());
        assert_eq!(majority(&mut t), None);
    }

    #[test]
    fn pace() {
        let ms = Duration::from_millis;
        let mut p = Pace::new();
        let still = |p: &mut Pace| {
            !p.poll(60, ms(120), true, ms(200))
                && !p.poll(60, ms(320), true, ms(400))
                && !p.poll(60, ms(420), true, ms(500))
        };
        assert!(still(&mut p));
        assert_eq!(p.after(false), FAST_MS);
        assert!(still(&mut p));
        assert_eq!(p.after(false), IDLE_MS);
        assert!(!p.poll(60, ms(120), true, ms(200)) && !p.poll(30, ms(3920), true, ms(4000)));
        assert_eq!(p.after(false), IDLE_MS);
        assert!(p.poll(120, ms(1920), true, ms(2000)));
        assert_eq!(p.after(false), FAST_MS);
        p.poll(30, ms(720), true, ms(800));
        assert_eq!(p.after(true), FAST_MS);
        let mut q = Pace::new();
        assert!(!q.poll(120, ms(0), false, ms(2000)));
        assert_eq!(q.after(false), IDLE_MS);
        assert_eq!(q.after(true), FAST_MS);
    }
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().collect();
    if let Some(code) = cli(&args) {
        return code;
    }
    run_sampler()
}
