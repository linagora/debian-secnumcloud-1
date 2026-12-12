/* SPDX-License-Identifier: GPL-3.0-or-later */

//! CCBDos: creation of the first account at the first boot of the workstation, with `homectl create`.
//! homectl enrolls the FIDO2 security key itself (libfido2), so gnome-setup needs no FIDO2 code. homed checks the
//! polkit action `org.freedesktop.home1.create-home` (data/20-gnome-setup.rules).

use anyhow::anyhow;
use gtk::gio;
use log::info;

/// What the user page asks for
pub struct NewAccount {
    pub user_name: String,
    pub real_name: String,
    pub password: String,
    /// PIN of the FIDO2 security key to enroll, `None` without a security key
    pub fido2_pin: Option<String>,
}

/// User name accepted by homed for a regular account: lowercase letter or `_` first, then lowercase letters,
/// digits, `_` or `-`, 31 characters at most.
pub fn valid_user_name(name: &str) -> bool {
    let mut chars = name.chars();
    let Some(first) = chars.next() else {
        return false;
    };
    name.len() <= 31
        && (first.is_ascii_lowercase() || first == '_')
        && chars.all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_' || c == '-')
}

/// Create the homed account: home encrypted with LUKS2, unlocked by its password (and the security key).
/// Secrets go through the environment (`NEWPASSWORD`, `PIN`), never on the command line.
pub async fn create_account(account: &NewAccount) -> anyhow::Result<()> {
    if crate::is_demo() {
        info!("Not creating the account {} since setup is run in demo mode", account.user_name);
        return Ok(());
    }

    let mut args = vec![
        "homectl".to_string(),
        "create".to_string(),
        account.user_name.clone(),
        "--storage=luks".to_string(),
        // Never ask on a terminal: gnome-setup has none
        "--no-ask-password".to_string(),
    ];
    if !account.real_name.is_empty() {
        args.push(format!("--real-name={}", account.real_name));
    }
    if account.fido2_pin.is_some() {
        // First security key found; the user touches it when it blinks
        args.push("--fido2-device=auto".to_string());
    }

    let launcher = gio::SubprocessLauncher::new(
        gio::SubprocessFlags::STDOUT_PIPE | gio::SubprocessFlags::STDERR_MERGE,
    );
    launcher.setenv("NEWPASSWORD", &account.password, true);
    if let Some(pin) = &account.fido2_pin {
        launcher.setenv("PIN", pin, true);
    }

    info!("Creating the homed account {}", account.user_name);
    let argv: Vec<&std::ffi::OsStr> = args.iter().map(std::ffi::OsStr::new).collect();
    let process = launcher.spawn(&argv)?;
    let (stdout, _) = process.communicate_utf8_future(None).await?;
    let output = stdout.map(|s| s.to_string()).unwrap_or_default();

    if process.is_successful() {
        info!("Account {} created", account.user_name);
        Ok(())
    } else {
        // A refused password ends with an ask-password failure: show the reason homed gave instead
        let lines: Vec<&str> = output.trim().lines().collect();
        let message = lines
            .iter()
            .find(|line| line.starts_with("Password too weak:"))
            .or(lines.last())
            .unwrap_or(&"")
            .to_string();
        Err(anyhow!("homectl create failed ({}): {message}", process.exit_status()))
    }
}

/// Start `unit` (a oneshot run as root) and wait for it, through systemd.
pub async fn start_unit(unit: &str) -> anyhow::Result<()> {
    if crate::is_demo() {
        info!("Not starting {unit} since setup is run in demo mode");
        return Ok(());
    }
    super::systemd_manager::start_unit_and_wait(unit).await
}
