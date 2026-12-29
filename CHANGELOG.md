# Changelog

## Unreleased

- Classes that only this package uses are now `internal`: `HTTPClientUrl`, `HttpExchangeHandler` and `HttpWebSocketAdapter`, and with the first the class method `HTTPClient urlParts:`. The compiler refuses their names in another package (E0401, E0403 for the method). `HTTPClient parseUrl:` stays as it was. The next release therefore needs a new series, 0.6.0 (BT-7390).

## 0.5.0

A limit for WebSocket messages, and no request headers kept by a WebSocket
connection. It uses Buccaneer 0.1.15.

- **Change in behaviour: a raise in `onOpen:request:` closes the connection
  with 1011 and logs the error**, where the connection's process crashed. Its
  crash report could print the request.
- **`#maxMessageSize`** (new option of `HTTPServer`): the largest WebSocket
  message a client may send, in bytes, in one frame or in fragments, also as a
  `withArgs:` argument of a supervised server. A larger one ends the connection
  with close code 1009 at the frame that goes past it, not once all of it has
  arrived. The default stays 8 MB, the limit of a request body.
- **A WebSocket connection no longer keeps the upgrade request**, whose headers
  can hold cookies and tokens, so a crash report doesn't print them. Only what
  the handler keeps in `onOpen:request:` stays.
- **An unfinished WebSocket message takes memory in proportion to its bytes**,
  whatever the size of the pieces it arrives in (Buccaneer 0.1.15).
- The metadata of Buccaneer's `[buccaneer, websocket, stop]` telemetry event has
  no `#conn` any more.

## 0.4.1

**A server with a wrong option value now refuses to start**, with a `type_error`.

- **A wrong option value raises a `type_error`**, also from a supervised
  server's `withArgs:`. A supervised server started with `#bodyTimeout` `0`,
  `-1` or `"60s"`, and failed requests with a body. A `#errorResponse` that is
  no block was accepted, and the default answers were sent. A `#bind` that is
  no String, or an `#owner` that is no actor or Pid, raised an
  `HTTPServerStartError` naming an internal method. A
  supervised server with a `#handler` that can't answer requests started and
  answered 500.
- **`#acceptors`** (new option of `HTTPServer`): the number of processes
  waiting for new connections, also as a `withArgs:` argument of a supervised
  server. The default stays 100, a few hundred processes; `4` makes that about
  20, for a local or low-traffic server. Each acceptor allows 16,384 simultaneous
  connections, so fewer acceptors lower that limit too.

## 0.4.0

Server lifetime, start errors and hot reload. It needs Beamtalk 0.10.0 or later (`min-beamtalk`); 0.9.0 is not supported.

- **Change in behaviour: a whole request body must arrive within 60 s** when
  the server or `req body` reads it (with Buccaneer's `readAll:`). Before,
  only each read was limited, so an 8 MB upload at under about 1.1 Mbit/s no
  longer goes through by default. The new `#bodyTimeout` option of
  `HTTPServer` (milliseconds) sets the limit. `req readChunk` is not held to
  it.
- **A request body that does not arrive in time answers 408**, shaped by
  `#errorResponse` with the new reason `#bodyTimeout`, and closes the
  connection. It answered 500 before. An `#errorResponse` block that matches
  every `HTTPServerAnswerReason` needs the new case.
- **An answer of the server's own has one `connection` header at most.** A
  408 and a 413 say `connection: close`, as the server closes after them; an
  `#errorResponse` block's other `connection` headers are dropped.
- **HTTP/2 uploads over 16 KiB work, in both directions.** `HTTPServer`
  answered 413 to one, and `HTTPClient`'s could stall until the request timed
  out.
- **A request on a kept-alive connection no longer waits about 44 ms.**
  `HTTPClient` wrote a request in pieces, which TCP held back until the server
  acknowledged the first (measured on Linux: every HTTP/1.1 request on a
  reused connection, and some HTTP/2 requests with a body).
- **A CR or LF in a request's method, target, host or header line is
  refused** by `HTTPClient`, not written to the wire.
- **A failed client request keeps its cause.** `HTTPClient` now answers an
  `HTTPTransportError` (an `Error`) whose `reason` is `{cause, phase}`, such
  as `{#econnrefused, #connect}` or `{#timeout, #request}`, so a caller need
  not match the words of the message. The message is unchanged.
- **A failed start names its cause again** on Beamtalk 0.10.0: `HTTPServerStartError reason` held the underlying
  exception instead of the Symbol, such as `#eaddrinuse`.
- **The cause of a failed start is no longer read from the error's text.**
  It is the `reason` of Catalina's `ListenerError`, which needs Catalina
  0.2.11; this package now builds on Buccaneer 0.1.13 and Mint 0.2.4, which
  also carry the HTTP/2, kept-alive and body-deadline changes above.
  Where no error in the chain records a reason, the cause is the original
  `Exception`.
- **The port ends with the server.** When an `HTTPServer` actor was killed,
  its engine kept listening. The two are now linked, so the port is freed
  however the actor ends, and the actor ends if its engine does.
- **`#owner => anActorOrPid`** (new option): the server stops when that
  process ends, by a stop, a crash or a kill. Without it a server still
  outlives the process that started it.
- **`HTTPServerStartError`** (new): what `start:handler:` raises when it
  can't start. Its `reason` is `{cause, bind, port}`, such as
  `{#eaddrinuse, "127.0.0.1", 8080}`. It is an `InstantiationError`, so code
  that catches that class still does; its `kind` is `#signal`.
- **A server survives reloads of `HTTPServer` itself.** It held a block of its
  own class, so after two reloads every request was a 500, whatever the
  handler. The docs now recommend a value answering `handle:` for services,
  because a handler block has the same limit. A server whose handler block
  has lost its code answers 500 and logs why, once.
- **`HTTPRouter handle:`** (new): a router answers a request, so such a value
  can build its routes per request.
- `HTTPServer` is now a `Server` (a subclass of `Actor`).
- **`#errorResponse => block`** (new option): the application shapes the
  answers the server gives by itself (400, 413, 500, and a router's 404 and
  405). The block gets the status and an `HTTPServerAnswerReason`. The
  default answers are unchanged.

## 0.3.11

Patch release. Builds on Buccaneer 0.1.11 (with Catalina 0.2.10 and hpack 0.1.2) and Mint 0.2.3, so beamtalk-http resolves with the current versions of its server and client stacks. Through Catalina 0.2.10, a server connection's idle read timeout no longer fires up to 1 ms early. No API change.

## 0.3.10

Patch release. `HttpExchangeAdapter class>>responseHeaders:` takes `List(List(String | Binary))`, the header type `HTTPResponse` declares, instead of `List(List(String))`. The current Beamtalk type checker compares a list's element types (BT-6350), so 0.3.9 fails to build with it. The method only turns each header pair into a tuple, so there is no behaviour change. Tests that passed a handler block answering `nil`, or a `String | Binary` body to `++`, now use well-typed values. No assertion changed.

## 0.3.9

Patch release. `HttpChunkWriter`'s `sendChunk:` and `finish` declare
`Result(Nil, Object)` (BT-6355), which the current Beamtalk type checker
needs; the values returned are unchanged. The source is reformatted for
the width-100 formatter, and CI builds against the nightly Beamtalk
channel.

## 0.3.8

Patch release. `test/httpclient_test.bt` reaches `HTTPClient`'s `new` guard
through a dynamic send, so the suite builds and tests on the current
Beamtalk compiler, which rejects `new` on an Actor subclass at compile
time (BT-5812, BT-5874). No library behaviour change.

## Unreleased

### HTTPRequest bodyBytes: the raw body, no UTF-8 check (BT-4500)

`HTTPRequest bodyBytes -> Binary` answers the request body as raw bytes.
`body` must validate all of it to decide String or Binary (about 50 µs on
a 64 KiB body); a handler that only forwards or stores the bytes can skip
that cost. It reads like `body` (lazily from the exchange in the connection
process, the buffered body otherwise; a `withBody:` String answers its
bytes), and the two share one read per request. `body` itself is unchanged
apart from that: a second `body` call on a live exchange now answers the
same bytes instead of the empty remainder.

### Server: fewer per-request costs on body-reading handlers (BT-4500)

The Buccaneer adapter skips its post-handler body drain when the exchange
reports `bodyComplete` (Buccaneer after #39; an older Buccaneer keeps the
drain), and the drain no longer runs the UTF-8 check on bytes it discards.
Behaviour and API are unchanged.

### HTTPClient runs on Mint; gun is removed

`HTTPClient` now performs requests through
[Mint](https://github.com/jamesc/beamtalk-mint), a pure-Beamtalk
HTTP/1.1 and HTTP/2 client, instead of gun. `native/beamtalk_http.erl`
(and its `beamtalk_http_tests` / `beamtalk_http_response` companions)
is deleted, gun and cowlib leave `beamtalk.toml`/`beamtalk.lock`, and
the client helpers live in `src/httpclient.bt` with BUnit coverage in
`test/httpclient_utils_test.bt`. The public API is unchanged: the same
one-shot verbs, `request:url:options:` (`#headers`/`#body`/`#timeout`/
`#maxBodyBytes`) and the persistent `spawnWith:` style, with the same
`Result` / `type_error` outcomes.

Behaviour notes:

- **`https` negotiates H1 and H2.** Plain `http` uses `MintHTTP1`;
  `https` offers both `h2` and `http/1.1` over ALPN with gun's
  verification (`verify_peer` against the system CA bundle, SNI,
  HTTPS hostname check) and runs the negotiated protocol.
- **Persistent clients reuse one connection.** Instance requests share
  the actor's Mint connection across calls (reconnecting when the
  server closed it); one-shot class methods still connect per request.
- **Timeouts.** The `#timeout` option still bounds a request, but the
  connect phase now shares the request timeout instead of gun's
  dedicated 2s connect / 5s TLS-handshake caps. DNS resolution,
  socket connect, the H2 handshake, the stream and a single
  idempotent retry all draw from the one budget: each phase gets
  what is left when it starts.
- **`maxBodyBytes` is enforced after the body arrives.** Mint delivers
  whole bodies, so an over-large body is still downloaded before it is
  refused, where gun aborted the transfer mid-stream.
- **Request options are strict.** Keys beyond `#headers`, `#body`,
  `#timeout` and `#maxBodyBytes` raise a `type_error` (gun silently
  ignored them), and header names/values containing CR or LF raise
  instead of being spliced raw into the request.
- **Persistent retry is idempotent-only.** A reused connection that
  drops mid-request retries once over a fresh connection for idempotent
  methods (GET, HEAD, OPTIONS, TRACE, DELETE, PUT); POST and PATCH
  return the failure instead of risking a double submit.

## 0.3.0 (unreleased)

### Breaking: the server runs on Buccaneer only; cowboy is removed

`HTTPServer` now always serves through
[Buccaneer](https://github.com/jamesc/beamtalk-buccaneer), a pure-Beamtalk
HTTP/1.1, HTTP/2 and WebSocket engine (a port of Elixir's Bandit). In 0.2
Buccaneer was opt-in behind `#backend => #buccaneer`, and cowboy was the
default. cowboy and ranch are no longer dependencies: the only native
dependency left is gun (with cowlib), for `HTTPClient`.

The same handlers, routers, plugs and tests run unchanged. What changes
for code that used the 0.2 default:

- **`#backend` option and `BEAMTALK_HTTP_BACKEND` are removed.** There
  is one engine, so there is nothing to select. Like any other unknown
  option, a `#backend` key is ignored. To keep cowboy, pin `http = "0.2.0"`.
- **`HTTPServer` is a plain Beamtalk actor.** It owns the Buccaneer server
  directly. The internal `HTTPBuccaneerServer` class is gone, and
  `HTTPServer start:handler:options:` always answers an `HTTPServer`.

### Behaviour differences from the 0.2 cowboy server

- **Response compression is on by default.** A request whose
  `accept-encoding` allows it gets a compressed body (zstd on OTP 28+, then
  gzip, x-gzip, deflate), and every response but a 204 carries
  `vary: accept-encoding`. cowboy sent bodies identity-encoded unless a
  handler compressed them. A handler opts a response out by setting its own
  `content-encoding`, a strong `etag` or `cache-control: no-transform`.
  `HTTPServer` does not expose Buccaneer's `#compress` switch yet. `HTTPClient`
  sends no `accept-encoding` unless you add one, so it still gets plain
  bodies by default.
- **Request bodies are capped at 8 MB.** `req body` answers 413 past it;
  cowboy read bodies of any size. `req readChunk` streams larger bodies in
  parts. Block and router handlers read the body lazily (on first
  `req body`); `HTTPHandler` actors still get the whole body before they
  are called.
- **Repeated request headers stay separate** `#(name, value)` pairs in
  `req headers`; cowboy joined them into one value with `", "`.
- **Bad input answers 400 without running the handler**: malformed
  percent-encoding or invalid UTF-8 in the query, an invalid UTF-8 header
  value, malformed chunk framing. cowboy crashed some of these into a 500.
  The query 400's body is `Bad Request: invalid UTF-8 in query` (cowboy's
  was `... in query_value`).
- **Streaming, files and WebSocket work.** `HTTPResponse streamWith:`,
  `file:`, `file:offset:length:` and `upgradeWebSocket:` were 500s on
  cowboy; they are served now.
- **Start-time failures are catchable.** An invalid handler raises a
  `type_error` before anything starts, and a port already in use raises an
  `Error` that `on:do:`/`Result tryDo:` can catch; on cowboy the native
  listener failure crashed the starting process.
- **Response headers.** The engine adds `date` and `content-length` as
  cowboy did, but no `server` header (cowboy sent `server: Cowboy`).
- **Request limits** follow Bandit's defaults: a 10,000-byte request line
  and header line, at most 50 request headers, and unlimited requests per
  keep-alive connection. cowboy's defaults were an 8,000-byte request
  line, 100 headers and 1,000 requests per connection.

### Other changes

- `HTTPRouter` matching is now written in Beamtalk (it was the native
  `beamtalk_http_router` module). Routes, parameters, wildcards and the
  404/405 answers behave as before. `HTTPRouter>>match:path:` answers
  `{#ok, handler, params}`, `#method_not_allowed` or `#not_found`.
- The client test suite runs against a Buccaneer-backed BUnit fixture
  (`HTTPTestServer`) instead of a cowboy test server. The cowboy server's
  and router's EUnit suites are now BUnit tests.
- Removed native modules: `beamtalk_http_server`,
  `beamtalk_http_server_handler`, `beamtalk_http_router` and the cowboy
  test server. The remaining native modules (`beamtalk_http`,
  `beamtalk_http_text`, `beamtalk_http_response`) belong to the gun client.
- gun's cowlib is now locked at 2.13.0, the version gun 2.1.0 asks for;
  cowboy had pulled it up to 2.21.0.
