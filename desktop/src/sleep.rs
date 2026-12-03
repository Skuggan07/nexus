//! "Why won't it sleep?": finds out what keeps a PC awake.
//!
//! * Windows' own sleep setting ("Never" is the most common reason) and how long ago
//!   the mouse or keyboard was used: any user can read these.
//! * Programs, drivers and services that ask Windows to stay awake (`powercfg
//!   /requests`): only an administrator can see those, so the Update center's one-time
//!   "Set up" also adds a small system task that writes that list to a file Nexus
//!   can read.

use serde::{Deserialize, Serialize};

pub const TASK: &str = "Nexus Sleep Check";
const FOLDER: &str = r"C:\ProgramData\NexusUpdate";

/// One thing that keeps the PC (or its screen) awake.
#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct Reason {
    /// The program, driver or service ("chrome.exe", "Realtek Audio") or a plain
    /// description ("Windows sleep setting").
    pub who: String,
    /// What it is doing ("Playing audio"); may be empty.
    #[serde(default)]
    pub why: String,
    /// What it keeps awake: "pc" (stops sleep) or "screen" (keeps the screen on).
    pub keeps: String,
    /// What Windows calls it: "PROCESS", "SERVICE" or "DRIVER" (needed to ignore it).
    #[serde(default)]
    pub kind: String,
}

/// The answer to "why won't it sleep?". Sent to other devices as JSON.
#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct Report {
    /// Seconds without use before Windows sleeps, plugged in / on battery
    /// (0 = never; None = unknown).
    #[serde(default)]
    pub after_ac: Option<u64>,
    #[serde(default)]
    pub after_dc: Option<u64>,
    /// Seconds since the mouse or keyboard was last used.
    #[serde(default)]
    pub idle: u64,
    /// Everything found that keeps it awake (empty = nothing; it should sleep).
    #[serde(default)]
    pub reasons: Vec<Reason>,
    /// Whether the list of programs could be read (needs "Set up" once).
    #[serde(default)]
    pub full: bool,
    /// A short summary in plain words.
    #[serde(default)]
    pub summary: String,
    /// Things Windows has been told to ignore ("Ignore" in Nexus).
    #[serde(default)]
    pub ignored: Vec<Reason>,
    /// Whether "Ignore" works here (needs the Set up from build 52 or newer).
    #[serde(default)]
    pub can_ignore: bool,
}

/// The last two hex numbers in `powercfg /query` output: the plugged-in and battery
/// values (the labels around them are translated, the numbers are not).
pub fn parse_query(text: &str) -> (Option<u64>, Option<u64>) {
    let nums: Vec<u64> = text
        .lines()
        .filter_map(|l| {
            let i = l.rfind("0x")?;
            u64::from_str_radix(l[i + 2..].trim(), 16).ok()
        })
        .collect();
    match nums.len() {
        n if n >= 2 => (Some(nums[n - 2]), Some(nums[n - 1])),
        _ => (None, None),
    }
}

/// Reads `powercfg /requests` output: sections like "DISPLAY:" and "SYSTEM:", each
/// listing "[PROCESS] \Device\...\chrome.exe" lines followed by what it is doing.
pub fn parse_requests(text: &str) -> Vec<Reason> {
    let mut out: Vec<Reason> = Vec::new();
    let mut keeps: Option<&str> = None;
    let mut last: Option<usize> = None;
    for line in text.lines().map(str::trim) {
        if line.is_empty() {
            continue;
        }
        if line.ends_with(':') && line[..line.len() - 1].chars().all(|c| c.is_ascii_uppercase()) {
            keeps = match &line[..line.len() - 1] {
                "DISPLAY" => Some("screen"),
                "SYSTEM" | "AWAYMODE" | "EXECUTION" => Some("pc"),
                _ => None,
            };
            last = None;
            continue;
        }
        let Some(k) = keeps else { continue };
        if let Some(rest) = line.strip_prefix('[') {
            let Some((kind, name)) = rest.split_once(']') else { continue };
            let name = name.trim();
            let who = match kind {
                // A full path: keep just the file name.
                "PROCESS" => name.rsplit(['\\', '/']).next().unwrap_or(name).to_string(),
                // "\Device\...\svchost.exe (Service Name)": keep the service name.
                "SERVICE" => name
                    .rsplit_once('(')
                    .map(|(_, s)| s.trim_end_matches(')').to_string())
                    .unwrap_or_else(|| name.to_string()),
                _ => name.to_string(),
            };
            if out.iter().any(|r| r.who == who && r.keeps == k) {
                last = None;
                continue;
            }
            out.push(Reason { who, why: String::new(), keeps: k.into(), kind: kind.to_string() });
            last = Some(out.len() - 1);
        } else if let Some(i) = last {
            if out[i].why.is_empty() {
                out[i].why = line.to_string();
            }
        }
    }
    out
}

/// Reads `powercfg /requestsoverride` output: "[PROCESS]", "[SERVICE]" and "[DRIVER]"
/// sections, each listing "name SYSTEM DISPLAY …".
pub fn parse_overrides(text: &str) -> Vec<Reason> {
    const REQ: [&str; 4] = ["SYSTEM", "DISPLAY", "AWAYMODE", "EXECUTION"];
    let mut out = Vec::new();
    let mut kind = "";
    for line in text.lines().map(str::trim) {
        if let Some(k) = line.strip_prefix('[').and_then(|l| l.strip_suffix(']')) {
            kind = match k {
                "PROCESS" => "PROCESS",
                "SERVICE" => "SERVICE",
                "DRIVER" => "DRIVER",
                _ => "",
            };
            continue;
        }
        if kind.is_empty() || line.is_empty() {
            continue;
        }
        let mut words: Vec<&str> = line.split_whitespace().collect();
        let mut keeps = "screen";
        while let Some(w) = words.last() {
            if !REQ.contains(w) {
                break;
            }
            if *w != "DISPLAY" {
                keeps = "pc";
            }
            words.pop();
        }
        if words.is_empty() {
            continue;
        }
        out.push(Reason { who: words.join(" "), why: String::new(), keeps: keeps.into(), kind: kind.into() });
    }
    out
}

/// Whether a name can be handed to Windows safely (no quotes or line breaks).
pub fn safe_name(kind: &str, who: &str) -> bool {
    matches!(kind, "PROCESS" | "SERVICE" | "DRIVER")
        && !who.trim().is_empty()
        && who.len() <= 200
        && !who.chars().any(|c| c == '"' || c == '|' || c.is_control())
}

fn minutes(secs: u64) -> String {
    match secs {
        0..=89 => format!("{secs} s"),
        s if s < 5400 => format!("{} min", (s + 30) / 60),
        s => format!("{:.1} h", s as f64 / 3600.0),
    }
}

/// Puts the findings into words.
pub fn summarize(r: &mut Report, on_battery: bool) {
    let after = if on_battery { r.after_dc } else { r.after_ac };
    let blocking: Vec<&Reason> = r.reasons.iter().filter(|x| x.keeps == "pc").collect();
    r.summary = match after {
        Some(0) => "Sleep is turned off in Windows (\"Put the computer to sleep: Never\").".into(),
        _ if !blocking.is_empty() => {
            let names: Vec<String> = blocking.iter().map(|b| b.who.clone()).collect();
            format!("{} keeps it awake.", names.join(", "))
        }
        Some(a) if r.idle < a => format!(
            "Nothing is blocking sleep. It was used {} ago and sleeps after {} without use.",
            minutes(r.idle),
            minutes(a)
        ),
        Some(_) if !r.full => {
            "Windows' setting allows sleep and it's been unused long enough, so a program is probably keeping it \
             awake. Press Set up in the Update center on that PC once to see which."
                .into()
        }
        Some(_) => "Nothing is keeping it awake that Windows reports. It should go to sleep.".into(),
        None => "Couldn't read Windows' sleep setting.".into(),
    };
}

#[cfg(windows)]
fn run(cmd: &str, args: &[&str]) -> Option<std::process::Output> {
    use std::os::windows::process::CommandExt;
    std::process::Command::new(cmd).args(args).creation_flags(0x0800_0000).output().ok()
}

/// Whether "Set up" added the task that can read the list of programs.
#[cfg(windows)]
pub fn ready() -> bool {
    run("schtasks.exe", &["/query", "/tn", TASK]).is_some_and(|o| o.status.success())
}

#[cfg(not(windows))]
pub fn ready() -> bool {
    false
}

/// Asks the system task for the list of programs keeping the PC awake.
#[cfg(windows)]
fn requests() -> Option<String> {
    let file = std::path::Path::new(FOLDER).join("requests.txt");
    let before = std::fs::metadata(&file).and_then(|m| m.modified()).ok();
    if !run("schtasks.exe", &["/run", "/tn", TASK]).is_some_and(|o| o.status.success()) {
        return None;
    }
    for _ in 0..40 {
        std::thread::sleep(std::time::Duration::from_millis(250));
        let now = std::fs::metadata(&file).and_then(|m| m.modified()).ok();
        if now.is_some() && now != before {
            std::thread::sleep(std::time::Duration::from_millis(200));
            let bytes = std::fs::read(&file).ok()?;
            return Some(String::from_utf8_lossy(&bytes).trim_start_matches('\u{feff}').to_string());
        }
    }
    None
}

#[cfg(windows)]
fn on_battery() -> bool {
    use windows_sys::Win32::System::Power::{GetSystemPowerStatus, SYSTEM_POWER_STATUS};
    let mut s: SYSTEM_POWER_STATUS = unsafe { std::mem::zeroed() };
    unsafe { GetSystemPowerStatus(&mut s) != 0 && s.ACLineStatus == 0 }
}

/// Looks at this PC now (takes a second or two).
#[cfg(windows)]
pub fn check() -> Report {
    let mut r = Report { idle: crate::automation::idle_time().as_secs(), ..Default::default() };
    if let Some(o) = run("powercfg.exe", &["/query", "SCHEME_CURRENT", "SUB_SLEEP", "STANDBYIDLE"]) {
        (r.after_ac, r.after_dc) = parse_query(&String::from_utf8_lossy(&o.stdout));
    }
    if let Some(text) = requests() {
        r.full = true;
        r.reasons = parse_requests(&text);
        for x in &mut r.reasons {
            if x.who.eq_ignore_ascii_case("nexus.exe") {
                x.why = "Someone is watching this screen from Nexus".into();
            }
        }
        if let Ok(bytes) = std::fs::read(std::path::Path::new(FOLDER).join("overrides.txt")) {
            r.ignored = parse_overrides(String::from_utf8_lossy(&bytes).trim_start_matches('\u{feff}'));
        }
        // Windows may still list what it now ignores; it no longer blocks sleep.
        let ignored = r.ignored.clone();
        r.reasons.retain(|x| !ignored.iter().any(|i| i.kind == x.kind && i.who.eq_ignore_ascii_case(&x.who)));
    }
    r.can_ignore = std::path::Path::new(FOLDER).join("ignore").is_dir();
    summarize(&mut r, on_battery());
    r
}

/// Tells Windows to ignore (or stop ignoring) one thing that keeps the PC awake. The
/// system task does it the next time it runs, which `check` starts right away.
#[cfg(windows)]
pub fn ignore(kind: &str, who: &str, on: bool) -> Result<(), String> {
    if !safe_name(kind, who) {
        return Err("That name can't be ignored".into());
    }
    let dir = std::path::Path::new(FOLDER).join("ignore");
    if !dir.is_dir() {
        return Err("Press Set up in \"Why won't it sleep?\" on that PC once more first".into());
    }
    let line = format!("{}|{kind}|{who}", if on { "add" } else { "remove" });
    let name = format!("{}-{}.txt", crate::store::now_unix(), std::process::id());
    std::fs::write(dir.join(name), line).map_err(|e| format!("Could not ask Windows: {e}"))
}

#[cfg(not(windows))]
pub fn ignore(_kind: &str, _who: &str, _on: bool) -> Result<(), String> {
    Err("Only on Windows".into())
}

#[cfg(not(windows))]
pub fn check() -> Report {
    Report { summary: "Only on Windows".into(), ..Default::default() }
}

/// The script the system task runs: first apply any "Ignore" / "Stop ignoring" asks
/// Nexus left in the ignore folder (only well-formed ones), then write what Windows
/// is ignoring and what keeps the PC awake.
const SLEEP_SCRIPT: &str = r#"$d = 'C:\ProgramData\NexusUpdate'
Get-ChildItem -Path "$d\ignore" -Filter *.txt -ErrorAction SilentlyContinue | ForEach-Object {
  $parts = ((Get-Content -Raw -LiteralPath $_.FullName) -replace '^\uFEFF', '').Trim() -split '\|', 3
  Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
  if ($parts.Count -eq 3 -and @('PROCESS','SERVICE','DRIVER') -contains $parts[1] -and $parts[2] -notmatch '["|\r\n]' -and $parts[2].Length -le 200) {
    if ($parts[0] -eq 'add') { & powercfg.exe /requestsoverride $parts[1] $parts[2] SYSTEM DISPLAY AWAYMODE EXECUTION }
    elseif ($parts[0] -eq 'remove') { & powercfg.exe /requestsoverride $parts[1] $parts[2] }
  }
}
powercfg /requestsoverride | Out-File -FilePath "$d\overrides.txt" -Encoding utf8
powercfg /requests | Out-File -FilePath "$d\requests.txt" -Encoding utf8
"#;

/// What "Set up" adds: the script, the folder Nexus leaves "Ignore" asks in (which
/// signed-in users may write to), and the task that runs the script as the system.
pub fn setup_script() -> String {
    let xml = format!(
        r#"<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>Lists what keeps this PC awake, for Nexus.</Description><SecurityDescriptor>D:(A;;FA;;;BA)(A;;FA;;;SY)(A;;GRGX;;;AU)</SecurityDescriptor></RegistrationInfo>
  <Principals><Principal id="Author"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><ExecutionTimeLimit>PT1M</ExecutionTimeLimit><Enabled>true</Enabled></Settings>
  <Actions Context="Author"><Exec><Command>powershell.exe</Command><Arguments>-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{FOLDER}\sleep.ps1"</Arguments></Exec></Actions>
</Task>"#
    );
    use base64::Engine as _;
    let b64 = |s: &str| base64::engine::general_purpose::STANDARD.encode(s.as_bytes());
    format!(
        "[IO.File]::WriteAllText(\"{FOLDER}\\sleep.ps1\", [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('{}'))); \
         New-Item -ItemType Directory -Force -Path '{FOLDER}\\ignore' | Out-Null; \
         icacls '{FOLDER}\\ignore' /grant '*S-1-5-32-545:(OI)(CI)M' | Out-Null; \
         $sx = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('{}')); \
         Register-ScheduledTask -TaskName '{TASK}' -Xml $sx -Force | Out-Null",
        b64(SLEEP_SCRIPT),
        b64(&xml)
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_sleep_setting() {
        let text = "Power Setting GUID: 29f6c1db-86da-48c5-9fdb-f2b67b1f44da  (Sleep after)\n\
                    Minimum Possible Setting: 0x00000000\n\
                    Maximum Possible Setting: 0xffffffff\n\
                    Possible Settings increment: 0x00000001\n\
                    Possible Settings units: Seconds\n\
                    Current AC Power Setting Index: 0x00000708\n\
                    Current DC Power Setting Index: 0x00000000\n";
        assert_eq!(parse_query(text), (Some(1800), Some(0)));
        assert_eq!(parse_query("nothing"), (None, None));
    }

    #[test]
    fn reads_requests() {
        let text = "DISPLAY:\n[PROCESS] \\Device\\HarddiskVolume3\\Program Files\\Google\\Chrome\\Application\\chrome.exe\n\
                    Video Wake Lock\n\nSYSTEM:\n[DRIVER] Realtek High Definition Audio (HDAUDIO\\FUNC_01)\n\
                    An audio stream is currently in use.\n[SERVICE] \\Device\\HarddiskVolume3\\Windows\\System32\\svchost.exe (Windows Update)\n\
                    \nAWAYMODE:\nNone.\n\nEXECUTION:\nNone.\n\nPERFBOOST:\nNone.\n\nACTIVELOCKSCREEN:\nNone.\n";
        let r = parse_requests(text);
        assert_eq!(r.len(), 3);
        assert_eq!((r[0].who.as_str(), r[0].why.as_str(), r[0].keeps.as_str()), ("chrome.exe", "Video Wake Lock", "screen"));
        assert_eq!(r[1].keeps, "pc");
        assert!(r[1].who.starts_with("Realtek"));
        assert_eq!(r[2].who, "Windows Update");
        assert!(parse_requests("SYSTEM:\nNone.\n").is_empty());
        assert_eq!(r[1].kind, "DRIVER");
    }

    #[test]
    fn reads_overrides() {
        let text = "[SERVICE]\n\n[PROCESS]\nchrome.exe DISPLAY\n[DRIVER]\nLegacy Kernel Caller SYSTEM DISPLAY AWAYMODE EXECUTION\n";
        let r = parse_overrides(text);
        assert_eq!(r.len(), 2);
        assert_eq!((r[0].who.as_str(), r[0].kind.as_str(), r[0].keeps.as_str()), ("chrome.exe", "PROCESS", "screen"));
        assert_eq!((r[1].who.as_str(), r[1].kind.as_str(), r[1].keeps.as_str()), ("Legacy Kernel Caller", "DRIVER", "pc"));
        assert!(safe_name("DRIVER", "Legacy Kernel Caller"));
        assert!(!safe_name("DRIVER", "bad\"name"));
        assert!(!safe_name("FILE", "x"));
    }

    #[test]
    fn explains() {
        let mut r = Report { after_ac: Some(0), ..Default::default() };
        summarize(&mut r, false);
        assert!(r.summary.contains("Never"));
        let mut r = Report {
            after_ac: Some(600),
            idle: 2000,
            full: true,
            reasons: vec![Reason { who: "Spotify.exe".into(), why: String::new(), keeps: "pc".into(), kind: "PROCESS".into() }],
            ..Default::default()
        };
        summarize(&mut r, false);
        assert!(r.summary.starts_with("Spotify.exe"));
    }
}
