// freqprobe - is the CPU really running at the frequency the kernel asked the SCMI firmware for?
//
// Pins itself to one CPU, spins a dependent add chain and prints, per ~200 ms window:
//   chain   MHz from the chain itself: CHAIN adds per iteration, one cycle each (register add, latency 1), over the
//           thread's CPU time. Needs no kernel support, so it is the independent clock.
//   pmu     MHz from the PMU cycle counter (perf_event_open, user+kernel of this thread) over the same CPU time
//   req     scaling_cur_freq  - policy->cur, what the kernel last asked for
//   fw      cpuinfo_cur_freq  - what the scmi driver reads back from the firmware (PERF_LEVEL_GET)
//   avg     cpuinfo_avg_freq  - the kernel's own AMU-based average, when the attribute exists
// Read-only: writes nothing under /sys.  Usage: freqprobe <cpu> [seconds=8]
#define _GNU_SOURCE
#include <fcntl.h>
#include <linux/perf_event.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#define CHAIN 32

static uint64_t ns(clockid_t c) {
    struct timespec t;
    clock_gettime(c, &t);
    return (uint64_t)t.tv_sec * 1000000000ull + (uint64_t)t.tv_nsec;
}

// the loop-carried dependency is x: CHAIN adds = CHAIN cycles per iteration; the counter is a parallel 1-cycle chain.
// `one` comes in a register so no core can fold the adds at rename.
static uint64_t __attribute__((noinline)) chain(uint64_t iters, uint64_t one) {
    uint64_t x = 0;
    __asm__ volatile("1:\n"
                     ".rept 32\n"
                     "add %[x], %[x], %[o]\n"
                     ".endr\n"
                     "subs %[n], %[n], #1\n"
                     "b.ne 1b\n"
                     : [x] "+r"(x), [n] "+r"(iters)
                     : [o] "r"(one)
                     : "cc");
    return x;
}

static long rd_khz(const char *dir, const char *name) {
    char p[256], b[64];
    snprintf(p, sizeof p, "%s/%s", dir, name);
    int fd = open(p, O_RDONLY);
    if (fd < 0) return -1;
    ssize_t n = read(fd, b, sizeof b - 1);
    close(fd);
    if (n <= 0) return -1;
    b[n] = 0;
    char *end;
    long v = strtol(b, &end, 10);
    return end == b ? -1 : v;
}

static uint64_t rd_cycles(int fd) {
    uint64_t v = 0;
    if (fd < 0 || read(fd, &v, sizeof v) != sizeof v) return 0;
    return v;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: freqprobe <cpu> [seconds=8]\n");
        return 2;
    }
    int cpu = atoi(argv[1]);
    double secs = argc > 2 ? atof(argv[2]) : 8.0;
    volatile uint64_t one = 1;

    cpu_set_t set;
    CPU_ZERO(&set);
    CPU_SET(cpu, &set);
    if (sched_setaffinity(0, sizeof set, &set)) {
        perror("sched_setaffinity");
        return 1;
    }
    char dir[128];
    snprintf(dir, sizeof dir, "/sys/devices/system/cpu/cpu%d/cpufreq", cpu);

    struct perf_event_attr pa;
    memset(&pa, 0, sizeof pa);
    pa.size = sizeof pa;
    pa.type = PERF_TYPE_HARDWARE;
    pa.config = PERF_COUNT_HW_CPU_CYCLES;
    pa.exclude_hv = 1;
    int pfd = (int)syscall(SYS_perf_event_open, &pa, 0, -1, -1, 0);
    if (pfd < 0) perror("perf_event_open (pmu column will be 0)");

    // size the first window to ~200 ms at whatever speed the core has right now
    uint64_t t0 = ns(CLOCK_THREAD_CPUTIME_ID);
    chain(2000000, one);
    uint64_t cal = ns(CLOCK_THREAD_CPUTIME_ID) - t0;
    uint64_t iters = cal ? (uint64_t)(2000000.0 * 200e6 / (double)cal) : 2000000;

    printf("# cpu%d: %s seconds, chain=%d adds/iter\n", cpu, argv[2] ? argv[2] : "8", CHAIN);
    printf("#   t_s   chain_MHz     pmu_MHz     req_MHz      fw_MHz     avg_MHz  cpu%%\n");
    uint64_t start = ns(CLOCK_MONOTONIC_RAW);
    for (;;) {
        uint64_t w0 = ns(CLOCK_MONOTONIC_RAW);
        uint64_t c0 = rd_cycles(pfd), u0 = ns(CLOCK_THREAD_CPUTIME_ID);
        chain(iters, one);
        uint64_t u1 = ns(CLOCK_THREAD_CPUTIME_ID), c1 = rd_cycles(pfd);
        uint64_t w1 = ns(CLOCK_MONOTONIC_RAW);
        double cpu_s = (double)(u1 - u0) / 1e9, wall_s = (double)(w1 - w0) / 1e9;
        long req = rd_khz(dir, "scaling_cur_freq"), fw = rd_khz(dir, "cpuinfo_cur_freq"),
             avg = rd_khz(dir, "cpuinfo_avg_freq");
        printf("%7.2f %11.1f %11.1f %11.1f %11.1f %11.1f %5.1f\n", (double)(w1 - start) / 1e9,
               (double)iters * CHAIN / cpu_s / 1e6, (double)(c1 - c0) / cpu_s / 1e6, req / 1e3, fw / 1e3, avg / 1e3,
               100.0 * cpu_s / wall_s);
        if ((double)(w1 - start) / 1e9 >= secs) break;
        if (cpu_s > 0) iters = (uint64_t)((double)iters * 0.2 / cpu_s); // keep windows at ~200 ms as the core ramps
    }
    return 0;
}
