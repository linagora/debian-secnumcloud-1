project('ccbdos-bundles', 'c',
  version: '0.1.0',
  license: 'LGPL-2.1-or-later',
  default_options: ['c_std=gnu11', 'warning_level=1'])

gtk = dependency('gtk4', version: '>=4.12')
adw = dependency('libadwaita-1', version: '>=1.4')

executable('ccbdos-bundles',
  ['main.c', 'bundles.c'],
  dependencies: [gtk, adw],
  install: true)

install_data('org.ccbdos.Bundles.desktop',
  install_dir: get_option('datadir') / 'applications')
