///|
/// The binary's name, as its messages write it.
pub let binary : String = "macpermit"

///|
/// What `doctor` found, and the line that fixes it.
#derive(Eq, Debug)
pub(all) struct Finding {
  finding : String
  fix : String
}

///|
/// Why `macpermit` refused a command. A refused command pressed nothing.
#derive(Eq, Debug)
pub(all) enum Refusal {
  /// The arguments do not parse.
  Usage
  NoDriver
  NoApp
  AmbiguousApp
  TwoEntries
  NoPassword
  NoAdmin
  Recording
  Busy
  Unreadable
}

///|
/// Every refusal, in the order the manual lists them.
pub fn Refusal::all() -> Array[Refusal] {
  [
    Usage,
    NoDriver,
    NoApp,
    AmbiguousApp,
    TwoEntries,
    NoPassword,
    NoAdmin,
    Recording,
    Busy,
    Unreadable,
  ]
}

///|
pub impl @help.Table for Refusal with fn code(self) {
  match self {
    Usage => "usage"
    NoDriver => "no_driver"
    NoApp => "no_app"
    AmbiguousApp => "ambiguous_app"
    TwoEntries => "two_entries"
    NoPassword => "no_password"
    NoAdmin => "no_admin"
    Recording => "recording"
    Busy => "busy"
    Unreadable => "unreadable"
  }
}

///|
pub impl @help.Table for Refusal with fn help(self) {
  match self {
    Usage =>
      "The arguments do not parse: the message names what is wrong, and the command's `--help` says what it takes."
    NoDriver =>
      "Cua Driver is not installed, does not run, or lacks its own Accessibility permission: without it nothing in System Settings can be read or pressed."
    NoApp =>
      "The app is not one on this Mac: give the path of its `.app`, or its bundle identifier."
    AmbiguousApp =>
      "Another app on this Mac has the same file name under another bundle identifier. System Settings shows names alone, so the two could be mistaken for each other."
    TwoEntries =>
      "The page lists two entries with the app's name, and nothing on it tells them apart."
    NoPassword =>
      "The change makes System Settings ask for a password, and no command that prints it is configured."
    NoAdmin =>
      "The user is no administrator, and Privileges.app is not here to make them one."
    Recording =>
      "Cua Driver is recording: a recording keeps what is typed, the password among it."
    Busy =>
      "Something is open in System Settings already (a menu, a sheet, a question, a file panel) that this run did not open: it presses nothing over it, and closes nothing. While a file panel is up, System Settings goes to no other page."
    Unreadable =>
      "The page could not be read: it did not open in time, or its title is not one this tool knows in English or Simplified Chinese."
  }
}

///|
/// One reason a command was refused: its code, what happened, its fix.
#derive(Eq, Debug)
pub(all) struct Fault {
  code : Refusal
  message : String
  fix : String
}

///|
/// Who made an app, as its code signature says: what macOS ties a
/// permission to.
#derive(Eq, Debug, ToJson, @json.FromJson)
pub(all) struct Signature {
  signed : Bool
  identifier : String
  /// Empty for an app signed with no team: ad hoc, or by Apple.
  team : String
  notarized : Bool
  /// What Gatekeeper calls its source, such as `Notarized Developer ID`.
  source : String
}

///|
/// The one app a command is about.
#derive(Eq, Debug, ToJson, @json.FromJson)
pub(all) struct App {
  name : String
  path : String
  bundle_id : String
  signature : Signature
}

///|
/// One entry of a permission's list, as System Settings shows it.
#derive(Eq, Debug, ToJson, @json.FromJson)
pub(all) struct Entry {
  name : String
  state : String
  detail : String
}

///|
/// A permission's list. Where it could not be `read`, `entries` is empty
/// and says nothing.
#derive(Eq, Debug, ToJson, @json.FromJson)
pub(all) struct List {
  permission : String
  read : Bool
  entries : FixedArray[Entry]
}

///|
/// What an app has of a permission: `state` is `unknown` where the page
/// could not be read, and `detail` says why.
#derive(Eq, Debug, ToJson, @json.FromJson)
pub(all) struct Holding {
  permission : String
  /// Whether the list has the app at all.
  listed : Bool
  state : String
  detail : String
}

///|
/// What a run would do to a permission.
#derive(Eq, Debug, ToJson, @json.FromJson)
pub(all) struct Plan {
  permission : String
  now : String
  wanted : String
  /// In order; none where it is so already.
  steps : FixedArray[String]
  /// What having it lets the app do; none for turning off.
  allows : FixedArray[String]
}

///|
/// What a run did to a permission. Where it is not as wanted now, `why`
/// says what stopped the run, and `left` what to do; else `why` is empty.
#derive(Eq, Debug, ToJson, @json.FromJson)
pub(all) struct Change {
  permission : String
  before : String
  wanted : String
  /// Read from the page again after the last step.
  after : String
  did : FixedArray[String]
  /// Where it fell short, each thing the page showed and when.
  saw : FixedArray[String]
  allows : FixedArray[String]
  restart : Bool
  why : String
  left : String
}

///|
/// The command lines that put the world back, the last change first, and
/// what none of them can.
#derive(Eq, Debug)
pub(all) struct TakingBack {
  undo : FixedArray[String]
  irreversible : String
}

///|
/// What a command answers: it prints its words (`words`), or its one JSON
/// object with `--json`. Its lists are
/// `FixedArray`s: `moon prove` 0.1.20261207 cannot read an `Array` in an
/// enum's payload.
#derive(Eq, Debug)
pub(all) enum Answer {
  /// `status`'s answer with no app: every entry of each list.
  /// `open` in this and the next three: the file panel that was up before
  /// the run and is left alone, in words; empty for none.
  Lists(lists~ : FixedArray[List], open~ : String)
  /// `status`'s answer for one app: what it has of each permission.
  Held(app~ : App, permissions~ : FixedArray[Holding], open~ : String)
  /// What `on` or `off` would do, with `--dry-run`.
  Planned(
    app~ : App,
    plan~ : FixedArray[Plan],
    taking_back~ : TakingBack,
    open~ : String,
  )
  /// What `on` or `off` found, did and saw after.
  Changed(
    app~ : App,
    permissions~ : FixedArray[Change],
    met~ : Bool,
    admin~ : String?,
    taking_back~ : TakingBack,
    open~ : String,
  )
  /// `doctor`'s answer: each finding with its fix.
  Doctor(findings~ : FixedArray[Finding])
  /// A refusal, naming every fault at once.
  Refused(error~ : String, faults~ : FixedArray[Fault])
}

///|
/// An exit code: 0 for an answer, 1 to 125 for a refusal, so it never reads
/// as a signal or a shell's own code. Its one constructor checks the bound.
#derive(Eq, Debug)
pub struct ExitCode {
  code : Int32
}

///|
/// The only way to make an exit code: `moon prove` refuses one past 125.
pub fn ExitCode::new(
  code : Int32,
) -> ExitCode where {
  proof_require: 0 <= code && code <= 125,
} {
  { code, }
}

///|
/// The code, for the process to exit with.
pub fn ExitCode::get(self : ExitCode) -> Int32 {
  self.code
}

///|
/// The exit code a command refused for this reason exits with.
pub fn Refusal::exit_code(
  self : Refusal,
) -> ExitCode where {
  proof_ensure: result => 0 < result.code && result.code <= 125,
} {
  match self {
    Usage => ExitCode::new(2)
    NoDriver => ExitCode::new(3)
    NoApp => ExitCode::new(4)
    AmbiguousApp => ExitCode::new(5)
    TwoEntries => ExitCode::new(6)
    NoPassword => ExitCode::new(7)
    NoAdmin => ExitCode::new(8)
    Recording => ExitCode::new(9)
    Busy => ExitCode::new(10)
    Unreadable => ExitCode::new(11)
  }
}

///|
/// The answer when the arguments did not parse: `message` says why; its fix
/// points at the help of `command`, the command they name, else the index.
pub fn Answer::usage(message : String, command? : String) -> Answer {
  let help = match command {
    Some(command) => "\{binary} \{command} --help"
    None => "\{binary} --help"
  }
  Answer::refuse(
    Usage,
    message,
    "run `\{help}`, then the command with what it takes",
  )
}

///|
/// The answer refusing for `code`: `message` says what happened, `fix` what
/// to do.
pub fn Answer::refuse(code : Refusal, message : String, fix : String) -> Answer {
  Refused(error=message, faults=[{ code, message, fix, }])
}

///|
/// The exit code: derived here, from the first fault's refusal.
pub fn Answer::exit_code(
  self : Answer,
) -> ExitCode where {
  proof_ensure: result => 0 <= result.code && result.code <= 125,
} {
  match self {
    Refused(faults~, ..) =>
      if faults.length() > 0 {
        faults[0].code.exit_code()
      } else {
        ExitCode::new(1)
      }
    Changed(met~, ..) =>
      if met {
        ExitCode::new(0)
      } else {
        ExitCode::new(UNMET)
      }
    _ => ExitCode::new(0)
  }
}

///|
/// The exit code of a run that did not bring every permission to what was
/// wanted: an answer, not a refusal, as it may have changed something.
pub const UNMET : Int32 = 40

///|
/// The answer of a run that did `permissions`: `met` where none says why it
/// fell short.
pub fn Answer::changed(
  app : App,
  permissions : FixedArray[Change],
  admin : String?,
  taking_back : TakingBack,
  open~ : String = "",
) -> Answer {
  let met = permissions.iter().all(change => change.why == "")
  Changed(app~, permissions~, met~, admin~, taking_back~, open~)
}

///|
/// The name of `permission` in answers.
pub fn permission_name(permission : @settings.Permission) -> String {
  match permission {
    Accessibility => "accessibility"
    ScreenRecording => "screen_recording"
  }
}

///|
/// The name of `state` in answers.
pub fn state_name(state : @settings.State) -> String {
  match state {
    On => "on"
    Limited => "limited"
    Off => "off"
    Absent => "absent"
  }
}

///|
/// What `permission` lets an app do, in System Settings' own words.
pub fn allows(permission : @settings.Permission) -> FixedArray[String] {
  match permission {
    Accessibility =>
      [
        "Read, Change, Delete, and Export All Your Data", "Read and Monitor Everything",
        "Control Your Mac, Apps, and Settings", "View History and Browse As You on Websites",
        "View Hidden and Recently Deleted Photos",
      ]
    ScreenRecording =>
      [
        "Record the content of your screen and audio, even while you use other apps",
      ]
  }
}

///|
/// How a person gets to add an app to the Screen Recording list.
pub let adding_by_hand : String = "System Settings, Privacy & Security, Screen & System Audio Recording, Add under the first list, answer macOS's question"

///|
/// What a run would do to bring `permission` from `state` to `wanted`: none
/// where it is so. `answers`: the password may go to a question that names
/// nothing.
pub fn steps(
  permission : @settings.Permission,
  wanted : @settings.Goal,
  state : @settings.State,
  answers~ : Bool = false,
) -> FixedArray[String] {
  if @settings.satisfied(permission, wanted, state) {
    return []
  }
  let remove = "remove its entry (System Settings asks for the password)"
  let add = "add it with full control (System Settings asks for the password)"
  match (permission, wanted, state) {
    (ScreenRecording, _, Absent) if answers =>
      [
        "add it to the list of screen and audio: where macOS asks for the password first, it is given, though that question names no app and may be about another program's change of the page",
      ]
    (ScreenRecording, _, Absent) =>
      [
        "add it to the list of screen and audio: where macOS asks for the password first, this stops, as that question names no app, and a person adds it by hand (\{adding_by_hand}, choose the app)",
      ]
    (ScreenRecording, TurnOn, _) => ["turn its switch on"]
    (ScreenRecording, TurnOff, _) => ["turn its switch off"]
    (Accessibility, TurnOn, Absent) => [add]
    // An entry cannot be widened: macOS offers full control only to a new one.
    (Accessibility, TurnOn, _) => [remove, add]
    (Accessibility, TurnOff, _) => [remove]
  }
}

///|
/// `word` as one word of a shell's command line.
fn quoted(word : String) -> String {
  "'" + word.replace_all(old="'", new="'\\''") + "'"
}

///|
/// What takes back the changes of `app`'s permissions, each given with what
/// it was before and is after, in the order they were made.
pub fn taking_back(
  path : String,
  changed : Array[(@settings.Permission, @settings.State, @settings.State)],
) -> TakingBack {
  let (undo, never) = ([], [])
  for change in changed.rev() {
    let (permission, before, after) = change
    if before == after {
      continue
    }
    let flag = match permission {
      Accessibility => "--accessibility"
      ScreenRecording => "--screen-recording"
    }
    match (permission, before, after) {
      (Accessibility, Limited | Off, _) =>
        never.push(
          "the app's entry under Accessibility allowed only what was chosen in it, and macOS keeps no copy of a removed entry",
        )
      (_, On, _) => undo.push("\{binary} on \{quoted(path)} \{flag}")
      (_, _, On) => undo.push("\{binary} off \{quoted(path)} \{flag}")
      _ => ()
    }
  }
  { undo: FixedArray::from_array(undo), irreversible: never.join("; "), }
}
