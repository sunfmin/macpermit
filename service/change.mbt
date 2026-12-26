///|
/// A run on one app's permissions.
priv struct Run {
  driver : Driver
  app : @core.App
  names : FixedArray[String]
}

///|
fn Run::host(self : Run) -> Host {
  self.driver.host
}

///|
/// How the change of one permission went.
priv struct Went {
  permission : @settings.Permission
  before : @settings.State
  mut after : @settings.State?
  did : Array[String]
  mut restart : Bool
  mut why : String
  /// What is still open on the page, which this run did not close.
  mut open : String
}

///|
/// The page of `permission` in System Settings.
fn address(permission : @settings.Permission) -> String {
  let page = match permission {
    Accessibility => "Privacy_Accessibility"
    ScreenRecording => "Privacy_ScreenCapture"
  }
  "x-apple.systempreferences:com.apple.preference.security?\{page}"
}

///|
/// The System Settings window that shows `permission`'s page now: its
/// process and its number. None while it shows another.
async fn Driver::window(
  self : Driver,
  permission : @settings.Permission,
) -> (Int32, Int32) {
  if self.found is Some((page, pid, window)) && page == permission {
    return (pid, window)
  }
  guard self.settings() is Some(pid) else {
    raise Failed("System Settings does not run")
  }
  let windows = self.windows(pid~)
  guard windows
    .iter()
    .find_first(window => @page.language(permission, window.title) is Some(_))
    is Some(window) else {
    let titles = windows
      .iter()
      .filter(window => window.title != "")
      .map(window => "“\{window.title}”")
      .join(", ")
    raise Failed(
      "System Settings shows no window titled as this page is in English or Simplified Chinese; it shows \{if titles == "" { "none" } else { titles }}",
    )
  }
  self.found = Some((permission, pid, window.id))
  (pid, window.id)
}

///|
/// Reads `permission`'s page as it is now, for the app known by `names`.
async fn Driver::page(
  self : Driver,
  permission : @settings.Permission,
  names : FixedArray[String],
  path : String,
) -> @page.Page {
  let (pid, window) = self.window(permission)
  errdefer {
    // It may be another window by now, or another page in it.
    self.found = None
  }
  let tree = self.call("get_window_state", {
    "pid": Json::number(pid.to_double()),
    "window_id": Json::number(window.to_double()),
    "include_screenshot": Json::boolean(false),
    "tree_format": Json::string("elements"),
    "max_elements": Json::number(4000),
    "timeout_ms": Json::number(8000),
  })
  @page.Page::read(@page.Tree::read(tree), permission, names, path)
}

///|
/// What an error of a look says.
fn said(error : Error) -> String {
  match error {
    Failed(why) => why
    NotSent(code~, message~) => "Cua Driver refused: \{message} (\{code})"
    @page.Unreadable(why) => why
    error => error.to_string()
  }
}

///|
/// Opens `permission`'s page, without bringing System Settings to the
/// front, and reads it once it is there and reads the same twice: a list
/// still filling would tell an app as absent.
async fn Driver::open(
  self : Driver,
  permission : @settings.Permission,
  names : FixedArray[String],
  path : String,
) -> @page.Page {
  let limits = self.host.limits
  let start = @async.now()
  self.host.run("open", ["-g", address(permission)], limits.read) |> ignore
  let mut before : FixedArray[@page.Entry]? = None
  for ;; {
    let why = try {
      let page = self.page(permission, names, path)
      if before == Some(page.entries) {
        return page
      }
      let first = before is None
      before = Some(page.entries)
      if first {
        "it was read only once in that time"
      } else {
        "its list keeps changing"
      }
    } catch {
      error => {
        before = None
        said(error)
      }
    }
    if @async.now() - start > limits.step.to_int64() {
      raise Refuse(
        Unreadable,
        "the page of \{@core.permission_name(permission)} cannot be read in \{limits.step / 1000} s: \{why}",
        "open System Settings, Privacy & Security, and see what it shows; `\{@core.binary} doctor` says whether this Mac is set up",
      )
    }
    @async.sleep(limits.pause)
  }
}

///|
/// What the app has of a permission on `page`.
fn state_on(page : @page.Page, names : FixedArray[String]) -> @settings.State {
  page.entry(names).map_or(@settings.State::Absent, entry => entry.state)
}

///|
/// What pressing `control` is called in the answer.
fn deed(control : @settings.Control) -> String {
  match control {
    Add => "pressed Add"
    Requested => "chose the app under Recently Requested"
    ChooseApp => "pressed Choose App…"
    Override => "chose Override System Protections"
    Ok => "confirmed one thing it allows"
    AllowOverride => "pressed Allow System & App Protection Override"
    Row => "selected its row"
    RemoveRow => "pressed Remove"
    UsePassword => "chose Use Password…"
    Later => "answered Later to quitting the app"
    Toggle => "pressed its switch"
    GoToFolder => "opened Go to Folder in the file panel"
    FillPath => "gave the file panel the app's path"
    EnterPath => "went to the app in the file panel"
    OpenFile => "opened the app in the file panel"
  }
}

///|
/// Presses `control` on `page`; whether there was something to press.
async fn Run::press(
  self : Run,
  permission : @settings.Permission,
  page : @page.Page,
  control : @settings.Control,
) -> Bool {
  guard page.token(control) is Some(token) else { return false }
  match control {
    FillPath => self.driver.fill(token, self.app.path)
    GoToFolder => {
      let (pid, main) = self.driver.window(permission)
      // The panel is a window of its own beside the page's.
      let panel = self.driver
        .windows(pid~)
        .iter()
        .find_first(window => window.id != main && window.title != "")
        .map_or(main, window => window.id)
      self.driver.key_in_front("g", pid, panel, modifiers=["cmd", "shift"])
    }
    EnterPath => {
      let (pid, main) = self.driver.window(permission)
      self.driver.key_in_front("return", pid, main, token~)
    }
    _ => self.driver.press(token)
  }
  true
}

///|
/// Gives the password to the question about `action`, which `page` showed.
/// Every check is made again on the page as it is right before: the
/// question may have changed while the owner's command ran. False, and
/// nothing given, where the question is no longer that one.
async fn Run::give(
  self : Run,
  permission : @settings.Permission,
  wanted : @settings.Goal,
  action : @settings.Action,
  past : @settings.Done,
  page : @page.Page,
) -> Bool {
  let (short, full) = self.host().user()
  if page.user is Some((field, shown)) && shown != short && shown != full {
    self.driver.fill(field, short)
  }
  let secret = self.host().password()
  if self.driver.records() {
    raise Failed("Cua Driver began to record: the password was not given")
  }
  // Looked for again: whose window it is counts here.
  self.driver.found = None
  let now = self.driver.page(permission, self.names, self.app.path)
  guard @settings.decide(permission, wanted, now.sight, past) is Give(asked) &&
    asked == action &&
    now.secure != "" else {
    return false
  }
  if now.user is Some((_, shown)) && shown != short && shown != full {
    raise Failed(
      "the question's user name could not be filled: the password was not given",
    )
  }
  self.driver.type_secret(now.secure, secret)
  true
}

///|
/// Sends the question on its way, once the password is in its field. A
/// driver that sent nothing is asked again; a key that was sent is not.
async fn Run::submit(
  self : Run,
  permission : @settings.Permission,
  action : @settings.Action,
) -> Unit {
  for tries = 5; ; tries = tries - 1 {
    let page = self.driver.page(permission, self.names, self.app.path)
    guard page.sight is Question(action=asked, touch=false) && asked == action else {
      return
    }
    return self.driver.enter(page.secure) catch {
      NotSent(..) if tries > 1 => {
        @async.sleep(self.host().limits.pause)
        continue
      }
      error => raise error
    }
  }
}

///|
/// Brings `went.permission` to `wanted`: looks at the page, does the one
/// next step `@settings.decide` names, and looks again, until the page
/// shows it with nothing over it, or a limit passes. Why it stopped short
/// is in `went.why`.
async fn Run::bring(self : Run, wanted : @settings.Goal, went : Went) -> Unit {
  let limits = self.host().limits
  let permission = went.permission
  let start = @async.now()
  let mut past = @settings.Done::none()
  let mut last : @settings.Sight? = None
  let mut since = start
  let mut trouble = ""
  let mut pressed : (@settings.Control, Int64)? = None
  for ;; {
    let now = @async.now()
    if now - start > limits.change.to_int64() {
      went.why = "it was not done in \{limits.change / 1000} s\{trouble}"
      return
    }
    let page = self.driver.page(permission, self.names, self.app.path) catch {
      error => {
        if now - since > limits.step.to_int64() {
          went.why = "the page cannot be read: \{said(error)}"
          return
        }
        @async.sleep(limits.pause)
        continue
      }
    }
    if page.mine > 1 {
      went.why = "the page now lists two entries named `\{self.app.name}`"
      return
    }
    if last != Some(page.sight) {
      last = Some(page.sight)
      since = now
    }
    let step = @settings.decide(permission, wanted, page.sight, past)
    match step {
      Finished => if now - since >= limits.settle.to_int64() { return }
      Halt =>
        // A sheet still being drawn says little: it is looked at again.
        if now - since >= limits.settle.to_int64() {
          went.why = "something else is asked, and nothing was pressed: \{page.says}"
          went.open = page.says
          return
        }
      Wait => {
        let given = page.sight is Question(..)
        let most = if given { limits.accept } else { limits.step }
        if now - since > most.to_int64() {
          went.why = if given {
            "the password was not accepted, and is not tried again"
          } else {
            "nothing more came for \{most / 1000} s\{trouble}"
          }
          return
        }
      }
      Give(action) => {
        let tried = past.gave(action)
        try {
          if self.give(permission, wanted, action, past, page) {
            // Counted before it is sent on: it is never typed again.
            past = tried
            went.did.push("gave the password to: \{page.says}")
            self.submit(permission, action)
          }
        } catch {
          error => {
            went.why = said(error)
            return
          }
        }
        since = @async.now()
      }
      // What a press opens may come late: the same is not pressed again at once.
      Press(control) if pressed is Some((before, at)) &&
        before == control &&
        !(control is Ok) &&
        now - at < limits.settle.to_int64() => ()
      Press(control) =>
        try {
          if self.press(permission, page, control) {
            past = past.pressed(control)
            pressed = Some((control, now))
            went.did.push(deed(control))
            if control == Later {
              went.restart = true
            }
            trouble = ""
          } else if now - since > limits.step.to_int64() {
            went.why = "what to press next is not on the page (\{deed(control)})"
            return
          }
        } catch {
          NotSent(..) as error => {
            // Nothing was sent (the owner's hands are on the Mac, or the page
            // was drawn again): the page is looked at again.
            trouble = "; \{said(error)}"
            if now - since > limits.step.to_int64() {
              went.why = said(error)
              return
            }
          }
          error => {
            went.why = said(error)
            return
          }
        }
    }
    @async.sleep(limits.pause)
  }
}

///|
/// Leaves the page as a run that stopped short should: what this run opened
/// is cancelled, what it did not know is left; then reads what the app has.
async fn Run::settle(self : Run, went : Went) -> Unit noraise {
  let permission = went.permission
  let limits = self.host().limits
  // What stopped the run by asking something else is not pressed at all.
  let halted = went.open != ""
  for tries = 6; tries > 0; tries = tries - 1 {
    let page = self.driver.page(permission, self.names, self.app.path) catch {
      _ => {
        @async.sleep(limits.pause)
        continue
      }
    }
    went.open = match page.sight {
      Bare(..) => ""
      _ => page.says
    }
    went.after = if page.mine > 1 {
      None
    } else {
      Some(state_on(page, self.names))
    }
    if page.leave == "" ||
      page.sight is Bare(..) ||
      (halted && !(page.sight is Foreign)) {
      break
    }
    let action = if page.sight is Menu(..) { "cancel" } else { "press" }
    self.driver.press(page.leave, action~) catch {
      _ => ()
    }
    @async.sleep(limits.pause * 3)
  }
}
