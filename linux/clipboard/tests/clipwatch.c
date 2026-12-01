// clipwatch SECONDS: print when the session's clipboard / primary selection changes and the mime types offered.
// Never reads the data (no receive request). ext-data-control-v1; no surface, nothing on screen.
#define _POSIX_C_SOURCE 200809L
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <wayland-client.h>
#include "ext-data-control-v1.h"

static struct ext_data_control_manager_v1 *mgr;
static struct wl_seat *seat;
static char types[2048];

static void stamp(void) { struct timespec t; clock_gettime(CLOCK_REALTIME, &t); struct tm tm; localtime_r(&t.tv_sec, &tm);
    printf("%02d:%02d:%02d.%03ld ", tm.tm_hour, tm.tm_min, tm.tm_sec, t.tv_nsec / 1000000); }
static void offer_mime(void *d, struct ext_data_control_offer_v1 *o, const char *mime)
{ (void)d; (void)o; if (strlen(types) + strlen(mime) + 3 < sizeof types) { strcat(types, mime); strcat(types, " | "); } }
static const struct ext_data_control_offer_v1_listener offer_l = { offer_mime };
static void dev_offer(void *d, struct ext_data_control_device_v1 *dev, struct ext_data_control_offer_v1 *o)
{ (void)d; (void)dev; types[0] = 0; ext_data_control_offer_v1_add_listener(o, &offer_l, NULL); }
static void dev_sel(void *d, struct ext_data_control_device_v1 *dev, struct ext_data_control_offer_v1 *o)
{ (void)d; (void)dev; stamp(); printf("clipboard: %s\n", o ? types : "(empty)"); fflush(stdout); if (o) ext_data_control_offer_v1_destroy(o); }
static void dev_fin(void *d, struct ext_data_control_device_v1 *dev) { (void)d; (void)dev; printf("finished\n"); exit(0); }
static void dev_psel(void *d, struct ext_data_control_device_v1 *dev, struct ext_data_control_offer_v1 *o)
{ (void)d; (void)dev; stamp(); printf("primary: %s\n", o ? types : "(empty)"); fflush(stdout); if (o) ext_data_control_offer_v1_destroy(o); }
static const struct ext_data_control_device_v1_listener dev_l = { dev_offer, dev_sel, dev_fin, dev_psel };

static void reg_global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t ver)
{
    (void)d; (void)ver;
    if (!strcmp(iface, ext_data_control_manager_v1_interface.name))
        mgr = wl_registry_bind(r, name, &ext_data_control_manager_v1_interface, 1);
    else if (!strcmp(iface, wl_seat_interface.name) && !seat)
        seat = wl_registry_bind(r, name, &wl_seat_interface, 1);
}
static void reg_remove(void *d, struct wl_registry *r, uint32_t n) { (void)d; (void)r; (void)n; }
static const struct wl_registry_listener reg_l = { reg_global, reg_remove };

int main(int argc, char **argv)
{
    long secs = argc > 1 ? atol(argv[1]) : 5;
    struct wl_display *dpy = wl_display_connect(NULL);
    if (!dpy) { fprintf(stderr, "clipwatch: no wayland display\n"); return 1; }
    struct wl_registry *reg = wl_display_get_registry(dpy);
    wl_registry_add_listener(reg, &reg_l, NULL);
    wl_display_roundtrip(dpy);
    if (!mgr || !seat) { fprintf(stderr, "clipwatch: no ext_data_control_manager_v1 (or seat)\n"); return 1; }
    struct ext_data_control_device_v1 *dev = ext_data_control_manager_v1_get_data_device(mgr, seat);
    ext_data_control_device_v1_add_listener(dev, &dev_l, NULL);
    wl_display_roundtrip(dpy);
    time_t end = time(NULL) + secs;
    struct pollfd p = { wl_display_get_fd(dpy), POLLIN, 0 };
    while (time(NULL) < end) {
        wl_display_flush(dpy);
        if (poll(&p, 1, 500) > 0) { if (wl_display_dispatch(dpy) < 0) break; }
        else wl_display_dispatch_pending(dpy);
    }
    wl_display_disconnect(dpy);
    return 0;
}
