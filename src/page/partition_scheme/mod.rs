/* SPDX-License-Identifier: GPL-3.0-or-later */

use std::cell::RefCell;

use adw::prelude::*;
use adw::subclass::prelude::*;
use gtk::glib;

use crate::page::base::{BasePage, BasePageExt, BasePageImpl};

/// A partition scheme of pages.conf (`[scheme:<name>]`): a directory of systemd-repart
/// definitions passed to systemd-sysinstall.
#[derive(Debug, Clone)]
pub struct PartitionScheme {
    pub name: String,
    pub title: String,
    pub description: Option<String>,
    pub definitions: String,
}

glib::wrapper! {
    pub struct PartitionSchemePage(ObjectSubclass<imp::PartitionSchemePage>)
        @extends gtk::Widget, adw::NavigationPage, BasePage,
        @implements gtk::Accessible, gtk::Buildable, gtk::ConstraintTarget;
}

thread_local! {
    /// Schemes of pages.conf. Kept here so that the page rebuilt on a language change
    /// (`BasePageExt::rebuild`, no constructor arguments) gets them back.
    static SCHEMES: RefCell<Vec<PartitionScheme>> = const { RefCell::new(Vec::new()) };
}

impl PartitionSchemePage {
    pub fn set_schemes(schemes: Vec<PartitionScheme>) {
        SCHEMES.with(|s| s.replace(schemes));
    }

    /// No page with less than two schemes: the definitions of `[page:installer]` are used.
    pub fn new() -> Option<Self> {
        if SCHEMES.with(|s| s.borrow().len()) < 2 {
            None
        } else {
            Some(glib::Object::new())
        }
    }
}

mod imp {
    use super::*;

    #[derive(Debug, Default, gtk::CompositeTemplate)]
    #[template(file = "src/page/partition_scheme/page.blp")]
    pub struct PartitionSchemePage {
        #[template_child]
        schemes_list: TemplateChild<gtk::ListBox>,
        schemes: RefCell<Vec<(PartitionScheme, gtk::CheckButton)>>,
    }

    #[glib::object_subclass]
    impl ObjectSubclass for PartitionSchemePage {
        const NAME: &'static str = "SetupPartitionSchemePage";
        type Type = super::PartitionSchemePage;
        type ParentType = BasePage;

        fn class_init(klass: &mut Self::Class) {
            klass.bind_template();
            klass.bind_template_callbacks();
        }

        fn instance_init(obj: &glib::subclass::InitializingObject<Self>) {
            obj.init_template();
        }
    }

    impl ObjectImpl for PartitionSchemePage {
        fn constructed(&self) {
            self.parent_constructed();
            self.add_rows(SCHEMES.with(|s| s.borrow().clone()));
        }
    }
    impl WidgetImpl for PartitionSchemePage {}
    impl NavigationPageImpl for PartitionSchemePage {}
    impl BasePageImpl for PartitionSchemePage {}

    #[gtk::template_callbacks]
    impl PartitionSchemePage {
        /// One row per scheme. The scheme already in use (coming back to this page) is selected,
        /// the first one otherwise.
        fn add_rows(&self, schemes: Vec<PartitionScheme>) {
            let current = crate::interfaces::definitions();
            let selected = schemes.iter().position(|s| s.definitions == current).unwrap_or(0);

            let mut group: Option<gtk::CheckButton> = None;
            let mut rows = Vec::with_capacity(schemes.len());
            for (i, scheme) in schemes.into_iter().enumerate() {
                let check = gtk::CheckButton::builder()
                    .valign(gtk::Align::Center)
                    .active(i == selected)
                    .build();
                check.set_group(group.as_ref());
                group.get_or_insert_with(|| check.clone());

                let row = adw::ActionRow::builder()
                    .title(&scheme.title)
                    .activatable_widget(&check)
                    .build();
                if let Some(description) = &scheme.description {
                    row.set_subtitle(description);
                }
                row.add_prefix(&check);
                self.schemes_list.append(&row);

                rows.push((scheme, check));
            }
            self.schemes.replace(rows);
        }

        #[template_callback]
        fn next(&self) {
            if let Some((scheme, _)) =
                self.schemes.borrow().iter().find(|(_, check)| check.is_active())
            {
                log::info!("Partition scheme {} ({})", scheme.name, scheme.definitions);
                crate::interfaces::set_definitions(Some(scheme.definitions.clone()));
            }
            self.obj().go_next();
        }
    }
}
