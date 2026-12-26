///|
/// Cua Driver, in one session of its own: the only way this tool reads or
/// presses anything in System Settings.
priv struct Driver {
  host : Host
  session : String
  /// The process of System Settings, once found.
  mut found : Int32?
  /// The windows of a file panel that was up before this run: never read as
  /// this run's, never pressed.
  mut left : Array[Int32]
  /// The windows in which macOS itself asked something before this run.
  mut asked : Array[Int32]
}

///|
/// An app as the driver lists it.
priv struct Listed {
  bundle_id : String
  path : String
  pid : Int32
  running : Bool
}

///|
/// A window as the driver lists it.
priv struct Window {
  id : Int32
  app : String
  title : String
  /// Its place in the stack: the highest is in front.
  z : Int32
  layer : Int32
}

///|
/// The driver sent nothing, and why: `code` is its own.
priv suberror NotSent {
  NotSent(code~ : String, message~ : String)
}

///|
/// The driver failed, and may have sent something: `code` is its own, empty
/// where it gave none.
priv suberror Broke {
  Broke(tool~ : String, code~ : String, exit~ : Int32)
}

///|
/// Another app took the front while a key was sent: the key may have landed,
/// or a part of it. The page is looked at before anything is sent again.
priv suberror Unsure {
  Unsure(String)
}

///|
/// The codes that say so: the driver's own, and this tool's name for the
/// answer it gives in words alone.
fn is_unsure(code : String) -> Bool {
  code is ("delivery_failed" | "focus_not_restored")
}

///|
/// A password field holds a part of what was typed, or may.
priv suberror Partial

///|
/// `code` where it reads as one: a driver's words are never carried on in
/// its place, as they may hold what it was given.
fn code_of(code : String) -> String {
  if code.length() <= 64 &&
    code.iter().all(c => c is ('a'..<='z' | '0'..<='9' | '_')) {
    code
  } else {
    ""
  }
}

///|
/// System Settings shows no window of the page asked for, and what it shows.
priv suberror Elsewhere {
  Elsewhere(String)
}

///|
fn text(json : Json?) -> String {
  match json {
    Some(String(text)) => text
    _ => ""
  }
}

///|
fn whole(json : Json?) -> Int32 {
  match json {
    Some(Number(number, ..)) => number.to_int()
    _ => 0
  }
}

///|
fn items(json : Json, key : String) -> Array[Map[String, Json]] {
  guard json is Object(answer) && answer.get(key) is Some(Array(items)) else {
    return []
  }
  items
  .iter()
  .filter_map(item => if item is Object(item) { Some(item) } else { None })
  .collect()
}

///|
/// Calls the driver's `tool`, its arguments on stdin, never in argv.
async fn Driver::call(
  self : Driver,
  tool : String,
  args : Map[String, Json],
) -> Json {
  let args = args.copy()
  args["session"] = Json::string(self.session)
  let ran = self.host.run(
    "cua-driver",
    ["call", tool],
    self.host.limits.read,
    fed=Json::object(args).stringify(),
  )
  let answer = @json.parse(ran.out) catch {
    _ => {
      if ran.code != 0 && (ran.out + ran.err).contains("restoring focus failed") {
        raise Broke(tool~, code="focus_not_restored", exit=ran.code)
      }
      raise Failed("Cua Driver's `\{tool}` answered no JSON, exit \{ran.code}")
    }
  }
  guard answer is Object(fields) else {
    raise Broke(tool~, code="", exit=ran.code)
  }
  if fields.get("refusal") is Some(Object(refusal)) {
    raise NotSent(
      code=code_of(text(refusal.get("code"))),
      message=text(refusal.get("message")),
    )
  }
  // A second way it refuses, with no `refusal`: its code stands on top.
  if fields.get("dispatched") is Some(False) {
    raise NotSent(
      code=code_of(text(fields.get("code"))),
      message=text(fields.get("message")),
    )
  }
  if ran.code != 0 {
    raise Broke(tool~, code=code_of(text(fields.get("code"))), exit=ran.code)
  }
  answer
}

///|
async fn Driver::apps(self : Driver) -> Array[Listed] {
  items(self.call("list_apps", Map([])), "apps").map(app => {
    bundle_id: text(app.get("bundle_id")),
    path: text(app.get("launch_path")),
    pid: whole(app.get("pid")),
    running: app.get("running") is Some(True),
  })
}

///|
/// The windows of the process `pid`, or everyone's.
async fn Driver::windows(self : Driver, pid? : Int32) -> Array[Window] {
  let args : Map[String, Json] = match pid {
    Some(pid) => { "pid": Json::number(pid.to_double()) }
    None => Map([])
  }
  items(self.call("list_windows", args), "windows").map(window => {
    id: whole(window.get("window_id")),
    app: text(window.get("app_name")),
    title: text(window.get("title")),
    z: whole(window.get("z_index")),
    layer: whole(window.get("layer")),
  })
}

///|
/// The process of macOS's own System Settings: by its identifier and the
/// sealed system volume it lies on, never by a window's name.
async fn Driver::settings(self : Driver) -> Int32? {
  self
  .apps()
  .iter()
  .find_first(app => {
    app.running &&
    app.bundle_id == "com.apple.systempreferences" &&
    app.path == "/System/Applications/System Settings.app"
  })
  .map(app => app.pid)
}

///|
/// Presses what `token` stands for, in the background.
async fn Driver::press(
  self : Driver,
  token : String,
  action~ : String = "press",
) -> Unit {
  let args : Map[String, Json] = { "element_token": Json::string(token) }
  if action != "press" {
    args["action"] = Json::string(action)
  }
  self.call("click", args) |> ignore
}

///|
/// Writes `value` in the field `token`. Not for a secret.
async fn Driver::fill(self : Driver, token : String, value : String) -> Unit {
  self.call("set_value", {
    "element_token": Json::string(token),
    "value": Json::string(value),
  })
  |> ignore
}

///|
/// Sends a key; `Unsure` where it may have landed or not.
async fn Driver::key(self : Driver, args : Map[String, Json]) -> Unit {
  ignore(self.call("press_key", args)) catch {
    Broke(code~, ..) if is_unsure(code) => raise Unsure(code)
    error => raise error
  }
}

///|
/// Sends Return to the field `token`, in the background.
async fn Driver::enter(self : Driver, token : String) -> Unit {
  self.key({
    "element_token": Json::string(token),
    "key": Json::string("return"),
  })
}

///|
/// Waits until the same window has stood in front for a moment, or a limit
/// passes: an app that just took the front may take it again.
async fn Driver::calm(self : Driver) -> Unit {
  let limits = self.host.limits
  let front = async fn() -> Int32 {
    let mut top : Window? = None
    for window in self.windows() {
      if window.layer == 0 &&
        (top is None || (top is Some(high) && window.z > high.z)) {
        top = Some(window)
      }
    }
    top.map_or(0, window => window.id)
  }
  let start = @async.now()
  let mut before = front()
  // From after the look: a driver still busy with the key answers late.
  let mut since = @async.now()
  while @async.now() - since < limits.settle.to_int64() &&
        @async.now() - start < limits.step.to_int64() {
    @async.sleep(limits.pause)
    let now = front()
    if now != before {
      before = now
      since = @async.now()
    }
  }
}

///|
/// Sends keys to the field `token` of `window`, with it in front for that
/// moment: the file panel takes no key in the background, nor in front
/// without a field of its own.
async fn Driver::key_in_front(
  self : Driver,
  key : String,
  window : Int32,
  token : String,
  modifiers~ : Array[String] = [],
) -> Unit {
  let args : Map[String, Json] = {
    "window_id": Json::number(window.to_double()),
    "key": Json::string(key),
    "delivery_mode": Json::string("foreground"),
    "element_token": Json::string(token),
  }
  if !modifiers.is_empty() {
    args["modifiers"] = Json::array(modifiers.map(key => Json::string(key)))
  }
  self.key(args)
}

///|
/// Types `part`, a piece of a secret, into the field `token`. It goes over the pipe to
/// `cua-driver`'s stdin and its private socket, and nothing the driver
/// answers is carried on but its code: its words count the letters.
/// `NotSent` where it says that no key was sent, `Partial` where a part of
/// it may be in the field.
async fn Driver::type_secret(
  self : Driver,
  token : String,
  part : String,
) -> Unit {
  ignore(
    self.call("type_text", {
      "element_token": Json::string(token),
      "text": Json::string(part),
      "literal": Json::boolean(true),
    }),
  ) catch {
    NotSent(code~, ..) => raise NotSent(code~, message="")
    Broke(code~, ..) if code == "type_text_incomplete" || is_unsure(code) =>
      raise Partial
    Broke(code~, exit~, ..) => {
      let code = if code == "" { "exit \{exit}, with no code" } else { code }
      raise Failed("Cua Driver failed to type into the password field: \{code}")
    }
    _ =>
      raise Failed(
        "Cua Driver failed to type into the password field: it gave no answer that can be read",
      )
  }
}

///|
/// Whether anyone records what the driver does: a recording keeps each
/// call's arguments.
async fn Driver::records(self : Driver) -> Bool {
  guard self.call("get_recording_state", Map([])) is Object(state) else {
    return true
  }
  !(state.get("enabled") is Some(False) && state.get("recording") is Some(False))
}

///|
/// Ends the driver's session, and with it the cursor it shows.
async fn Driver::end(self : Driver) -> Unit noraise {
  ignore(self.call("end_session", Map([]))) catch {
    _ => ()
  }
}
