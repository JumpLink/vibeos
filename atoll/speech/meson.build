project('atoll-speech', 'c',
  version: '0.2.0',
  license: 'MIT',
  meson_version: '>= 0.60',
  default_options: ['c_std=gnu11', 'warning_level=2'])

add_project_arguments('-D_GNU_SOURCE', '-Wno-unused-parameter', language: 'c')

glib = dependency('glib-2.0', version: '>= 2.74')
gio = dependency('gio-2.0')
gio_unix = dependency('gio-unix-2.0')
json = dependency('json-glib-1.0')
dl = meson.get_compiler('c').find_library('dl', required: false)
m = meson.get_compiler('c').find_library('m', required: false)

pkglibdir = get_option('prefix') / get_option('libdir') / 'atoll-speech'
systemd_user_unit = get_option('systemd_user_unit')

conf = configuration_data()
conf.set_quoted('PACKAGE_VERSION', meson.project_version())
conf.set_quoted('PKGLIBDIR', pkglibdir)
config_h = configure_file(output: 'config.h', configuration: conf)

dbus_xml = 'org.atollos.Speech.Recognizer.xml'
dbus_src = import('gnome').gdbus_codegen('speech-dbus',
  sources: dbus_xml,
  interface_prefix: 'org.atollos.Speech.',
  namespace: 'AtollSpeech')

executable('atoll-speech',
  ['atoll-speech.c', 'speech-library.c', 'speech-models.c', 'speech-moonshine.c',
   'speech-vosk.c', 'speech-test.c', dbus_src],
  dependencies: [glib, gio, gio_unix, json, dl, m],
  install: true,
  install_dir: get_option('prefix') / get_option('libexecdir'))

executable('atoll-speech-recognize',
  ['atoll-speech-recognize.c'],
  dependencies: [glib, gio, gio_unix, json],
  install: true)

install_man('atoll-speech-recognize.1')

install_data(dbus_xml,
  install_dir: get_option('prefix') / get_option('datadir') / 'dbus-1' / 'interfaces')

service = configuration_data()
service.set('libexecdir', get_option('prefix') / get_option('libexecdir'))
service.set('systemd_line', systemd_user_unit ? 'SystemdService=atoll-speech.service' : '')
configure_file(
  input: 'org.atollos.Speech.Recognizer.service.in',
  output: 'org.atollos.Speech.Recognizer.service',
  configuration: service,
  install_dir: get_option('prefix') / get_option('datadir') / 'dbus-1' / 'services')

if systemd_user_unit
  unit = configuration_data()
  unit.set('libexecdir', get_option('prefix') / get_option('libexecdir'))
  configure_file(
    input: 'atoll-speech.service.in',
    output: 'atoll-speech.service',
    configuration: unit,
    install_dir: get_option('systemd_user_unit_dir') != ''
      ? get_option('systemd_user_unit_dir')
      : get_option('prefix') / get_option('libdir') / 'systemd' / 'user')
endif
