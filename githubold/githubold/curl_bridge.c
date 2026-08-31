#include "curl_bridge.h"
#include <curl/curl.h>
#include <stdlib.h>

// Wraps the CURL easy handle together with its request-header list. CurlHandle
// (opaque void*) points at one of these rather than a bare CURL*, so that
// curl_slist_free_all can run on cleanup instead of leaking the list.
typedef struct {
    CURL *easy;
    struct curl_slist *headers;
} CurlBridgeCtx;

void curl_bridge_global_init(void) {
    curl_global_init(CURL_GLOBAL_ALL);
}

CurlHandle curl_bridge_init(void) {
    CurlBridgeCtx *ctx = (CurlBridgeCtx *)malloc(sizeof(CurlBridgeCtx));
    if (!ctx) return NULL;
    ctx->easy = curl_easy_init();
    ctx->headers = NULL;
    // Every transfer runs off the main thread. With NOSIGNAL unset libcurl's
    // synchronous resolver arms alarm()/siglongjmp for the timeout, which is
    // undefined on a non-main thread and takes the process down. It also stops
    // a SIGPIPE from a half-closed socket killing the app.
    curl_easy_setopt(ctx->easy, CURLOPT_NOSIGNAL, 1L);
    return ctx;
}

void curl_bridge_cleanup(CurlHandle h) {
    CurlBridgeCtx *ctx = (CurlBridgeCtx *)h;
    if (!ctx) return;
    if (ctx->headers) curl_slist_free_all(ctx->headers);
    curl_easy_cleanup(ctx->easy);
    free(ctx);
}

void curl_bridge_set_url(CurlHandle h, const char *url) {
    curl_easy_setopt(((CurlBridgeCtx *)h)->easy, CURLOPT_URL, url);
}

void curl_bridge_set_user_agent(CurlHandle h, const char *ua) {
    curl_easy_setopt(((CurlBridgeCtx *)h)->easy, CURLOPT_USERAGENT, ua);
}

void curl_bridge_set_cainfo(CurlHandle h, const char *path) {
    CURL *easy = ((CurlBridgeCtx *)h)->easy;
    curl_easy_setopt(easy, CURLOPT_CAINFO, path);
    curl_easy_setopt(easy, CURLOPT_SSL_VERIFYPEER, 1L);
    curl_easy_setopt(easy, CURLOPT_SSL_VERIFYHOST, 2L);
}

void curl_bridge_set_method(CurlHandle h, const char *method) {
    curl_easy_setopt(((CurlBridgeCtx *)h)->easy, CURLOPT_CUSTOMREQUEST, method);
}

void curl_bridge_set_body(CurlHandle h, const void *bytes, size_t len) {
    CURL *easy = ((CurlBridgeCtx *)h)->easy;
    // POSTFIELDSIZE must precede COPYPOSTFIELDS, otherwise libcurl treats the
    // buffer as a NUL-terminated string and truncates binary bodies.
    curl_easy_setopt(easy, CURLOPT_POSTFIELDSIZE, (long)len);
    curl_easy_setopt(easy, CURLOPT_COPYPOSTFIELDS, bytes);
}

void curl_bridge_set_accept_encoding(CurlHandle h) {
    // "" = advertise every encoding this libcurl was built with.
    curl_easy_setopt(((CurlBridgeCtx *)h)->easy, CURLOPT_ACCEPT_ENCODING, "");
}

void curl_bridge_set_follow_redirects(CurlHandle h) {
    CURL *easy = ((CurlBridgeCtx *)h)->easy;
    curl_easy_setopt(easy, CURLOPT_FOLLOWLOCATION, 1L);
    curl_easy_setopt(easy, CURLOPT_MAXREDIRS, 10L);
}

void curl_bridge_set_timeout(CurlHandle h, long secs) {
    curl_easy_setopt(((CurlBridgeCtx *)h)->easy, CURLOPT_TIMEOUT, secs);
}

void curl_bridge_set_write_fn(CurlHandle h, CurlBridgeWriteFn fn, void *userdata) {
    CURL *easy = ((CurlBridgeCtx *)h)->easy;
    curl_easy_setopt(easy, CURLOPT_WRITEFUNCTION, fn);
    curl_easy_setopt(easy, CURLOPT_WRITEDATA, userdata);
}

void curl_bridge_set_header_fn(CurlHandle h, CurlBridgeWriteFn fn, void *userdata) {
    CURL *easy = ((CurlBridgeCtx *)h)->easy;
    curl_easy_setopt(easy, CURLOPT_HEADERFUNCTION, fn);
    curl_easy_setopt(easy, CURLOPT_HEADERDATA, userdata);
}

void curl_bridge_set_progress_fn(CurlHandle h, CurlBridgeProgressFn fn, void *clientp) {
    CURL *easy = ((CurlBridgeCtx *)h)->easy;
    curl_easy_setopt(easy, CURLOPT_NOPROGRESS, 0L);
    curl_easy_setopt(easy, CURLOPT_XFERINFOFUNCTION, fn);
    curl_easy_setopt(easy, CURLOPT_XFERINFODATA, clientp);
}

void curl_bridge_add_header(CurlHandle h, const char *header) {
    CurlBridgeCtx *ctx = (CurlBridgeCtx *)h;
    ctx->headers = curl_slist_append(ctx->headers, header);
    curl_easy_setopt(ctx->easy, CURLOPT_HTTPHEADER, ctx->headers);
}

int curl_bridge_perform(CurlHandle h) {
    return (int)curl_easy_perform(((CurlBridgeCtx *)h)->easy);
}

long curl_bridge_response_code(CurlHandle h) {
    long code = 0;
    curl_easy_getinfo(((CurlBridgeCtx *)h)->easy, CURLINFO_RESPONSE_CODE, &code);
    return code;
}

const char *curl_bridge_strerror(int code) {
    return curl_easy_strerror((CURLcode)code);
}
