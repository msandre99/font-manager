using FontManager;

void test_preserve_extension () {
    string stem;
    string ext;
    FontFileRenamer.split_stem_and_extension ("Inter.v4-Regular.ttf", out stem, out ext);
    assert_cmpstr (stem, CompareOperator.EQ, "Inter.v4-Regular");
    assert_cmpstr (ext, CompareOperator.EQ, ".ttf");

    FontFileRenamer.split_stem_and_extension ("fixed.pcf.gz", out stem, out ext);
    assert_cmpstr (stem, CompareOperator.EQ, "fixed");
    assert_cmpstr (ext, CompareOperator.EQ, ".pcf.gz");

    try {
        string res1 = FontFileRenamer.build_target_filename ("Roboto.otf", "RobotoCustom");
        assert_cmpstr (res1, CompareOperator.EQ, "RobotoCustom.otf");

        // Evita duplicar a extensão se o usuário digitá-la junto
        string res2 = FontFileRenamer.build_target_filename ("Roboto.otf", "RobotoCustom.OTF");
        assert_cmpstr (res2, CompareOperator.EQ, "RobotoCustom.otf");
    } catch (RenameError e) {
        assert_not_reached ();
    }
}

void test_reject_invalid_names () {
    string[] bad_names = { "", "   ", ".", "..", "a/b", "a\\b", "../escape", "bad\nname", ".ttf" };

    foreach (string bad in bad_names) {
        bool threw = false;
        try {
            FontFileRenamer.build_target_filename ("Font.ttf", bad);
        } catch (RenameError e) {
            threw = true;
        }
        assert_true (threw);
    }

    // Simula buffer contendo byte NUL embutido
    bool nul_threw = false;
    try {
        FontFileRenamer.build_target_filename ("Font.ttf", "abc", 6);
    } catch (RenameError.INVALID_NAME e) {
        nul_threw = true;
    } catch (RenameError e) {
        assert_not_reached ();
    }
    assert_true (nul_threw);
}

void test_rename_success_duplicate_and_security () {
    string tmp_root = DirUtils.make_tmp ("fm-rename-test-XXXXXX");
    string allowed_dir = Path.build_filename (tmp_root, "fonts");
    string sibling_dir = Path.build_filename (tmp_root, "fonts_evil");
    DirUtils.create_with_parents (allowed_dir, 0755);
    DirUtils.create_with_parents (sibling_dir, 0755);

    string src_path = Path.build_filename (allowed_dir, "Original.ttf");
    string existing_path = Path.build_filename (allowed_dir, "Taken.ttf");
    string outside_path = Path.build_filename (sibling_dir, "Outside.ttf");
    string symlink_path = Path.build_filename (allowed_dir, "Link.ttf");

    FileUtils.set_contents (src_path, "dummy-ttf-data");
    FileUtils.set_contents (existing_path, "existing-data");
    FileUtils.set_contents (outside_path, "outside-data");
    FileUtils.symlink (outside_path, symlink_path);

    var renamer = new FontFileRenamer ({ allowed_dir });

    // 1. Rejeita arquivo fora do diretório permitido (inclusive prefixo parecido)
    bool blocked_outside = false;
    try {
        renamer.rename_file (outside_path, "Hacked");
    } catch (RenameError.SYSTEM_OR_DISALLOWED_DIR e) {
        blocked_outside = true;
    } catch (RenameError e) {
        assert_not_reached ();
    }
    assert_true (blocked_outside);

    // 2. Rejeita link simbólico
    bool blocked_symlink = false;
    try {
        renamer.rename_file (symlink_path, "NewLink");
    } catch (RenameError.SYMLINK_NOT_SUPPORTED e) {
        blocked_symlink = true;
    } catch (RenameError e) {
        assert_not_reached ();
    }
    assert_true (blocked_symlink);

    // 3. Rejeita nome duplicado
    bool blocked_dup = false;
    try {
        renamer.rename_file (src_path, "Taken");
    } catch (RenameError.TARGET_EXISTS e) {
        blocked_dup = true;
    } catch (RenameError e) {
        assert_not_reached ();
    }
    assert_true (blocked_dup);
    assert_true (FileUtils.test (src_path, FileTest.EXISTS));

    // 4. Renomeação válida
    try {
        string new_path = renamer.rename_file (src_path, "Renamed");
        assert_cmpstr (Path.get_basename (new_path), CompareOperator.EQ, "Renamed.ttf");
        assert_false (FileUtils.test (src_path, FileTest.EXISTS));
        assert_true (FileUtils.test (new_path, FileTest.EXISTS));
    } catch (RenameError e) {
        assert_not_reached ();
    }
}

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/rename/preserve-extension", test_preserve_extension);
    Test.add_func ("/rename/reject-invalid-names", test_reject_invalid_names);
    Test.add_func ("/rename/success-duplicate-security", test_rename_success_duplicate_and_security);
    return Test.run ();
}
