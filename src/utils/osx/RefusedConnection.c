#include <errno.h>
#include <sys/socket.h>

// Seen on macOS 27.3: a connection that is refused while it is being made says EISCONN ("is connected") when connect() is called a
// second time, where it used to give the reason. Qt (6.9.3, QNativeSocketEngine) calls it a second time to learn how it went, takes the
// connection for made, sends its request into nothing and waits for the request's own time limit. The server's other address, IPv4
// beside IPv6, is never tried. The socket still knows the reason; this gives it, to every library of the client.
// The socket tells its reason once. Whoever asks again gets EINVAL, as from earlier systems: Qt does ask again after a reset.
//
// The answer changes only for a socket that says it is connected and has nobody at the other end. dyld puts this in the place of
// connect() because the client is linked with this library; it does so for libraries that are there at the start only.
static int connectAndTellTheTruth(int socket, const struct sockaddr *address, socklen_t size)
{
  const int result = connect(socket, address, size);
  if (result == 0 || errno != EISCONN)
    return result;

  struct sockaddr_storage peer;
  socklen_t peerSize = sizeof peer;
  int reason = 0;
  socklen_t reasonSize = sizeof reason;
  if (getpeername(socket, (struct sockaddr *)&peer, &peerSize) == 0)
    errno = EISCONN;
  else
    errno = getsockopt(socket, SOL_SOCKET, SO_ERROR, &reason, &reasonSize) == 0 && reason ? reason : EINVAL;
  return result;
}

__attribute__((used, section("__DATA,__interpose"))) static const struct
{
  const void *with;
  const void *what;
} interposed[] = {{(const void *)connectAndTellTheTruth, (const void *)connect}};
