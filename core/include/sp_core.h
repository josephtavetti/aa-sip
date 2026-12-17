/**
 * sp_core.h - Softphone core C API
 *
 * A small, stable, FFI-friendly wrapper around baresip/libre (BSD-3-Clause).
 * The Flutter app talks ONLY to this API via dart:ffi.
 *
 * Threading model
 * ---------------
 *  - sp_start() spawns one internal SIP thread that runs the libre main loop.
 *  - Every other sp_* function may be called from any thread; the call is
 *    serialized onto the SIP thread internally.
 *  - Events are delivered through the callback on the SIP thread as a
 *    heap-allocated, NUL-terminated JSON string. The receiver OWNS the string
 *    and must release it with sp_free_string() (this makes it safe for
 *    asynchronous receivers such as Dart's NativeCallable.listener).
 *
 * Identifiers
 * -----------
 *  - An account is identified by its SIP AOR, e.g. "sip:alice@example.com".
 *  - A call is identified by its SIP Call-ID string.
 */
#ifndef SP_CORE_H
#define SP_CORE_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#  define SP_API __declspec(dllexport)
#else
#  define SP_API __attribute__((visibility("default")))
#endif

/** Event callback. `json` must be freed with sp_free_string(). */
typedef void (*sp_event_cb)(char *json);

/* ---- lifecycle ------------------------------------------------------ */

/** Returns a heap-allocated default baresip config for this platform.
 *  Free with sp_free_string(). The app may edit it before sp_start(). */
SP_API char *sp_default_config(void);

/** Initialise and start the SIP thread.
 *  @param config     Full baresip config text (NULL = sp_default_config()).
 *  @param user_agent SIP User-Agent string (NULL = "Softphone").
 *  @param cb         Event callback (may be NULL).
 *  @return 0 on success, otherwise an errno-style code. */
SP_API int  sp_start(const char *config, const char *user_agent,
		     sp_event_cb cb);

/** Stop everything and release all resources. Blocks until done. */
SP_API void sp_stop(void);

/** Release a string returned by this library. */
SP_API void sp_free_string(char *s);

/** Library version string (static, do not free). */
SP_API const char *sp_version(void);

/* ---- accounts ------------------------------------------------------- */

/** Add an account. `aor_line` uses baresip's account syntax, e.g.
 *  "\"Alice\" <sip:alice@example.com;transport=tls>;regint=600"
 *  Registration starts automatically if regint > 0.
 *  @param password   SIP digest password, passed separately so it never has
 *                    to be escaped into the AOR line (NULL = none).
 *  @param aor_out    optional buffer that receives the canonical AOR. */
SP_API int  sp_account_add(const char *aor_line, const char *password,
			   char *aor_out, size_t aor_out_size);
SP_API int  sp_account_remove(const char *aor);
SP_API int  sp_account_register(const char *aor);
SP_API int  sp_account_unregister(const char *aor);
/** 1 = registered, 0 = not registered, <0 = not found */
SP_API int  sp_account_is_registered(const char *aor);

/* ---- calls ---------------------------------------------------------- */

/** Place a call from account `aor` to `uri` ("sip:bob@example.com" or just
 *  "bob"/"1001" which is completed with the account's domain).
 *  @param call_id_out buffer receiving the new Call-ID. */
SP_API int  sp_call(const char *aor, const char *uri,
		    char *call_id_out, size_t call_id_out_size);
SP_API int  sp_answer(const char *call_id);
/** Hang up / reject. scode 0 = default (BYE/CANCEL or 486 Busy). */
SP_API int  sp_hangup(const char *call_id, int scode);
SP_API int  sp_hold(const char *call_id, int hold);
SP_API int  sp_mute(const char *call_id, int mute);
/** Send one DTMF digit: 0-9 * # A-D */
SP_API int  sp_dtmf(const char *call_id, char digit);
/** Blind transfer to `uri`. */
SP_API int  sp_transfer(const char *call_id, const char *uri);
/** Attended transfer: connect `call_id`'s peer with `target_call_id`'s. */
SP_API int  sp_transfer_attended(const char *call_id,
				 const char *target_call_id);

/* ---- misc ----------------------------------------------------------- */

/** Do-not-disturb: new incoming calls are rejected with 480. */
SP_API int  sp_set_dnd(int enabled);
/** Deliver every SIP message (type "SIP") and info-level log lines
 *  (type "LOG") through the event callback. Warnings are always delivered
 *  as "LOG". Also enabled at start when SP_SIP_TRACE is set.
 *  Event: {"type":"SIP","text":"SEND TLS 1.2.3.4:5061 -> ...\nREGISTER ..."} */
SP_API int  sp_set_sip_trace(int enabled);

/** Call when the device switched networks (Wi-Fi <-> mobile data etc.):
 *  rebuilds the SIP transports and registers again immediately. */
SP_API int  sp_network_changed(void);

/** Tests only: moves the wall clock used for keep-alive and
 *  re-registration checks forward by the given number of seconds. */
SP_API int  sp_test_clock_skew(int seconds);

#ifdef __cplusplus
}
#endif

#endif /* SP_CORE_H */
