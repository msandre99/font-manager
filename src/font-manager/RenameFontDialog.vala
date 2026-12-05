/* RenameFontDialog.vala */

namespace FontManager {

    public class RenameFontDialog : Gtk.Window {

        public signal void file_renamed (string old_path, string new_path);

        private string source_path;
        private string original_basename;
        private string original_extension;
        private FontFileRenamer renamer;

        private Gtk.Entry name_entry;
        private Gtk.Label error_label;
        private Gtk.Button rename_button;

        public RenameFontDialog (Gtk.Window? parent,
                                 string source_path,
                                 int shared_face_count,
                                 FontFileRenamer renamer) {
            Object (
                transient_for: parent,
                modal: true,
                resizable: false,
                title: _("Rename Font File")
            );

            this.source_path = source_path;
            this.renamer = renamer;
            this.original_basename = Path.get_basename (source_path);

            string stem;
            FontFileRenamer.split_stem_and_extension (
                original_basename,
                out stem,
                out original_extension
            );

            build_ui (stem, shared_face_count);
        }

        private void build_ui (string initial_stem, int shared_face_count) {
            var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            root.margin_top = 18;
            root.margin_bottom = 18;
            root.margin_start = 18;
            root.margin_end = 18;
            root.set_size_request (420, -1);

            var current_label = new Gtk.Label (
                _("Current file: %s").printf (original_basename)
            );
            current_label.xalign = 0.0f;
            current_label.add_css_class ("dim-label");
            current_label.ellipsize = Pango.EllipsizeMode.MIDDLE;
            root.append (current_label);

            if (shared_face_count > 1) {
                var warning_label = new Gtk.Label (
                    ngettext (
                        "This file contains %d font face. Renaming it updates all faces in the file.",
                        "This file contains %d font faces. Renaming it updates all faces in the file.",
                        shared_face_count
                    ).printf (shared_face_count)
                );
                warning_label.xalign = 0.0f;
                warning_label.wrap = true;
                warning_label.add_css_class ("warning");
                root.append (warning_label);
            }

            var input_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            name_entry = new Gtk.Entry ();
            name_entry.text = initial_stem;
            name_entry.hexpand = true;
            name_entry.activates_default = true;
            input_row.append (name_entry);

            if (original_extension != "") {
                var ext_label = new Gtk.Label (original_extension);
                ext_label.add_css_class ("dim-label");
                input_row.append (ext_label);
            }
            root.append (input_row);

            error_label = new Gtk.Label ("");
            error_label.xalign = 0.0f;
            error_label.wrap = true;
            error_label.visible = false;
            error_label.add_css_class ("error");
            root.append (error_label);

            var button_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            button_box.halign = Gtk.Align.END;
            button_box.margin_top = 6;

            var cancel_button = new Gtk.Button.with_mnemonic (_("_Cancel"));
            cancel_button.clicked.connect (() => {
                this.close ();
            });

            rename_button = new Gtk.Button.with_mnemonic (_("_Rename"));
            rename_button.add_css_class ("suggested-action");
            rename_button.clicked.connect (on_rename_clicked);

            button_box.append (cancel_button);
            button_box.append (rename_button);
            root.append (button_box);

            this.set_child (root);
            this.set_default_widget (rename_button);

            name_entry.changed.connect (validate_live);
            validate_live ();
        }

        private void validate_live () {
            try {
                FontFileRenamer.build_target_filename (original_basename, name_entry.text);
                error_label.visible = false;
                rename_button.sensitive = true;
            } catch (RenameError.UNCHANGED e) {
                error_label.visible = false;
                rename_button.sensitive = false;
            } catch (RenameError e) {
                error_label.label = e.message;
                error_label.visible = true;
                rename_button.sensitive = false;
            }
        }

        private void on_rename_clicked () {
            try {
                string new_path = renamer.rename_file (source_path, name_entry.text);
                file_renamed (source_path, new_path);
                this.close ();
            } catch (RenameError e) {
                error_label.label = e.message;
                error_label.visible = true;
            }
        }
    }
}
