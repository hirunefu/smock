// The listeners of the three ports: how each is opened, and what serves the
// connections it accepts.

///|
/// A connection's byte stream, plain TCP or TLS. The code that serves a
/// connection is generic over its stream, and each type it is called with
/// gets a copy of that code in the binary, so every port calls it with
/// `&ByteStream`.
priv trait ByteStream: @io.Reader + @io.Writer + ReadOutput {}

///|
impl ByteStream for @socket.Tcp

///|
impl ByteStream for TlsStream

///|
/// Listens on `port` of every IPv4 address, or logs why it cannot.
async fn listen(
  logger : @log.Logger,
  listener : String,
  port : Int32,
) -> @socket.TcpServer? {
  let address = "0.0.0.0:\{port}"
  try @socket.TcpServer(@socket.Addr::parse(address), reuse_addr=true) catch {
    err => {
      logger.error("cannot listen", fields={
        "listener": Json::string(listener),
        "address": Json::string(address),
        "error": Json::string(err.to_string()),
      })
      None
    }
  } noraise {
    server => Some(server)
  }
}

///|
/// Accepts connections on `listener` and hands each one to `serve`, which
/// serves it in a task of its own, until the task is cancelled.
async fn accept_loop(
  listener : @socket.TcpServer,
  serve : (@socket.Tcp) -> Unit,
) -> Unit {
  for ;; {
    let (conn, _) = listener.accept()
    serve(conn)
  }
}

///|
/// Logs that the listeners `plain` and `tls` are open. Each line names the
/// protocols its port serves: the plain port HTTP/1.1, and HTTP/2 by prior
/// knowledge; the TLS port those of `alpn`, which ALPN offers.
fn log_listening(
  settings : @settings.ServeSettings,
  logger : @log.Logger,
  plain : @socket.TcpServer,
  tls : @socket.TcpServer,
  alpn~ : Array[String],
) -> Unit {
  logger.info("listening", fields={
    "listener": "plain",
    "address": Json::string("0.0.0.0:\{plain.addr.port()}"),
    "protocols": ["http/1.1", "h2c"],
  })
  let tls_fields : Map[String, Json] = {
    "listener": "tls",
    "address": Json::string("0.0.0.0:\{tls.addr.port()}"),
    "protocols": Json::array(alpn.map(protocol => Json::string(protocol))),
  }
  if settings.tls is Some(files) {
    add_file_fields(tls_fields, files)
  }
  logger.info("listening", fields=tls_fields)
}

///|
/// Serves the Admin API on `listener`, each connection in a task of `group`
/// that does not keep the group from ending, until the task is cancelled.
async fn[X] Startup::serve_admin(
  self : Startup,
  group : @async.TaskGroup[X],
  listener : @socket.TcpServer,
) -> Unit {
  let { settings, admin, .. } = self
  accept_loop(listener, conn => {
    group.spawn_bg(no_wait=true, allow_failure=true, () => {
      defer conn.close()
      let _ = serve_connection(
        (conn : &ByteStream),
        settings,
        respond=(stream, request, _, _) => {
          @io.Writer::write(stream, admin.respond(request))
          @http1.keeps_open(request~)
        },
        reject=(stream, status, is_head, _) => {
          @io.Writer::write(stream, admin.reject(status, is_head~))
        },
      )
    })
  })
}

///|
/// Accepts the connections of the listeners `plain` and `tls`, and serves
/// each in a task of `group`, among `connections`, until the task is
/// cancelled, which closes both listeners.
async fn[X] MockPorts::accept(
  self : MockPorts,
  group : @async.TaskGroup[X],
  connections : Connections,
  certificates : Certificates,
  plain : @socket.TcpServer,
  tls : @socket.TcpServer,
) -> Unit {
  @async.with_task_group(listeners => {
    listeners.spawn_bg(() => {
      defer plain.close()
      accept_loop(plain, conn => {
        connections.serve(group, conn, connection => {
          let _ = self.serve((conn : &ByteStream), conn, connection, h2c=true)
        })
      })
    })
    listeners.spawn_bg(() => {
      defer tls.close()
      accept_loop(tls, conn => {
        connections.serve(group, conn, connection => {
          self.serve_tls(conn, connection, certificates)
        })
      })
    })
  })
}

///|
/// Serves `connection`, which the TLS port has accepted as `conn`: its
/// handshake, with the certificate that `certificates` select, then the
/// protocol that ALPN chose, then its close_notify.
///
/// The connection's loop has a task group of its own, which a timeout ends
/// (`Watchdog`). So the handshake before it and the close_notify after it
/// have the group and the watchdog made here, which last as long as the
/// connection.
async fn MockPorts::serve_tls(
  self : MockPorts,
  conn : @socket.Tcp,
  connection : Connection,
  certificates : Certificates,
) -> Unit {
  @async.with_task_group(group => {
    let { idle_timeout_ms, write_timeout_ms, .. } = self.settings
    let watchdog = Watchdog::new(group, write_timeout=write_timeout_ms)
    // A connection that is still in its handshake has sent no request bytes,
    // so the idle timeout bounds the handshake too. It gets the certificate
    // presented when its handshake starts: a later one is for later
    // connections.
    let now = @async.now()
    watchdog.reading(now + idle_timeout_ms.to_int64(), now)
    guard TlsStream::accept(conn, name => certificates.select(name))
      is Some(stream) else {
      return
    }
    watchdog.stop_reading()
    // ALPN chose the protocol: HTTP/2, whose loop reads the preface itself,
    // or HTTP/1.1, which never looks for it.
    let writable = if stream.is_http2() {
      self.serve_http2((stream : &ByteStream), connection, b"")
    } else {
      self.serve((stream : &ByteStream), conn, connection, h2c=false)
    }
    // A reset sends no close_notify: the RST alone ends the connection. Nor
    // does a connection whose client takes nothing more, as after a write
    // timed out, nor one that the drain closes or cuts, whose cancelled task
    // never gets here. Any other has the write timeout for it, as for any
    // write, and closes without it once that has passed.
    if writable {
      watchdog.writing(@async.now())
      stream.shutdown()
    }
  })
}
