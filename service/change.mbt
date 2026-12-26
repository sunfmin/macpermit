///|
/// A run on one app's permissions.
priv struct Run {
  driver : Driver
  app : @core.App
  names : FixedArray[String]
  /// Whether the password may go to a question that names neither the app
  /// nor what is done: its user chose so, and named where it comes from.
  may_any : Bool
}

///|
/// What a person does, once the question that names nothing stopped the run.
async fn Run::by_hand(self : Run, went : Went) -> String {
  let app = self.app
  guard went.permission is ScreenRecording && went.before is Absent else {
    // Only a new entry raises it: the switch of one in the list does not.
    return "a second run stops at the same: a person makes this change in System Settings by hand"
  }
  let choice = if self.may_any {
    ""
  } else {
    let source = if self.host().password_command() is Err(why) {
      "; it needs a password command too, and \{why}"
    } else {
      ""
    }
    ". Or let the password go to that question, by \"\{RISK}\": true in `\{self.host().config}`: it may then approve another program's change of that page, made in the same moment\{source}"
  }
  "a second run stops at the same. Without the password this tool turns Screen Recording on for an app already in the list; \{app.name} is not in it. A person adds it by hand: \{@core.adding_by_hand}, choose \{app.path}. In the list, `\{@core.binary} on \{app.bundle_id} --screen-recording` turns its switch\{choice}"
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
  /// Each thing the page showed, with the seconds since the run began on it.
  saw : Array[String]
  mut restart : Bool
  mut why : String
  /// What a person does, where another run would stop at the same.
  mut by_hand : String
  /// What is still open on the page, which this run did not close.
  mut open : String
  /// Whether this run began it.
  mut begun : Bool
  /// Whether this run pressed what opens a file panel: one that comes is its
  /// own, to be closed.
  mut added : Bool
  /// Whether what that press opens has not been seen yet.
  mut coming : Bool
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
/// The window `window` of the process `pid` as it is now.
async fn Driver::tree(self : Driver, pid : Int32, window : Int32) -> @page.Tree {
  @page.Tree::read(
    self.call("get_window_state", {
      "pid": Json::number(pid.to_double()),
      "window_id": Json::number(window.to_double()),
      "include_screenshot": Json::boolean(false),
      "tree_format": Json::string("elements"),
      "max_elements": Json::number(4000),
      "timeout_ms": Json::number(8000),
    }),
  )
}

///|
/// The file panel among `windows` of System Settings, with its "Go to
/// folder" where that is open: each window with its number.
async fn Driver::panels(
  self : Driver,
  pid : Int32,
  windows : Array[Window],
) -> Array[(Int32, @page.Tree)] {
  let panels = []
  for window in windows {
    let tree = self.tree(pid, window.id) catch {
      // It closed since it was listed, or shows no tree: not a panel now.
      NotSent(..) | @page.Unreadable(_) => continue
      error => raise error
    }
    if tree.is_panel() {
      panels.push((window.id, tree))
    }
  }
  panels
}

///|
/// Whether `window` is titled as the page of either permission.
fn Window::is_page(self : Window) -> Bool {
  [@settings.Permission::Accessibility, ScreenRecording]
  .iter()
  .any(permission => @page.language(permission, self.title) is Some(_))
}

///|
/// Remembers a file panel that is up before this run does anything: it is
/// another's, read around and left as it is.
async fn Driver::notice(self : Driver) -> Unit {
  self.asked = self.asking().map(window => window.id)
  guard self.settings() is Some(pid) else { return }
  let windows = self
    .windows(pid~)
    .iter()
    .filter(window => !window.is_page())
    .collect()
  self.left = self.panels(pid, windows).map(panel => panel.0)
}

///|
/// The windows in which macOS itself asks something, outside System
/// Settings: they are named, never read or pressed.
async fn Driver::asking(self : Driver) -> Array[Window] {
  let askers = [
    "SecurityAgent", "universalAccessAuthWarn", "coreautha", "coreauthd", "UserNotificationCenter",
  ]
  self.windows().iter().filter(window => askers.contains(window.app)).collect()
}

///|
/// What macOS began to ask elsewhere since this run began, for the answer
/// of a run that stops; empty for nothing.
async fn Driver::asks_elsewhere(self : Driver) -> String {
  let asking = self.asking() catch {
    NotSent(..) | Broke(..) => []
    error => raise error
  }
  match asking.iter().find_first(window => !self.asked.contains(window.id)) {
    Some(window) =>
      "; macOS asks something in a window of \{window.app}\{if window.title == "" { "" } else { ", “\{window.title}”" }}, which this run neither read nor pressed"
    None => ""
  }
}

///|
/// What the answer says of a panel that was up before; empty for none.
fn Driver::open_before(self : Driver) -> String {
  if self.left.is_empty() {
    ""
  } else {
    "a file panel is open in System Settings, not opened by this run, and was left alone: while it is up, System Settings goes to no other page; press its Cancel"
  }
}

///|
/// Reads `permission`'s page as it is now, with the file panel this run
/// opened in front of it, for the app known by `names`.
async fn Driver::page(
  self : Driver,
  permission : @settings.Permission,
  names : FixedArray[String],
  path : String,
) -> @page.Page {
  let pid = match self.found {
    Some(pid) => pid
    None => {
      guard self.settings() is Some(pid) else {
        raise Failed("System Settings does not run")
      }
      self.found = Some(pid)
      pid
    }
  }
  let windows = self.windows(pid~)
  guard windows
    .iter()
    .find_first(window => @page.language(permission, window.title) is Some(_))
    is Some(main) else {
    // It may run anew by now, as another process.
    self.found = None
    let titles = windows
      .iter()
      .filter(window => window.title != "")
      .map(window => "“\{window.title}”")
      .join(", ")
    raise Elsewhere(
      "System Settings shows no window titled as this page is in English or Simplified Chinese; it shows \{if titles == "" { "none" } else { titles }}",
    )
  }
  let others = windows
    .iter()
    .filter(window => !window.is_page() && !self.left.contains(window.id))
    .collect()
  let page = @page.Page::read(self.tree(pid, main.id), permission, names)
  // Read after the page: a panel that comes in between is seen.
  page.under(self.panels(pid, others), names, path)
}

///|
/// Whether this run pressed nothing yet: what is asked then is another's.
fn Went::untouched(self : Went) -> Bool {
  !self.added && self.did.is_empty()
}

///|
/// What an error of a look says.
fn said(error : Error) -> String {
  match error {
    Failed(why) => why
    Elsewhere(why) => why
    Broke(tool~, code~, exit~) =>
      "Cua Driver's `\{tool}` failed, exit \{exit}\{if code == "" { "" } else { ": " + code }}"
    NotSent(code~, message~) => "Cua Driver refused: \{message} (\{code})"
    @page.Unreadable(why) => why
    Partial => "Cua Driver typed only a part"
    Unsure(code) =>
      "another app took the front while Cua Driver sent a key, twice: \{code}"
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
      Elsewhere(why) => {
        before = None
        if self.left.length() > 0 &&
          @async.now() - start > limits.settle.to_int64() * 2 {
          raise Refuse(
            Busy,
            "the page of \{@core.permission_name(permission)} cannot be reached: \{self.open_before()}",
            "press Cancel in the file panel in System Settings, then run this again",
          )
        }
        why
      }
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
/// What `sight` is called in the answer.
fn shown(sight : @settings.Sight) -> String {
  match sight {
    Bare(state~, ..) => "the list, the app \{@core.state_name(state)}"
    Menu(..) => "the menu of Add"
    Choose => "the choice between full control and chosen apps"
    Review(left~) => "the review of what it allows, \{left} to confirm"
    Question(touch~, ..) =>
      if touch {
        "the question, by Touch ID"
      } else {
        "the question, by password"
      }
    Restart => "the sheet about quitting the app"
    Panel(ready~) =>
      if ready {
        "a file panel, the app chosen"
      } else {
        "a file panel"
      }
    GoTo(..) => "the file panel's Go to Folder"
    Blank => "a sheet still empty"
    Unlock(touch~) =>
      "the question before any change of the page, by \{if touch { "Touch ID" } else { "password" }}"
    Foreign => "a question this run does not know"
  }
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
/// How long the same control is not pressed again. What `Add` opens may be
/// slow, the file panel being another process, and so may the panel be to
/// close: a second press would stand behind the first.
fn pace(control : @settings.Control, limits : Limits) -> Int64 {
  if control is (Add | OpenFile) {
    (limits.step / 3).to_int64()
  } else {
    limits.settle.to_int64()
  }
}

///|
/// Presses `control` on `page`; whether there was something to press.
async fn Run::press(
  self : Run,
  page : @page.Page,
  control : @settings.Control,
) -> Bool {
  guard page.token(control) is Some(token) else { return false }
  match control {
    FillPath => self.driver.fill(token, self.app.path)
    GoToFolder =>
      self.driver.key_in_front("g", page.window, token, modifiers=[
        "cmd", "shift",
      ])
    EnterPath => self.driver.key_in_front("return", page.window, token)
    _ => self.driver.press(token)
  }
  true
}

///|
/// The page as it is now, if it still shows the question about `action`
/// that the password may go to.
async fn Run::asked(
  self : Run,
  permission : @settings.Permission,
  wanted : @settings.Goal,
  action : @settings.Action,
  past : @settings.Done,
) -> @page.Page? {
  let page = self.driver.page(permission, self.names, self.app.path)
  if @settings.decide(permission, wanted, page.sight, past) is Give(asked) &&
    asked == action &&
    page.secure != "" {
    Some(page)
  } else {
    None
  }
}

///|
/// How many letters of a password are typed at a time: few enough that the
/// driver has the time to send them all.
const PIECE : Int32 = 4

///|
/// `secret` in pieces to type, in order.
fn pieces(secret : String) -> Array[String] {
  let letters = secret.to_array()
  let pieces = []
  for i = 0; i < letters.length(); i = i + PIECE {
    let end = if i + PIECE < letters.length() {
      i + PIECE
    } else {
      letters.length()
    }
    pieces.push(String::from_array(letters[i:end]))
  }
  pieces
}

///|
/// Types `secret` into the question on `page`, piece by piece, each piece
/// looked for in the field before the next. `Partial` where not all of it
/// is there. False where the question is no longer that one. No count and
/// no piece leaves this function.
async fn Run::put(
  self : Run,
  look : async () -> @page.Page?,
  page : @page.Page,
  secret : String,
) -> Bool {
  let mut page = page
  let mut sent = 0
  let mut shows = false
  for piece in pieces(secret) {
    self.driver.type_secret(page.secure, piece) catch {
      // Something of it is in the field already: that is not nothing sent.
      NotSent(..) if sent > 0 => raise Partial
      error => raise error
    }
    sent += piece.length()
    // The field shows a letter a moment after it was typed.
    for tries = 10; tries > 0; tries = tries - 1 {
      guard look() is Some(now) else { return false }
      page = now
      if page.typed > 0 {
        shows = true
      }
      if page.typed == sent || (tries < 8 && !shows) {
        // Some fields show nothing of what they hold: the driver's word that
        // it sent the piece stands there.
        break
      }
      @async.sleep(self.host().limits.pause)
    } nobreak {
      raise Partial
    }
  }
  true
}

///|
/// Empties the password field of the question, and proves it: it showed
/// letters before, and shows none after. False where it cannot be proved.
async fn Run::empty(self : Run, look : async () -> @page.Page?) -> Bool {
  guard look() is Some(page) && page.typed > 0 else { return false }
  self.driver.fill(page.secure, "")
  for tries = 10; tries > 0; tries = tries - 1 {
    guard look() is Some(page) else { return false }
    if page.typed == 0 {
      return true
    }
    @async.sleep(self.host().limits.pause)
  }
  false
}

///|
/// Gives the password to the question about `action`, once that has stood
/// long enough to take keys. Every check is made again on the page as it is
/// right before: the question may have changed while the owner's command
/// ran. Tried once more only where nothing was sent, or where the field
/// that took a part is proved empty again. False where the question is no
/// longer that one.
async fn Run::give(
  self : Run,
  permission : @settings.Permission,
  wanted : @settings.Goal,
  action : @settings.Action,
  past : @settings.Done,
) -> Bool {
  let (short, full) = self.host().user()
  let named = page => {
    match (page : @page.Page).user {
      Some((_, shown)) => shown == short || shown == full
      None => true
    }
  }
  let look = async fn() { self.asked(permission, wanted, action, past) }
  for tries = 2; ; tries = tries - 1 {
    try {
      @async.sleep(self.host().limits.settle)
      guard look() is Some(page) else { return false }
      if !named(page) && page.user is Some((field, _)) {
        self.driver.fill(field, short)
      }
      let secret = self.host().password()
      if self.driver.records() {
        raise Failed("Cua Driver began to record: the password was not given")
      }
      // Looked for again: whose window it is counts here.
      self.driver.found = None
      guard look() is Some(now) else { return false }
      if !named(now) {
        raise Failed(
          "the question's user name could not be filled: the password was not given",
        )
      }
      if now.typed > 0 && !self.empty(look) {
        raise Failed(
          "the password field held something and could not be emptied: the password was not given",
        )
      }
      guard look() is Some(now) else { return false }
      return self.put(look, now, secret)
    } catch {
      NotSent(..) if tries > 1 => ()
      NotSent(code~, ..) =>
        raise Failed(
          "Cua Driver would not type into the password field, no key was sent: \{code}",
        )
      Partial => {
        let empty = self.empty(look) catch {
          NotSent(..) | Broke(..) => false
          error => raise error
        }
        if !empty {
          raise Failed(
            "Cua Driver typed only a part of the password, and the field could not be proved empty: the question was not sent on",
          )
        }
        if tries <= 1 {
          raise Failed(
            "Cua Driver typed only a part of the password, twice: the field was emptied, the question not sent on",
          )
        }
      }
      error => raise error
    }
  }
}

///|
/// Sends the question on its way, once the password is in its field. A
/// driver that sent nothing is asked again; a key that was sent is not.
async fn Run::submit(
  self : Run,
  permission : @settings.Permission,
  action : @settings.Action,
) -> Unit {
  let mut unsure = false
  for tries = 5; ; tries = tries - 1 {
    let page = self.driver.page(permission, self.names, self.app.path)
    let asked : @settings.Action = match page.sight {
      Question(action~, touch=false) => action
      Unlock(touch=false) => AnyChange
      _ => return
    }
    guard asked == action else { return }
    // A field that holds nothing now was sent on by the key before.
    if unsure && page.typed == 0 {
      return
    }
    return self.driver.enter(page.secure) catch {
      Unsure(_) if !unsure => {
        unsure = true
        self.driver.calm()
        continue
      }
      // It may have landed: what comes of the question tells.
      Unsure(_) => return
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
  let mut past = @settings.Done::none(may_any=self.may_any)
  let mut unsure = false
  let mut last : @settings.Sight? = None
  let mut since = start
  let mut looks = 0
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
      looks = 0
      went.saw.push("\{(now - start) / 1000} s: \{shown(page.sight)}")
    }
    if !(page.sight is (Bare(..) | Menu(..))) {
      went.coming = false
    }
    looks += 1
    let step = @settings.decide(permission, wanted, page.sight, past)
    match step {
      Finished =>
        // A sheet may still come: on a slow Mac the time alone is one look.
        if now - since >= limits.settle.to_int64() && looks >= 5 {
          return
        }
      Halt =>
        // A sheet still being drawn says little: it is looked at again.
        if now - since >= limits.settle.to_int64() {
          if page.sight is Unlock(..) && !went.untouched() {
            // This run's own press raised it: `settle` cancels it.
            let not = if past.gave_any > 0 {
              "it was given once in this run, and is not given again"
            } else {
              "it was not given"
            }
            went.why = "macOS asks for the password before any change of this page, in a question that names neither the app nor what is done, so \{not}: \{page.says}"
            went.by_hand = self.by_hand(went)
          } else {
            went.why = "something else is asked, and nothing was pressed: \{page.says}"
            went.open = page.says
          }
          return
        }
      Wait => {
        let given = page.sight is (Question(..) | Unlock(..))
        let most = if given { limits.accept } else { limits.step }
        if now - since > most.to_int64() {
          went.why = if given {
            "the password was not accepted, and is not tried again"
          } else {
            let stands = match page.sight {
              Panel(..) if past.open_file > 0 =>
                ": the file panel stays open after its Add was pressed"
              Bare(state=Absent, ..) if past.open_file > 0 =>
                ": the file panel took the app and closed, and the list still lacks it"
              sight => ", but \{shown(sight)}"
            }
            "nothing more came for \{most / 1000} s\{stands}\{trouble}\{self.driver.asks_elsewhere()}"
          }
          return
        }
      }
      Give(action) => {
        let tried = past.gave(action)
        try {
          if self.give(permission, wanted, action, past) {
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
        if action is AnyChange {
          // What `Add` opens comes only now: it is not pressed over it.
          pressed = Some((Add, since))
        }
      }
      // What a press opens may come late: the same is not pressed again at once.
      Press(control) if pressed is Some((before, at)) &&
        // Return takes a moment to choose the file in the panel.
        (before == control || (before, control) is (EnterPath, GoToFolder)) &&
        !(control is Ok) &&
        now - at < pace(control, limits) => ()
      Press(control) => {
        // Said before the press: a signal may end the run in the middle.
        if control is (Add | ChooseApp) {
          went.added = true
          went.coming = true
        }
        try {
          if self.press(page, control) {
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
          Unsure(_) if !unsure => {
            // The key may have landed: once the front is calm, what the page
            // shows then says whether it is sent once more.
            unsure = true
            past = past.pressed(control)
            pressed = Some((control, now))
            self.driver.calm()
          }
          error => {
            went.why = said(error)
            return
          }
        }
      }
    }
    @async.sleep(limits.pause)
  }
}

///|
/// Leaves the page as a run that stopped short should: what this run opened
/// is cancelled, also a file panel that is only coming, what it did not
/// know is left; then reads what the app has.
async fn Run::settle(self : Run, went : Went) -> Unit noraise {
  let permission = went.permission
  let limits = self.host().limits
  let start = @async.now()
  // What stopped the run by asking something else is not pressed at all.
  let halted = went.open != ""
  let mut tries = 12
  while tries > 0 {
    let page = self.driver.page(permission, self.names, self.app.path) catch {
      _ => {
        tries -= 1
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
    if page.sight is Bare(..) {
      if went.coming && @async.now() - start < pace(Add, limits) {
        @async.sleep(limits.pause)
        continue
      }
      break
    }
    if !(page.sight is Menu(..)) {
      went.coming = false
    }
    if page.sight is Restart {
      went.restart = true
    }
    let another = match page.sight {
      Panel(..) | GoTo(..) => !went.added
      Unlock(..) => went.untouched()
      _ => false
    }
    if another || (halted && !(page.sight is Foreign)) {
      break
    }
    // A thing still being drawn has nothing to press yet.
    if page.leave != "" {
      let action = if page.sight is Menu(..) { "cancel" } else { "press" }
      self.driver.press(page.leave, action~) catch {
        _ => ()
      }
    } else if !(page.sight is Blank) {
      break
    }
    tries -= 1
    @async.sleep(limits.pause * 3)
  }
}
