/* Drives the REAL Wazuh 5.0-rc2 https_client module (libhttps_client) the way
 * agentd + logcollector do:
 *   generator  -> logcollector-like output queue (cap 1024, drop when full)
 *   output thr -> blocked while the producer pause (WAIT_FILE) is armed, polled
 *                 every 5 s like os_wait(); otherwise hc_submit_event()
 * usage: drv50 host port keyhex rate seconds */
#define _POSIX_C_SOURCE 200809L
#include "https_client.h"
#include <pthread.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define QCAP 1024
static char *q[QCAP]; static int qh, qt, qn;
static pthread_mutex_t qm = PTHREAD_MUTEX_INITIALIZER;
static atomic_int paused, done;
static atomic_long lc_drop, acc_drop, submitted;
static hc_handle *H;

static double now(void) { struct timespec t; clock_gettime(CLOCK_REALTIME, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static void on_log(int level, const char *tag, const char *file, int line, const char *func, const char *msg, va_list a) {
    (void)tag; (void)file; (void)line; (void)func;
    if (level == 5) return;
    char b[1024]; vsnprintf(b, sizeof b, msg, a); printf("%.3f [hc:%d] %s\n", now(), level, b); fflush(stdout);
}
static void on_pause(bool p, const char *r, void *u) { (void)u; atomic_store(&paused, p); printf("%.3f PRODUCER_PAUSE=%d reason=%s\n", now(), p, r ? r : ""); fflush(stdout); }
static void on_level(int l, void *u) { (void)u; printf("%.3f BUFFER_LEVEL=%d\n", now(), l); fflush(stdout); }
static void on_state(int s, void *u) { (void)u; printf("%.3f STATE=%d\n", now(), s); fflush(stdout); }
static void on_startup(bool ok, const char *j, void *u) { (void)u; (void)j; printf("%.3f STARTUP=%d\n", now(), ok); fflush(stdout); }

static void *output(void *a) {
    (void)a;
    while (!atomic_load(&done) || qn) {
        if (atomic_load(&paused)) { sleep(5); continue; } /* os_wait(): LOCK_LOOP = 5 s */
        pthread_mutex_lock(&qm);
        if (!qn) { pthread_mutex_unlock(&qm); usleep(2000); continue; }
        char *m = q[qt]; qt = (qt + 1) % QCAP; qn--;
        pthread_mutex_unlock(&qm);
        if (!hc_submit_event(H, (const uint8_t *)m, strlen(m))) atomic_fetch_add(&acc_drop, 1);
        else atomic_fetch_add(&submitted, 1);
        free(m);
    }
    return NULL;
}

int main(int argc, char **argv) {
    double rate = atof(argv[4]); long secs = atol(argv[5]);
    hc_config_t c; memset(&c, 0, sizeof c);
    strncpy(c.server_host, argv[1], sizeof c.server_host - 1);
    c.server_port = (uint16_t)atoi(argv[2]);
    strcpy(c.agent_id, "001"); strncpy(c.agent_key, argv[3], sizeof c.agent_key - 1);
    c.verify_mode = HC_VERIFY_NONE;
    c.notify_interval_s = 10;           /* 5.0 default notify_time */
    c.batch_interval_ms = 10000;        /* <batch><interval> default 10 s */
    /* everything else 0 -> module defaults (1 MiB batch, 4x cap, 10 s timeout...) */
    strcpy(c.version, "5.0.0");
    strcpy(c.config_checksum, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
    hc_callbacks_t cb; memset(&cb, 0, sizeof cb);
    cb.log = on_log; cb.on_producer_pause = on_pause; cb.on_buffer_level = on_level;
    cb.on_state_change = on_state; cb.on_startup_result = on_startup;
    H = hc_create(&c, &cb);
    if (!H || !hc_start(H)) { fprintf(stderr, "start failed\n"); return 1; }
    pthread_t th; pthread_create(&th, NULL, output, NULL);
    double t0 = now(); long seq = 0;
    while (now() - t0 < secs) {
        seq++;
        char *m = malloc(160);
        snprintf(m, 160, "1:/tmp/app.log:Dec 01 00:00:00 host app[1]: seq=%ld written=%.3f", seq, now());
        pthread_mutex_lock(&qm);
        if (qn == QCAP) { pthread_mutex_unlock(&qm); free(m); atomic_fetch_add(&lc_drop, 1); }
        else { q[qh] = m; qh = (qh + 1) % QCAP; qn++; pthread_mutex_unlock(&qm); }
        if (seq % 50 == 0) { FILE *f = fopen("/tmp/drv50.seq", "w"); if (f) { fprintf(f, "%ld", seq); fclose(f); } }
        double nxt = t0 + seq / rate, d = nxt - now();
        if (d > 0) { struct timespec ts = {(time_t)d, (long)((d - (time_t)d) * 1e9)}; nanosleep(&ts, NULL); }
    }
    printf("%.3f GENERATOR_DONE last_seq=%ld\n", now(), seq); fflush(stdout);
    /* keep running so the backlog drains, then stop */
    long linger = argc > 6 ? atol(argv[6]) : 120;
    sleep(linger);
    atomic_store(&done, 1);
    printf("%.3f SUMMARY last_seq=%ld logcollector_queue_drops=%ld accumulator_drops=%ld submitted=%ld\n",
           now(), seq, atomic_load(&lc_drop), atomic_load(&acc_drop), atomic_load(&submitted));
    fflush(stdout);
    _exit(0);
}
