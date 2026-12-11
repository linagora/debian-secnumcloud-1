/* SPDX-License-Identifier: GPL-3.0-or-later */

use adw::subclass::prelude::*;

use gtk::glib;

use crate::osinfo::OsInfoCallbacks;
use crate::page::base::{BasePage, BasePageImpl};

glib::wrapper! {
    pub struct DonePage(ObjectSubclass<imp::DonePage>)
        @extends gtk::Widget, adw::NavigationPage, BasePage,
        @implements gtk::Accessible, gtk::Buildable, gtk::ConstraintTarget;
}

impl DonePage {
    pub fn new() -> Self {
        glib::Object::new()
    }
}

/// CCBDos: name of the disk that holds the running root (for example `sda`), read from sysfs.
/// The root is a dm-verity device: its disk is the parent of its first underlying partition.
fn root_disk() -> Option<String> {
    use std::os::unix::fs::MetadataExt;

    let dev = std::fs::metadata("/").ok()?.dev();
    let major = ((dev >> 8) & 0xfff) | ((dev >> 32) & !0xfff);
    let minor = (dev & 0xff) | ((dev >> 12) & !0xff);
    let mut block = std::fs::canonicalize(format!("/sys/dev/block/{major}:{minor}")).ok()?;

    if let Some(slave) = std::fs::read_dir(block.join("slaves"))
        .ok()
        .and_then(|mut entries| entries.next())
        .and_then(Result::ok)
    {
        block = std::fs::canonicalize(slave.path()).ok()?;
    }
    if block.join("partition").exists() {
        block = block.parent()?.to_path_buf();
    }

    Some(block.file_name()?.to_string_lossy().into_owned())
}

mod imp {
    use super::*;

    use adw::prelude::*;
    use gettextrs::gettext;
    use log::{error, info, warn};

    use std::cell::RefCell;
    use std::path::Path;

    use crate::interfaces::Shutdown;
    use crate::osinfo;

    #[derive(Debug, Default, gtk::CompositeTemplate)]
    #[template(file = "src/page/done/done_page.blp")]
    pub struct DonePage {
        #[template_child]
        info: TemplateChild<adw::StatusPage>,
        #[template_child]
        cancel_btn: TemplateChild<gtk::Button>,
        #[template_child]
        reboot_btn: TemplateChild<gtk::Button>,
        /// CCBDos: disk holding the running root, the USB drive outside a session
        boot_disk: RefCell<Option<String>>,
    }

    #[glib::object_subclass]
    impl ObjectSubclass for DonePage {
        const NAME: &'static str = "SetupInstallDonePage";
        type Type = super::DonePage;
        type ParentType = BasePage;

        fn class_init(klass: &mut Self::Class) {
            klass.bind_template();
            klass.bind_template_callbacks();
            OsInfoCallbacks::bind_template_callbacks(klass);
        }

        fn instance_init(obj: &glib::subclass::InitializingObject<Self>) {
            obj.init_template();
        }
    }

    impl ObjectImpl for DonePage {
        fn constructed(&self) {
            self.parent_constructed();

            // Read before the drive is removed: once it is gone, its partitions leave sysfs
            if !crate::in_session() {
                *self.boot_disk.borrow_mut() = super::root_disk();
            }

            // Signal rather than the shown() vfunc: BasePage does not chain the AdwNavigationPage vfuncs
            self.obj().connect_shown(|obj| obj.imp().wait_for_drive_removal());
        }
    }

    impl WidgetImpl for DonePage {}
    impl NavigationPageImpl for DonePage {}

    impl DonePage {
        /// CCBDos: Restart stays disabled until the boot drive is removed, so that the computer boots the
        /// installed disk
        fn wait_for_drive_removal(&self) {
            if crate::in_session() {
                return;
            }
            let Some(disk) = self.boot_disk.borrow().clone() else {
                warn!("Boot drive not found, Restart enabled");
                return;
            };

            info!("Waiting for the removal of the boot drive {disk}");
            self.reboot_btn.set_sensitive(false);
            let sysfs = Path::new("/sys/block").join(&disk);
            glib::timeout_add_local(
                std::time::Duration::from_millis(500),
                glib::clone!(
                    #[weak(rename_to = imp)]
                    self,
                    #[upgrade_or]
                    glib::ControlFlow::Break,
                    move || {
                        if sysfs.exists() {
                            return glib::ControlFlow::Continue;
                        }
                        info!("Boot drive {disk} removed");
                        imp.info.set_description(Some(
                            &gettext("The USB drive is removed. Restart to start using {os_name}.")
                                .replace("{os_name}", osinfo::name()),
                        ));
                        imp.reboot_btn.set_sensitive(true);
                        imp.reboot_btn.grab_focus();
                        glib::ControlFlow::Break
                    }
                ),
            );
        }
    }

    impl BasePageImpl for DonePage {}

    #[gtk::template_callbacks]
    impl DonePage {
        #[template_callback]
        async fn on_reboot(&self) {
            let interface = Shutdown::new();

            if let Err(error) = interface.reboot().await {
                error!("Failed to reboot system: {error}");
            }
        }
    }
}
