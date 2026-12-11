/* SPDX-License-Identifier: GPL-3.0-or-later */

//! CCBDos: last page of the first boot. ccbdos-firstboot-done.service (root) writes /var/lib/ccbdos/firstboot-done,
//! so the next boots skip the first boot wizard. gnome-setup then exits: its unit stops the session
//! (ExecStopPost=gnome-session-ctl --shutdown) and GDM shows the login screen.

use adw::prelude::*;
use adw::subclass::prelude::*;
use gettextrs::gettext;
use gtk::glib;
use log::warn;

use crate::osinfo;
use crate::page::base::{BasePage, BasePageImpl};

/// Oneshot unit of data/ccbdos-firstboot-done.service.in, allowed by data/20-gnome-setup.rules
const DONE_UNIT: &str = "ccbdos-firstboot-done.service";

glib::wrapper! {
    pub struct FirstbootDonePage(ObjectSubclass<imp::FirstbootDonePage>)
        @extends gtk::Widget, adw::NavigationPage, BasePage,
        @implements gtk::Accessible, gtk::Buildable, gtk::ConstraintTarget;
}

impl FirstbootDonePage {
    pub fn new() -> Self {
        glib::Object::new()
    }
}

mod imp {
    use super::*;

    #[derive(Debug, Default, gtk::CompositeTemplate)]
    #[template(file = "src/page/firstboot_done/page.blp")]
    pub struct FirstbootDonePage {
        #[template_child]
        start_btn: TemplateChild<gtk::Button>,
        #[template_child]
        error_label: TemplateChild<gtk::Label>,
    }

    #[glib::object_subclass]
    impl ObjectSubclass for FirstbootDonePage {
        const NAME: &'static str = "SetupFirstbootDonePage";
        type Type = super::FirstbootDonePage;
        type ParentType = BasePage;

        fn class_init(klass: &mut Self::Class) {
            klass.bind_template();
            klass.bind_template_callbacks();
            osinfo::OsInfoCallbacks::bind_template_callbacks(klass);
        }

        fn instance_init(obj: &glib::subclass::InitializingObject<Self>) {
            obj.init_template();
        }
    }

    impl ObjectImpl for FirstbootDonePage {}
    impl WidgetImpl for FirstbootDonePage {}
    impl NavigationPageImpl for FirstbootDonePage {}
    impl BasePageImpl for FirstbootDonePage {}

    #[gtk::template_callbacks]
    impl FirstbootDonePage {
        #[template_callback]
        async fn on_start(&self) {
            self.start_btn.set_sensitive(false);
            if let Err(error) = crate::interfaces::start_unit(DONE_UNIT).await {
                warn!("Unable to mark the first boot as done: {error}");
                self.error_label
                    .set_label(&gettext("The first boot could not be completed. Restart the computer to try again."));
                self.error_label.set_visible(true);
                self.start_btn.set_sensitive(true);
                return;
            }
            if let Some(window) = self.obj().root().and_downcast::<gtk::Window>() {
                window.close();
            }
        }
    }
}
