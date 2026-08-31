#ifndef curl_bridge_h
#define curl_bridge_h

#include <stddef.h>

typedef void *CurlHandle;

typedef size_t (*CurlBridgeWriteFn)(const void *ptr, size_t size, size_t nmemb, void *userdata);

typedef int (*CurlBridgeProgressFn)(void *clientp,
                                    long long dltotal, long long dlnow,
                                    long long ultotal, long long ulnow);

void        curl_bridge_global_init(void);
CurlHandle  curl_bridge_init(void);
void        curl_bridge_cleanup(CurlHandle h);

void        curl_bridge_set_url(CurlHandle h, const char *url);
void        curl_bridge_set_user_agent(CurlHandle h, const char *ua);
void        curl_bridge_set_follow_redirects(CurlHandle h);
void        curl_bridge_set_timeout(CurlHandle h, long secs);

/// Enables full TLS peer+host verification against the given CA bundle (bundled
/// cacert.pem). Unlike the sibling projects (oldpipe/podcold/reddiold) there is
/// deliberately NO noverify escape hatch here: githubold sends a Personal Access
/// Token on every request, so an unverified connection would leak the token to
/// any MITM on the network path.
void        curl_bridge_set_cainfo(CurlHandle h, const char *path);

/// HTTP method for write actions ("POST", "PATCH", "PUT", "DELETE").
/// GET is the default and needs no call.
void        curl_bridge_set_method(CurlHandle h, const char *method);

/// Request body. Copied by libcurl (CURLOPT_COPYPOSTFIELDS), so the caller's
/// buffer does not need to outlive the call. POSTFIELDSIZE is set first so
/// bodies containing NUL bytes are handled correctly.
void        curl_bridge_set_body(CurlHandle h, const void *bytes, size_t len);

/// Transparent gzip/deflate. GitHub JSON compresses ~5-8x, a large win on
/// A5/A6 hardware over slow links. Requires libcurl built with zlib (-lz).
void        curl_bridge_set_accept_encoding(CurlHandle h);

void        curl_bridge_set_write_fn(CurlHandle h, CurlBridgeWriteFn fn, void *userdata);

/// Response-header callback — needed for ETag (conditional requests return 304,
/// which does NOT count against the rate limit) and x-ratelimit-* tracking.
void        curl_bridge_set_header_fn(CurlHandle h, CurlBridgeWriteFn fn, void *userdata);

void        curl_bridge_set_progress_fn(CurlHandle h, CurlBridgeProgressFn fn, void *clientp);

/// Adds a raw request header line (e.g. "Authorization: Bearer ..."). May be
/// called repeatedly; the list is freed in curl_bridge_cleanup.
void        curl_bridge_add_header(CurlHandle h, const char *header);

int         curl_bridge_perform(CurlHandle h);
long        curl_bridge_response_code(CurlHandle h);
const char *curl_bridge_strerror(int code);

#endif /* curl_bridge_h */
