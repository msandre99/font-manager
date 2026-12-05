renamer_vala = configure_file(
    input: '../src/font-manager/FontFileRenamer.vala',
    output: 'FontFileRenamer.vala',
    copy: true,
)

rename_test = executable(
    'test-rename-font',
    ['test-rename-font.vala', renamer_vala],
    dependencies: [
        dependency('glib-2.0'),
        dependency('gio-2.0'),
        meson.get_compiler('vala').find_library('posix'),
    ],
)

test('rename-font', rename_test)
