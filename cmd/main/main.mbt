///|
/// Who runs a command: the agent.
let by_the_agent : String = "Run by the agent"

///|
/// The app of `on` and `off`: one, never a pattern or a list.
let one_app : @help.Arg = @help.Arg::positional(
  "app",
  help="The one app: the path of its `.app`, or its bundle identifier.",
  field=Text,
)

///|
/// What `on` and `off` take after the app.
fn change_args(verb : String) -> Array[@help.Arg] {
  [
    one_app,
    @help.Arg::flag(
      "accessibility",
      help="\{verb} Accessibility: full control of the Mac and all its apps.",
      field=Switch,
    ),
    @help.Arg::flag(
      "screen-recording",
      help="\{verb} Screen Recording: the screen and the system's audio.",
      field=Switch,
      key="screen_recording",
    ),
    @help.Arg::flag(
      "dry-run",
      help="Answer what would be done; press nothing.",
      field=Switch,
      key="dry_run",
    ),
  ]
}

///|
/// The binary's commands, each answering its help.
enum Command {
  Status
  On
  Off
  Doctor
  Help
}

///|
impl @help.Command for Command with fn help(self) {
  match self {
    Status =>
      @help.CommandHelp::new(
        "status",
        group=by_the_agent,
        text=(
          #|Says what the Accessibility and Screen Recording lists of System Settings have. Changes nothing; opens the two pages in the background to read them.
          #|
          #|Each state is one of: `on` (for Accessibility, full control: “Control your entire Mac and all apps”), `limited` (Accessibility only: some chosen apps, or none, as `detail` says), `off` (listed, its switch off), `absent` (not in the list).
          #|
          #|With no app, every entry: `{"lists": [{"permission": "accessibility", "read": true, "entries": [{"name": "…", "state": "…", "detail": "…"}]}], "open": ""}`. With one: `{"app": {"name": "…", "path": "…", "bundle_id": "…", "signature": {…}}, "holds": [{"permission": "…", "listed": true, "state": "…", "detail": "…"}], "open": ""}`.
          #|
          #|`open` is empty, or says that a file panel is up in System Settings that this run did not open, and left. While one is, System Settings goes to no other page: the list that cannot be reached is `"read": false`, the app's state on it `unknown`. Still an answer, exit 0.
        ),
        args=[
          @help.Arg::positional(
            "app",
            help="Only this app: the path of its `.app`, or its bundle identifier.",
            required=false,
            field=Optional(Text),
          ),
        ],
      )
    On =>
      @help.CommandHelp::new(
        "on",
        group=by_the_agent,
        text=(
          #|Turns the named permissions on for one app, in System Settings, as its owner would by hand.
          #|
          #|Accessibility is full control: the app may then read, change and delete all the owner's data, watch what they type, and act as them. Turn it on only for an app its owner named, and look at `app.signature` (who signed it, whether Apple notarized it) with `--dry-run` first.
          #|
          #|It reads the page, changes only what is not so, and reads it again. A `limited` entry is removed and added again, as macOS widens none. Accessibility asks for a password. The tool holds none and has no default source: whoever uses it names the command that prints it, `password_command` in `~/.config/macpermit/config.json` (`macpermit doctor` shows one), and with none set a change of Accessibility is refused, `no_password`, before anything is pressed: a person then makes the change and enters it. A standard user is made an administrator by Privileges.app for the run, and is a standard user again at its end. An app System Settings does not offer is added by path in its file panel, which comes to the front for a moment, and is closed again where the run ends short. A file panel that was up before is never touched: `on` is refused, `busy`, until it is cancelled.
          #|
          #|Screen Recording works for an app already in the list, on or off: its switch is turned. For one that is not, macOS may ask for the password before it lets anything be added, in a question that names neither the app nor what is done. The password does not go to it, whatever `password_command` says: the run cancels it and exits 40. A person then adds the app by hand: System Settings, Privacy & Security, Screen & System Audio Recording, `Add` under the first list, answer the question, choose the app. `macpermit status <app>` says whether it is in the list.
          #|
          #|One choice changes that, off unless the user of the tool makes it: `"password_may_approve_an_unnamed_change": true` in the same file. The gap it opens: the question reads the same for every change of the page, so where another program asks for a change of its own in that same moment, the password may approve that one. Even so it goes there only to add the app, only right after this run's own `Add`, with nothing open before, and once a run; the list is read after. An agent does not make this choice for the owner.
          #|
          #|Answers `{"app": {…}, "changed": true, "met": true, "permissions": [{"permission": "…", "before": "absent", "wanted": "on", "after": "on", "did": ["…"], "saw": [], "allows": ["…"], "restart": false, "why": "", "left": ""}], "admin": "…", "open": "", "undo": ["…"]}`; `restart` is true where the app must be quit and reopened first. Already so is a success with `"changed": false`. A run that stops short exits 40, `"met": false`: `why` says what stopped it, `saw` each thing the page showed and at what second, `after` what the page shows now, `left` what to do.
        ),
        args=change_args("Turn on"),
      )
    Off =>
      @help.CommandHelp::new(
        "off",
        group=by_the_agent,
        text=(
          #|Turns the named permissions off for one app: its Accessibility entry is removed (which asks for the password), its Screen Recording switch turned off. An app that is not in a list is off already.
          #|
          #|Answers as `on` does, and exits 40 as it does. With a file panel up that this run did not open, it does what the page shown allows, and says so in `open`; a page that cannot be reached is refused, `busy`. A `limited` entry that is removed cannot be put back as it was: `irreversible` says so, and `"undo"` is `null`.
        ),
        args=change_args("Turn off"),
      )
    Doctor =>
      @help.CommandHelp::new(
        "doctor",
        group=by_the_agent,
        text=(
          #|Says whether this Mac can run `macpermit`: Cua Driver and its own two permissions, the password command (with none, Screen Recording's switch still works), an administrator or Privileges.app, macOS's version. Reads everything, changes nothing, and never runs the password command.
          #|
          #|Answers `{"findings": [{"finding": "…", "fix": "…"}]}`, empty when there is nothing to fix.
        ),
      )
    Help =>
      @help.CommandHelp::new(
        "help",
        group=by_the_agent,
        text="Shows one topic of this manual, or all of it.",
        args=[
          @help.Arg::positional(
            "topic",
            help="The topic, or `all` for the whole manual; none answers the index.",
            required=false,
          ),
        ],
        request=false,
      )
  }
}

///|
/// The binary's manual, assembled from the help written on each type.
fn manual() -> @help.Help[Command] {
  @help.Help::new(
    @core.binary,
    text=(
      #|`macpermit` turns two privacy permissions of a Mac on and off for one app its owner names: Accessibility and Screen Recording. An agent runs it while nobody is at the screen; it presses the buttons of System Settings through Cua Driver, and writes no permission any other way.
      #|
      #|Every command answers in words on stdout, to be read as they are; with `--json`, one JSON object, for a program. The exit code says which of two shapes it has:
      #|
      #|- 0 or 40, an answer: the object on the command's own page, whose fields its words hold too. 40 is an `on` or `off` that stopped short, `"met": false`: it may have pressed something, and says what.
      #|- any other, a refusal: nothing was pressed. It is `{"error": "…", "faults": [{"code": "…", "message": "…", "fix": "…"}]}`, in words an `error:` and a `fix:` line for each fault. The exit code is the first fault's; each code is one of:
      #|
      #|{table:refusal}
      #|
      #|Run `macpermit doctor` first on a new Mac, then `on … --dry-run` before `on`.
    ),
    commands=[
      // in the order `help` lists them
      Status,
      On,
      Off,
      Doctor,
      Help,
    ],
  ).table("refusal", @core.Refusal::all())
}

///|
/// Prints `answer` and exits with its code.
fn finish(answer : @core.Answer) -> Unit {
  @output.words(printed(answer))
  exit(answer)
}

///|
/// `answer` as this run prints it: in words, or its one JSON object when
/// its arguments ask for JSON or its command always answers it.
fn printed(answer : @core.Answer) -> String {
  if manual().json(@env.args()[1:].to_owned()) {
    ToJson::to_json(answer).stringify()
  } else {
    answer.words()
  }
}

///|
/// Exits with `answer`'s code, once it is printed.
fn exit(answer : @core.Answer) -> Unit {
  let code = answer.exit_code().get()
  if code != 0 {
    @env.exit(code)
  }
}

///|
/// Answers `help`: the index with no topic, else the topic, `all` the whole
/// manual.
fn help(manual : @help.Help[Command], args : @argparse.Matches) -> Unit {
  let topic = value(args, "topic")
  let answer = try {
    if topic == "" {
      manual.index()
    } else {
      manual.topic_help(topic)
    }
  } catch {
    Faults(faults) => return finish(@core.Answer::usage(faults.join("; ")))
  }
  @output.markdown(answer)
}

///|
/// Entry point: parse argv into a `Request`, carry it to `handle`, print its
/// `Answer` with the exit code it derives.
fn main {
  let argv = @env.args()[1:].to_owned()
  if argv == ["--version"] {
    @output.markdown("\{@core.binary} \{version}")
    return
  }
  let manual = manual()
  match manual.parse(argv, env=@env.get_env_vars()) {
    Answer(text) => @output.markdown(text)
    Refused(why) =>
      finish(@core.Answer::usage(why, command?=manual.command_named(argv)))
    Run(Help, args) => help(manual, args)
    // Every other command: its `Request`, read as its help declares it.
    Run(command, args) => {
      guard request(manual, command, args) is Some(request) else { return }
      finish(@service.handle(request))
    }
  }
}

///|
/// `command`'s `Request`, read from `args` as its help declares each
/// field; `None` once the refusal of what it lacks is printed.
fn request(
  manual : @help.Help[Command],
  command : Command,
  args : @argparse.Matches,
) -> @core.Request? {
  let refused = match manual.request(command, args) {
    Ok(json) =>
      try {
        return Some(@json.from_json(json))
      } catch {
        error => error.to_string()
      }
    Err(why) => why
  }
  finish(@core.Answer::usage(refused))
  None
}

///|
/// The one value an argument was given; empty when it was given none.
fn value(args : @argparse.Matches, name : String) -> String {
  match args.values.get(name) {
    Some([value, ..]) => value
    _ => ""
  }
}
