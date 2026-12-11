/* SPDX-License-Identifier: GPL-3.0-or-later */

use std::cell::RefCell;

use adw::prelude::*;
use adw::subclass::prelude::*;
use gtk::glib;
use log::warn;

use crate::interfaces::TimedatedProxy;
use crate::page::base::{BasePage, BasePageExt, BasePageImpl, BasePagePropertiesExt};

glib::wrapper! {
    pub struct TimezonePage(ObjectSubclass<imp::TimezonePage>)
        @extends gtk::Widget, adw::NavigationPage, BasePage,
        @implements gtk::Accessible, gtk::Buildable, gtk::ConstraintTarget;
}

impl TimezonePage {
    pub fn new() -> Self {
        glib::Object::new()
    }

    /// Time zone selected when the live system has none (`[page:timezone] default=` in pages.conf).
    pub fn set_default_timezone(&self, timezone: Option<String>) {
        self.imp().default_timezone.replace(timezone.filter(|t| !t.is_empty()));
    }
}

mod imp {
    use super::*;

    #[derive(Debug, Default, gtk::CompositeTemplate)]
    #[template(file = "src/page/timezone/page.blp")]
    pub struct TimezonePage {
        #[template_child]
        timezone_row: TemplateChild<adw::ComboRow>,
        #[template_child]
        timezones: TemplateChild<gtk::StringList>,
        pub(super) default_timezone: RefCell<Option<String>>,
    }

    #[glib::object_subclass]
    impl ObjectSubclass for TimezonePage {
        const NAME: &'static str = "SetupTimezonePage";
        type Type = super::TimezonePage;
        type ParentType = BasePage;

        fn class_init(klass: &mut Self::Class) {
            klass.bind_template();
            klass.bind_template_callbacks();
        }

        fn instance_init(obj: &glib::subclass::InitializingObject<Self>) {
            obj.init_template();
        }
    }

    impl ObjectImpl for TimezonePage {
        fn constructed(&self) {
            self.parent_constructed();

            let obj = self.obj().downgrade();
            glib::spawn_future_local(async move {
                if let Some(obj) = obj.upgrade() {
                    obj.imp().load_timezones().await;
                }
            });
        }
    }

    impl WidgetImpl for TimezonePage {}
    impl NavigationPageImpl for TimezonePage {}
    impl BasePageImpl for TimezonePage {}

    #[gtk::template_callbacks]
    impl TimezonePage {
        /// Fills the list from timedated and selects the time zone of the live system, the default
        /// of pages.conf when the live system has none (UTC).
        async fn load_timezones(&self) {
            let timedated = match TimedatedProxy::new(crate::system_bus()).await {
                Ok(proxy) => proxy,
                Err(error) => {
                    warn!("Failed to obtain timedated proxy: {error}");
                    self.obj().set_ready(true);
                    return;
                }
            };

            let list = match timedated.list_timezones().await {
                Ok(list) => list,
                Err(error) => {
                    warn!("Failed to list time zones from timedated: {error}");
                    self.obj().set_ready(true);
                    return;
                }
            };
            let current = timedated.timezone().await.unwrap_or_default();

            let names: Vec<&str> = list.iter().map(String::as_str).collect();
            self.timezones.splice(0, self.timezones.n_items(), &names);

            let default = self.default_timezone.borrow().clone();
            let wanted = match default {
                Some(default) if current.is_empty() || current == "UTC" || current == "Etc/UTC" => {
                    default
                }
                _ => current,
            };
            if let Some(position) = list.iter().position(|tz| *tz == wanted) {
                self.timezone_row.set_selected(position as u32);
            }

            self.obj().set_ready(true);
        }

        fn selected_timezone(&self) -> Option<String> {
            self.timezone_row
                .selected_item()
                .and_downcast::<gtk::StringObject>()
                .map(|item| item.string().to_string())
        }

        #[template_callback]
        async fn next(&self) {
            let obj = self.obj();
            if !obj.ready() {
                return;
            }

            // systemd-sysinstall copies the time zone of the live system to the target (copyTimezone)
            if let Some(timezone) = self.selected_timezone() {
                obj.set_ready(false);
                match TimedatedProxy::new(crate::system_bus()).await {
                    Ok(timedated) => {
                        if let Err(error) = timedated.set_timezone(&timezone, true).await {
                            warn!("Failed to set the time zone {timezone} with timedated: {error}");
                        }
                    }
                    Err(error) => warn!("Failed to obtain timedated proxy: {error}"),
                }
                obj.set_ready(true);
            }

            obj.go_next();
        }
    }
}
