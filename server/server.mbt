// The start-up and the drain of `smock serve`: the listeners, the first
// load of the definitions and the certificates, and the end.

///|
/// Runs `smock serve`: listens on the admin port, loads the definitions and
/// the TLS certificate files, generating a self-signed default certificate
/// without default files, then listens on the plain and the TLS port, and
/// serves until SIGTERM, then drains. SIGINT and SIGHUP end the process at
/// once, without a drain, so that Ctrl-C stops a local smock promptly. The plain and TLS ports serve the
/// same Mocks; the admin port serves the Admin API and the probes, from
/// before the definitions load, so that the startup probe can tell that
/// they have not loaded yet, until the drain ends.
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
  let token = if settings.admin_auth {
    match read_admin_token(settings, logger) {
      Some(token) => Some(token)
      None => return 1
    }
  } else {
    None
  }
  // The environment variables templates may read are read once, here: every
  // load, reload and Ephemeral Stub uses these values.
  let template_env = template_env(settings.template_env)
  // Watching starts before the first load, so that no change made while it
  // reads the files goes unnoticed. Without a definitions directory, there
  // is nothing to watch and nothing to reload. A poll first compares a stamp
  // of what a reload reads with the last one, and reads only when it may
  // have changed.
  let watch = match settings.dir {
    None => None
    Some(dir) =>
      Some(
        @watch.Watch(stamp=stamp => {
          @defdir.stamp(stamp, dir, body_file_dir=settings.body_file_dir)
        }),
      )
  }
  // The certificate and key files are watched too, all of them in one
  // watch, also from before the first load, and its polls compare a stamp
  // of the files the same way.
  let pairs = match settings.tls {
    Some(files) => [files, ..settings.tls_mock_certs.values()]
    None => [..settings.tls_mock_certs.values()]
  }
  let tls_watch = if pairs.is_empty() {
    None
  } else {
    Some(@watch.Watch(stamp=stamp => stamp_pairs(stamp, pairs)))
  }
  // The process generator. Its seed is logged, so that a run can be
  // replayed with --seed.
  let seed = match settings.seed {
    Some(seed) => seed
    None => @settings.random_seed()
  }
  let rand = @prng.Generator(seed)
  logger.info("random seed", fields={
    "seed": Json::number(seed.to_double(), repr=seed.to_string()),
  })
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
        lifecycle.drain()
      })
      group.spawn_bg(() => {
        status.val = @async.protect_from_cancel(() => {
          run(
            settings,
            logger,
            stdout,
            lifecycle,
            admin,
            admin_listener,
            journal~,
            state_max_bytes=bounds.state.max_bytes,
            metrics~,
            watch~,
            tls_watch~,
            rand~,
            reloads~,
            traffic~,
            template_env~,
          )
        })
      })
    })
  })
  status.val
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
/// the TLS port; serves the Mocks there, recording them in a Journal with
/// the settings `journal`, until the drain starts; and drains. Templates
/// read the environment variables `template_env`, and the per-Session state
/// of the whole process is bounded by `state_max_bytes`.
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
async fn run(
  settings : @settings.ServeSettings,
  logger : @log.Logger,
  stdout : StdoutLines?,
  lifecycle : Lifecycle,
  admin : Admin,
  admin_listener : @socket.TcpServer,
  journal~ : @engine.JournalSettings,
  state_max_bytes~ : Int32,
  metrics~ : @metrics.Registry,
  watch~ : @watch.Watch?,
  tls_watch~ : @watch.Watch?,
  rand~ : @prng.Generator,
  reloads~ : @metrics.Counter,
  traffic~ : Traffic,
  template_env~ : @template.Env,
) -> Int32 {
  let connections = Connections::new()
  @async.with_task_group(group => {
    // In the mockoon log format, the lines the logger queues are written
    // as they come, until the end. `serve` writes the last ones.
    if stdout is Some(stdout) {
      group.spawn_bg(no_wait=true, () => stdout.run())
    }
    // The admin port serves until the end, and neither it nor its
    // connections keep smock from stopping.
    group.spawn_bg(no_wait=true, () => {
      accept_loop(admin_listener, conn => {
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
    })
    let snapshot = match
      @defdir.load(
        settings.dir,
        body_file_dir=settings.body_file_dir,
        env=template_env,
        header_size_limit=settings.header_size_limit,
      ) {
      Ok(snapshot) => snapshot
      Err(diagnostics) => {
        for diagnostic in diagnostics {
          logger.error("invalid definitions", fields={
            "file": Json::string(diagnostic.file),
            "pointer": Json::string(diagnostic.pointer),
            "error": Json::string(diagnostic.message),
          })
        }
        return 1
      }
    }
    let engine = @engine.Engine(
      snapshot,
      journal~,
      env=template_env,
      state_max_bytes~,
      header_size_limit=settings.header_size_limit,
      body_limit=settings.body_limit,
    )
    lifecycle.started(engine)
    // The Mockoon-equivalent lines exist only in the mockoon log format.
    let mockoon = match stdout {
      Some(stdout) => Some(MockoonLines::new(engine, stdout))
      None => None
    }
    let ports : MockPorts = {
      engine,
      rand,
      settings,
      sessions: admin.sessions,
      dates: admin.dates,
      traffic,
      lifecycle,
      logger,
      mockoon,
    }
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
        metrics~,
      )
      is Some(certificates) else {
      return 1
    }
    guard listen(logger, "plain", settings.port) is Some(plain) else {
      return 1
    }
    guard listen(logger, "tls", settings.tls_port) is Some(tls_listener) else {
      plain.close()
      return 1
    }
    lifecycle.serving()
    // Each port names the protocols it serves: the plain port HTTP/1.1, and
    // HTTP/2 by prior knowledge; the TLS port those ALPN offers.
    logger.info("listening", fields={
      "listener": "plain",
      "address": Json::string("0.0.0.0:\{plain.addr.port()}"),
      "protocols": ["http/1.1", "h2c"],
    })
    let tls_fields : Map[String, Json] = {
      "listener": "tls",
      "address": Json::string("0.0.0.0:\{tls_listener.addr.port()}"),
      "protocols": Json::array(alpn.map(protocol => Json::string(protocol))),
    }
    if settings.tls is Some(files) {
      add_file_fields(tls_fields, files)
    }
    logger.info("listening", fields=tls_fields)
    // Every listener is open, so a client that connects on reading these
    // lines is served, once the accept loops below take its connection.
    if mockoon is Some(lines) {
      lines.started(plain.addr.port())
    }
    if watch is Some(watch) && settings.dir is Some(dir) {
      let reloader : Reloader = {
        dir,
        body_file_dir: settings.body_file_dir,
        engine,
        logger,
        reloads,
        last_read: (snapshot.digest, []),
        after_swap: () => {
          certificates.after_swap()
          if mockoon is Some(lines) {
            lines.rebuild(engine)
          }
        },
      }
      group.spawn_bg(no_wait=true, () => reloader.run(watch))
    }
    if tls_watch is Some(watch) {
      group.spawn_bg(no_wait=true, () => certificates.run(watch))
    }
    let listening = group.spawn(() => {
      @async.with_task_group(listeners => {
        listeners.spawn_bg(() => {
          defer plain.close()
          accept_loop(plain, conn => {
            connections.serve(group, conn, connection => {
              let _ = ports.serve(conn, conn, connection, h2c=true)
            })
          })
        })
        listeners.spawn_bg(() => {
          defer tls_listener.close()
          accept_loop(tls_listener, conn => {
            connections.serve(group, conn, connection => {
              // A connection that is still in its handshake has sent no
              // request bytes, so the idle timeout bounds the handshake too.
              // It gets the certificate presented when its handshake
              // starts: a later one is for later connections.
              let stream = @async.with_timeout_opt(settings.idle_timeout_ms, () => {
                TlsStream::accept(conn, name => certificates.select(name))
              })
              guard stream is Some(Some(stream)) else { return }
              // ALPN chose the protocol: HTTP/2, whose loop reads the
              // preface itself, or HTTP/1.1, which never looks for it.
              let writable = if stream.is_http2() {
                ports.serve_http2(stream, connection, b"")
              } else {
                ports.serve(stream, conn, connection, h2c=false)
              }
              // A reset sends no close_notify: the RST alone ends the
              // connection. Nor does a connection whose client takes nothing
              // more, as after a write timed out: the write would wait.
              if writable {
                stream.shutdown()
              }
            })
          })
        })
      })
    })
    lifecycle.wait_for_drain()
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
    if mockoon is Some(lines) {
      lines.stopped()
    }
    0
  })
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
