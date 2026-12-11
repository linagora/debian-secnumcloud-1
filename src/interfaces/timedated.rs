/* SPDX-License-Identifier: GPL-3.0-or-later */

use zbus::{proxy, Result};

#[proxy(
    interface = "org.freedesktop.timedate1",
    default_service = "org.freedesktop.timedate1",
    default_path = "/org/freedesktop/timedate1"
)]
pub trait Timedated {
    #[zbus(property)]
    fn timezone(&self) -> Result<String>;
    fn set_timezone(&self, timezone: &str, interactive: bool) -> Result<()>;
    fn list_timezones(&self) -> Result<Vec<String>>;
}
