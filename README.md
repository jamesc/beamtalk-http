# beamtalk-http

HTTP client and server library for [Beamtalk](https://beamtalk.dev).

Built on [mint](https://github.com/jamesc/beamtalk-mint) (client, a
pure-Beamtalk HTTP/1.1 and HTTP/2 engine) and
[Buccaneer](https://github.com/jamesc/beamtalk-buccaneer) (server), a
pure-Beamtalk HTTP/1.1, HTTP/2 and WebSocket engine. Since 0.3.0 the
server no longer uses cowboy, and the client no longer uses gun; see
the [CHANGELOG](CHANGELOG.md) for what changed.

## Installation

Add the dependency to your `beamtalk.toml`:

```toml
[dependencies]
http = "0.5.0"
```

Then run:

```bash
beamtalk build
```

## Usage

### HTTP Client (one-shot)

```beamtalk
resp := (HTTPClient get: "https://httpbin.org/get") unwrap
resp status   // => 200
resp body     // => "..."

resp := (HTTPClient post: "https://httpbin.org/post" body: "{}") unwrap
```

### HTTP Client (persistent actor)

```beamtalk
client := HTTPClient spawnWith: #{
  #baseUrl => "https://api.example.com",
  #headers => #(#("Authorization", "Bearer token")),
  #timeout => 10000
}
resp := (client get: "/users") unwrap
client stop
```

#### When a request fails

A request that gets no response answers `Result error:`. For a failure on
the wire the error is an `HTTPTransportError`, whose `reason` is
`{cause, phase}`:

```beamtalk
(HTTPClient get: "http://127.0.0.1:8080/") ifError: [:e |
  e reason match: [
    {#econnrefused, _} -> Logger warn: "the service is not running";
    {#timeout, #request} -> Logger warn: "it did not answer in time";
    _ -> Logger warn: e message
  ]
]
```

The phase is `#connect` when a connection could not be opened, and
`#request` when the request failed on an open one. The cause is a Symbol:

| Cause | Meaning |
|-------|---------|
| `#econnrefused` | Nothing is listening on the port |
| `#timeout` | The `#timeout` budget ran out |
| `#nxdomain` | The host name does not resolve |
| `#tls_alert` | The TLS handshake failed, e.g. an untrusted certificate |
| `#closed` | The peer closed the connection |
| `#protocol` | The peer's bytes are not valid HTTP |
| `#unknown` | The transport named no reason |

Other reasons of the operating system keep their own names, such as
`#enetunreach`.

### HTTP Server

```beamtalk
srv := HTTPServer start: 8080 handler: [:req |
  req method == "GET" ifTrue: [
    HTTPResponse new: #{ #status => 200, #body => "hello" }
  ] ifFalse: [
    HTTPResponse new: #{ #status => 405, #body => "method not allowed" }
  ]
]
srv port   // => 8080
srv stop
```

A block is fine for a script. For a service, use a value answering `handle:`,
which goes on working when its class is reloaded:

```beamtalk
Value subclass: HelloService
  handle: req :: HTTPRequest -> HTTPResponse =>
    HTTPResponse new: #{ #status => 200, #body => "hello" }

srv := HTTPServer start: 8080 handler: HelloService new
```

See [Handler styles](#handler-styles-value-actor-or-block).

#### Lifetime

The port is bound for as long as the server actor lives, so it is free again
when the server stops, crashes or is killed. To end the server with the actor
that started it, name that actor as its owner:

```beamtalk
Actor subclass: Dashboard
  late state: server :: HTTPServer

  initialize -> Nil =>
    self.server := HTTPServer start: 8080 handler: HelloService new
      options: #{ #owner => self }
    nil
```

It stops when the owner ends, whether by a stop, a crash or a kill. Without
`#owner` it goes on. In a supervision tree, make the server a child instead:

```beamtalk
Supervisor subclass: AppSup
  childSpecs -> List(SupervisionSpec) => #(
    (HTTPServer supervisionSpec
      withId: #http
      withRestart: #permanent
      withArgs: #{ #port => 8080, #handler => HelloService new })
  )
```

#### When it can't start

`start:handler:` raises an `HTTPServerStartError` (an `InstantiationError`)
whose `reason` is `{cause, bind, port}`:

```beamtalk
[HTTPServer start: 8080 handler: HelloService new] on: HTTPServerStartError do: [:e |
  e reason match: [
    {#eaddrinuse, _, port} -> Logger warn: "port {port} is taken";
    _ -> e signal
  ]
]
```

`HTTPServer spawnWith:` and a supervisor raise or answer their own error,
with the same text in its `hint`.

#### Shaping the server's own answers

The server answers some requests by itself, in plain text. The
`#errorResponse` option shapes all of these, for example as JSON. It is a
block that gets the status and the reason and answers an `HTTPResponse`:

```beamtalk
json := [:status :reason |
  HTTPResponse new: #{
    #status => status,
    #headers => #(#("content-type", "application/json")),
    #body => "\{\"error\":\"{reason}\"}"
  }
]
HTTPServer start: 8080 handler: HelloService new options: #{#errorResponse => json}
```

| Status | Reason | When |
|---|---|---|
| 400 | `#invalidQuery` | a query key or value is not valid UTF-8, or has a bad `%` escape |
| 400 | `#invalidHeader` | a header value is not valid UTF-8 |
| 400 | `#invalidBody` | the request body's framing is malformed, found by the server |
| 408 | `#bodyTimeout` | the whole body did not arrive within 60 s (`#bodyTimeout`) |
| 413 | `#bodyTooLarge` | the body is over 8 MB, whether the handler reads it or not |
| 500 | `#handlerFailed` | the handler raised, answered no `HTTPResponse`, or never started its stream |
| 404 | `#notFound` | an `HTTPRouter` has no route for the path and no `notFound:` |
| 405 | `#methodNotAllowed` | an `HTTPRouter` has the path under another method |

The block's response is sent only if its status is 4xx or 5xx (it may be
another one than it was given) and its body is plain: no stream, file or
WebSocket upgrade. If the block raises or answers anything else, the default
goes out and the error is logged. A router's 404 and 405 are shaped in any
handler that passes it the server's request, a value answering `handle:`
included.

Like a handler block, this block is gone once the class that made it has
been reloaded twice; the answers are then the defaults, each logged.

The engine, Buccaneer, sends some answers itself, which the option does not
change: 400 for a request it cannot parse (request line, headers, `host`,
request target, or a refused WebSocket upgrade), 408 for a read timeout, 414
for a request line that is too long, 431 for headers that are too large or
too many, and 500 for a failure of the engine. A malformed body that the
handler itself reads with `req body` or `req readChunk` is one of these 400s.

### Server engine

`HTTPServer` runs on Buccaneer, the only server engine since 0.3.0.
Request handling to know about:

- `req body` is capped at 8 MB (larger bodies answer 413), while
  `req readChunk` streams past that in parts (below).
- The whole body must also arrive within 60 s, or the request answers 408
  and the connection closes. The `#bodyTimeout` option (milliseconds) sets
  another limit; an 8 MB upload in 60 s needs about 1.1 Mbit/s.
  `req readChunk` is not held to it.
- Responses are compressed when the client asks for it: a request with
  `accept-encoding: gzip` (or `deflate`, or `zstd` on OTP 28+) gets an
  encoded body, and responses carry `vary: accept-encoding` (except
  204s). A handler opts one response out by setting its own
  `content-encoding`, a strong `etag` or `cache-control: no-transform`.
- Repeated request headers arrive as separate `#(name, value)` pairs.
- Malformed percent-encoding or invalid UTF-8 in the query, an invalid
  UTF-8 header value and malformed chunk framing answer 400 without
  running the handler.
- The handler is validated at start: a value or actor responding to
  `handle:`, a block, or an `HTTPRouter` (anything else raises a
  `type_error`).
- `#bind` takes IPv4 dotted quads and IPv6 (with `::` compression and
  embedded v4 tails).

cowboy was removed in 0.3.0, along with the `#backend` option. Pin
`http = "0.2.0"` to stay on cowboy.

### Streaming

Handlers answer one `HTTPResponse` value in three shapes. Plain values
go out with `status`/`headers`/`body` as before. The other two stream,
in bounded memory:

```beamtalk
// Chunked: the adapter runs the block in the connection process.
HTTPResponse streamWith: [:resp |
  resp startChunked: 200 headers: #(#("content-type", "text/plain"))
  resp sendChunk: "part 1"
  resp sendChunk: "part 2"
  resp finish]

// Sendfile (a read-and-send loop over TLS): plain values.
(HTTPResponse file: "test/fixtures/stream_file") withStatus: 200
(HTTPResponse file: "test/fixtures/stream_file" offset: 4 length: 6)
  withStatus: 200
```

`startChunked:` answers `Result ok: nil`, or `Result error: #closed`
when the client has gone (as does `sendChunk:`); a second start raises
`AlreadySent`. If the block returns without `finish`, the adapter
finishes the response; if it never calls `startChunked:headers:`, the
request is a 500. A raise after the headers went out cannot become a
500: the connection is closed and the error is logged.

Request bodies stream the same way, for block and router handlers
(which run in the connection process):

```beamtalk
total := 0
done := false
[done] whileFalse: [
  chunk := (req readChunk) unwrap   // empty means end
  chunk isEmpty ifTrue: [done := true] ifFalse: [total := total + chunk size]
]
```

`req body` stays and reads the rest (bounded by 8 MB, 413 past it).

`req body` answers a String when the bytes are valid UTF-8 and a Binary
otherwise, so it checks every byte. A handler that only forwards, stores
or hashes the body (an echo, a binary upload) can call `req bodyBytes`
instead: the raw Binary, with no UTF-8 check and no String retagging. It
reads the same way as `body` (lazily from the connection, or the buffered
body for actors and `withBody:` copies, same 8 MB cap), and the two share
one read, so calling both, in either order, never reads the socket twice.
`req inform: 103 headers: h` sends an interim response (`Result error:
#not_supported` on HTTP/1.0); `100 Continue` goes out automatically on
the first body read. A `handle:` handler (value or actor) gets the whole
body read before it is called.

Every handle here is owner-bound: `readChunk`, `inform:headers:` and
the writer's methods (`startChunked:headers:`, `sendChunk:`, `finish`)
work only in the connection process and raise a clear `#not_owner`
error anywhere else. (`req body` answers the buffered body off-owner,
so actors keep working; without an exchange, as in a hand-built
request, `readChunk` and `inform:headers:` answer `Result error:
#not_supported`.)

### WebSocket

Any handler — value, actor, router or block — upgrades a
connection by answering `HTTPResponse upgradeWebSocket: HandlerClass`:

```beamtalk
HTTPServer start: 8080 handler: [:req |
  HTTPResponse upgradeWebSocket: EchoHandler]
```

`HandlerClass` makes a `WebSocketHandler` Value that runs in the
connection process — no actor per connection, no extra hop per frame.
The handler is its own state: `onOpen:request:` (sent to the class)
answers the first state, and each data callback answers the next:

```beamtalk
sealed Value subclass: EchoHandler
  class onOpen: ws :: WebSocketHandle request: req :: HTTPRequest -> EchoHandler =>
    self new

  onText: text :: String ws: ws :: WebSocketHandle -> EchoHandler =>
    ws sendText: text
    self

  onClose: reason :: Object -> Object => nil
```

`onBinary:` takes the binary frames, `onInfo:` (optional) takes any
other message to the connection process, and `onClose:` (optional)
ends it — `#normal`, `#remote`, `#shutdown`, `#timeout` or
`{#error, reason}`, as the engine reports it. Pings are answered by
the engine itself, so the handler never sees control frames. Frames
go out through `ws` (`sendText:`, `sendBinary:`, `close:`,
`close:`), a handle owned by the connection process that the handler
may keep in a field. Like the streaming handles, it is owner-bound:
anything but the connection process raises `#not_owner`.

`#maxMessageSize` sets the largest message a client may send, in bytes,
whether it comes in one frame or in fragments:

```beamtalk
HTTPServer start: 8080 handler: handler options: #{#maxMessageSize => 65536}
```

A larger one ends the connection with close code 1009 at the frame that
goes past the limit. A single frame that is too large is refused from its
header, before its payload is read. The default is 8 MB, the limit of a
request body, so set it if your messages are small: until a message is
complete, the server holds what has arrived of it, for every connection.
The smallest value is 125, the size a ping may have. The server negotiates
no compression, so a message is never larger than its bytes on the wire.

The upgrade request goes to `onOpen:request:` alone. Keep what you need
of it in a field in `onOpen:request:`, and not the whole request: its headers
can hold cookies and tokens, and a crash report prints the handler's fields.
If `onOpen:request:` raises, the connection closes with 1011 and the error is
logged.

A handler that wants an actor forwards to one itself: create or look
up the actor in `onOpen:`, keep it in a field, and cast each message
to it. The actor pushes back by sending a message to the connection
process (`ws pid`), which arrives in the handler's `onInfo:`. The
actor never touches `ws`:

```beamtalk
class onOpen: ws :: WebSocketHandle request: req :: HTTPRequest -> RoomHandler =>
  room := WsRoomActor spawn
  room join: ws pid!
  (self new withRoom: room) withWsPid: ws pid

onText: text :: String ws: _ws :: WebSocketHandle -> RoomHandler =>
  self room post: text!
  self

onInfo: message :: Object ws: ws :: WebSocketHandle -> RoomHandler =>
  message match: [
    {#roomCast, text} -> ws sendText: (text asStringUnchecked);
    _ -> nil
  ]
  self
```

### HTTP Router

```beamtalk
router := HTTPRouter build: [:r |
  r get: "/hello" handler: [:req |
    HTTPResponse new: #{ #status => 200, #body => "hello world" }
  ]
  r post: "/echo" handler: [:req |
    HTTPResponse new: #{ #status => 200, #body => req body }
  ]
]

srv := HTTPServer start: 8080 handler: router
```

A router holds blocks, so in a service build it per request, in a value:
`handle: req => self router handle: req` (see "Handler styles" below).

### Plug middleware

`Plug`/`PlugChain` compose reusable request/response middleware (JSON body
parsing, auth checks, logging) around a handler, the same "onion" style as
Rack or Express middleware:

```beamtalk
Value subclass: RequestLogger
  call: request :: HTTPRequest next: next :: Block(HTTPRequest, HTTPResponse) -> HTTPResponse =>
    response := next value: request
    Logger info: request method ++ " " ++ request path ++ " -> " ++ response status printString
    response

handler := PlugChain
  chain: #(RequestLogger new)
  handler: [:req | HTTPResponse new: #{ #status => 200, #body => "ok" }]
srv := HTTPServer start: 8080 handler: handler
```

A `PlugChain`'s composed handler is a plain block, so it runs outside the
owning actor's process and stops working once its classes are reloaded twice.
See "Handler styles" below for services and for live, mutable actor state.

### Handler styles: value, actor or block

`HTTPServer` takes three kinds of handler:

| Handler | Runs in | Sees | After its class is reloaded twice |
|---|---|---|---|
| Value answering `handle:` | the connection process | its fields | runs the current code |
| `HTTPHandler` actor | the actor's process, one request at a time | its live state | runs the current code |
| Block, `HTTPRouter`, `PlugChain` | the connection process | what the block captured | every request is a 500 |

**Use a value for a service**, anything that stays up while its code is
upgraded. A block belongs to the version of the module that made it, and the
VM keeps two versions: the second reload of that class removes the block's
code. A `handle:` send finds the current code each time. When a block's code
is gone, the server answers 500 and logs the cause once.

A value can still use a router or a `PlugChain`: it builds them per request,
so their blocks are always the current ones.

```beamtalk
typed Value subclass: UserService
  field: store :: UserStore

  handle: request :: HTTPRequest -> HTTPResponse => self router handle: request

  router -> HTTPRouter =>
    HTTPRouter routes: #(
      HTTPRoute get: "/users/:id" handler: [:req | self show: req]
    )

  show: req :: HTTPRequest -> HTTPResponse =>
    HTTPResponse new: #{ #status => 200, #body => (self.store nameOf: (req param: "id")) }

srv := HTTPServer start: 8080 handler: (UserService store: store)
```

Use an actor when the handler needs live state: `self.field` in a block is
what it was when the block was made, so state attached to an actor after the
server started stays invisible to a block. A value can also hold an actor and
ask it, which leaves the requests concurrent.

Use a block or a router in scripts and tests, or to stream a request body:
a `handle:` handler gets the whole body read before it is called, so
`req readChunk` has nothing left for it.

An actor streams the same way every handler does, with `streamWith:`:
the block is created in the actor but runs in the
connection process. It sees the actor's fields as captured when the block
was made, assigning one raises `actor_state_unreachable`, and a send to
`self` is an ordinary sync message to the actor — so the block can pull
each chunk from the live actor:

```beamtalk
Actor subclass: ReportHandler
  handle: req :: HTTPRequest -> HTTPResponse =>
    HTTPResponse streamWith: [:resp |
      resp startChunked: 200 headers: #(#("content-type", "text/csv"))
      [self hasMoreRows] whileTrue: [resp sendChunk: self nextRows]
      resp finish]
```

## Classes

| Class | Description |
|-------|-------------|
| `HTTPClient` | Actor-based HTTP client for one-shot and persistent requests |
| `HTTPTransportError` | Why a client request failed on the wire |
| `HTTPServer` | HTTP server actor, served by Buccaneer |
| `HTTPServerStartError` | Why a server could not start, and on which address |
| `HTTPServerAnswer` | A response the server gives by itself (`#errorResponse`) |
| `HTTPHandler` | Protocol for a value or actor that handles requests |
| `HTTPRequest` | Incoming HTTP request representation |
| `HTTPResponse` | HTTP response builder |
| `HTTPRouter` | URL routing with method-based dispatch |
| `HTTPRoute` | Individual route definition |
| `HTTPRouteBuilder` | Fluent route builder |
| `Plug` | Protocol for composable request/response middleware |
| `PlugChain` | Composes a list of `Plug`s and a handler into one handler block |

## Development

```bash
just build    # Build the package
just test     # Run tests
just fmt      # Check formatting
just ci       # Full CI check (fmt + build + test)
```

## License

Apache-2.0 -- Copyright 2026 James Casey
