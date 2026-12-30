// The start-up and the drain of `smock serve`: the listeners, the first
// load of the definitions and the certificates, and the end.

///|
/// Runs `smock serve`: listens on the admin port, loads the definitions and
/// the TLS certificate files, generating a self-signed default certificate
/// without default files, then listens on the plain and the TLS port, and
/// serves until SIGTERM, then drains. SIGINT and SIGHUP end the process at
/// once, without a drain, so that Ctrl-C stops a local smock promptly. The
/// plain and TLS ports serve the same Mocks; the admin port serves the
/// Admin API and the probes, from before the definitions load, so that the
/// startup probe can tell that they have not loaded yet, until the drain
/// ends.
///
/// Returns the exit status: 0 after the drain, and 1 when Admin API
/// authentication is on and no token is set, the definition set is invalid,
/// the default TLS certificate or a Mock's own cannot be loaded, the
/// self-signed certificate cannot be generated, or a port cannot be listened
/// on. Every problem is logged first.
///
/// `stdout` is given in the mockoon log format only, and decides it here:
/// `logger` then writes through it, as the Mockoon-equivalent lines do, and
/// every line is out when `serve` returns.
pub async fn serve(
  settings : @settings.ServeSettings,
  logger : @log.Logger,
  stdout~ : StdoutLines?,
) -> Int32 {
  defer (if stdout is Some(stdout) { stdout.flush() })
  // When the process started, as process_start_time_seconds gives it.
  let started_at = @async.now()
  // Only SIGTERM cancels the program, which starts the drain below. SIGINT
  // and SIGHUP keep their default action: the process ends at once.
  @signal.set_global_cancellation_signals([SIGTERM])
  guard Startup::new(settings, logger, stdout, started_at~) is Some(startup) else {
    return 1
  }
  guard listen(logger, "admin", settings.admin_port) is Some(admin_listener) else {
    return 1
  }
  defer admin_listener.close()
  logger.info("listening", fields={
    "listener": "admin",
    "address": Json::string("0.0.0.0:\{admin_listener.addr.port()}"),
    "protocols": ["http/1.1"],
  })
  // The runtime cancels the whole program on SIGTERM, the one cancellation
  // signal set above. The watcher below notices that and starts the drain,
  // while the server runs protected from the cancellation, so that it can
  // drain and then return its exit status. Catching the cancellation keeps
  // the runtime from ending the process with the signal, so that it exits
  // with that status.
  let status = Ref(0)
  let _ = @async.handle_cancellation(() => {
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        let _ = @async.handle_cancellation(sleep_forever)
        startup.lifecycle.drain()
      })
      group.spawn_bg(() => {
        status.val = @async.protect_from_cancel(() => {
          startup.run(admin_listener)
        })
      })
    })
  })
  status.val
}

///|
/// What `serve` makes before the definitions load, for `Startup::run` to
/// serve with.
priv struct Startup {
  settings : @settings.ServeSettings
  logger : @log.Logger
  /// What `logger` writes through in the mockoon log format, and only then.
  stdout : StdoutLines?
  lifecycle : Lifecycle
  admin : Admin
  /// The settings of the Journal that records the requests to the Mocks.
  journal : @engine.JournalSettings
  /// The bound on the per-Session state of the whole process.
  state_max_bytes : Int32
  /// The environment variables templates may read.
  template_env : @template.Env
  /// The process generator.
  rand : @prng.Generator
  /// `smock_definition_reloads_total`, by result.
  reloads : @metrics.Counter
  traffic : Traffic
  /// The watch of the definitions directory, if there is one.
  watch : @watch.Watch?
  /// The watch of the certificate and key files, if there are any.
  tls_watch : @watch.Watch?
}

///|
/// Makes what the process that started at `started_at` serves with, and
/// registers its metrics. Returns `None`, with why logged, when Admin API
/// authentication is on and no token is set.
async fn Startup::new(
  settings : @settings.ServeSettings,
  logger : @log.Logger,
  stdout : StdoutLines?,
  started_at~ : Int64,
) -> Startup? {
  let token = if settings.admin_auth {
    match read_admin_token(settings, logger) {
      Some(token) => Some(token)
      None => return None
    }
  } else {
    None
  }
  // The environment variables templates may read are read once, here: every
  // load, reload and Ephemeral Stub uses these values.
  let template_env = template_env(settings.template_env)
  let watch = watch_definitions(settings)
  let tls_watch = watch_certificates(settings)
  let rand = process_generator(settings, logger)
  let bounds = byte_bounds(settings)
  logger.info("journal byte bound", fields=bounds.journal.log_fields())
  logger.info("state byte bound", fields=bounds.state.log_fields())
  let journal = @engine.JournalSettings(
    enabled=settings.journal,
    max_entries=settings.journal_max_entries,
    max_bytes=bounds.journal.max_bytes,
    body_limit=settings.journal_body_limit,
  )
  let metrics = @metrics.Registry()
  let build = @buildinfo.current()
  build.register_metric(metrics)
  let reloads = register_reload_metric(metrics)
  let traffic = Traffic::register(metrics)
  let lifecycle = Lifecycle::new()
  let admin = Admin::new(
    lifecycle,
    build,
    metrics~,
    journal_metrics=JournalMetrics::register(metrics),
    state_metrics=StateMetrics::register(metrics),
    process_metrics=ProcessMetrics::register(
      metrics,
      started_at~,
      files=ProcessFiles::of_self(),
    ),
    log_metrics=LogMetrics::register(metrics, stdout),
    logger~,
    token~,
    replica=replica_name(),
    replicas=settings.replicas,
    sessions={
      header: settings.session_header,
      member_name: settings.session_member,
    },
    dates=@http1.DateCache(),
  )
  Some({
    settings,
    logger,
    stdout,
    lifecycle,
    admin,
    journal,
    state_max_bytes: bounds.state.max_bytes,
    template_env,
    rand,
    reloads,
    traffic,
    watch,
    tls_watch,
  })
}

///|
/// Watches the definitions directory, if there is one: without it, there is
/// nothing to watch and nothing to reload. Watching starts before the first
/// load, so that no change made while it reads the files goes unnoticed. A
/// poll first compares a stamp of what a reload reads with the last one, and
/// reads only when it may have changed.
async fn watch_definitions(settings : @settings.ServeSettings) -> @watch.Watch? {
  guard settings.dir is Some(dir) else { return None }
  Some(
    @watch.Watch(stamp=stamp => {
      @defdir.stamp(stamp, dir, body_file_dir=settings.body_file_dir)
    }),
  )
}

///|
/// Watches the certificate and key files, if there are any: all of them in
/// one watch, also from before the first load, and its polls compare a stamp
/// of the files the same way.
async fn watch_certificates(
  settings : @settings.ServeSettings,
) -> @watch.Watch? {
  let pairs = match settings.tls {
    Some(files) => [files, ..settings.tls_mock_certs.values()]
    None => [..settings.tls_mock_certs.values()]
  }
  if pairs.is_empty() {
    return None
  }
  Some(@watch.Watch(stamp=stamp => stamp_pairs(stamp, pairs)))
}

///|
/// The process generator. Its seed is logged, so that a run can be replayed
/// with --seed.
fn process_generator(
  settings : @settings.ServeSettings,
  logger : @log.Logger,
) -> @prng.Generator {
  let seed = match settings.seed {
    Some(seed) => seed
    None => @settings.random_seed()
  }
  let rand = @prng.Generator(seed)
  logger.info("random seed", fields={
    "seed": Json::number(seed.to_double(), repr=seed.to_string()),
  })
  rand
}

///|
/// Sleeps until the task is cancelled.
async fn sleep_forever() -> Unit {
  for ;; {
    @async.sleep(0x7fffffff)
  }
}

///|
/// Serves the Admin API on `admin_listener`, from now until it returns;
/// loads the definitions and the TLS certificates; listens on the plain and
/// the TLS port; serves the Mocks there until the drain starts; and drains.
/// Returns the exit status: 0 after the drain, or 1 when the definition set
/// is invalid, a TLS certificate cannot be loaded or generated, or a port
/// cannot be listened on.
///
/// The drain closes the plain and TLS listeners and the idle connections at
/// once. The responses in progress go on, and end with
/// `Connection: close`; Server-Sent Event streams and delays go on too. Each
/// HTTP/2 connection, idle or not, gets GOAWAY, and closes once its streams
/// have ended (`H2Connection::start_drain`). When none is left, or when the
/// drain timeout expires and cuts those still open and they have ended, the
/// drain ends. The admin port serves throughout, so the probes can be read
/// during the drain.
///
/// In the mockoon log format, when `stdout` is given, the
/// `Server started on port …` line of each Mock comes right after the TLS
/// port's `listening` line, and the `Server stopped` line of each Mock
/// served then right after `drain ended`. A reload writes neither.
async fn Startup::run(
  self : Startup,
  admin_listener : @socket.TcpServer,
) -> Int32 {
  let { settings, logger, lifecycle, .. } = self
  let connections = Connections::new()
  @async.with_task_group(group => {
    // In the mockoon log format, the lines the logger queues are written
    // as they come, until the end. `serve` writes the last ones.
    if self.stdout is Some(stdout) {
      group.spawn_bg(no_wait=true, () => stdout.run())
    }
    // The admin port serves until the end, and neither it nor its
    // connections keep smock from stopping.
    group.spawn_bg(no_wait=true, () => self.serve_admin(group, admin_listener))
    guard self.load_definitions() is Some(snapshot) else { return 1 }
    let engine = @engine.Engine(
      snapshot,
      journal=self.journal,
      env=self.template_env,
      state_max_bytes=self.state_max_bytes,
      header_size_limit=settings.header_size_limit,
      body_limit=settings.body_limit,
    )
    lifecycle.started(engine)
    let ports = self.mock_ports(engine)
    // Without default certificate files, the TLS port presents a
    // self-signed certificate generated for the Hosts served, unless SNI
    // chooses a Mock's own. Every certificate accepts the protocols
    // --tls-http2 gives by ALPN.
    let alpn = tls_alpn(settings.tls_http2)
    guard Certificates::load(
        settings.tls,
        settings.tls_mock_certs,
        alpn~,
        engine~,
        logger~,
        metrics=self.admin.metrics,
      )
      is Some(certificates) else {
      return 1
    }
    guard listen(logger, "plain", settings.port) is Some(plain) else {
      return 1
    }
    guard listen(logger, "tls", settings.tls_port) is Some(tls) else {
      plain.close()
      return 1
    }
    lifecycle.serving()
    // Every listener is open, so a client that connects on reading these
    // lines is served, once the accept loops below take its connection.
    log_listening(settings, logger, plain, tls, alpn~)
    if ports.mockoon is Some(lines) {
      lines.started(plain.addr.port())
    }
    if self.watch is Some(watch) && settings.dir is Some(dir) {
      let reloader = self.reloader(dir, snapshot, ports, certificates)
      group.spawn_bg(no_wait=true, () => reloader.run(watch))
    }
    if self.tls_watch is Some(watch) {
      group.spawn_bg(no_wait=true, () => certificates.run(watch))
    }
    let listening = group.spawn(() => {
      ports.accept(group, connections, certificates, plain, tls)
    })
    lifecycle.wait_for_drain()
    ports.drain(connections, listening)
    0
  })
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
        conn,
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
/// Reads the definitions directory for the first time, or returns `None`
/// when the definition set is invalid, with each of its problems logged.
async fn Startup::load_definitions(self : Startup) -> @definitions.Snapshot? {
  let { settings, .. } = self
  match
    @defdir.load(
      settings.dir,
      body_file_dir=settings.body_file_dir,
      env=self.template_env,
      header_size_limit=settings.header_size_limit,
    ) {
    Ok(snapshot) => Some(snapshot)
    Err(diagnostics) => {
      for diagnostic in diagnostics {
        self.logger.error("invalid definitions", fields={
          "file": Json::string(diagnostic.file),
          "pointer": Json::string(diagnostic.pointer),
          "error": Json::string(diagnostic.message),
        })
      }
      None
    }
  }
}

///|
/// What the plain and the TLS port serve the Mocks of `engine` with. The
/// Mockoon-equivalent lines exist only in the mockoon log format.
fn Startup::mock_ports(self : Startup, engine : @engine.Engine) -> MockPorts {
  {
    engine,
    rand: self.rand,
    settings: self.settings,
    sessions: self.admin.sessions,
    dates: self.admin.dates,
    traffic: self.traffic,
    lifecycle: self.lifecycle,
    logger: self.logger,
    mockoon: match self.stdout {
      Some(stdout) => Some(MockoonLines::new(engine, stdout))
      None => None
    },
  }
}

///|
/// What reloads `dir`, the definitions directory, whose first load gave
/// `snapshot`, into the engine of `ports`. After a new set, `certificates`
/// and the Mockoon-equivalent lines follow it.
fn Startup::reloader(
  self : Startup,
  dir : String,
  snapshot : @definitions.Snapshot,
  ports : MockPorts,
  certificates : Certificates,
) -> Reloader {
  let { engine, mockoon, .. } = ports
  {
    dir,
    body_file_dir: self.settings.body_file_dir,
    engine,
    logger: self.logger,
    reloads: self.reloads,
    last_read: (snapshot.digest, []),
    after_swap: () => {
      certificates.after_swap()
      if mockoon is Some(lines) {
        lines.rebuild(engine)
      }
    },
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
          let _ = self.serve(conn, conn, connection, h2c=true)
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
/// protocol that ALPN chose.
async fn MockPorts::serve_tls(
  self : MockPorts,
  conn : @socket.Tcp,
  connection : Connection,
  certificates : Certificates,
) -> Unit {
  // A connection that is still in its handshake has sent no request bytes,
  // so the idle timeout bounds the handshake too. It gets the certificate
  // presented when its handshake starts: a later one is for later
  // connections.
  let stream = @async.with_timeout_opt(self.settings.idle_timeout_ms, () => {
    TlsStream::accept(conn, name => certificates.select(name))
  })
  guard stream is Some(Some(stream)) else { return }
  // ALPN chose the protocol: HTTP/2, whose loop reads the preface itself, or
  // HTTP/1.1, which never looks for it.
  let writable = if stream.is_http2() {
    self.serve_http2(stream, connection, b"")
  } else {
    self.serve(stream, conn, connection, h2c=false)
  }
  // A reset sends no close_notify: the RST alone ends the connection. Nor
  // does a connection whose client takes nothing more, as after a write
  // timed out: the write would wait.
  if writable {
    stream.shutdown()
  }
}

///|
/// Drains `connections`, once the drain has started, and returns when they
/// have all ended. `listening` is the task that accepts connections.
async fn MockPorts::drain(
  self : MockPorts,
  connections : Connections,
  listening : @async.Task[Unit],
) -> Unit {
  let { settings, logger, .. } = self
  logger.info("drain started", fields={
    "timeoutMs": Json::number(settings.drain_timeout_ms.to_double()),
  })
  // Cancelling the accept loops closes the listeners, so that new
  // connections are refused.
  listening.cancel()
  listening.wait() catch {
    _ => ()
  }
  connections.drain()
  let ended = @async.with_timeout_opt(settings.drain_timeout_ms, () => {
    connections.wait_all_ended()
  })
  let cut = if ended is Some(_) { 0 } else { connections.cut() }
  // The connections just cut end once their cancellation has run, and a
  // request among them writes its Transaction recorded line then: so the
  // drain ends once they have, and that line comes before `drain ended`.
  // The task group would wait for them anyway.
  if cut > 0 {
    connections.wait_all_ended()
  }
  logger.info("drain ended", fields={
    "connectionsCut": Json::number(cut.to_double()),
  })
  if self.mockoon is Some(lines) {
    lines.stopped()
  }
}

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
