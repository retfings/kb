///|
/// Monotonic session clock + per-action clocks (all milliseconds).
pub struct SessionClock {
  t0 : Double
}

///|
pub fn SessionClock::new() -> SessionClock {
  { t0: now_s(), }
}

///|
fn SessionClock::now(self : SessionClock) -> Double {
  now_s() - self.t0
}

///|
fn SessionClock::session_ms_to(self : SessionClock, abs_s : Double) -> Double {
  abs_s - self.t0
}

///|
fn ms_between(a : Double?, b : Double?) -> Double? {
  match (a, b) {
    (Some(x), Some(y)) => Some((y - x) * 1000.0)
    _ => None
  }
}

///|
pub struct ActionTiming {
  turn : Int32
  index : Int32
  command : String
  mut frame_t : Double?
  mut request_t : Double?
  mut headers_t : Double?
  mut line_start_t : Double?
  mut line_done_t : Double?
  mut dispatched_t : Double?
  app_response_t : Double?
  feedback_t : Double?
  mut verdict : String
  mut risk : Double?
  mut risk_backend : String
  mut error : String
  mut skipped : Bool
}

///|
fn ActionTiming::new(
  turn : Int32,
  index : Int32,
  command : String,
) -> ActionTiming {
  {
    turn,
    index,
    command,
    frame_t: None,
    request_t: None,
    headers_t: None,
    line_start_t: None,
    line_done_t: None,
    dispatched_t: None,
    app_response_t: None,
    feedback_t: None,
    verdict: "",
    risk: None,
    risk_backend: "",
    error: "",
    skipped: false,
  }
}

///|
struct TimingClocks {
  observation : Double?
  transport : Double?
  inference : Double?
  dispatch : Double?
  app_response : Double?
  feedback : Double?
  line : Double?
  total : Double?
}

///|
fn ActionTiming::clocks(self : ActionTiming) -> TimingClocks {
  let headers = match self.headers_t {
    Some(h) => Some(h)
    None => self.request_t
  }
  {
    observation: ms_between(self.frame_t, self.request_t),
    transport: ms_between(self.request_t, self.headers_t),
    inference: ms_between(headers, self.line_start_t),
    dispatch: ms_between(self.line_done_t, self.dispatched_t),
    app_response: ms_between(self.dispatched_t, self.app_response_t),
    feedback: ms_between(self.app_response_t, self.feedback_t),
    line: ms_between(self.line_start_t, self.line_done_t),
    total: ms_between(self.frame_t, self.dispatched_t),
  }
}

///|
/// Largest-total-first? No: table rows in action order, like freefall.
pub fn timing_table(timings : Array[ActionTiming]) -> String {
  let head = pad_left("#", 5) +
    "  " +
    pad_right("command", 34) +
    pad_left("obs", 7) +
    pad_left("net", 7) +
    pad_left("inf", 7) +
    pad_left("line", 7) +
    pad_left("disp", 7) +
    pad_left("app", 7) +
    pad_left("fb", 7) +
    pad_left("total", 7)
  let sb = StringBuilder()
  sb.write_string(head)
  sb.write_char('\n')
  for _ in 0..<head.length() {
    sb.write_char('-')
  }
  let fmt_cell = v => {
    match v {
      Some(x) => pad_left(round0(x), 7)
      None => pad_left("-", 7)
    }
  }
  let mut n = 0
  for t in timings {
    n += 1
    let c = t.clocks()
    let mut cmd = t.command
    if cmd.length() > 34 {
      cmd = cmd.substring(start=0, end=31) + "..."
    }
    sb.write_char('\n')
    sb.write_string(pad_left(n.to_string(), 5))
    sb.write_string("  ")
    sb.write_string(pad_right(cmd, 34))
    sb.write_string(fmt_cell(c.observation))
    sb.write_string(fmt_cell(c.transport))
    sb.write_string(fmt_cell(c.inference))
    sb.write_string(fmt_cell(c.line))
    sb.write_string(fmt_cell(c.dispatch))
    sb.write_string(fmt_cell(c.app_response))
    sb.write_string(fmt_cell(c.feedback))
    sb.write_string(fmt_cell(c.total))
  }
  sb.to_string()
}

///|
/// Local-only JSONL log of timings and events under runs/.
pub struct Telemetry {
  clock : SessionClock
  session_id : String
  path : String
  mut file : @fs.File?
}

///|
pub async fn Telemetry::new(
  runs_dir : String,
  clock : SessionClock,
  enabled : Bool,
) -> Telemetry {
  let now_ms = @env.now()
  let sid = "kb-\{now_ms}"
  let path = trim_trailing_slash(runs_dir) + "/" + sid + ".jsonl"
  let mut fh : @fs.File? = None
  if enabled {
    @fs.mkdir(runs_dir, recursive=true) catch {
      _ => ()
    }
    try {
      let f = @fs.open(
        path,
        mode=@fs.WriteOnly,
        append=true,
        create_mode=@fs.OpenOrCreate,
        permission=0o600,
      )
      fh = Some(f)
    } catch {
      _ => ()
    }
  }
  { clock, session_id: sid, path, file: fh, }
}

///|
fn trim_trailing_slash(s : String) -> String {
  let mut p = trim_str(s)
  while p.length() > 1 && (p.has_suffix("/") || p.has_suffix("\\")) {
    p = p.substring(start=0, end=p.length() - 1)
  }
  p
}

///|
pub async fn Telemetry::event(
  self : Telemetry,
  type_ : String,
  fields : Map[String, Json],
) -> Unit {
  match self.file {
    None => ()
    Some(f) => {
      let m : Map[String, Json] = Map::new()
      m["t"] = Json::number((self.clock.now() * 10000.0).round() / 10000.0)
      m["type"] = Json::string(type_)
      for k in fields.keys() {
        if fields.get(k) is Some(v) {
          m[k] = v
        }
      }
      let line = Json::object(m).stringify() + "\n"
      f.write(line) catch {
        _ => ()
      }
    }
  }
}

///|
pub fn Telemetry::close(self : Telemetry) -> Unit {
  match self.file {
    Some(f) => {
      f.close()
      self.file = None
    }
    None => ()
  }
}

///|
/// Read a JSONL run log. Returns events and a warning for a partial final line.
async fn read_run_file(path : String) -> Result[(Array[Json], String?), String] {
  let data = @fs.read_file(path) catch {
    _ => return Err("cannot read \{path}")
  }
  let text = data.text() catch { _ => return Err("invalid UTF-8 in \{path}") }
  let mut body = text
  if body.has_prefix("\u{feff}") {
    body = body.substring(start=1)
  }
  let out : Array[Json] = []
  let lines = body.split("\n").to_array()
  let mut warning : String? = None
  let mut idx = 0
  for raw_line in lines {
    idx += 1
    let line = raw_line.to_owned()
    if trim_str(line).is_empty() {
      continue
    }
    let parsed = @json.parse(line) catch {
      _ => {
        warning = Some(
          "warning: \{path}: invalid JSON record at line \{idx}; showing complete records only",
        )
        break
      }
    }
    out.push(parsed)
  }
  Ok((out, warning))
}

///|
async fn latest_run_file(dir : String) -> Result[String, String] {
  let names = @fs.readdir(dir) catch { _ => return Err("no runs in \{dir}") }
  let mut best = ""
  let mut best_mtime : Int64 = -1
  for name in names {
    let n = name
    if n.has_suffix(".jsonl") {
      let full = trim_trailing_slash(dir) + "/" + n
      let mt = try {
        let (m, _) = @fs.mtime(full)
        m
      } catch {
        _ => 0L
      }
      if mt >= best_mtime {
        best_mtime = mt
        best = full
      }
    }
  }
  if best.is_empty() {
    Err("no runs in \{dir}")
  } else {
    Ok(best)
  }
}

///|
pub fn Telemetry::session_id(self : Telemetry) -> String {
  self.session_id
}

///|
pub fn Telemetry::log_path(self : Telemetry) -> String {
  self.path
}

///|
fn timing_event_fields(t : ActionTiming) -> Map[String, Json] {
  let c = t.clocks()
  let fields : Map[String, Json] = Map::new()
  fields["turn"] = Json::number(t.turn.to_double())
  fields["index"] = Json::number(t.index.to_double())
  fields["command"] = Json::string(t.command)
  fields["frame_t"] = opt_num(t.frame_t)
  fields["request_t"] = opt_num(t.request_t)
  fields["headers_t"] = opt_num(t.headers_t)
  fields["line_start_t"] = opt_num(t.line_start_t)
  fields["line_done_t"] = opt_num(t.line_done_t)
  fields["dispatched_t"] = opt_num(t.dispatched_t)
  fields["app_response_t"] = opt_num(t.app_response_t)
  fields["feedback_t"] = opt_num(t.feedback_t)
  fields["verdict"] = Json::string(t.verdict)
  fields["risk"] = opt_num(t.risk)
  fields["risk_backend"] = Json::string(t.risk_backend)
  fields["error"] = Json::string(t.error)
  fields["skipped"] = Json::boolean(t.skipped)
  fields["clocks"] = Json::object({
    "observation": opt_num(c.observation),
    "transport": opt_num(c.transport),
    "inference": opt_num(c.inference),
    "dispatch": opt_num(c.dispatch),
    "app_response": opt_num(c.app_response),
    "feedback": opt_num(c.feedback),
    "line": opt_num(c.line),
    "total": opt_num(c.total),
  })
  fields
}

///|
fn opt_num(v : Double?) -> Json {
  match v {
    Some(x) => Json::number(x)
    None => Json::null()
  }
}

///|
fn opt_int(v : Int32?) -> Json {
  match v {
    Some(x) => Json::number(x.to_double())
    None => Json::null()
  }
}
