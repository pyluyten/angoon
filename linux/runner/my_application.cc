#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <fcntl.h>
#include <glib/gstdio.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Give the desktop portal a read-only descriptor for an independent copy.
// Keep the copy available while the chooser and the receiving app start.
static void remove_copy(gpointer data) {
  auto* path = static_cast<gchar*>(data);
  g_autofree gchar* dir = g_path_get_dirname(path);
  g_remove(path);
  g_rmdir(dir);
  g_free(path);
}

static void clipboard_image(GtkClipboard*, GdkPixbuf* image, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  if (!image) {
    fl_method_call_respond_success(call, nullptr, nullptr);
    return;
  }
  g_autofree gchar* bytes = nullptr;
  gsize size = 0;
  if (static_cast<gint64>(gdk_pixbuf_get_width(image)) *
          gdk_pixbuf_get_height(image) > 24000000 ||
      !gdk_pixbuf_save_to_buffer(image, &bytes, &size, "png", nullptr,
                                 "compression", "2", nullptr) ||
      size > 32 * 1024 * 1024) {
    fl_method_call_respond_error(call, "clipboard", "Cannot read image", nullptr, nullptr);
    return;
  }
  g_autoptr(FlValue) result = fl_value_new_uint8_list(
      reinterpret_cast<const guint8*>(bytes), size);
  fl_method_call_respond_success(call, result, nullptr);
}

static void share_note(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  if (g_strcmp0(fl_method_call_get_name(call), "clipboardImage") == 0) {
    gtk_clipboard_request_image(gtk_clipboard_get(GDK_SELECTION_CLIPBOARD),
                                clipboard_image, g_object_ref(call));
    return;
  }
  if (g_strcmp0(fl_method_call_get_name(call), "share") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  auto* bus = g_application_get_dbus_connection(G_APPLICATION(data));
  auto* args = fl_method_call_get_args(call);
  auto* name = fl_value_get_string(fl_value_lookup_string(args, "filename"));
  auto* text = fl_value_get_string(fl_value_lookup_string(args, "markdown"));
  // The host portal cannot resolve files in Flatpak's private /tmp.
  g_autofree gchar* dir = g_build_filename(g_get_user_cache_dir(),
                                           "angoon-XXXXXX", nullptr);
  if (!bus || !name[0] || !strcmp(name, ".") || !strcmp(name, "..") ||
      strchr(name, '/') || g_mkdir_with_parents(g_get_user_cache_dir(), 0700) ||
      !g_mkdtemp(dir)) {
    fl_method_call_respond_error(call, "copy", "Cannot share note", nullptr, nullptr);
    return;
  }
  g_autofree gchar* path = g_build_filename(dir, name, nullptr);
  if (!g_file_set_contents(path, text, -1, nullptr)) {
    g_rmdir(dir);
    fl_method_call_respond_error(call, "copy", "Cannot share note", nullptr, nullptr);
    return;
  }
  int fd = g_open(path, O_RDONLY | O_CLOEXEC, 0);
  if (fd < 0) {
    remove_copy(g_steal_pointer(&path));
    fl_method_call_respond_error(call, "open", "Cannot open copy", nullptr, nullptr);
    return;
  }
  g_autoptr(GUnixFDList) files = g_unix_fd_list_new_from_array(&fd, 1);
  GVariantBuilder options;
  g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
  g_variant_builder_add(&options, "{sv}", "ask", g_variant_new_boolean(TRUE));
  g_dbus_connection_call_with_unix_fd_list(
      bus, "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
      "org.freedesktop.portal.OpenURI", "OpenFile",
      g_variant_new("(sha{sv})", "", 0, &options), G_VARIANT_TYPE("(o)"),
      G_DBUS_CALL_FLAGS_NONE, -1, files, nullptr,
      [](GObject* object, GAsyncResult* result, gpointer payload) {
        auto* pending = FL_METHOD_CALL(payload);
        g_autoptr(GError) error = nullptr;
        g_autoptr(GVariant) reply = g_dbus_connection_call_with_unix_fd_list_finish(
            G_DBUS_CONNECTION(object), nullptr, result, &error);
        if (error) {
          fl_method_call_respond_error(pending, "portal", error->message, nullptr, nullptr);
        } else {
          fl_method_call_respond_success(pending, nullptr, nullptr);
        }
        g_object_unref(pending);
      }, g_object_ref(call));
  // Remove on normal shutdown, or after an hour in long-running sessions.
  auto* app = G_APPLICATION(data);
  g_signal_connect_swapped(app, "shutdown", G_CALLBACK(+[](gpointer file) {
    g_source_remove_by_user_data(file);
  }), path);
  g_timeout_add_seconds_full(G_PRIORITY_DEFAULT, 3600, [](gpointer file) {
    g_signal_handlers_disconnect_by_data(g_application_get_default(), file);
    return G_SOURCE_REMOVE;
  }, g_steal_pointer(&path), remove_copy);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  // Resolve the icon from the relocatable bundle, regardless of the cwd.
  g_autofree gchar* executable = g_file_read_link("/proc/self/exe", nullptr);
  if (executable != nullptr) {
    g_autofree gchar* bundle = g_path_get_dirname(executable);
    g_autofree gchar* icon = g_build_filename(
        bundle, "data", "flutter_assets", "assets", "branding", "angoon.png",
        nullptr);
    // Keep the X11 window property below the maximum request size.
    g_autoptr(GError) icon_error = nullptr;
    g_autoptr(GdkPixbuf) pixbuf = gdk_pixbuf_new_from_file_at_scale(
        icon, 128, 128, TRUE, &icon_error);
    if (pixbuf != nullptr) {
      gtk_window_set_icon(window, pixbuf);
    } else {
      g_warning("Cannot load Angoon icon: %s", icon_error->message);
    }
  }
  gtk_window_set_default_size(window, 1160, 760);
  gtk_widget_set_size_request(GTK_WIDGET(window), 340, 360);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, g_getenv("FLATPAK_ID") ? "Angoon" : "Angoon · Lab");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Map the parent before Flutter submits frames to its Wayland subsurface.
  // Waiting for the first frame can stall EGL during the initial resize.
  gtk_widget_show(GTK_WIDGET(window));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "angoon/linux", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, share_note, application, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  const gchar* id = g_getenv("FLATPAK_ID");
  if (!id) id = APPLICATION_ID;
  g_set_prgname(id);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", id, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
