// All GTK and PipeWire callbacks run on the same main context. No audio data
// ever crosses this bridge. Blood reads a consistent registry between events.
#include <gtk/gtk.h>
#include <glib-unix.h>
#include <pipewire/pipewire.h>
#include <math.h>
#include <stdio.h>

static GtkWidget *area;
static cairo_surface_t *surface;
static cairo_t *cr;
static PangoLayout *layout;
static PangoFontDescription *font;
static int width, height;
static double px, py;
static bool closing, dirty, lost, online, changed;
static char problem[512];
static guint clear_id, watch_id;
static GQueue events = G_QUEUE_INIT;
typedef struct { uint32_t type; double x, y, delta; } Input;
static Input current;

static void push(unsigned type, double delta) {
    Input *e = g_queue_peek_tail(&events);
    if (!e || type != 3 || e->type != 3) {
        e = g_new(Input, 1);
        g_queue_push_tail(&events, e);
    }
    *e = (Input){type, px, py, delta};
}
static gboolean dismiss(void *unused) {
    (void)unused;
    problem[0] = 0; clear_id = 0; dirty = true; return G_SOURCE_REMOVE;
}
static void warn_user(const char *s) {
    g_strlcpy(problem, s, sizeof problem);
    dirty = true;
    if (clear_id) g_source_remove(clear_id);
    clear_id = g_timeout_add(5000, dismiss, NULL);
}

// The server can recycle object IDs. Use a fresh handle for every registry
// announcement, including after reconnection, for GUI state and edit requests.
typedef struct {
    uint32_t id, kind, a, b, handle;
    char name[512], detail[160];
} Object;
static GPtrArray *objects;
static uint32_t next_handle;
static struct pw_loop *loop;
static struct pw_context *context;
static struct pw_core *core;
static struct pw_registry *registry;
static struct spa_hook reg_listener, core_listener;
static int initial_sync, edit_sync;
static struct pw_proxy *created;
static bool editing;

static const char *prop(const struct spa_dict *p, const char *key) {
    return p ? spa_dict_lookup(p, key) : NULL;
}
static void global(void *data, uint32_t id, uint32_t permissions,
                   const char *type, uint32_t version, const struct spa_dict *p) {
    (void)data; (void)permissions; (void)version;
    Object obj = {.id = id};
    const char *name = NULL, *detail = NULL;
    if (!strcmp(type, PW_TYPE_INTERFACE_Node)) {
        obj.kind = 1;
        name = prop(p, PW_KEY_NODE_DESCRIPTION) ?: prop(p, PW_KEY_NODE_NICK)
            ?: prop(p, PW_KEY_APP_NAME) ?: prop(p, PW_KEY_NODE_NAME);
        detail = prop(p, PW_KEY_MEDIA_CLASS);
    } else if (!strcmp(type, PW_TYPE_INTERFACE_Port)) {
        const char *node = prop(p, PW_KEY_NODE_ID), *dir = prop(p, PW_KEY_PORT_DIRECTION);
        if (!node || !dir) return;
        obj.kind = !strcmp(dir, "out") ? 3 : 2;
        obj.a = strtoul(node, NULL, 10);
        name = prop(p, PW_KEY_PORT_NAME) ?: prop(p, PW_KEY_PORT_ALIAS);
        detail = prop(p, PW_KEY_FORMAT_DSP);
    } else if (!strcmp(type, PW_TYPE_INTERFACE_Link)) {
        const char *out = prop(p, PW_KEY_LINK_OUTPUT_PORT), *in = prop(p, PW_KEY_LINK_INPUT_PORT);
        if (!out || !in) return;
        obj.kind = 4;
        obj.a = strtoul(out, NULL, 10); obj.b = strtoul(in, NULL, 10);
    } else return;
    obj.handle = ++next_handle;
    g_strlcpy(obj.name, name ?: "Unnamed", sizeof obj.name);
    g_strlcpy(obj.detail, detail ?: "", sizeof obj.detail);
    g_ptr_array_add(objects, g_memdup2(&obj, sizeof obj));
    if (online) changed = true;
}
static Object *at(guint i) { return g_ptr_array_index(objects, i); }
static void removed(void *data, uint32_t id) {
    (void)data;
    for (guint i = 0; i < objects->len; ++i)
        if (at(i)->id == id) { g_ptr_array_remove_index(objects, i); changed = true; break; }
}
static const struct pw_registry_events reg_events = {
    PW_VERSION_REGISTRY_EVENTS, .global = global, .global_remove = removed
};
static void done(void *data, uint32_t id, int seq) {
    (void)data;
    if (id != PW_ID_CORE) return;
    if (seq == initial_sync) { online = true; changed = true; }
    if (editing && seq == edit_sync) {
        if (created) pw_proxy_destroy(created);
        created = NULL; editing = false;
    }
}
static void error(void *data, uint32_t id, int seq, int res, const char *message) {
    (void)data; (void)seq;
    if (res == -EPIPE || res == -ECONNRESET || (id == PW_ID_CORE && !online)) lost = true;
    else warn_user(message ?: "PipeWire rejected this operation");
}
static const struct pw_core_events core_events = {
    PW_VERSION_CORE_EVENTS, .done = done, .error = error
};
static gboolean read_pw(int fd, GIOCondition condition, void *data) {
    (void)fd; (void)data;
    if ((condition & (G_IO_ERR | G_IO_HUP)) || pw_loop_iterate(loop, 0) < 0) lost = true;
    if (lost) { watch_id = 0; return G_SOURCE_REMOVE; }
    return G_SOURCE_CONTINUE;
}
static void disconnect_pw(void) {
    if (watch_id) g_source_remove(watch_id);
    if (created) pw_proxy_destroy(created);
    if (registry) pw_proxy_destroy((struct pw_proxy *)registry);
    if (core) pw_core_disconnect(core);
    if (context) pw_context_destroy(context);
    if (loop) { pw_loop_leave(loop); pw_loop_destroy(loop); }
    g_ptr_array_set_size(objects, 0);
    loop = NULL; context = NULL; core = NULL; registry = NULL; created = NULL;
    watch_id = 0; online = editing = lost = false; changed = true;
}
static gboolean connect_pw(void *unused) {
    (void)unused;
    loop = pw_loop_new(NULL);
    if (loop) {
        pw_loop_enter(loop);
        context = pw_context_new(loop, NULL, 0);
    }
    if (context) core = pw_context_connect(context, pw_properties_new(PW_KEY_APP_NAME, "Rubrum", NULL), 0);
    if (core) registry = pw_core_get_registry(core, PW_VERSION_REGISTRY, 0);
    if (!registry) { disconnect_pw(); return G_SOURCE_CONTINUE; }
    pw_core_add_listener(core, &core_listener, &core_events, NULL);
    pw_registry_add_listener(registry, &reg_listener, &reg_events, NULL);
    initial_sync = pw_core_sync(core, PW_ID_CORE, 0);
    watch_id = g_unix_fd_add(pw_loop_get_fd(loop), G_IO_IN | G_IO_HUP | G_IO_ERR, read_pw, NULL);
    return G_SOURCE_REMOVE;
}
uint32_t rubrum_count(void) { return online ? objects->len : 0; }
uint32_t rubrum_online(void) { return online; }
uint32_t rubrum_prop(uint32_t i, uint32_t key) {
    if (i >= objects->len) return 0;
    Object *o = at(i);
    switch (key) { case 0: return o->kind; case 1: return o->id; case 2: return o->a;
        case 3: return o->b; default: return o->handle; }
}
uint64_t rubrum_string(uint32_t i, uint32_t key, uint8_t *buf, size_t len) {
    const char *s = key == 2 ? problem : i >= objects->len ? "" : key ? at(i)->detail : at(i)->name;
    size_t n = MIN(strlen(s), len);
    const char *end;
    g_utf8_validate(s, n, &end);
    memcpy(buf, s, end-s); return end-s;
}
static Object *lookup(uint32_t handle, unsigned kind) {
    for (guint i=0; i < objects->len; i++)
        if (at(i)->handle == handle && at(i)->kind == kind) return at(i);
    return NULL;
}
void rubrum_edit(uint32_t output, uint32_t input, uint32_t link) {
    if (!online || !registry || lost) return;
    if (editing) { warn_user("Waiting for PipeWire. Try again."); return; }
    if (link) {
        Object *o = lookup(link, 4);
        if (!o || pw_registry_destroy(registry, o->id) < 0) { warn_user("Cannot disconnect link"); return; }
    } else {
        Object *a = lookup(output, 3), *b = lookup(input, 2);
        if (!a || !b) { warn_user("Port is no longer available"); return; }
        struct pw_properties *p = pw_properties_new(PW_KEY_OBJECT_LINGER, "true", NULL);
        pw_properties_setf(p, PW_KEY_LINK_OUTPUT_NODE, "%u", a->a);
        pw_properties_setf(p, PW_KEY_LINK_OUTPUT_PORT, "%u", a->id);
        pw_properties_setf(p, PW_KEY_LINK_INPUT_NODE, "%u", b->a);
        pw_properties_setf(p, PW_KEY_LINK_INPUT_PORT, "%u", b->id);
        created = pw_core_create_object(core, "link-factory", PW_TYPE_INTERFACE_Link,
                                        PW_VERSION_LINK, &p->dict, 0);
        pw_properties_free(p);
        if (!created) { warn_user("Cannot create link"); return; }
    }
    editing = true; edit_sync = pw_core_sync(core, PW_ID_CORE, 0);
}

// GTK event adapter. The drawing commands below target a HiDPI backing
// surface so GTK can repaint damage independently of the Blood event loop.
static gboolean close_window(GtkWindow *w, gpointer data) {
    (void)w; (void)data; closing = true; return TRUE;
}
static void resize(GtkDrawingArea *a, int w, int h, gpointer data) {
    (void)a; (void)data; width = w; height = h; push(1, 0);
}
static void paint(GtkDrawingArea *a, cairo_t *c, int w, int h, gpointer data) {
    (void)a; (void)w; (void)h; (void)data;
    if (surface) { cairo_set_source_surface(c, surface, 0, 0); cairo_paint(c); }
}
static void motion(GtkEventControllerMotion *m, double x, double y, void *data) {
    (void)m; (void)data; px = x; py = y; push(3,0);
}
static void click(GtkGestureClick *g, int count, double x, double y, void *data) {
    (void)count; px = x; py = y;
    push(GPOINTER_TO_UINT(data), gtk_gesture_single_get_current_button(GTK_GESTURE_SINGLE(g)));
}
static gboolean scroll(GtkEventControllerScroll *c, double dx, double dy, void *data) {
    (void)c; (void)data; (void)dx; push(6,dy); return TRUE;
}
static gboolean key(GtkEventControllerKey *c, guint k, guint code, GdkModifierType mods, void *data) {
    (void)c; (void)code; (void)data;
    if ((mods & GDK_CONTROL_MASK) && gdk_keyval_to_lower(k) == GDK_KEY_q) { closing = true; return TRUE; }
    switch (gdk_keyval_to_lower(k)) {
        case GDK_KEY_Escape: push(7,0); break;
        case GDK_KEY_Delete: case GDK_KEY_BackSpace: push(8,0); break;
        case GDK_KEY_f: case GDK_KEY_0: push(9,0); break;
        case GDK_KEY_a: push(10,0); break;
        case GDK_KEY_plus: case GDK_KEY_equal: push(11,0); break;
        case GDK_KEY_minus: push(12,0); break;
        default: return FALSE;
    }
    return TRUE;
}
uint32_t rubrum_open(void) {
    g_set_prgname("rubrum"); g_set_application_name("Rubrum");
    if (!gtk_init_check()) { fputs("Rubrum needs a Wayland or X11 display.\n",stderr); return 0; }
#if GTK_CHECK_VERSION(4,20,0)
    g_object_set(gtk_settings_get_default(), "gtk-interface-color-scheme", GTK_INTERFACE_COLOR_SCHEME_DARK, NULL);
#else
    g_object_set(gtk_settings_get_default(), "gtk-application-prefer-dark-theme", TRUE, NULL);
#endif
    GtkWidget *win = gtk_window_new();
    gtk_window_set_title(GTK_WINDOW(win), "Rubrum — PipeWire Patchbay");
    gtk_window_set_default_size(GTK_WINDOW(win), 1220, 800);
    area = gtk_drawing_area_new();
    gtk_widget_set_size_request(area, 760, 420);
    gtk_window_set_child(GTK_WINDOW(win), area);
    gtk_drawing_area_set_draw_func(GTK_DRAWING_AREA(area), paint, NULL, NULL);
    g_signal_connect(area,"resize",G_CALLBACK(resize),NULL);
    g_signal_connect(win,"close-request",G_CALLBACK(close_window),NULL);
    GtkEventController *m = gtk_event_controller_motion_new();
    g_signal_connect(m,"motion",G_CALLBACK(motion),NULL);
    gtk_widget_add_controller(area,m);
    GtkGesture *g = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(g),0);
    g_signal_connect(g,"pressed",G_CALLBACK(click),GUINT_TO_POINTER(4));
    g_signal_connect(g,"released",G_CALLBACK(click),GUINT_TO_POINTER(5));
    gtk_widget_add_controller(area,GTK_EVENT_CONTROLLER(g));
    GtkEventController *s = gtk_event_controller_scroll_new(GTK_EVENT_CONTROLLER_SCROLL_VERTICAL);
    g_signal_connect(s,"scroll",G_CALLBACK(scroll),NULL);
    gtk_widget_add_controller(area,s);
    GtkEventController *keys = gtk_event_controller_key_new();
    g_signal_connect(keys,"key-pressed",G_CALLBACK(key),NULL);
    gtk_widget_add_controller(win,keys);
    font = pango_font_description_from_string("Inter,Adwaita Sans,Cantarell,Sans");
    pw_init(NULL,NULL);
    objects = g_ptr_array_new_with_free_func(g_free);
    if (connect_pw(NULL)) g_timeout_add_seconds(2,connect_pw,NULL);
    gtk_window_present(GTK_WINDOW(win));
    return 1;
}
uint32_t rubrum_next(void) {
    for (;;) {
        if (closing) { disconnect_pw(); pw_deinit(); return 0; }
        if (lost) { disconnect_pw(); g_timeout_add_seconds(2, connect_pw, NULL); }
        if (changed) { changed = false; return 2; }
        if (!g_queue_is_empty(&events)) {
            Input *e = g_queue_pop_head(&events);
            current = *e; g_free(e); return current.type;
        }
        if (dirty) { dirty = false; return 13; }
        g_main_context_iteration(NULL, TRUE);
    }
}
double rubrum_input(uint32_t k) {
    switch (k) {case 0:return width; case 1:return height; case 2:return current.x;
        case 3:return current.y; default:return current.delta;}
}
void rubrum_cursor(uint32_t k) {
    static const char *const cursors[] = {"default","pointer","grab","grabbing","crosshair"};
    gtk_widget_set_cursor_from_name(area,cursors[MIN(k,4)]);
}
void rubrum_begin(void) {
    int scale = gtk_widget_get_scale_factor(area);
    if (surface && (cairo_image_surface_get_width(surface) != width*scale ||
                    cairo_image_surface_get_height(surface) != height*scale)) {
        cairo_surface_destroy(surface); surface = NULL;
    }
    if (!surface) {
        surface = cairo_image_surface_create(CAIRO_FORMAT_RGB24,width*scale,height*scale);
        cairo_surface_set_device_scale(surface,scale,scale);
    }
    cr = cairo_create(surface);
    cairo_set_line_cap(cr,CAIRO_LINE_CAP_ROUND);
    layout = pango_cairo_create_layout(cr);
    pango_layout_set_single_paragraph_mode(layout,TRUE);
    pango_layout_set_ellipsize(layout,PANGO_ELLIPSIZE_END);
}
void rubrum_end(void) {
    g_object_unref(layout); cairo_destroy(cr); gtk_widget_queue_draw(area);
}
void rubrum_transform(double x, double y, double z) {
    cairo_identity_matrix(cr); cairo_translate(cr,x,y); cairo_scale(cr,z,z);
}
static void color(uint32_t c) {
    cairo_set_source_rgb(cr, (c>>16 & 255)/255., (c>>8 & 255)/255., (c & 255)/255.);
}
void rubrum_rect(double x,double y,double w,double h,double r,uint32_t c) {
    color(c);
    if (r <= 0) cairo_rectangle(cr,x,y,w,h);
    else {
        r = MIN(r, MIN(w,h)/2);
        cairo_new_sub_path(cr);
        cairo_arc(cr,x+w-r,y+r,r,-G_PI_2,0);
        cairo_arc(cr,x+w-r,y+h-r,r,0,G_PI_2);
        cairo_arc(cr,x+r,y+h-r,r,G_PI_2,G_PI);
        cairo_arc(cr,x+r,y+r,r,G_PI,3*G_PI_2);
        cairo_close_path(cr);
    }
    cairo_fill(cr);
}
void rubrum_line(double x,double y,double a,double b,double weight,uint32_t c) {
    color(c); cairo_set_line_width(cr,weight);
    cairo_move_to(cr,x,y); cairo_line_to(cr,a,b); cairo_stroke(cr);
}
void rubrum_wire(double x,double y,double a,double b,double bend,double weight,uint32_t c) {
    color(c); cairo_set_line_width(cr,weight);
    cairo_move_to(cr,x,y); cairo_curve_to(cr,x+bend,y,a-bend,b,a,b); cairo_stroke(cr);
}
void rubrum_text(double x,double center,double w,double size,uint32_t weight,uint32_t c,
             const uint8_t *s,size_t n) {
    if (!n || w <= 0) return;
    color(c);
    pango_font_description_set_absolute_size(font,size*PANGO_SCALE);
    pango_font_description_set_weight(font,weight);
    pango_layout_set_font_description(layout,font);
    pango_layout_set_width(layout, (int)(w*PANGO_SCALE));
    pango_layout_set_text(layout,(const char *)s,n);
    int h; pango_layout_get_pixel_size(layout,NULL,&h);
    cairo_move_to(cr,x,center-h*.5); pango_cairo_show_layout(cr,layout);
}
void rubrum_grid(double x,double y,double gap,uint32_t c) {
    color(c);
    for(double u=fmod(x,gap);u<width;u+=gap)
        for(double v=fmod(y,gap);v<height;v+=gap)
            cairo_rectangle(cr,round(u),round(v),1.6,1.6);
    cairo_fill(cr);
}
