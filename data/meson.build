desktop_file = i18n.merge_file(
        input: 'org.gnome.Setup.desktop.in',
       output: 'org.gnome.Setup.desktop',
         type: 'desktop',
       po_dir: '../po',
      install: true,
  install_dir: get_option('datadir') / 'applications'
)

desktop_utils = find_program('desktop-file-validate', required: false)
if desktop_utils.found()
  test('Validate desktop file', desktop_utils, args: [desktop_file])
endif

appstream_file = i18n.merge_file(
        input: 'org.gnome.Setup.metainfo.xml.in',
       output: 'org.gnome.Setup.metainfo.xml',
       po_dir: '../po',
      install: true,
  install_dir: get_option('datadir') / 'metainfo'
)

appstreamcli = find_program('appstreamcli', required: false, disabler: true)
test('Validate appstream file', appstreamcli,
     args: ['validate', '--no-net', '--explain', appstream_file])

install_data('org.gnome.Setup.gschema.xml',
  install_dir: get_option('datadir') / 'glib-2.0' / 'schemas'
)

compile_schemas = find_program('glib-compile-schemas', required: false, disabler: true)
test('Validate schema file',
     compile_schemas,
     args: ['--strict', '--dry-run', meson.current_source_dir()])

install_subdir(
  'definitions',
  strip_directory: true,
  install_dir:  config_dir / 'definitions',
)

install_data('pages.conf',
  install_dir: config_dir,
)

install_data(
  '20-gnome-setup.rules',
  install_dir: get_option('datadir') / 'polkit-1' / 'rules.d',
)

# CCBDos: language and keyboard pages, denied by the D-Bus policy of Debian
install_data(
  'org.gnome.Setup.locale1.conf',
  install_dir: get_option('datadir') / 'dbus-1' / 'system.d',
)

node = find_program('node', required: false, disabler: true)
test('Validate polkit rule behaviour', node,
     args: [files('tests/polkit-rule-test.js'), files('20-gnome-setup.rules')])

configure_file(
    input: 'gnome-setup.service.in',
    output: 'gnome-setup.service',
    configuration: {
        'bindir': bin_dir,
        'libexecdir': libexec_dir,
    },
    install_dir: systemd_userunitdir
)

configure_file(
    input: 'gnome-setup.session.conf.in',
    output: 'gnome-setup.conf',
    configuration: {},
    install_dir: systemd_userunitdir / 'gnome-session@gnome-initial-setup.target.d',
)

subdir('icons')

# CCBDos: skip gnome-initial-setup in the session of the installer drive
install_data('gnome-initial-setup-installer.conf',
    rename: '50-gnome-setup.conf',
    install_dir: systemd_userunitdir / 'gnome-initial-setup.service.d',
)

# CCBDos: gnome-initial-setup stays on the workstation, no wizard at the first login of each account
install_data('gnome-initial-setup-first-login.conf',
    rename: '50-gnome-setup.conf',
    install_dir: systemd_userunitdir / 'gnome-initial-setup-first-login.service.d',
)

# CCBDos: marks the first boot as done (started by the last page of the initial-setup mode)
install_data('ccbdos-firstboot-done.service',
    install_dir: systemd_systemunitdir,
)

# CCBDos: no console account wizard, gnome-setup creates the account
install_data('systemd-homed-firstboot-gnome-setup.conf',
    rename: '50-gnome-setup.conf',
    install_dir: systemd_systemunitdir / 'systemd-homed-firstboot.service.d',
)

# CCBDos: short stop of the gnome-initial-setup session (data/gnome-session-initial-setup-stop.conf)
install_data('gnome-session-initial-setup-stop.conf',
    rename: '50-ccbdos-stop.conf',
    install_dir: systemd_userunitdir / 'gnome-session-manager@gnome-initial-setup.service.d',
)
