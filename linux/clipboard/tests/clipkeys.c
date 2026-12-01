// clipkeys: fake touch / keys into a headless TEST KWin (KWIN_WAYLAND_NO_PERMISSION_CHECKS=1), from stdin.
//   t X Y      tap (down, 60 ms, up)       kd KEY / ku KEY   key down / up (evdev)   k KEY  press + release
//   s MS       sleep
#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <wayland-client.h>
#include "fake-input.h"

static struct org_kde_kwin_fake_input *fi;
static void reg_global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t ver)
{
    (void)d;
    if (!strcmp(iface, org_kde_kwin_fake_input_interface.name))
        fi = wl_registry_bind(r, name, &org_kde_kwin_fake_input_interface, ver < 4 ? ver : 4);
}
static void reg_remove(void *d, struct wl_registry *r, uint32_t n) { (void)d; (void)r; (void)n; }
static const struct wl_registry_listener reg_l = { reg_global, reg_remove };
static void msleep(long ms) { struct timespec t = { ms / 1000, (ms % 1000) * 1000000L }; nanosleep(&t, NULL); }

int main(void)
{
    struct wl_display *dpy = wl_display_connect(NULL);
    if (!dpy) { fprintf(stderr, "clipkeys: no wayland display\n"); return 1; }
    struct wl_registry *reg = wl_display_get_registry(dpy);
    wl_registry_add_listener(reg, &reg_l, NULL);
    wl_display_roundtrip(dpy);
    if (!fi) { fprintf(stderr, "clipkeys: no fake input\n"); return 1; }
    org_kde_kwin_fake_input_authenticate(fi, "clipkeys", "y700 clipboard test");
    wl_display_roundtrip(dpy);
    char line[128];
    while (fgets(line, sizeof line, stdin)) {
        double x, y; unsigned key; long ms;
        if (sscanf(line, "t %lf %lf", &x, &y) == 2) {
            org_kde_kwin_fake_input_touch_down(fi, 0, wl_fixed_from_double(x), wl_fixed_from_double(y));
            org_kde_kwin_fake_input_touch_frame(fi);
            wl_display_flush(dpy); msleep(60);
            org_kde_kwin_fake_input_touch_up(fi, 0);
            org_kde_kwin_fake_input_touch_frame(fi);
        } else if (sscanf(line, "kd %u", &key) == 1) {
            org_kde_kwin_fake_input_keyboard_key(fi, key, 1);
        } else if (sscanf(line, "ku %u", &key) == 1) {
            org_kde_kwin_fake_input_keyboard_key(fi, key, 0);
        } else if (sscanf(line, "k %u", &key) == 1) {
            org_kde_kwin_fake_input_keyboard_key(fi, key, 1);
            wl_display_flush(dpy); msleep(30);
            org_kde_kwin_fake_input_keyboard_key(fi, key, 0);
        } else if (sscanf(line, "s %ld", &ms) == 1) {
            wl_display_flush(dpy); msleep(ms);
        }
        wl_display_flush(dpy); msleep(30);
    }
    wl_display_roundtrip(dpy);
    wl_display_disconnect(dpy);
    return 0;
}
