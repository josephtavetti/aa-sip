/**
 * sp_core_test.c - Loopback integration test for sp_core.
 *
 * Two processes - alice (port 5070) and bob (port 5071) - call each other over
 * real SIP/UDP on 127.0.0.1, exercising: start, accounts, call, incoming,
 * answer, RTP, DTMF, mute, hold/resume, reject, hangup, stop.
 * Bob's events are piped back to alice's process so one place asserts all.
 * Audio uses the ausine (source) and aufile (sink) modules, so no sound
 * hardware is needed.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <time.h>
#include <errno.h>
#include <unistd.h>
#include <signal.h>
#include <sys/wait.h>
#include "sp_core.h"

#define MAXEV 512
static char *evq[MAXEV];
static int evn;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cv = PTHREAD_COND_INITIALIZER;
static int failures;
static int pipe_wr = -1;   /* bob: write side to alice */

static long now_ms(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec * 1000L + t.tv_nsec / 1000000L;
}

static void on_event(char *json)
{
	if (pipe_wr >= 0) {           /* bob forwards every event */
		dprintf(pipe_wr, "%s\n", json);
	}
	pthread_mutex_lock(&mu);
	printf("  %ld event: %s\n", now_ms() % 100000, json);
	if (evn < MAXEV)
		evq[evn++] = json;
	else
		sp_free_string(json);
	pthread_cond_broadcast(&cv);
	pthread_mutex_unlock(&mu);
}

/* Wait until an event containing all given substrings has arrived. */
static int wait_for(const char *a, const char *b, int timeout_ms, char *out,
		    size_t outsz)
{
	struct timespec ts;
	int i, found = 0;

	clock_gettime(CLOCK_REALTIME, &ts);
	ts.tv_sec  += timeout_ms / 1000;
	ts.tv_nsec += (timeout_ms % 1000) * 1000000L;
	if (ts.tv_nsec >= 1000000000L) { ts.tv_sec++; ts.tv_nsec -= 1000000000L; }

	pthread_mutex_lock(&mu);
	for (;;) {
		for (i = 0; i < evn; i++) {
			if (evq[i] && strstr(evq[i], a) &&
			    (!b || strstr(evq[i], b))) {
				if (out)
					snprintf(out, outsz, "%s", evq[i]);
				sp_free_string(evq[i]);
				evq[i] = NULL;
				found = 1;
				break;
			}
		}
		if (found)
			break;
		if (pthread_cond_timedwait(&cv, &mu, &ts) == ETIMEDOUT)
			break;
	}
	pthread_mutex_unlock(&mu);
	return found;
}

static void check(int ok, const char *what)
{
	printf("%ld %s %s\n", now_ms() % 100000, ok ? "[PASS]" : "[FAIL]", what);
	if (!ok)
		failures++;
}

static void extract(const char *json, const char *key, char *out, size_t sz)
{
	char pat[64];
	const char *p, *e;

	snprintf(pat, sizeof(pat), "\"%s\":\"", key);
	p = strstr(json, pat);
	out[0] = 0;
	if (!p)
		return;
	p += strlen(pat);
	e = strchr(p, '"');
	if (e && (size_t)(e - p) < sz) {
		memcpy(out, p, e - p);
		out[e - p] = 0;
	}
}

static void msleep(int ms)
{
	struct timespec t = { ms / 1000, (ms % 1000) * 1000000L };
	nanosleep(&t, NULL);
}

#define CFG(port) \
		"sip_listen\t127.0.0.1:" port "\n" \
		"net_interface\t127.0.0.1\n" \
		"audio_player\taufile,/tmp/sp_core_test_rx_" port ".wav\n" \
		"audio_source\tausine,440\n" \
		"audio_alert\taufile,/dev/null\n" \
		"call_max_calls\t4\n" \
		"module\topus.so\n" \
		"module\tg711.so\n" \
		"module\tauconv.so\n" \
		"module\tauresamp.so\n" \
		"module\tausine.so\n" \
		"module\taufile.so\n"

/* Callee process: answer the 1st call, reject the 2nd with 486. */
static int bob_main(int wr, int rd)
{
	char ev[2048], id[256], dummy;

	pipe_wr = wr;
	if (sp_start(CFG("5071"), "SoftphoneBob/0.1", on_event))
		return 1;
	if (sp_account_add("Bob <sip:bob@127.0.0.1>;regint=0", NULL, NULL, 0))
		return 1;
	dprintf(wr, "{\"type\":\"BOB_READY\"}\n");

	if (wait_for("\"CALL_INCOMING\"", NULL, 10000, ev, sizeof(ev))) {
		extract(ev, "call_id", id, sizeof(id));
		sp_answer(id);
	}
	if (wait_for("\"CALL_INCOMING\"", NULL, 20000, ev, sizeof(ev))) {
		extract(ev, "call_id", id, sizeof(id));
		sp_hangup(id, 486);
	}
	if (read(rd, &dummy, 1) < 0)  /* alice closes the pipe when done */
		dummy = 0;
	sp_stop();
	return 0;
}

/* Alice: read bob's forwarded events into the shared queue. */
static void *pipe_reader(void *arg)
{
	FILE *f = fdopen((int)(intptr_t)arg, "r");
	char line[4096];
	size_t n;
	char *dup;

	while (f && fgets(line, sizeof(line), f)) {
		n = strlen(line);
		if (n && line[n-1] == '\n')
			line[--n] = 0;
		dup = malloc(n + 7);
		snprintf(dup, n + 7, "[bob] %s", line);
		/* reuse queue (sp_free_string == free) */
		pthread_mutex_lock(&mu);
		printf("  event: %s\n", dup);
		if (evn < MAXEV) evq[evn++] = dup; else free(dup);
		pthread_cond_broadcast(&cv);
		pthread_mutex_unlock(&mu);
	}
	return NULL;
}

int main(void)
{
	const char *cfg = CFG("5070");
	int up[2], down[2], status = 0;
	pid_t child;
	pthread_t rdr;
	char *unused_cfg_tail = "";
	char alice[128], bob[128], out_id[256], in_id[256], ev[2048], codec[64];
	char *def;
	int err;

	printf("sp_core %s loopback test\n", sp_version());
	(void)unused_cfg_tail;

	if (pipe(up) || pipe(down))
		return 1;
	child = fork();
	if (child == 0) {
		close(up[0]); close(down[1]);
		_exit(bob_main(up[1], down[0]));
	}
	close(up[1]); close(down[0]);
	pthread_create(&rdr, NULL, pipe_reader, (void *)(intptr_t)up[0]);
	check(wait_for("BOB_READY", NULL, 5000, NULL, 0), "bob process ready");

	def = sp_default_config();
	check(def && strstr(def, "opus") && strstr(def, "dtls_srtp"),
	      "default config is generated");
	sp_free_string(def);

	err = sp_start(cfg, "SoftphoneTest/0.1", on_event);
	check(err == 0, "sp_start");
	if (err)
		return 1;
	check(sp_start(cfg, NULL, on_event) == EALREADY, "double start refused");

	/* alice's calls carry the headers Avetti Answer adds on transfer */
	err = sp_account_add("Alice <sip:alice@127.0.0.1>;regint=0;"
			     "x_headers=X-Avetti-Call-Id:abc123,"
			     "X-Caller-Number:+16475551234,X-Other:ignored",
			     "s3cr;t>pw",
			     alice, sizeof(alice));
	check(err == 0 && strcmp(alice, "sip:alice@127.0.0.1") == 0,
	      "add account alice");
	err = sp_account_add("Carol <sip:carol@127.0.0.1>;regint=0", NULL,
			     bob, sizeof(bob));
	check(err == 0, "add second local account");
	{
		char aor3[128];
		err = sp_account_add("\"Dave \\\"D\\\" Smith\" "
			"<sip:dave@127.0.0.1;transport=tcp>;auth_user=dave2;"
			"outbound=\"sip:127.0.0.1;transport=tcp\";regint=0;"
			"mediaenc=srtp;medianat=ice;"
			"stunserver=\"stun:stun.example.com:3478\"",
			"pw", aor3, sizeof(aor3));
		check(err == 0 && strcmp(aor3, "sip:dave@127.0.0.1") == 0,
		      "complex account line (as built by the app) parses");
		check(sp_account_remove(aor3) == 0, "remove complex account");
		err = sp_account_add("<sip:erin@127.0.0.1:5090;transport=tcp>;"
				     "regint=0", NULL, aor3, sizeof(aor3));
		printf("  (aor with port reported as '%s')\n", aor3);
		check(err == 0 && sp_account_remove(aor3) == 0,
		      "AOR returned by add works for remove (port case)");
	}
	check(sp_account_is_registered("sip:nobody@x") < 0,
	      "unknown account reports not-found");

	err = sp_call(alice, "sip:bob@127.0.0.1:5071", out_id, sizeof(out_id));
	check(err == 0 && out_id[0], "alice places call to bob");

	check(wait_for("[bob] {\"type\":\"CALL_INCOMING\"", NULL, 3000,
		       ev, sizeof(ev)), "bob receives CALL_INCOMING");
	extract(ev, "call_id", in_id, sizeof(in_id));
	check(strcmp(in_id, out_id) == 0, "same Call-ID on both sides");
	check(strstr(ev, "\"peer_name\":\"Alice\"") != NULL,
	      "caller display name delivered");
	check(strstr(ev, "\"X-Avetti-Call-Id\":\"abc123\"") != NULL &&
	      strstr(ev, "\"X-Caller-Number\":\"+16475551234\"") != NULL,
	      "Avetti caller headers delivered on CALL_INCOMING");
	check(strstr(ev, "X-Other") == NULL,
	      "other X- headers are not passed on");
	check(wait_for("\"CALL_ESTABLISHED\"", "\"direction\":\"out\"", 3000,
		       NULL, 0), "call established (alice side)");
	check(wait_for("[bob] {\"type\":\"CALL_ESTABLISHED\"", NULL, 3000,
		       NULL, 0), "call established (bob side)");
	check(wait_for("[bob] {\"type\":\"CALL_RTPESTAB\"", NULL, 4000,
		       NULL, 0), "RTP media reaches bob");
	check(wait_for("{\"type\":\"CALL_RTPESTAB\"", "sip:alice", 4000,
		       NULL, 0), "RTP media reaches alice");

	check(sp_dtmf(out_id, '5') == 0, "alice sends DTMF 5");
	check(wait_for("[bob] {\"type\":\"CALL_DTMF_START\"", "\"text\":\"5\"", 3000, NULL, 0),
	      "bob receives DTMF 5");
	check(sp_dtmf(out_id, 'x') == EINVAL, "invalid DTMF digit rejected");

	check(sp_mute(out_id, 1) == 0 && sp_mute(out_id, 0) == 0,
	      "mute / unmute");

	check(sp_hold(out_id, 1) == 0, "alice puts call on hold");
	check(wait_for("[bob] {\"type\":\"CALL_HOLD\"", NULL, 3000, NULL, 0),
	      "bob sees CALL_HOLD");
	msleep(300);
	check(sp_hold(out_id, 0) == 0, "alice resumes call");
	check(wait_for("[bob] {\"type\":\"CALL_RESUME\"", NULL, 3000, NULL, 0),
	      "bob sees CALL_RESUME");

	/* Blind transfer: alice asks bob to call carol (alice's 2nd account) */
	check(sp_transfer(out_id, "sip:carol@127.0.0.1:5070") == 0,
	      "alice transfers bob to carol");
	check(wait_for("[bob] {\"type\":\"CALL_OUTGOING\"", "carol", 3000,
		       NULL, 0), "bob follows the transfer (new call to carol)");
	check(wait_for("{\"type\":\"CALL_INCOMING\",\"aor\":\"sip:carol",
		       "sip:bob@127.0.0.1", 3000, ev, sizeof(ev)),
	      "carol receives the transferred call");
	{
		char tid[256];
		extract(ev, "call_id", tid, sizeof(tid));
		check(sp_answer(tid) == 0, "carol answers");
		check(wait_for("[bob] {\"type\":\"CALL_ESTABLISHED\"",
			       "carol", 3000, NULL, 0),
		      "bob <-> carol established");
		msleep(500);
		check(sp_hangup(tid, 0) == 0, "carol hangs up");
		check(wait_for("[bob] {\"type\":\"CALL_CLOSED\"", "carol",
			       3000, NULL, 0), "bob sees carol call closed");
	}

	{
		char key[300];
		snprintf(key, sizeof(key), "\"call_id\":\"%s\"", out_id);
		check(wait_for("{\"type\":\"CALL_CLOSED\",\"aor\":\"sip:alice",
			       key, 3000, ev, sizeof(ev)) &&
		      strstr(ev, "transfer"),
		      "alice's original call closes after successful transfer");
	}
	check(wait_for("[bob] {\"type\":\"CALL_CLOSED\"", "sip:alice", 3000,
		       NULL, 0), "bob's original call with alice closed");
	msleep(300);
	check(sp_hangup(out_id, 0) == ENOENT, "hangup of closed call -> ENOENT");

	/* second call: bob rejects with 486 */
	err = sp_call(alice, "sip:bob@127.0.0.1:5071", out_id, sizeof(out_id));
	check(err == 0 && wait_for("[bob] {\"type\":\"CALL_INCOMING\"",
				   NULL, 3000, NULL, 0),
	      "second call arrives (bob rejects it with 486)");
	{
		char key[300];
		snprintf(key, sizeof(key), "\"call_id\":\"%s\"", out_id);
		check(wait_for("{\"type\":\"CALL_CLOSED\",\"aor\":\"sip:alice",
			       key, 3000, ev, sizeof(ev)) &&
		      strstr(ev, "\"scode\":486"),
		      "alice sees CALL_CLOSED with scode 486");
	}

	check(sp_account_remove(bob) == 0, "remove account");
	check(sp_account_remove(bob) == ENOENT, "remove twice -> ENOENT");

	(void)codec;
	sp_stop();
	check(sp_call(alice, "x", out_id, sizeof(out_id)) == EAGAIN,
	      "API refuses calls after stop");

	close(down[1]);                 /* tell bob to quit */
	waitpid(child, &status, 0);
	check(WIFEXITED(status) && WEXITSTATUS(status) == 0,
	      "bob process exited cleanly");

	printf("\n%s (%d failure%s)\n", failures ? "FAILED" : "ALL PASSED",
	       failures, failures == 1 ? "" : "s");
	return failures ? 1 : 0;
}
