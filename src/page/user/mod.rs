/* SPDX-License-Identifier: GPL-3.0-or-later */

//! CCBDos: first account of the workstation, created at its first boot (mode `initial-setup`).
//! A systemd-homed account, home encrypted with LUKS2, optionally with a FIDO2 security key.

use std::cell::Cell;

use adw::prelude::*;
use adw::subclass::prelude::*;
use gettextrs::gettext;
use gtk::glib;
use log::warn;

use crate::interfaces::{create_account, valid_user_name, NewAccount};
use crate::page::base::{BasePage, BasePageExt, BasePageImpl, BasePagePropertiesExt};

glib::wrapper! {
    pub struct UserPage(ObjectSubclass<imp::UserPage>)
        @extends gtk::Widget, adw::NavigationPage, BasePage,
        @implements gtk::Accessible, gtk::Buildable, gtk::ConstraintTarget;
}

impl UserPage {
    pub fn new() -> Self {
        glib::Object::new()
    }
}

/// User name proposed from the full name: first word, lowercase ASCII letters and digits only
fn user_name_from(real_name: &str) -> String {
    let name: String = real_name
        .split_whitespace()
        .next()
        .unwrap_or_default()
        .to_lowercase()
        .chars()
        .filter(|c| c.is_ascii_lowercase() || c.is_ascii_digit())
        .take(31)
        .collect();
    if name.starts_with(|c: char| c.is_ascii_digit()) {
        String::new()
    } else {
        name
    }
}

mod imp {
    use super::*;

    #[derive(Debug, Default, gtk::CompositeTemplate)]
    #[template(file = "src/page/user/page.blp")]
    pub struct UserPage {
        #[template_child]
        real_name_row: TemplateChild<adw::EntryRow>,
        #[template_child]
        user_name_row: TemplateChild<adw::EntryRow>,
        #[template_child]
        password_row: TemplateChild<adw::PasswordEntryRow>,
        #[template_child]
        confirm_row: TemplateChild<adw::PasswordEntryRow>,
        #[template_child]
        fido2_row: TemplateChild<adw::SwitchRow>,
        #[template_child]
        pin_row: TemplateChild<adw::PasswordEntryRow>,
        #[template_child]
        status_label: TemplateChild<gtk::Label>,
        #[template_child]
        error_label: TemplateChild<gtk::Label>,
        /// The user typed a user name: the full name no longer replaces it
        user_name_edited: Cell<bool>,
        /// The account exists: going back and forth does not create it again
        created: Cell<bool>,
    }

    #[glib::object_subclass]
    impl ObjectSubclass for UserPage {
        const NAME: &'static str = "SetupUserPage";
        type Type = super::UserPage;
        type ParentType = BasePage;

        fn class_init(klass: &mut Self::Class) {
            klass.bind_template();
            klass.bind_template_callbacks();
        }

        fn instance_init(obj: &glib::subclass::InitializingObject<Self>) {
            obj.init_template();
        }
    }

    impl ObjectImpl for UserPage {}
    impl WidgetImpl for UserPage {}
    impl NavigationPageImpl for UserPage {}
    impl BasePageImpl for UserPage {}

    #[gtk::template_callbacks]
    impl UserPage {
        fn show_error(&self, message: &str) {
            self.error_label.set_label(message);
            self.error_label.set_visible(true);
        }

        fn set_busy(&self, message: Option<&str>) {
            self.status_label.set_label(message.unwrap_or_default());
            self.status_label.set_visible(message.is_some());
            for row in [
                self.real_name_row.upcast_ref::<gtk::Widget>(),
                self.user_name_row.upcast_ref(),
                self.password_row.upcast_ref(),
                self.confirm_row.upcast_ref(),
                self.fido2_row.upcast_ref(),
                self.pin_row.upcast_ref(),
            ] {
                row.set_sensitive(message.is_none());
            }
        }

        #[template_callback]
        fn real_name_changed(&self) {
            if !self.user_name_edited.get() {
                let proposed = user_name_from(&self.real_name_row.text());
                // Setting the text calls update_ready, which must not count it as an edit by the user
                self.user_name_row.set_text(&proposed);
                self.user_name_edited.set(false);
            }
            self.update_ready();
        }

        #[template_callback]
        fn update_ready(&self) {
            let user_name = self.user_name_row.text();
            if user_name != user_name_from(&self.real_name_row.text()) {
                self.user_name_edited.set(true);
            }

            let password = self.password_row.text();
            let confirm = self.confirm_row.text();
            let fido2 = self.fido2_row.is_active();

            self.error_label.set_visible(false);
            if !user_name.is_empty() && !valid_user_name(&user_name) {
                self.show_error(&gettext(
                    "The user name must start with a lowercase letter and contain only lowercase letters, digits, \"-\" and \"_\".",
                ));
            } else if password != confirm && !confirm.is_empty() {
                self.show_error(&gettext("The passwords do not match."));
            }

            let ready = self.created.get()
                || (valid_user_name(&user_name)
                    && !password.is_empty()
                    && password == confirm
                    && (!fido2 || !self.pin_row.text().is_empty()));
            self.obj().set_ready(ready);
        }

        #[template_callback]
        async fn next(&self) {
            let obj = self.obj();
            if !obj.ready() {
                return;
            }
            if self.created.get() {
                obj.go_next();
                return;
            }
            obj.set_ready(false);

            let fido2 = self.fido2_row.is_active();
            let account = NewAccount {
                user_name: self.user_name_row.text().to_string(),
                real_name: self.real_name_row.text().trim().to_string(),
                password: self.password_row.text().to_string(),
                fido2_pin: fido2.then(|| self.pin_row.text().to_string()),
            };

            self.set_busy(Some(&if fido2 {
                gettext("Creating the account. Touch the security key when it blinks.")
            } else {
                gettext("Creating the account…")
            }));
            let result = create_account(&account).await;
            self.set_busy(None);

            match result {
                Ok(()) => {
                    self.created.set(true);
                    obj.set_can_pop(false);
                    obj.go_next();
                }
                Err(error) => {
                    warn!("Unable to create the account: {error}");
                    // homectl explains the refusal (weak password, name taken, no security key found)
                    self.show_error(&format!(
                        "{}\n{}",
                        gettext("The account could not be created."),
                        error.to_string().split("): ").last().unwrap_or_default()
                    ));
                    obj.set_ready(true);
                }
            }
        }
    }
}
