sources = [
    'base.vala',
    'file_downloader.vala',
    'list_downloader.vala',
]

deps = [
    dependency('gee-0.8'),
    dependency('libsoup-3.0'),
    dependency('gio-2.0'),
]

libsoup_downloader = library(
    proj_name,
    sources,
    dependencies: deps,
    install: true,
    install_vala_vapi: true,
    install_vala_header: true,
)

import('pkgconfig').generate(
    libsoup_downloader,
    name: proj_name,
    filebase: proj_name,
    version: meson.project_version(),
    requires: deps,
    install_dir: get_option('libdir') / 'pkgconfig',
)

libsoup_downloader_dep = declare_dependency(
    include_directories: include_directories('.'),
    dependencies: deps,
	link_with: libsoup_downloader,
)