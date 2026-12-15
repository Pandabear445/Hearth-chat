#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <glib/gstdio.h>
#include <string.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  FlMethodChannel* window_channel;
};

// ------------------------------------------------------------------------------------------------ cindrly/window
// The app draws its own title bar (M4 spec §3.2); this channel is the whole interface: minimize, toggleMaximize,
// close, startDrag, systemTitleBar / setSystemTitleBar (Settings → Desktop, restart to apply), and `state` events
// (focused, maximized, fullscreen) sent back to Dart.

// The "Use the system title bar" choice: a flag file in the user's config directory, read before the window exists.
static gchar* system_title_bar_path() {
  return g_build_filename(g_get_user_config_dir(), APPLICATION_ID, "system-title-bar", nullptr);
}

static gboolean use_system_title_bar() {
  g_autofree gchar* path = system_title_bar_path();
  return g_file_test(path, G_FILE_TEST_EXISTS);
}

static void set_system_title_bar(gboolean on) {
  g_autofree gchar* path = system_title_bar_path();
  if (on) {
    g_autofree gchar* dir = g_path_get_dirname(path);
    g_mkdir_with_parents(dir, 0700);
    g_file_set_contents(path, "1", 1, nullptr);
  } else {
    g_remove(path);
  }
}

static void send_window_state(MyApplication* self) {
  if (self->window == nullptr || self->window_channel == nullptr) return;
  GdkWindow* gdk = gtk_widget_get_window(GTK_WIDGET(self->window));
  GdkWindowState st = gdk != nullptr ? gdk_window_get_state(gdk) : (GdkWindowState)0;
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "focused", fl_value_new_bool(gtk_window_is_active(self->window)));
  fl_value_set_string_take(args, "maximized", fl_value_new_bool((st & GDK_WINDOW_STATE_MAXIMIZED) != 0));
  fl_value_set_string_take(args, "fullscreen", fl_value_new_bool((st & GDK_WINDOW_STATE_FULLSCREEN) != 0));
  fl_method_channel_invoke_method(self->window_channel, "state", args, nullptr, nullptr, nullptr);
}

static gboolean on_window_state(GtkWidget*, GdkEvent*, gpointer user_data) {
  send_window_state(MY_APPLICATION(user_data));
  return FALSE;
}

static void on_active_changed(GObject*, GParamSpec*, gpointer user_data) {
  send_window_state(MY_APPLICATION(user_data));
}

static void start_drag(GtkWindow* window) {
  GdkWindow* gdk = gtk_widget_get_window(GTK_WIDGET(window));
  if (gdk == nullptr) return;
  GdkSeat* seat = gdk_display_get_default_seat(gdk_window_get_display(gdk));
  GdkDevice* pointer = gdk_seat_get_pointer(seat);
  gint x = 0, y = 0;
  gdk_device_get_position(pointer, nullptr, &x, &y);
  gtk_window_begin_move_drag(window, GDK_BUTTON_PRIMARY, x, y, GDK_CURRENT_TIME);
}

static void window_method_call(FlMethodChannel* channel, FlMethodCall* call, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(call);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(method, "minimize") == 0) {
    gtk_window_iconify(self->window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "toggleMaximize") == 0) {
    if (gtk_window_is_maximized(self->window)) {
      gtk_window_unmaximize(self->window);
    } else {
      gtk_window_maximize(self->window);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "close") == 0) {
    gtk_window_close(self->window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "startDrag") == 0) {
    start_drag(self->window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "systemTitleBar") == 0) {
    g_autoptr(FlValue) on = fl_value_new_bool(use_system_title_bar());
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(on));
  } else if (strcmp(method, "setSystemTitleBar") == 0) {
    FlValue* args = fl_method_call_get_args(call);
    set_system_title_bar(args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL && fl_value_get_bool(args));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 720);

  // The app draws its own title bar unless the person chose the system's (tiling window managers).
  gtk_window_set_decorated(window, use_system_title_bar());
  // The Electron app's minimum (M4 spec §3.2).
  GdkGeometry hints;
  hints.min_width = 900;
  hints.min_height = 580;
  gtk_window_set_geometry_hints(window, nullptr, &hints, GDK_HINT_MIN_SIZE);
  gtk_window_set_title(window, "Cindrly");
  self->window = window;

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

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  FlEngine* engine = fl_view_get_engine(view);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(fl_engine_get_binary_messenger(engine), "cindrly/window",
                                               FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->window_channel, window_method_call, self, nullptr);
  g_signal_connect(window, "window-state-event", G_CALLBACK(on_window_state), self);
  g_signal_connect(window, "notify::is-active", G_CALLBACK(on_active_changed), self);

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
  g_clear_object(&self->window_channel);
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

static void my_application_init(MyApplication* self) {
  self->window = nullptr;
  self->window_channel = nullptr;
}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
