// Claude Code runs this when a session asks for permission. It passes the request to Topside and
// prints the answer. With no answer it prints nothing, and the prompt in Claude Code goes on as usual.
#include <arpa/inet.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

static int send_all(int s, const char *p, size_t n) {
    while (n > 0) { ssize_t w = write(s, p, n); if (w <= 0) return 0; p += w; n -= (size_t)w; }
    return 1;
}

int main(int argc, char **argv) {
    const char *home = getenv("HOME");
    if (!home) return 0;
    struct sockaddr_un a = { .sun_family = AF_UNIX };
    int n = argc > 1 ? snprintf(a.sun_path, sizeof a.sun_path, "%s", argv[1])
                     : snprintf(a.sun_path, sizeof a.sun_path, "%s/Library/Application Support/Topside/ask.sock", home);
    int s = socket(AF_UNIX, SOCK_STREAM, 0), on = 1;
    if (n >= (int)sizeof a.sun_path || s < 0 || connect(s, (struct sockaddr *)&a, sizeof a) != 0) return 0;
    setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);

    size_t size = 0, room = 1 << 16;
    char *in = malloc(room);
    for (ssize_t r; in && (r = read(0, in + size, room - size)) > 0;) {
        size += (size_t)r;
        if (size == room) { room *= 2; if (room > 64u << 20) return 0; in = realloc(in, room); }
    }
    if (!in) return 0;
    uint32_t length = htonl((uint32_t)size);
    if (!send_all(s, (char *)&length, 4) || !send_all(s, in, size)) return 0;

    char out[4096];
    for (ssize_t r; (r = read(s, out, sizeof out)) > 0;) fwrite(out, 1, (size_t)r, stdout);
    return 0;
}
