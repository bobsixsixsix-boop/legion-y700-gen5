// y700-keeprot [-f] OUTPUT: ask KWin to set OUTPUT's rotation to the rotation it has now (kde_output_management_v2).
// -f: stay running and do it again 1.5 s after every rotation (KWin's own output events; watching iio-sensor-proxy
// from a script missed every turn, 11-13).
// KWin stores that as the manual rotation; on screen wake it falls back to the manual one for a moment (see
// y700-rotsync), so after this the fallback is invisible. libkscreen (kscreen-doctor) drops a rotation equal to the
// current one, hence this client. Prints "OUTPUT <wl transform> applied" or exits 1.
// Build: wayland-scanner client-header/private-code for kde-output-device-v2.xml and kde-output-management-v2.xml
// (plasma-wayland-protocols v1.20.0 = KWin 6.6: device v20, management v19); cc ... -lwayland-client
#include <poll.h>
#include <stdio.h>
#include <time.h>
#include <stdlib.h>
#include <string.h>
#include <wayland-client.h>
#include "kde-output-device-v2.h"
#include "kde-output-management-v2.h"

#define MAXDEV 8
static struct kde_output_management_v2 *mgmt;
static struct { struct kde_output_device_v2 *dev; char name[64]; int transform; } devs[MAXDEV];
static int ndev, result;   // result: 0 pending, 1 applied, -1 failed
static int changed;        // a done event arrived (the device's state is complete)

// only geometry (opcode 0) and name (opcode 14) matter; a dispatcher spares a 43-entry listener
static int dev_dispatch(const void *impl, void *target, uint32_t opcode, const struct wl_message *msg, union wl_argument *args)
{
    (void)impl; (void)msg;
    int i = (int)(intptr_t)wl_proxy_get_user_data(target);
    if (opcode == 0) devs[i].transform = args[7].i;
    else if (opcode == 3) changed = 1;   // done
    else if (opcode == 14) snprintf(devs[i].name, sizeof devs[i].name, "%s", args[0].s);
    return 0;
}

static void reg_global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t ver)
{
    (void)d;
    if (!strcmp(iface, kde_output_management_v2_interface.name)) {
        mgmt = wl_registry_bind(r, name, &kde_output_management_v2_interface, ver < 19 ? ver : 19);
    } else if (!strcmp(iface, kde_output_device_v2_interface.name) && ndev < MAXDEV) {
        devs[ndev].dev = wl_registry_bind(r, name, &kde_output_device_v2_interface, ver < 20 ? ver : 20);
        devs[ndev].transform = -1;
        wl_proxy_add_dispatcher((struct wl_proxy *)devs[ndev].dev, dev_dispatch, NULL, (void *)(intptr_t)ndev);
        ndev++;
    }
}
static void reg_remove(void *d, struct wl_registry *r, uint32_t n) { (void)d; (void)r; (void)n; }
static const struct wl_registry_listener reg_l = { reg_global, reg_remove };

static void cfg_applied(void *d, struct kde_output_configuration_v2 *c) { (void)d; result = 1; kde_output_configuration_v2_destroy(c); }
static void cfg_failed(void *d, struct kde_output_configuration_v2 *c) { (void)d; result = -1; kde_output_configuration_v2_destroy(c); }
static void cfg_reason(void *d, struct kde_output_configuration_v2 *c, const char *s) { (void)d; (void)c; fprintf(stderr, "failure: %s\n", s); }
static const struct kde_output_configuration_v2_listener cfg_l = { cfg_applied, cfg_failed, cfg_reason };

static long long now_ms(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000LL + t.tv_nsec / 1000000;
}

static void apply(struct wl_display *dpy, int i, int wait)
{
    struct kde_output_configuration_v2 *cfg = kde_output_management_v2_create_configuration(mgmt);
    result = 0;
    kde_output_configuration_v2_add_listener(cfg, &cfg_l, NULL);
    kde_output_configuration_v2_transform(cfg, devs[i].dev, devs[i].transform);
    kde_output_configuration_v2_apply(cfg);
    if (wait) while (!result && wl_display_dispatch(dpy) != -1) {}
    else wl_display_flush(dpy);
}

int main(int argc, char **argv)
{
    const int follow = argc == 3 && !strcmp(argv[1], "-f");
    if (argc != 2 && !follow) { fprintf(stderr, "usage: y700-keeprot [-f] OUTPUT\n"); return 2; }
    const char *out = argv[argc - 1];
    struct wl_display *dpy = wl_display_connect(NULL);
    if (!dpy) { fprintf(stderr, "no wayland display\n"); return 1; }
    struct wl_registry *reg = wl_display_get_registry(dpy);
    wl_registry_add_listener(reg, &reg_l, NULL);
    wl_display_roundtrip(dpy);   // globals
    wl_display_roundtrip(dpy);   // the devices' initial events
    if (!mgmt) { fprintf(stderr, "no kde_output_management_v2\n"); return 1; }
    int i;
    for (i = 0; i < ndev && strcmp(devs[i].name, out); i++) {}
    if (i == ndev || devs[i].transform < 0) { fprintf(stderr, "%s not found\n", out); return 1; }
    apply(dpy, i, 1);
    printf("%s %d %s\n", out, devs[i].transform, result == 1 ? "applied" : "failed");
    fflush(stdout);
    if (!follow) return result == 1 ? 0 : 1;

    int last = devs[i].transform;
    long long due = -1;
    changed = 0;
    for (;;) {
        while (wl_display_prepare_read(dpy) != 0) wl_display_dispatch_pending(dpy);
        wl_display_flush(dpy);
        struct pollfd pfd = { wl_display_get_fd(dpy), POLLIN, 0 };
        int timeout = due < 0 ? -1 : (int)(due - now_ms() > 0 ? due - now_ms() : 0);
        if (poll(&pfd, 1, timeout) > 0) {
            if (wl_display_read_events(dpy) < 0) return 1;
        } else {
            wl_display_cancel_read(dpy);
        }
        if (wl_display_dispatch_pending(dpy) < 0) return 1;   // KWin went away: systemd restarts us
        if (changed) {
            changed = 0;
            if (devs[i].transform != last) due = now_ms() + 1500;   // let a turn settle (and the flips of one)
        }
        if (due >= 0 && now_ms() >= due) {
            due = -1;
            if (devs[i].transform != last) {
                last = devs[i].transform;
                apply(dpy, i, 0);
                printf("%s %d sent\n", out, last);
                fflush(stdout);
            }
        }
    }
}
