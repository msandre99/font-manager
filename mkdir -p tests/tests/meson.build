rename_test = executable(
    'test-rename-font',
    ['test-rename-font.vala', '../src/font-manager/FontFileRenamer.vala'],
    dependencies: [
        dependency('glib-2.0'),
        dependency('gio-2.0'),
        meson.get_compiler('vala').find_library('posix'),
    ],
)

test('rename-font', rename_test)
