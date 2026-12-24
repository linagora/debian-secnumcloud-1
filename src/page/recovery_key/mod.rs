/* SPDX-License-Identifier: GPL-3.0-or-later */

mod qr_code;

use adw::subclass::prelude::*;

use gtk::glib;
use gtk::prelude::*;
use log::warn;

use crate::osinfo::OsInfoCallbacks;
use crate::page::base::{BasePage, BasePageExt, BasePageImpl};

/// CCBDos: root units of the main repository (desktop profile), allowed by data/20-gnome-setup.rules while the keys
/// are not confirmed. The first one enrolls the keys and writes them to /run, the second one ends this step and
/// powers off.
const SHOW_UNIT: &str = "ccbdos-recovery-keys-show.service";
const CONFIRM_UNIT: &str = "ccbdos-recovery-keys-confirm.service";

glib::wrapper! {
    pub struct RecoveryKeyPage(ObjectSubclass<imp::RecoveryKeyPage>)
        @extends gtk::Widget, adw::NavigationPage, BasePage,
        @implements gtk::Accessible, gtk::Buildable, gtk::ConstraintTarget;
}

impl RecoveryKeyPage {
    pub fn new() -> Self {
        glib::Object::new()
    }
}

mod imp {
    use super::*;

    use crate::interfaces::{CryptEnroll, Shutdown};
    use adw::prelude::*;
    use gettextrs::gettext;
    use std::cell::{Cell, OnceCell};

    #[derive(Debug, Default, gtk::CompositeTemplate)]
    #[template(file = "src/page/recovery_key/recovery_key_page.blp")]
    pub struct RecoveryKeyPage {
        #[template_child]
        status_page: TemplateChild<adw::StatusPage>,
        #[template_child]
        keys_list: TemplateChild<gtk::ListBox>,
        #[template_child]
        confirm_btn: TemplateChild<gtk::CheckButton>,
        #[template_child]
        done_btn: TemplateChild<gtk::Button>,
        #[template_child]
        error_label: TemplateChild<gtk::Label>,
        #[template_child]
        qr_code_dialog: TemplateChild<adw::Dialog>,
        #[template_child]
        qr_code_picture: TemplateChild<gtk::Picture>,
        interface: OnceCell<CryptEnroll>,
        /// CCBDos: no key could be enrolled after a factory reset
        failed: Cell<bool>,
    }

    #[glib::object_subclass]
    impl ObjectSubclass for RecoveryKeyPage {
        const NAME: &'static str = "SetupRecoveryKeyPage";
        type Type = super::RecoveryKeyPage;
        type ParentType = BasePage;

        fn class_init(klass: &mut Self::Class) {
            klass.bind_template();
            klass.bind_template_callbacks();

            qr_code::QRCodePaintable::static_type();
            OsInfoCallbacks::bind_template_callbacks(klass);
        }

        fn instance_init(obj: &glib::subclass::InitializingObject<Self>) {
            obj.init_template();
        }
    }

    impl ObjectImpl for RecoveryKeyPage {
        fn constructed(&self) {
            self.parent_constructed();
            let interface = CryptEnroll::new();
            self.interface.set(interface).unwrap();

            if crate::recovery_keys_pending() {
                self.status_page.set_description(Some(&gettext("The disk of this computer has new recovery keys. Write them down or save them outside of the computer, such as on paper in your safe or in a password manager. Each one opens its volume if the security chip (TPM) refuses. They are shown only once. Then power off the computer and hand it over: its user creates their account at the next start.")));
                self.done_btn.set_label(&gettext("_Power Off"));
            }

            glib::spawn_future_local(glib::clone!(
                #[weak(rename_to = this)]
                self,
                async move {
                    this.set_recovery_key().await;
                }
            ));
        }
    }
    impl WidgetImpl for RecoveryKeyPage {}
    impl NavigationPageImpl for RecoveryKeyPage {}
    impl BasePageImpl for RecoveryKeyPage {}

    #[gtk::template_callbacks]
    impl RecoveryKeyPage {
        /// systemd 262 has no MakeRecoveryKey: Enroll generates the key and returns it. The key
        /// is enrolled on the installed disk as soon as the installation finished, then shown
        /// once. It is kept in memory only.
        async fn set_recovery_key(&self) {
            if crate::recovery_keys_pending() {
                self.set_keys_after_reset().await;
                return;
            }

            let interface = self.interface.get().unwrap();

            while !crate::is_demo() && crate::interfaces::installed_node().is_none() {
                glib::timeout_future(std::time::Duration::from_millis(500)).await;
            }

            // CCBDos: one key per volume (/var and /home), enrolled by the post-install unit
            if let Some(keys) = crate::interfaces::recovery_keys_from_unit() {
                for (volume, key) in &keys {
                    self.add_key(volume, key);
                }
                self.confirm_btn.set_sensitive(true);
                return;
            }

            let node = crate::interfaces::installed_luks_node();
            log::info!("Enrolling a recovery key on {node}");
            let recovery_key = match interface.enroll_recovery_key(&node, None).await {
                Ok(Some(recovery_key)) => recovery_key,
                Ok(None) => {
                    warn!("Systemd-cryptenroll didn't report a recovery key");
                    return;
                }
                Err(error) => {
                    warn!("Unable to enroll recovery key via systemd-cryptenroll: {error}");
                    return;
                }
            };

            self.add_key(&gettext("Recovery Key"), &recovery_key);
            self.confirm_btn.set_sensitive(true);
        }

        /// CCBDos: first boot after a factory reset. The volumes are open: the unit unlocks them with the TPM2 and
        /// replaces the keys of a previous boot that were not confirmed.
        async fn set_keys_after_reset(&self) {
            if let Err(error) = crate::interfaces::start_unit(SHOW_UNIT).await {
                warn!("Unable to enroll the recovery keys: {error}");
                self.show_enroll_error();
                return;
            }
            let Some(keys) = crate::interfaces::recovery_keys_from_unit() else {
                self.show_enroll_error();
                return;
            };
            for (volume, key) in &keys {
                self.add_key(volume, key);
            }
            self.confirm_btn.set_sensitive(true);
        }

        /// CCBDos: no account is created on a workstation without recovery keys, the only way out is to power off
        fn show_enroll_error(&self) {
            self.failed.set(true);
            self.status_page.set_description(None);
            self.keys_list.set_visible(false);
            self.confirm_btn.set_visible(false);
            self.show_error(&gettext("The recovery keys could not be created. Power off the computer: the next start tries again. If it fails again, the system must be reinstalled."));
            self.done_btn.set_sensitive(true);
        }

        fn show_error(&self, message: &str) {
            self.error_label.set_label(message);
            self.error_label.set_visible(true);
        }

        /// A row with the name of the volume, its recovery key and a button for the QR code.
        fn add_key(&self, volume: &str, key: &str) {
            let row = adw::ActionRow::builder()
                .title(volume)
                .subtitle(key)
                .subtitle_selectable(true)
                .use_markup(false)
                .activatable(false)
                .build();
            row.add_css_class("property");
            row.add_css_class("monospace");

            let button = gtk::Button::builder()
                .icon_name("qr-code-symbolic")
                .tooltip_text(gettext("Show QR Code for Recovery Key"))
                .valign(gtk::Align::Center)
                .build();
            button.add_css_class("flat");
            let key = key.to_string();
            button.connect_clicked(glib::clone!(
                #[weak(rename_to = this)]
                self,
                move |_| this.show_qr_code_dialog(&key)
            ));
            row.add_suffix(&button);

            self.keys_list.append(&row);
        }

        fn show_qr_code_dialog(&self, key: &str) {
            let paintable = qr_code::QRCodePaintable::new(key, self.obj().color());
            self.qr_code_picture.set_paintable(Some(&paintable));
            self.qr_code_dialog.present(Some(&*self.obj()));
        }

        #[template_callback]
        fn close_qr_code_dialog(&self) {
            self.qr_code_dialog.close();
        }

        #[template_callback]
        async fn on_done(&self) {
            if !crate::recovery_keys_pending() {
                self.obj().go_next();
                return;
            }

            // CCBDos: after a factory reset, the administrator powers off, the user creates the account at the next
            // boot. Without keys, the marker stays: the next boot comes back here.
            self.done_btn.set_sensitive(false);
            let result = if self.failed.get() {
                Shutdown::new().power_off().await.map_err(anyhow::Error::from)
            } else {
                crate::interfaces::start_unit(CONFIRM_UNIT).await
            };
            if let Err(error) = result {
                warn!("Unable to power off: {error}");
                self.show_error(&gettext(
                    "The computer could not be powered off. Try again.",
                ));
                self.done_btn.set_sensitive(true);
            }
        }
    }
}
