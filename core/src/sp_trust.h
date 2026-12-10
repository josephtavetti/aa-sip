#ifndef SP_TRUST_H
#define SP_TRUST_H

#include <openssl/ssl.h>

/** Make TLS server verification use the OS trust store (Apple, Windows).
 *  @return 0 on success, otherwise an errno-style code. */
int sp_trust_setup(SSL_CTX *ctx);

#endif
