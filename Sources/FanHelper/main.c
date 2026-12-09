// Privileged helper for Activity Switchboard.
// It does one thing: set the fan to automatic or to a given rpm.
//
// Protocol (Unix socket, one line per connection): "auto", "set <rpm>", "keep", "status".
// Reply: "<version> <auto|manual> <rpm> <reason>".
//
// Safeguards (they live here, not in the app, because the app can crash):
//  - the rpm is always clamped to the minimum and maximum reported for each fan;
//  - it reverts to automatic on start, on exit, when the app goes silent,
//    when the chip gets too hot or when the temperature cannot be read.
#include <IOKit/IOKitLib.h>
#include <errno.h>
#include <math.h>
#include <poll.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#define VERSION 3
#define TICK_MS 2000
#define HEARTBEAT_S 20.0
// Compared with the CPU or GPU average, whichever is higher. A single sensor is no use: on an M2
// some spots reach 110 degrees with macOS in control and no thermal warning at all.
#define HOT 100.0f         // sustained for HOT_TICKS checks
#define HOT_TICKS 3
#define VERY_HOT 105.0f    // immediate
#define MAX_FANS 4
#define MAX_SENSORS 48

// MARK: SMC

typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } Vers;
typedef struct { uint16_t version, length; uint32_t cpu, gpu, mem; } PLimit;
typedef struct { uint32_t size, type; uint8_t attr; } KeyInfo;
typedef struct {
    uint32_t key; Vers vers; PLimit plimit; KeyInfo info;
    uint8_t result, status, data8; uint32_t data32; uint8_t bytes[32];
} Param;
_Static_assert(sizeof(Param) == 80, "the SMC expects 80 bytes");

static io_connect_t conn;

static uint32_t cc(const char *s) {
    return (uint32_t)(uint8_t)s[0] << 24 | (uint32_t)(uint8_t)s[1] << 16 | (uint32_t)(uint8_t)s[2] << 8 | (uint8_t)s[3];
}

static bool smc(Param *in, Param *out) {
    size_t n = sizeof(Param);
    memset(out, 0, n);
    return IOConnectCallStructMethod(conn, 2, in, sizeof(Param), out, &n) == KERN_SUCCESS && out->result == 0;
}

static bool smc_info(uint32_t key, KeyInfo *info) {
    Param in = { .key = key, .data8 = 9 }, out;
    if (!smc(&in, &out)) return false;
    *info = out.info;
    return true;
}

static bool smc_read(uint32_t key, void *dst, uint32_t size) {
    KeyInfo info;
    if (!smc_info(key, &info) || info.size != size) return false;
    Param in = { .key = key, .info = info, .data8 = 5 }, out;
    if (!smc(&in, &out)) return false;
    memcpy(dst, out.bytes, size);
    return true;
}

#ifdef SIMULATE
// For tests only (never compiled into the app): does not write to the hardware.
static uint8_t sim_mode[MAX_FANS], sim_next[MAX_FANS];
static double sim_at;               // the real chip takes a while to reflect a mode change
static double now_s(void);
static float sim_target[MAX_FANS];
static bool smc_write(uint32_t key, const void *src, uint32_t size) {
    int fan = (int)((key >> 16) & 0xff) - '0';
    if (size == 1) { sim_next[fan] = *(const uint8_t *)src; sim_at = now_s() + 1; } else memcpy(&sim_target[fan], src, 4);
    return true;
}
#else
static bool smc_write(uint32_t key, const void *src, uint32_t size) {
    KeyInfo info;
    if (!smc_info(key, &info) || info.size != size) return false;
    Param in = { .key = key, .info = info, .data8 = 6 }, out;
    memcpy(in.bytes, src, size);
    return smc(&in, &out);
}
#endif

static uint32_t fan_key(int fan, const char *suffix) {
    char k[5] = { 'F', (char)('0' + fan), suffix[0], suffix[1], 0 };
    return cc(k);
}

// MARK: Fans

static int fans;
static float fan_min[MAX_FANS], fan_max[MAX_FANS];
static uint32_t sensors[MAX_SENSORS];
static int sensor_count;

static int read_mode(int f) {
#ifdef SIMULATE
    if (now_s() >= sim_at) sim_mode[f] = sim_next[f];
    return sim_mode[f];
#else
    uint8_t m;
    return smc_read(fan_key(f, "Md"), &m, 1) ? m : -1;
#endif
}

static float clamp_rpm(int f, float rpm) { return fminf(fmaxf(rpm, fan_min[f]), fan_max[f]); }

static bool owned;          // we asked for manual mode and have not released it yet
static int watch_ticks;     // checks left to do after releasing

/// The SMC confirms a mode change late: reading right after writing returns the old value.
static bool wait_mode(int f, bool want_manual) {
    for (int i = 0; i < 30; i++) {
        int m = read_mode(f);
        if (m != -1 && (m == 1) == want_manual) return true;
        usleep(100000);
    }
    return false;
}

static bool apply_manual(float rpm) {
    owned = true;
    for (int f = 0; f < fans; f++) {
        uint8_t one = 1;
        float t = clamp_rpm(f, rpm);
        if (read_mode(f) != 1 && !smc_write(fan_key(f, "Md"), &one, 1)) return false;
        if (!smc_write(fan_key(f, "Tg"), &t, 4)) return false;
    }
    for (int f = 0; f < fans; f++) if (!wait_mode(f, true)) return false;
    return true;
}

/// Releases control. If we took it, always write 0, even when the read says it is
/// already automatic (that may be the old value). Otherwise only touch mode 1.
static bool apply_auto(void) {
    bool ok = true;
    for (int f = 0; f < fans; f++) {
        uint8_t zero = 0;
        if (!owned && read_mode(f) != 1) continue;
        bool sent = smc_write(fan_key(f, "Md"), &zero, 1);
        ok = wait_mode(f, false) && (sent || read_mode(f) != 1) && ok;
    }
    if (ok && owned) { owned = false; watch_ticks = 5; }
    return ok;
}

static void discover(void) {
    uint8_t n = 0;
    smc_read(cc("FNum"), &n, 1);
    for (int f = 0; f < n && f < MAX_FANS; f++) {
        float lo, hi;
        if (!smc_read(fan_key(f, "Mn"), &lo, 4) || !smc_read(fan_key(f, "Mx"), &hi, 4)) break;
        if (!(lo > 0 && hi > lo && hi < 20000)) break;
        fan_min[f] = lo; fan_max[f] = hi; fans = f + 1;
    }
    uint8_t c[4] = { 0 };
    smc_read(cc("#KEY"), c, 4);
    uint32_t total = (uint32_t)c[0] << 24 | (uint32_t)c[1] << 16 | (uint32_t)c[2] << 8 | c[3];
    for (uint32_t i = 0; i < total && sensor_count < MAX_SENSORS; i++) {
        Param in = { .data8 = 8, .data32 = i }, out;
        if (!smc(&in, &out)) continue;
        uint32_t prefix = out.key >> 16;
        if (prefix != ('T' << 8 | 'p') && prefix != ('T' << 8 | 'g')) continue;   // CPU and GPU
        float v;
        if (smc_read(out.key, &v, 4) && v > 5 && v < 130) sensors[sensor_count++] = out.key;
    }
}

/// CPU or GPU average temperature, whichever is higher; -1 if it cannot be read.
static float chip_temp(void) {
#ifdef SIMULATE
    FILE *fp = fopen(getenv("SIM_TEMP") ?: "", "r");
    float t = 50;
    if (fp) { if (fscanf(fp, "%f", &t) != 1) t = -1; fclose(fp); }
    return t;
#else
    float sum[2] = { 0 }, v;
    int n[2] = { 0 };
    for (int i = 0; i < sensor_count; i++) {
        int g = ((sensors[i] >> 16) & 0xff) == 'g';
        if (smc_read(sensors[i], &v, 4) && v > 5 && v < 130) { sum[g] += v; n[g]++; }
    }
    if (n[0] == 0) return -1;
    return fmaxf(sum[0] / n[0], n[1] ? sum[1] / n[1] : -1);
#endif
}

// MARK: State

static bool manual, releasing;
static float target;
static const char *reason = "ok";
static double last_beat, last_tick;
static int hot_ticks, lost_ticks;
static volatile sig_atomic_t stop;

static double now_s(void) {           // keeps counting while the Mac sleeps
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec + (double)t.tv_nsec / 1e9;
}

static void go_auto(const char *why) {
    releasing = !apply_auto();      // if it cannot be released, tick() keeps trying
    manual = false;
    reason = why;
}

static bool at_full_speed(void) {
    for (int f = 0; f < fans; f++) if (clamp_rpm(f, target) < fan_max[f] * 0.95f) return false;
    return true;
}

/// When dangerously hot macOS takes over, unless the fan is already near full speed.
static bool too_hot(void) {
    float t = chip_temp();
    if (t < 0) { go_auto("sensor"); return true; }
    if (at_full_speed()) { hot_ticks = 0; return false; }
    hot_ticks = t >= HOT ? hot_ticks + 1 : 0;
    if (t >= VERY_HOT || hot_ticks >= HOT_TICKS) { go_auto("heat"); return true; }
    return false;
}

static void tick(void) {
    last_tick = now_s();
    if (releasing || watch_ticks > 0) {
        if (watch_ticks > 0) watch_ticks--;
        releasing = !apply_auto();
    }
    if (!manual) return;
    if (last_tick - last_beat > HEARTBEAT_S) { go_auto("timeout"); return; }
    if (too_hot()) return;
    for (int f = 0; f < fans; f++) {
        if (read_mode(f) == 1) continue;
        // macOS took control back: retry a few times, then let it have it.
        if (++lost_ticks > 5 || !apply_manual(target)) go_auto("rejected");
        return;
    }
    lost_ticks = 0;
}

static void handle(int fd, uid_t owner) {
    uid_t uid; gid_t gid;
    if (getpeereid(fd, &uid, &gid) != 0 || (uid != owner && uid != 0)) return;
    struct timeval tv = { .tv_sec = 1 };
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);

    char buf[64];
    ssize_t n = recv(fd, buf, sizeof buf - 1, 0);
    if (n <= 0) return;
    buf[n] = 0;
    buf[strcspn(buf, "\r\n")] = 0;

    if (!strcmp(buf, "auto")) {
        go_auto("ok");
    } else if (!strncmp(buf, "set ", 4)) {
        char *end;
        long rpm = strtol(buf + 4, &end, 10);
        if (end == buf + 4 || *end || rpm <= 0 || rpm > 20000 || fans == 0) return;
        target = clamp_rpm(0, (float)rpm);
        hot_ticks = lost_ticks = 0;
        if (!too_hot()) {
            if (apply_manual(target)) { manual = true; releasing = false; watch_ticks = 0; reason = "ok"; last_beat = now_s(); }
            else go_auto("rejected");
        }
    } else if (!strcmp(buf, "keep")) {
        if (manual) last_beat = now_s();
    } else if (strcmp(buf, "status")) {
        return;
    }
    char out[96];
    int len = snprintf(out, sizeof out, "%d %s %d %s\n", VERSION, manual ? "manual" : "auto", (int)target, reason);
    send(fd, out, (size_t)len, 0);
}

static void on_signal(int s) { (void)s; stop = 1; }

int main(int argc, char **argv) {
    if (argc != 3) { fprintf(stderr, "usage: %s <uid> <socket>\n", argv[0]); return 64; }
    char *end;
    unsigned long owner = strtoul(argv[1], &end, 10);
    if (*end || !*argv[1]) return 64;

    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!svc || IOServiceOpen(svc, mach_task_self(), 0, &conn) != KERN_SUCCESS) return 1;
    IOObjectRelease(svc);

    struct sigaction sa = { .sa_handler = on_signal };   // no SA_RESTART: wakes up poll()
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    sigaction(SIGHUP, &sa, NULL);

    discover();
    go_auto("ok");      // in case a previous run died in manual

    struct sockaddr_un addr = { .sun_family = AF_UNIX };
    if (strlcpy(addr.sun_path, argv[2], sizeof addr.sun_path) >= sizeof addr.sun_path) return 64;
    unlink(argv[2]);
    int srv = socket(AF_UNIX, SOCK_STREAM, 0);
    umask(0177);
    if (srv < 0 || bind(srv, (struct sockaddr *)&addr, sizeof addr) != 0) return 1;
    if (chown(argv[2], (uid_t)owner, (gid_t)-1) != 0 || listen(srv, 4) != 0) return 1;

    struct pollfd p = { .fd = srv, .events = POLLIN };
    while (!stop) {
        // In automatic it sleeps and never wakes up until the app talks to it.
        int r = poll(&p, 1, manual || releasing || watch_ticks > 0 ? TICK_MS : -1);
        if (r < 0 && errno != EINTR) break;
        if (r > 0) {
            int fd = accept(srv, NULL, NULL);
            if (fd >= 0) { handle(fd, (uid_t)owner); close(fd); }
        }
        if ((manual || releasing || watch_ticks > 0) && now_s() - last_tick >= TICK_MS / 1000.0) tick();
    }
    go_auto("ok");
    unlink(argv[2]);
    return 0;
}
