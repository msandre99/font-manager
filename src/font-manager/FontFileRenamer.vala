/* FontFileRenamer.vala
 *
 * Renomeação segura de arquivos físicos de fonte em diretórios do usuário.
 */

namespace FontManager {

    public errordomain RenameError {
        EMPTY_NAME,
        INVALID_NAME,
        UNCHANGED,
        SOURCE_NOT_FOUND,
        NOT_NATIVE_FILE,
        SYMLINK_NOT_SUPPORTED,
        NOT_REGULAR_FILE,
        SYSTEM_OR_DISALLOWED_DIR,
        NOT_WRITABLE,
        TARGET_EXISTS,
        MOVE_FAILED
    }

    public class FontFileRenamer : Object {

        private string[] allowed_dirs;

        public FontFileRenamer (string[]? custom_allowed_dirs = null) {
            if (custom_allowed_dirs != null) {
                this.allowed_dirs = custom_allowed_dirs;
            } else {
                this.allowed_dirs = collect_default_user_font_dirs ();
            }
        }

        /**
         * Diretórios padrão controlados pelo usuário.
         * O chamador também pode injetar diretórios extras configurados pelo usuário
         * no Fontconfig, desde que residam sob o diretório HOME.
         */
        public static string[] collect_default_user_font_dirs () {
            string[] dirs = {};
            string home = Environment.get_home_dir ();
            string data_dir = Environment.get_user_data_dir ();

            dirs += Path.build_filename (data_dir, "fonts");
            dirs += Path.build_filename (home, ".fonts");

            return dirs;
        }

        /**
         * Separa nome-base e extensão, preservando extensões compostas de fontes bitmap.
         */
        public static void split_stem_and_extension (string filename,
                                                     out string stem,
                                                     out string extension) {
            string lower = filename.down ();
            string[] compound_exts = { ".pcf.gz", ".pcf.bz2", ".bdf.gz", ".bdf.bz2" };

            foreach (string cext in compound_exts) {
                if (lower.has_suffix (cext) && filename.length > cext.length) {
                    int cut = filename.length - cext.length;
                    stem = filename.substring (0, cut);
                    extension = filename.substring (cut);
                    return;
                }
            }

            int last_dot = filename.last_index_of_char ('.');
            if (last_dot <= 0 || last_dot == filename.length - 1) {
                stem = filename;
                extension = "";
            } else {
                stem = filename.substring (0, last_dot);
                extension = filename.substring (last_dot);
            }
        }

        /**
         * Valida o novo nome informado pelo usuário e garante preservação da extensão original.
         * O parâmetro raw_byte_length opcional permite detectar NUL embutido se vier de buffer bruto.
         */
        public static string build_target_filename (string original_basename,
                                                    string requested_name,
                                                    size_t? raw_byte_length = null) throws RenameError {
            if (raw_byte_length != null && raw_byte_length != requested_name.length) {
                throw new RenameError.INVALID_NAME (
                    _("File name cannot contain NUL bytes.")
                );
            }

            string trimmed = requested_name.strip ();
            if (trimmed.length == 0) {
                throw new RenameError.EMPTY_NAME (
                    _("File name cannot be empty.")
                );
            }

            if (trimmed == "." || trimmed == "..") {
                throw new RenameError.INVALID_NAME (
                    _("File name cannot be '.' or '..'.")
                );
            }

            if (trimmed.contains ("/") || trimmed.contains ("\\")) {
                throw new RenameError.INVALID_NAME (
                    _("File name cannot contain path separators ('/' or '\\').")
                );
            }

            unichar ch;
            int idx = 0;
            while (trimmed.get_next_char (ref idx, out ch)) {
                if (ch == 0 || ch < 0x20 || ch == 0x7f) {
                    throw new RenameError.INVALID_NAME (
                        _("File name contains invalid control characters.")
                    );
                }
            }

            string orig_stem;
            string orig_ext;
            split_stem_and_extension (original_basename, out orig_stem, out orig_ext);

            string new_stem = trimmed;
            if (orig_ext != "" && trimmed.down ().has_suffix (orig_ext.down ())) {
                new_stem = trimmed.substring (0, trimmed.length - orig_ext.length).strip ();
                if (new_stem.length == 0) {
                    throw new RenameError.EMPTY_NAME (
                        _("File name cannot be empty.")
                    );
                }
            }

            string candidate = new_stem + orig_ext;

            if (Path.get_basename (candidate) != candidate || candidate == "." || candidate == "..") {
                throw new RenameError.INVALID_NAME (
                    _("File name contains invalid path components.")
                );
            }

            if (candidate == original_basename) {
                throw new RenameError.UNCHANGED (
                    _("The new file name is identical to the current name.")
                );
            }

            return candidate;
        }

        private static string? canonicalize_existing_path (string path) {
            return Posix.realpath (path);
        }

        private static bool is_same_or_child_dir (string candidate_dir, string base_dir) {
            string norm_cand = candidate_dir;
            string norm_base = base_dir;

            while (norm_cand.length > 1 && norm_cand.has_suffix (Path.DIR_SEPARATOR_S)) {
                norm_cand = norm_cand.substring (0, norm_cand.length - 1);
            }
            while (norm_base.length > 1 && norm_base.has_suffix (Path.DIR_SEPARATOR_S)) {
                norm_base = norm_base.substring (0, norm_base.length - 1);
            }

            if (norm_cand == norm_base) {
                return true;
            }
            return norm_cand.has_prefix (norm_base + Path.DIR_SEPARATOR_S);
        }

        public bool is_in_allowed_directory (string canonical_parent_dir) {
            foreach (string dir in allowed_dirs) {
                string? canonical_allowed = canonicalize_existing_path (dir);
                if (canonical_allowed != null &&
                    is_same_or_child_dir (canonical_parent_dir, canonical_allowed)) {
                    return true;
                }
            }
            return false;
        }

        /**
         * Valida completamente se o arquivo de origem pode ser renomeado antes de abrir o diálogo.
         */
        public void validate_source_file (string source_path, out string canonical_parent) throws RenameError {
            var source_file = File.new_for_path (source_path);

            if (!source_file.is_native ()) {
                throw new RenameError.NOT_NATIVE_FILE (
                    _("Only local font files can be renamed.")
                );
            }

            FileInfo info;
            try {
                info = source_file.query_info (
                    FileAttribute.STANDARD_TYPE + "," + FileAttribute.ACCESS_CAN_WRITE,
                    FileQueryInfoFlags.NOFOLLOW_SYMLINKS
                );
            } catch (Error e) {
                throw new RenameError.SOURCE_NOT_FOUND (
                    _("The font file could not be accessed: %s").printf (e.message)
                );
            }

            var ftype = info.get_file_type ();
            if (ftype == FileType.SYMBOLIC_LINK) {
                throw new RenameError.SYMLINK_NOT_SUPPORTED (
                    _("Symbolic links cannot be renamed.")
                );
            }
            if (ftype != FileType.REGULAR) {
                throw new RenameError.NOT_REGULAR_FILE (
                    _("Only regular font files can be renamed.")
                );
            }

            string? parent_path = Path.get_dirname (source_path);
            if (parent_path == null) {
                throw new RenameError.SYSTEM_OR_DISALLOWED_DIR (
                    _("Could not determine the parent directory of the font file.")
                );
            }

            string? resolved_parent = canonicalize_existing_path (parent_path);
            if (resolved_parent == null || !is_in_allowed_directory (resolved_parent)) {
                throw new RenameError.SYSTEM_OR_DISALLOWED_DIR (
                    _("System fonts and fonts outside user directories cannot be renamed.")
                );
            }

            // Verifica permissão de escrita no arquivo e no diretório pai
            bool file_writable = info.get_attribute_boolean (FileAttribute.ACCESS_CAN_WRITE);
            if (!file_writable) {
                throw new RenameError.NOT_WRITABLE (
                    _("You do not have write permission for this font file.")
                );
            }

            var parent_file = File.new_for_path (resolved_parent);
            try {
                var parent_info = parent_file.query_info (
                    FileAttribute.ACCESS_CAN_WRITE,
                    FileQueryInfoFlags.NONE
                );
                if (!parent_info.get_attribute_boolean (FileAttribute.ACCESS_CAN_WRITE)) {
                    throw new RenameError.NOT_WRITABLE (
                        _("You do not have write permission for the containing folder.")
                    );
                }
            } catch (RenameError re) {
                throw re;
            } catch (Error e) {
                throw new RenameError.NOT_WRITABLE (
                    _("Could not verify folder permissions: %s").printf (e.message)
                );
            }

            canonical_parent = resolved_parent;
        }

        /**
         * Executa validação completa e renomeação segura sem sobrescrever arquivos existentes.
         * Retorna o novo caminho completo em caso de sucesso.
         */
        public string rename_file (string source_path, string requested_name) throws RenameError {
            string canonical_parent;
            validate_source_file (source_path, out canonical_parent);

            string original_basename = Path.get_basename (source_path);
            string target_name = build_target_filename (original_basename, requested_name);
            string target_path = Path.build_filename (canonical_parent, target_name);

            var source_file = File.new_for_path (Path.build_filename (canonical_parent, original_basename));
            var target_file = File.new_for_path (target_path);

            if (target_file.query_exists ()) {
                throw new RenameError.TARGET_EXISTS (
                    _("A file named “%s” already exists in this folder.").printf (target_name)
                );
            }

            try {
                // Sem FileCopyFlags.OVERWRITE para impedir sobrescrita em corrida (TOCTOU)
                source_file.move (
                    target_file,
                    FileCopyFlags.NONE | FileCopyFlags.NOFOLLOW_SYMLINKS,
                    null,
                    null
                );
            } catch (IOError.EXISTS e) {
                throw new RenameError.TARGET_EXISTS (
                    _("A file named “%s” already exists in this folder.").printf (target_name)
                );
            } catch (Error e) {
                throw new RenameError.MOVE_FAILED (
                    _("Failed to rename font file: %s").printf (e.message)
                );
            }

            return target_path;
        }
    }
}
