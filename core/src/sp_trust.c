/**
 * sp_trust.c - Verify SIP/TLS server certificates with the operating
 * system's own trust store, so no CA bundle has to be shipped.
 *
 *   Apple (iOS/macOS): OpenSSL hands the peer chain to Security.framework
 *                      (SecTrustEvaluateWithError + SSL policy + hostname).
 *   Windows:           OpenSSL 3.2+ "org.openssl.winstore:" store (system
 *                      certificate store incl. enterprise-deployed roots).
 *   Android / Linux:   CA file / path from the config (see the app).
 *
 * Copyright (c) 2026 Your Company. All rights reserved.
 */
#include <openssl/ssl.h>
#include <openssl/x509.h>
#include <openssl/x509v3.h>
#include <openssl/err.h>
#include <string.h>
#include "sp_trust.h"

#if defined(__APPLE__)
#include <Security/Security.h>
#include <CoreFoundation/CoreFoundation.h>

/* Called by OpenSSL instead of its own chain verification. */
static int apple_verify_cb(X509_STORE_CTX *xctx, void *arg)
{
	SSL *ssl = X509_STORE_CTX_get_ex_data(
		xctx, SSL_get_ex_data_X509_STORE_CTX_idx());
	X509 *leaf = X509_STORE_CTX_get0_cert(xctx);
	STACK_OF(X509) *chain = X509_STORE_CTX_get0_untrusted(xctx);
	CFMutableArrayRef certs = NULL;
	SecPolicyRef policy = NULL;
	SecTrustRef trust = NULL;
	CFStringRef host = NULL;
	char *ip = NULL;
	const char *name = NULL;
	int ok = 0;
	(void)arg;

	if (!leaf)
		goto out;

	certs = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
	if (!certs)
		goto out;

	/* leaf first, then the intermediates the server sent */
	for (int i = -1; i < (chain ? sk_X509_num(chain) : 0); i++) {
		X509 *x = (i < 0) ? leaf : sk_X509_value(chain, i);
		unsigned char *der = NULL;
		int len;
		CFDataRef data;
		SecCertificateRef sc;

		if (i >= 0 && !X509_cmp(x, leaf))
			continue;               /* leaf repeated in chain */

		len = i2d_X509(x, &der);
		if (len <= 0)
			goto out;
		data = CFDataCreate(NULL, der, len);
		OPENSSL_free(der);
		if (!data)
			goto out;
		sc = SecCertificateCreateWithData(NULL, data);
		CFRelease(data);
		if (!sc)
			goto out;
		CFArrayAppendValue(certs, sc);
		CFRelease(sc);
	}

	/* hostname: SNI (DNS names) or the IP that libre asked OpenSSL
	   to check (IP literals get no SNI) */
	if (ssl)
		name = SSL_get_servername(ssl, TLSEXT_NAMETYPE_host_name);
	if (!name && ssl) {
		ip = X509_VERIFY_PARAM_get1_ip_asc(SSL_get0_param(ssl));
		name = ip;
	}
	if (name)
		host = CFStringCreateWithCString(NULL, name,
						 kCFStringEncodingUTF8);

	policy = SecPolicyCreateSSL(true, host);
	if (!policy)
		goto out;

	if (SecTrustCreateWithCertificates(certs, policy, &trust)
	    != errSecSuccess)
		goto out;

	ok = SecTrustEvaluateWithError(trust, NULL) ? 1 : 0;

 out:
	if (!ok)
		X509_STORE_CTX_set_error(xctx, X509_V_ERR_CERT_UNTRUSTED);
	if (trust)  CFRelease(trust);
	if (policy) CFRelease(policy);
	if (host)   CFRelease(host);
	if (certs)  CFRelease(certs);
	OPENSSL_free(ip);
	return ok;
}
#endif


int sp_trust_setup(SSL_CTX *ctx)
{
	if (!ctx)
		return 22; /* EINVAL */

#if defined(__APPLE__)
	SSL_CTX_set_cert_verify_callback(ctx, apple_verify_cb, NULL);
	return 0;
#elif defined(_WIN32)
	if (SSL_CTX_load_verify_store(ctx, "org.openssl.winstore:") != 1) {
		ERR_clear_error();
		return 5;  /* EIO */
	}
	return 0;
#else
	(void)ctx;     /* Android/Linux: CA file from config */
	return 0;
#endif
}
