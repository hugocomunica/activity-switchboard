// Privileged helper for Activity Switchboard.
// It does one thing: set the fans to automatic or to a given rpm.
//
// Protocol (Unix socket, one line per connection): "auto", "set <rpm>" (all fans),
// "set <rpm> <rpm>..." (one per fan), "keep", "status".
// Reply: "<version> <auto|manual> <rpm of the first fan> <reason>".
//
// Three generations of Apple silicon:
//  - M1 and M2: writing the mode key is enough;
//  - M3 and M4: macOS holds the fans and rejects the write until the "Ftst" key is set to 1,
//    which must stay set while in manual (research: github.com/agoodkind/macos-smc-fan);
//  - M5: the mode key is spelled "F0md" instead of "F0Md".
// Only M2 has been tested on real hardware.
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

#define VERSION 4
#define TICK_MS 2000
#define HEARTBEAT_S 20.0
// Compared with the CPU or GPU average, whichever is higher. A single sensor is no use: on an M2
// some spots reach 110 degrees with macOS in control and no thermal warning at all.
#define HOT 100.0f         // sustained for HOT_TICKS checks
#define HOT_TICKS 3
#define VERY_HOT 105.0f    // immediate
#define MAX_FANS 4
#define UNLOCK_MS 8000     // how long macOS may take to let go of the fans on M3 and M4
#define MAX_SENSORS 64     // per group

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

#ifdef SIMULATE
// For tests only (never compiled into the app): does not touch the hardware.
// SIM_FANS: number of fans. SIM_GEN: 2 (M1/M2), 3 (M3/M4, needs Ftst), 5 (M5, "md").
static double now_s(void);
static uint8_t sim_mode[MAX_FANS], sim_next[MAX_FANS], sim_ftst;
static double sim_at, sim_ftst_at;      // the real chip takes a while to reflect a change
static float sim_target[MAX_FANS];
static int sim_env(const char *k, int d) { const char *v = getenv(k); return v ? atoi(v) : d; }
static void sim_dump(void) {
    FILE *fp = fopen(getenv("SIM_OUT") ?: "/dev/null", "w");
    if (!fp) return;
    fprintf(fp, "ftst=%d", sim_ftst);
    for (int f = 0; f < sim_env("SIM_FANS", 1); f++) fprintf(fp, " %d:%d", sim_next[f], (int)sim_target[f]);
    fclose(fp);
}
static bool sim_fan(uint32_t key, int *fan, char *a, char *b) {
    *fan = (int)((key >> 16) & 0xff) - '0'; *a = (char)(key >> 8); *b = (char)key;
    return key >> 24 == 'F' && *fan >= 0 && *fan < sim_env("SIM_FANS", 1);
}
static bool smc_has(uint32_t key) {
    int f; char a, b;
    if (key == cc("Ftst")) return sim_env("SIM_GEN", 2) == 3;
    return sim_fan(key, &f, &a, &b) && b == 'd' && a == (sim_env("SIM_GEN", 2) == 5 ? 'm' : 'M');
}
static bool smc_read(uint32_t key, void *dst, uint32_t size) {
    int f; char a, b;
    if (key == cc("FNum")) { *(uint8_t *)dst = (uint8_t)sim_env("SIM_FANS", 1); return true; }
    if (key == cc("Ftst")) { *(uint8_t *)dst = sim_ftst; return smc_has(key); }
    if (!sim_fan(key, &f, &a, &b)) return false;
    if (b == 'd') {
        if (!smc_has(key)) return false;
        if (now_s() >= sim_at) memcpy(sim_mode, sim_next, sizeof sim_mode);
        *(uint8_t *)dst = sim_mode[f];
        return true;
    }
    float v = b == 'n' ? 1199 + 100 * f : 7199 - 400 * f;
    memcpy(dst, &v, size);
    return b == 'n' || b == 'x';
}
static bool smc_write(uint32_t key, const void *src, uint32_t size) {
    int f; char a, b;
    if (key == cc("Ftst")) {
        if (!smc_has(key)) return false;
        sim_ftst = *(const uint8_t *)src; sim_ftst_at = now_s();
        if (!sim_ftst) { memset(sim_next, 3, sizeof sim_next); sim_at = now_s() + 1; }
        sim_dump();
        return true;
    }
    if (!sim_fan(key, &f, &a, &b)) return false;
    if (b == 'd') {
        if (!smc_has(key)) return false;
        if (sim_env("SIM_GEN", 2) == 3 && (!sim_ftst || now_s() < sim_ftst_at + 3 || getenv("SIM_REFUSE"))) return false;
        sim_next[f] = *(const uint8_t *)src; sim_at = now_s() + 1;
    } else memcpy(&sim_target[f], src, size);
    sim_dump();
    return true;
}
#else
static bool smc_info(uint32_t key, KeyInfo *info) {
    Param in = { .key = key, .data8 = 9 }, out;
    if (!smc(&in, &out)) return false;
    *info = out.info;
    return true;
}

static bool smc_has(uint32_t key) { KeyInfo info; return smc_info(key, &info) && info.size == 1; }

static bool smc_read(uint32_t key, void *dst, uint32_t size) {
    KeyInfo info;
    if (!smc_info(key, &info) || info.size != size) return false;
    Param in = { .key = key, .info = info, .data8 = 5 }, out;
    if (!smc(&in, &out)) return false;
    memcpy(dst, out.bytes, size);
    return true;
}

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
static uint32_t sensors[2][MAX_SENSORS];    // CPU, GPU
static int sensor_count[2];

static const char *mode_key = "Md";
static bool has_unlock;     // M3 and M4

static int read_mode(int f) {
    uint8_t m;
    return smc_read(fan_key(f, mode_key), &m, 1) ? m : -1;
}

static bool set_unlock(uint8_t on) { return smc_write(cc("Ftst"), &on, 1); }

static float clamp_rpm(int f, float rpm) { return fminf(fmaxf(rpm, fan_min[f]), fan_max[f]); }

static volatile sig_atomic_t stop;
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

/// Puts one fan in manual. On M3 and M4 macOS refuses at first: set the unlock key and insist.
static bool take(int f) {
    uint8_t one = 1;
    if (read_mode(f) == 1) return true;
    if (smc_write(fan_key(f, mode_key), &one, 1) && (!has_unlock || wait_mode(f, true))) return true;
    if (!has_unlock || !set_unlock(1)) return false;
    for (int i = 0; i < UNLOCK_MS / 100 && !stop; i++) {
        if (smc_write(fan_key(f, mode_key), &one, 1)) return true;
        usleep(100000);
    }
    return false;
}

static bool apply_manual(const float *rpm) {
    owned = true;
    for (int f = 0; f < fans; f++) {
        float t = clamp_rpm(f, rpm[f]);
        if (!take(f) || !smc_write(fan_key(f, "Tg"), &t, 4)) return false;
    }
    for (int f = 0; f < fans; f++) if (!wait_mode(f, true)) return false;
    return true;
}

/// Releases control. If we took it, always write 0, even when the read says it is
/// already automatic (that may be the old value). Otherwise only touch mode 1.
static bool apply_auto(void) {
    bool ok = true, sent[MAX_FANS], touched[MAX_FANS];
    for (int f = 0; f < fans; f++) {
        uint8_t zero = 0;
        touched[f] = owned || read_mode(f) == 1;
        sent[f] = touched[f] && smc_write(fan_key(f, mode_key), &zero, 1);
    }
    // Clearing the unlock key hands the fans back to macOS even if a write above was refused.
    uint8_t unlocked = 0;
    if (has_unlock && (owned || (smc_read(cc("Ftst"), &unlocked, 1) && unlocked))) ok = set_unlock(0);
    for (int f = 0; f < fans; f++) {
        if (touched[f]) ok = wait_mode(f, false) && (sent[f] || read_mode(f) != 1) && ok;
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
    if (!smc_has(fan_key(0, "Md")) && smc_has(fan_key(0, "md"))) mode_key = "md";
    has_unlock = smc_has(cc("Ftst"));
    uint8_t c[4] = { 0 };
    smc_read(cc("#KEY"), c, 4);
    uint32_t total = (uint32_t)c[0] << 24 | (uint32_t)c[1] << 16 | (uint32_t)c[2] << 8 | c[3];
    uint32_t m3[2][MAX_SENSORS];
    int m3_count[2] = { 0 };
    for (uint32_t i = 0; i < total; i++) {
        Param in = { .data8 = 8, .data32 = i }, out;
        if (!smc(&in, &out) || out.key >> 24 != 'T') continue;
        // "Tp" is the CPU and "Tg" the GPU, except on M3: there both are "Tf" and the next digit tells them apart.
        char kind = (char)(out.key >> 16), digit = (char)(out.key >> 8);
        int part = (digit - '0') & 3;
        bool f = kind == 'f' && digit >= '0' && digit <= '9' && part != 3;
        if (kind != 'p' && kind != 'g' && !f) continue;
        int g = f ? part != 0 : kind == 'g';
        uint32_t *list = f ? m3[g] : sensors[g];
        int *count = f ? &m3_count[g] : &sensor_count[g];
        float v;
        if (*count < MAX_SENSORS && smc_read(out.key, &v, 4) && v > 5 && v < 130) list[(*count)++] = out.key;
    }
    if (sensor_count[0] == 0) {
        memcpy(sensors, m3, sizeof sensors);
        memcpy(sensor_count, m3_count, sizeof sensor_count);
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
    for (int g = 0; g < 2; g++) for (int i = 0; i < sensor_count[g]; i++) {
        if (smc_read(sensors[g][i], &v, 4) && v > 5 && v < 130) { sum[g] += v; n[g]++; }
    }
    if (n[0] == 0) return -1;
    return fmaxf(sum[0] / n[0], n[1] ? sum[1] / n[1] : -1);
#endif
}

// MARK: State

static bool manual, releasing;
static float target[MAX_FANS];
static const char *reason = "ok";
static double last_beat, last_tick;
static int hot_ticks, lost_ticks;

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
    for (int f = 0; f < fans; f++) if (target[f] < fan_max[f] * 0.95f) return false;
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

    char buf[96];
    ssize_t n = recv(fd, buf, sizeof buf - 1, 0);
    if (n <= 0) return;
    buf[n] = 0;
    buf[strcspn(buf, "\r\n")] = 0;

    if (!strcmp(buf, "auto")) {
        go_auto("ok");
    } else if (!strncmp(buf, "set ", 4)) {
        long rpm[MAX_FANS];
        int n_rpm = 0;
        for (char *p = buf + 4, *end; *p; p = end) {
            if (n_rpm == MAX_FANS) return;
            rpm[n_rpm] = strtol(p, &end, 10);
            if (end == p || (*end && *end != ' ') || rpm[n_rpm] <= 0 || rpm[n_rpm] > 20000) return;
            n_rpm++;
        }
        if (fans == 0 || (n_rpm != 1 && n_rpm != fans)) return;
        for (int f = 0; f < fans; f++) target[f] = clamp_rpm(f, (float)rpm[n_rpm == 1 ? 0 : f]);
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
    int len = snprintf(out, sizeof out, "%d %s %d %s\n", VERSION, manual ? "manual" : "auto", (int)target[0], reason);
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
