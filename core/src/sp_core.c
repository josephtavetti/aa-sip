/**
 * sp_core.c - Softphone core, a thin wrapper around baresip/libre.
 *
 * Copyright (c) 2026 Your Company. All rights reserved.
 * baresip and libre are (c) Baresip Foundation et al., BSD-3-Clause.
 */
#include <string.h>
#include <stdlib.h>
#include <re.h>
#include <baresip.h>
#include "sp_core.h"
#include "sp_trust.h"

/* exported by libre's OpenSSL backend (not in its public headers) */
SSL_CTX *tls_ssl_ctx(const struct tls *tls);

#define SP_VERSION "0.1.0"

enum { ASYNC_WORKERS = 4 };

static struct {
	thrd_t thread;
	mtx_t lock;
	cnd_t cond;
	bool started;      /* SIP thread is running re_main() */
	bool init_done;    /* SIP thread finished its init step */
	int init_err;
	char *config;
	char *user_agent;
	sp_event_cb cb;
	struct mqueue *mq; /* jobs from API threads -> SIP thread */
	mtx_t api;         /* serializes API calls */
	bool sip_trace;
	bool dnd;          /* do-not-disturb: reject new incoming calls */
} sp;


/* ---- helpers -------------------------------------------------------- */

static char *dup_cstr(const char *s)
{
	size_t n;
	char *p;

	if (!s)
		return NULL;
	n = strlen(s);
	p = malloc(n + 1);
	if (p)
		memcpy(p, s, n + 1);
	return p;
}


static void copy_out(char *dst, size_t sz, const char *src)
{
	if (dst && sz)
		str_ncpy(dst, src ? src : "", sz);
}


/* ---- running work on the SIP thread -------------------------------- */

/* Generic argument bag for API jobs */
struct args {
	const char *s1, *s2;
	int i;
	char c;
	char *out;
	size_t outsz;
};

typedef int (job_fn)(struct args *a);

struct job {
	job_fn *fn;
	struct args *a;
	int result;
	bool done;
};


static void mq_handler(int id, void *data, void *arg)
{
	struct job *j = data;
	(void)id;
	(void)arg;

	j->result = j->fn(j->a);

	mtx_lock(&sp.lock);
	j->done = true;
	cnd_broadcast(&sp.cond);
	mtx_unlock(&sp.lock);
}


/* Execute fn(a) on the SIP thread and wait for its result. */
static int run(job_fn *fn, struct args *a)
{
	struct job j = { fn, a, 0, false };
	int err;

	mtx_lock(&sp.api);

	if (!sp.started) {
		err = EAGAIN;
		goto out;
	}

	if (thrd_equal(thrd_current(), sp.thread)) {
		err = fn(a);
		goto out;
	}

	err = mqueue_push(sp.mq, 0, &j);
	if (err)
		goto out;

	mtx_lock(&sp.lock);
	while (!j.done)
		cnd_wait(&sp.cond, &sp.lock);
	mtx_unlock(&sp.lock);
	err = j.result;

 out:
	mtx_unlock(&sp.api);
	return err;
}


static const char *platform_audio_driver(void)
{
#if defined(__ANDROID__)
	return "aaudio";
#elif defined(__APPLE__)
	return "audiounit";
#elif defined(_WIN32)
	return "wasapi";
#else
	return "pulse";
#endif
}


/* ---- events --------------------------------------------------------- */

static void emit_json(enum bevent_ev ev, struct bevent *event)
{
	struct call *call = bevent_get_call(event);
	struct ua *ua = bevent_get_ua(event);
	struct account *acc;
	const char *text = bevent_get_text(event);
	char *json = NULL;
	char *out;

	if (!ua && call)
		ua = call_get_ua(call);
	acc = ua ? ua_account(ua) : NULL;

	if (re_sdprintf(&json,
			"{\"type\":\"%s\",\"aor\":\"%H\",\"call_id\":\"%H\","
			"\"peer_uri\":\"%H\",\"peer_name\":\"%H\","
			"\"direction\":\"%s\",\"scode\":%u,"
			"\"text\":\"%H\"}",
			bevent_str(ev),
			utf8_encode, acc ? account_aor(acc) : "",
			utf8_encode, call ? call_id(call) : "",
			utf8_encode, call ? call_peeruri(call) : "",
			utf8_encode, call ? call_peername(call) : "",
			call ? (call_is_outgoing(call) ? "out" : "in") : "",
			call ? call_scode(call) : 0,
			utf8_encode, text ? text : ""))
		return;

	/* hand over a plain malloc'd copy the receiver frees */
	out = dup_cstr(json);
	mem_deref(json);
	if (out)
		sp.cb(out);
}


/* baresip leaves accepting an incoming SIP session to the application */
static void accept_incoming(struct bevent *event)
{
	const struct sip_msg *msg = bevent_get_msg(event);
	struct ua *ua;

	if (!msg)
		return;

	if (sp.dnd) {
		(void)sip_treply(NULL, uag_sip(), msg, 480,
				 "Temporarily Unavailable");
		bevent_stop(event);
		return;
	}

	ua = uag_find_msg(msg);
	if (!ua) {
		(void)sip_treply(NULL, uag_sip(), msg, 404, "Not Found");
		bevent_stop(event);
		return;
	}

	if (ua_accept(ua, msg))
		(void)sip_treply(NULL, uag_sip(), msg, 500,
				 "Server Internal Error");
	bevent_stop(event);
}


/* The peer asked us (REFER) to call a transfer target: place that call. */
static void follow_transfer(struct bevent *event)
{
	struct call *call = bevent_get_call(event);
	const char *target = bevent_get_text(event);
	struct call *call2 = NULL;
	struct pl pl;
	int err;

	if (!call || !target)
		return;

	err = ua_call_alloc(&call2, call_get_ua(call), VIDMODE_OFF, NULL, call,
			    call_localuri(call), true);
	if (!err) {
		pl_set_str(&pl, target);
		err = call_connect(call2, &pl);
	}

	if (err) {
		(void)call_notify_sipfrag(call, 500, "Call Error");
		mem_deref(call2);
	}
	/* call_connect() emits CALL_OUTGOING for the new leg itself */
}


/* Emit {"type":TYPE,"text":TEXT} (used for log lines and SIP messages). */
static void emit_text(const char *type, const char *text)
{
	char *json = NULL, *out;

	if (!sp.cb || !text)
		return;
	if (re_sdprintf(&json, "{\"type\":\"%s\",\"text\":\"%H\"}",
			type, utf8_encode, text))
		return;
	out = dup_cstr(json);
	mem_deref(json);
	if (out)
		sp.cb(out);
}


/* baresip log output -> app (may be called from any thread) */
static void log_handler(uint32_t level, const char *msg)
{
	if (level >= LEVEL_WARN || sp.sip_trace)
		emit_text("LOG", msg);
}

static struct log sp_log = { .h = log_handler };


/* SIP message trace -> app */
/* ---- NAT keep-alive for TCP/TLS registrations ---------------------- */

/*
 * Incoming calls arrive over the connection the app opened to register.
 * Routers drop idle connections after a few minutes, after which the
 * server can no longer reach the app (Twilio error 32011). Like Linphone,
 * send a CRLF ping on that connection every 25 s (RFC 5626 section 4.4.1;
 * no pong is required, so it also works with servers that don't answer).
 * If the connection is gone, register again at once over a new one,
 * instead of waiting for the next periodic re-registration.
 */
enum { KA_INTERVAL_MS = 25000 };

struct ka_flow {
	struct le le;
	char *aor;
	enum sip_transp tp;
	struct sa dst;     /* server end of the registration connection */
	struct sa laddr;   /* our end of it */
};

static struct list ka_flows;
static struct tmr ka_tmr;


static void ka_destructor(void *arg)
{
	struct ka_flow *f = arg;

	list_unlink(&f->le);
	mem_deref(f->aor);
}


static struct ka_flow *ka_find(const char *aor)
{
	struct le *le;

	for (le = list_head(&ka_flows); le; le = le->next) {
		struct ka_flow *f = le->data;
		if (aor && 0 == str_casecmp(f->aor, aor))
			return f;
	}
	return NULL;
}


/* Called with the local address of the connection that would be used.
   A different one means ours is gone: don't open a new one for a ping. */
static int ka_connh(struct sa *laddr, const struct sa *dst, struct mbuf *mb,
		    void *arg)
{
	struct ka_flow *f = arg;
	(void)dst;
	(void)mb;

	return sa_cmp(laddr, &f->laddr, SA_ALL) ? 0 : ECONNRESET;
}


static void ka_tick(void *arg)
{
	struct le *le = list_head(&ka_flows);
	(void)arg;

	while (le) {
		struct ka_flow *f = le->data;
		struct ua *ua = uag_find_aor(f->aor);
		struct mbuf *mb;
		int err;

		le = le->next;

		if (!ua) {
			mem_deref(f);
			continue;
		}
		if (!ua_isregistered(ua))
			continue;

		mb = mbuf_alloc(4);
		if (!mb)
			continue;
		(void)mbuf_write_str(mb, "\r\n\r\n");
		mb->pos = 0;

		err = sip_send_conn(uag_sip(), NULL, f->tp, &f->dst, NULL, mb,
				    ka_connh, f);
		mem_deref(mb);

		if (err) {
			warning("sp_core: %s: connection to server lost (%m),"
				" registering again\n", f->aor, err);
			mem_deref(f);   /* learned again on REGISTER_OK */
			(void)ua_register(ua);
		}
	}

	if (!list_isempty(&ka_flows))
		tmr_start(&ka_tmr, KA_INTERVAL_MS, ka_tick, NULL);
}


/* Called from the SIP trace hook for every message received over TCP/TLS:
   a 2xx to REGISTER tells which connection carries that registration. */
static void ka_learn(enum sip_transp tp, const struct sa *src,
		     const struct sa *dst, const uint8_t *pkt, size_t len)
{
	static const char sig[] = "SIP/2.0 2";
	struct sip_msg *msg = NULL;
	struct mbuf *mb;
	struct ua *ua;
	struct ka_flow *f;
	const char *aor;
	char *uri = NULL;

	if (len < sizeof(sig) || memcmp(pkt, sig, sizeof(sig) - 1))
		return;

	mb = mbuf_alloc(len);
	if (!mb)
		return;
	(void)mbuf_write_mem(mb, pkt, len);
	mb->pos = 0;

	if (sip_msg_decode(&msg, mb) ||
	    pl_strcasecmp(&msg->cseq.met, "REGISTER") ||
	    (msg->to.uri.port
	     ? re_sdprintf(&uri, "sip:%r@%r:%u", &msg->to.uri.user,
			   &msg->to.uri.host, msg->to.uri.port)
	     : re_sdprintf(&uri, "sip:%r@%r", &msg->to.uri.user,
			   &msg->to.uri.host)))
		goto out;

	ua = uag_find_aor(uri);
	if (!ua)
		goto out;

	aor = account_aor(ua_account(ua));
	f = ka_find(aor);
	if (!f) {
		f = mem_zalloc(sizeof(*f), ka_destructor);
		if (!f || str_dup(&f->aor, aor)) {
			mem_deref(f);
			goto out;
		}
		list_append(&ka_flows, &f->le, f);
	}

	f->tp    = tp;
	f->dst   = *src;
	f->laddr = *dst;

	if (!tmr_isrunning(&ka_tmr))
		tmr_start(&ka_tmr, KA_INTERVAL_MS, ka_tick, NULL);

 out:
	mem_deref(uri);
	mem_deref(msg);
	mem_deref(mb);
}


static void ka_close(void)
{
	tmr_cancel(&ka_tmr);
	list_flush(&ka_flows);
}


static void sip_trace(bool tx, enum sip_transp tp, const struct sa *src,
		      const struct sa *dst, const uint8_t *pkt, size_t len,
		      void *arg)
{
	char *text = NULL;
	size_t i;
	(void)arg;

	if (!tx && tp != SIP_TRANSP_UDP)
		ka_learn(tp, src, dst, pkt, len);

	if (!sp.sip_trace)
		return;

	/* keep-alive pings/pongs ("\r\n\r\n" / "\r\n") would flood the log */
	for (i = 0; i < len && (pkt[i] == '\r' || pkt[i] == '\n'); i++)
		;
	if (i == len)
		return;

	if (re_sdprintf(&text, "%s %s %J -> %J\n%b",
			tx ? "SEND" : "RECV", sip_transp_name(tp),
			src, dst, pkt, len))
		return;
	emit_text("SIP", text);
	mem_deref(text);
}


static void event_handler(enum bevent_ev ev, struct bevent *event, void *arg)
{
	(void)arg;

	if (ev == BEVENT_SIPSESS_CONN) {
		accept_incoming(event);
		return;
	}

	if (ev == BEVENT_CALL_TRANSFER)
		follow_transfer(event);

	if (!sp.cb)
		return;

	/* skip high-frequency noise */
	switch (ev) {
	case BEVENT_VU_TX:
	case BEVENT_VU_RX:
	case BEVENT_CALL_RTCP:
	case BEVENT_CALL_LOCAL_SDP:
	case BEVENT_CALL_REMOTE_SDP:
		return;
	default:
		break;
	}

	emit_json(ev, event);
}


/* ---- SIP thread ----------------------------------------------------- */

static void signal_init(int err)
{
	mtx_lock(&sp.lock);
	sp.init_err  = err;
	sp.init_done = true;
	cnd_signal(&sp.cond);
	mtx_unlock(&sp.lock);
}


static int sip_thread(void *arg)
{
	int err;
	(void)arg;

	err = libre_init();
	if (err)
		goto fail_libre;

	err = conf_configure_buf((const uint8_t *)sp.config,
				 strlen(sp.config));
	if (err)
		goto fail;

	err = re_thread_async_init(ASYNC_WORKERS);
	if (err)
		goto fail;

	err = baresip_init(conf_config());
	if (err)
		goto fail;

	err = ua_init(sp.user_agent, true, true, true);
	if (err)
		goto fail;

	/* verify SIP/TLS servers against the OS trust store (Apple/Windows) */
	if (uag_tls()) {
		int terr = sp_trust_setup(tls_ssl_ctx(uag_tls()));
		if (terr)
			warning("sp_core: OS trust store setup failed (%m)\n",
				terr);
	}

	err = conf_modules();
	if (err)
		goto fail;

	err = bevent_register(event_handler, NULL);
	if (err)
		goto fail;

	err = mqueue_alloc(&sp.mq, mq_handler, NULL);
	if (err)
		goto fail;

	log_register_handler(&sp_log);
	/* always on: the keep-alive learns its connections from it */
	sip_set_trace_handler(uag_sip(), sip_trace);

	sp.started = true;
	signal_init(0);

	(void)re_main(NULL);

	bevent_unregister(event_handler);
	log_unregister_handler(&sp_log);
	ka_close();

 fail:
	sp.mq = mem_deref(sp.mq);
	ua_stop_all(true);
	ua_close();
	module_app_unload();
	conf_close();
	baresip_close();
	mod_close();
	re_thread_async_close();
	libre_close();

 fail_libre:
	if (err)
		signal_init(err);
	return err;
}


/* ---- lifecycle ------------------------------------------------------ */

SP_API const char *sp_version(void)
{
	return SP_VERSION;
}


SP_API void sp_free_string(char *s)
{
	free(s);
}


SP_API char *sp_default_config(void)
{
	char *cfg = NULL, *out;
	const char *ad = platform_audio_driver();

	if (re_sdprintf(&cfg,
		"# Softphone default config (baresip format)\n"
		"sip_listen\t\t0.0.0.0:0\n"
		"sip_verify_server\tyes\n"
		"call_max_calls\t\t4\n"
		"call_hold_other_calls\tyes\n"
		"audio_player\t\t%s,\n"
		"audio_source\t\t%s,\n"
		"audio_alert\t\t%s,\n"
		"audio_level\t\tno\n"
		"ausrc_format\t\ts16\n"
		"auplay_format\t\ts16\n"
		"audio_buffer\t\t20-160\n"
		"audio_jitter_buffer_type\tadaptive\n"
		"audio_jitter_buffer_delay\t5-20\n"
		"rtp_stats\t\tno\n"
		"opus_bitrate\t\t28000\n"
		"opus_stereo\t\tno\n"
		"opus_sprop_stereo\tno\n"
		"dns_fallback\t\t8.8.8.8:53\n"
		/* codec preference = load order: Opus first, G.711 fallback */
		"module\t\t\topus" MOD_EXT "\n"
		"module\t\t\tg711" MOD_EXT "\n"
		"module\t\t\tauconv" MOD_EXT "\n"
		"module\t\t\tauresamp" MOD_EXT "\n"
		"module\t\t\t%s" MOD_EXT "\n"
		"module\t\t\tstun" MOD_EXT "\n"
		"module\t\t\tturn" MOD_EXT "\n"
		"module\t\t\tice" MOD_EXT "\n"
		"module\t\t\tsrtp" MOD_EXT "\n"
		"module\t\t\tdtls_srtp" MOD_EXT "\n"
		"module\t\t\tnetroam" MOD_EXT "\n",
		ad, ad, ad, ad))
		return NULL;

	out = dup_cstr(cfg);
	mem_deref(cfg);
	return out;
}


SP_API int sp_start(const char *config, const char *user_agent,
		    sp_event_cb cb)
{
	int err;

	if (sp.started)
		return EALREADY;

	memset(&sp, 0, sizeof(sp));
	sp.cb = cb;
	sp.sip_trace = getenv("SP_SIP_TRACE") != NULL;
	sp.user_agent = dup_cstr(user_agent ? user_agent : "Softphone");
	sp.config = config ? dup_cstr(config) : sp_default_config();
	if (!sp.config || !sp.user_agent) {
		err = ENOMEM;
		goto out;
	}

	mtx_init(&sp.lock, mtx_plain);
	mtx_init(&sp.api, mtx_plain);
	cnd_init(&sp.cond);

	err = thread_create_name(&sp.thread, "sp_sip", sip_thread, NULL);
	if (err)
		goto out;

	mtx_lock(&sp.lock);
	while (!sp.init_done)
		cnd_wait(&sp.cond, &sp.lock);
	err = sp.init_err;
	mtx_unlock(&sp.lock);

	if (err) {
		thrd_join(sp.thread, NULL);
		mtx_destroy(&sp.lock);
		mtx_destroy(&sp.api);
		cnd_destroy(&sp.cond);
	}

 out:
	if (err) {
		free(sp.config);
		free(sp.user_agent);
		sp.config = sp.user_agent = NULL;
	}
	return err;
}


static int do_stop(struct args *a)
{
	(void)a;
	ua_stop_all(true);
	re_cancel();
	return 0;
}


SP_API void sp_stop(void)
{
	if (!sp.started)
		return;

	(void)run(do_stop, NULL);

	mtx_lock(&sp.api);
	sp.started = false;
	mtx_unlock(&sp.api);

	thrd_join(sp.thread, NULL);

	mtx_destroy(&sp.lock);
	mtx_destroy(&sp.api);
	cnd_destroy(&sp.cond);
	free(sp.config);
	free(sp.user_agent);
	sp.config = sp.user_agent = NULL;
	sp.cb = NULL;
}


/* ---- accounts ------------------------------------------------------- */

static int do_account_add(struct args *a)
{
	struct ua *ua = NULL;
	struct account *acc;
	int err;

	err = ua_alloc(&ua, a->s1);
	if (err)
		return err;

	acc = ua_account(ua);
	account_set_answermode(acc, ANSWERMODE_MANUAL);

	/* Behind NAT the local address (e.g. 192.168.x.x) in the Contact is
	 * unreachable for the server, so incoming calls fail (Twilio 32011).
	 * Like Linphone, register the public address the server reports in
	 * Via received/rport instead. Can be overridden with ;sipnat=... */
	if (!account_sipnat(acc))
		(void)account_set_sipnat(acc, "rport");

	if (a->s2 && a->s2[0])
		account_set_auth_pass(acc, a->s2);
	copy_out(a->out, a->outsz, account_aor(acc));

	if (account_regint(acc) > 0)
		err = ua_register(ua);

	return err;
}


SP_API int sp_account_add(const char *aor_line, const char *password,
			  char *aor_out, size_t aor_out_size)
{
	struct args a = { .s1 = aor_line, .s2 = password, .out = aor_out,
			  .outsz = aor_out_size };
	return aor_line ? run(do_account_add, &a) : EINVAL;
}


static int do_account_remove(struct args *a)
{
	struct ua *ua = uag_find_aor(a->s1);

	if (!ua)
		return ENOENT;

	/* Do NOT call ua_unregister() first: if a REGISTER is still pending,
	   sipreg_unregister() starts a second request on the same sipreg, and
	   when one finishes the sipreg is freed while the other still uses it
	   (use-after-free -> crash). Destroying the UA lets libre's sipreg
	   destructor wait for the pending request and unregister safely. */
	mem_deref(ka_find(account_aor(ua_account(ua))));
	(void)ua_destroy(ua);
	return 0;
}


SP_API int sp_account_remove(const char *aor)
{
	struct args a = { .s1 = aor };
	return aor ? run(do_account_remove, &a) : EINVAL;
}


static int do_account_register(struct args *a)
{
	struct ua *ua = uag_find_aor(a->s1);

	if (!ua)
		return ENOENT;

	if (a->i)
		return ua_register(ua);  /* replaces the sipreg: safe */

	/* see do_account_remove(): only unregister when no REGISTER can be
	   pending, otherwise stop retrying and let the server expire it */
	if (ua_isregistered(ua))
		ua_unregister(ua);
	else
		ua_stop_register(ua);
	return 0;
}


SP_API int sp_account_register(const char *aor)
{
	struct args a = { .s1 = aor, .i = 1 };
	return aor ? run(do_account_register, &a) : EINVAL;
}


SP_API int sp_account_unregister(const char *aor)
{
	struct args a = { .s1 = aor, .i = 0 };
	return aor ? run(do_account_register, &a) : EINVAL;
}


static int do_account_is_registered(struct args *a)
{
	struct ua *ua = uag_find_aor(a->s1);

	if (!ua)
		return -ENOENT;

	return ua_isregistered(ua) ? 1 : 0;
}


SP_API int sp_account_is_registered(const char *aor)
{
	struct args a = { .s1 = aor };
	int r;

	if (!aor)
		return -EINVAL;

	r = run(do_account_is_registered, &a);
	return r == EAGAIN ? -EAGAIN : r;
}


/* ---- calls ---------------------------------------------------------- */

static struct call *find_call(const char *id)
{
	return id ? uag_call_find(id) : NULL;
}


static int do_call(struct args *a)
{
	struct ua *ua = uag_find_aor(a->s1);
	struct call *call = NULL;
	char *uric = NULL;
	struct pl pl;
	int err;

	if (!ua)
		return ENOENT;

	pl_set_str(&pl, a->s2);
	err = account_uri_complete_strdup(ua_account(ua), &uric, &pl);
	if (err)
		return err;

	err = ua_connect(ua, &call, NULL, uric, VIDMODE_OFF);
	if (!err)
		copy_out(a->out, a->outsz, call_id(call));

	mem_deref(uric);
	return err;
}


SP_API int sp_call(const char *aor, const char *uri,
		   char *call_id_out, size_t call_id_out_size)
{
	struct args a = { .s1 = aor, .s2 = uri, .out = call_id_out,
			  .outsz = call_id_out_size };
	return (aor && uri) ? run(do_call, &a) : EINVAL;
}


static int do_answer(struct args *a)
{
	struct call *call = find_call(a->s1);

	return call ? ua_answer(call_get_ua(call), call, VIDMODE_OFF)
		    : ENOENT;
}


SP_API int sp_answer(const char *call_id)
{
	struct args a = { .s1 = call_id };
	return run(do_answer, &a);
}


static int do_hangup(struct args *a)
{
	struct call *call = find_call(a->s1);

	if (!call)
		return ENOENT;

	ua_hangup(call_get_ua(call), call, (uint16_t)a->i, NULL);
	return 0;
}


SP_API int sp_hangup(const char *call_id, int scode)
{
	struct args a = { .s1 = call_id, .i = scode };
	return run(do_hangup, &a);
}


static int do_hold(struct args *a)
{
	struct call *call = find_call(a->s1);

	return call ? call_hold(call, a->i != 0) : ENOENT;
}


SP_API int sp_hold(const char *call_id, int hold)
{
	struct args a = { .s1 = call_id, .i = hold };
	return run(do_hold, &a);
}


static int do_mute(struct args *a)
{
	struct call *call = find_call(a->s1);

	if (!call || !call_audio(call))
		return ENOENT;

	audio_mute(call_audio(call), a->i != 0);
	return 0;
}


SP_API int sp_mute(const char *call_id, int mute)
{
	struct args a = { .s1 = call_id, .i = mute };
	return run(do_mute, &a);
}


static int do_dtmf(struct args *a)
{
	struct call *call = find_call(a->s1);
	int err;

	if (!call)
		return ENOENT;

	err  = call_send_digit(call, a->c);
	err |= call_send_digit(call, KEYCODE_REL);  /* end of tone */
	return err;
}


SP_API int sp_dtmf(const char *call_id, char digit)
{
	struct args a = { .s1 = call_id, .c = digit };

	if (!digit || !strchr("0123456789*#ABCDabcd", digit))
		return EINVAL;

	return run(do_dtmf, &a);
}


static int do_transfer(struct args *a)
{
	struct call *call = find_call(a->s1);
	char *uric = NULL;
	struct pl pl;
	int err;

	if (!call)
		return ENOENT;

	pl_set_str(&pl, a->s2);
	err = account_uri_complete_strdup(ua_account(call_get_ua(call)),
					  &uric, &pl);
	if (!err)
		err = call_transfer(call, uric);

	mem_deref(uric);
	return err;
}


SP_API int sp_transfer(const char *call_id, const char *uri)
{
	struct args a = { .s1 = call_id, .s2 = uri };
	return uri ? run(do_transfer, &a) : EINVAL;
}


static int do_transfer_attended(struct args *a)
{
	struct call *call   = find_call(a->s1);
	struct call *target = find_call(a->s2);

	return (call && target) ? call_replace_transfer(call, target)
				: ENOENT;
}


SP_API int sp_transfer_attended(const char *call_id,
				const char *target_call_id)
{
	struct args a = { .s1 = call_id, .s2 = target_call_id };
	return run(do_transfer_attended, &a);
}


/* ---- misc ----------------------------------------------------------- */

static int do_set_dnd(struct args *a)
{
	sp.dnd = a->i != 0;
	return 0;
}


SP_API int sp_set_dnd(int enabled)
{
	struct args a = { .i = enabled };
	return run(do_set_dnd, &a);
}


static int do_set_sip_trace(struct args *a)
{
	sp.sip_trace = a->i != 0;
	return 0;
}


SP_API int sp_set_sip_trace(int enabled)
{
	struct args a = { .i = enabled };
	return run(do_set_sip_trace, &a);
}
