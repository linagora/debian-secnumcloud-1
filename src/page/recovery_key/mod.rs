/* SPDX-License-Identifier: GPL-3.0-or-later */

mod qr_code;

use adw::subclass::prelude::*;

use gtk::glib;
use gtk::prelude::*;
use log::warn;

use crate::osinfo::OsInfoCallbacks;
use crate::page::base::{BasePage, BasePageExt, BasePageImpl};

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

    use crate::interfaces::CryptEnroll;
    use adw::prelude::*;
    use gettextrs::gettext;
    use std::cell::OnceCell;

    #[derive(Debug, Default, gtk::CompositeTemplate)]
    #[template(file = "src/page/recovery_key/recovery_key_page.blp")]
    pub struct RecoveryKeyPage {
        #[template_child]
        keys_list: TemplateChild<gtk::ListBox>,
        #[template_child]
        confirm_btn: TemplateChild<gtk::CheckButton>,
        #[template_child]
        done_btn: TemplateChild<gtk::Button>,
        #[template_child]
        qr_code_dialog: TemplateChild<adw::Dialog>,
        #[template_child]
        qr_code_picture: TemplateChild<gtk::Picture>,
        interface: OnceCell<CryptEnroll>,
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
            self.obj().go_next();
        }
    }
}
