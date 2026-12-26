///|
/// The binary built for native: the path of its executable.
async fn binary() -> String {
  let built = @process.run(
    "moon",
    ["build", "--target", "native", "cmd/main"],
    stdout=Collect,
    stderr=Collect,
  )
  let path = built
    .stdout_text()
    .split("\n")
    .filter_map(line => {
      let line = line.trim()
      if line.has_suffix("main.exe") {
        line.split(" ").to_array().last().map(path => path.to_owned())
      } else {
        None
      }
    })
  guard path.next() is Some(path) else {
    fail("`moon build` named no main.exe: \{built.stdout_text()}")
  }
  path
}

///|
/// What the real binary answers `args`: its exit code, stdout and stderr.
/// Asked for JSON, with `--json` before them, unless in `words`, `args`
/// alone, on the stand-ins' `mac`: without one, no command that asks the
/// Mac anything. `exe` is the binary already built, when a test has it.
async fn run(
  args : Array[String],
  exe? : String,
  words~ : Bool = false,
  mac? : @mac.Mac,
) -> (Int32, String, String) {
  let args = if words { args } else { ["--json", ..args] }
  let exe = match exe {
    Some(exe) => exe
    None => binary()
  }
  let ran = @process.run(
    exe,
    args,
    extra_env=environment(mac),
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  (ran.exit_code, ran.stdout_text(), ran.stderr_text())
}

///|
/// The environment in which the binary finds `mac`'s stand-ins first.
fn environment(mac : @mac.Mac?) -> Map[String, String] {
  match mac {
    None => Map([])
    Some(mac) => {
      let env = mac.env.copy()
      env["PATH"] = mac.path
      env["XDG_CONFIG_HOME"] = mac.dir
      env
    }
  }
}

///|
async test "doctor answers its findings, exit 0" {
  @mac.on_a_mac({}, mac => {
    let (code, out, err) = run(["doctor"], mac~)
    assert_eq((code, err), (0, ""))
    assert_eq(@json.parse(out), { "findings": [] })
  })
}

///|
/// What `ps` shows of every process now. It hides the environment of
/// macOS's own programs, which the stand-in looks through itself.
async fn processes() -> String {
  @process.run("/bin/ps", ["-axwwE", "-o", "command"], stdout=Collect).stdout_text()
}

///|
async test "on, run for real: the password shows in no process, answer or log" {
  let exe = binary()
  @mac.on_a_mac({ "faults": { "touch": 1 } }, mac => {
    let mut answered : (Int32, String, String)? = None
    let mut looks = 0
    @async.with_task_group(group => {
      group.spawn_bg(() => {
        answered = Some(run(["on", mac.app(), "--accessibility"], exe~, mac~))
      })
      while answered is None {
        let seen = processes()
        looks = looks + 1
        assert_false(seen.contains("Orchard"))
        @async.sleep(5)
      }
    })
    assert_true(looks > 20, msg="only \{looks} looks")
    guard! answered is Some((code, out, err))
    assert_eq((code, err), (0, ""))
    guard! @json.parse(out)
      is {
        "changed": True,
        "permissions": [{ "after": "on", "why": "", .. }],
        ..
      }
    let state = @fs.read_text("\{mac.dir}/state.json")
    assert_eq(mac.state()["submitted"], ["right"])
    assert_false((state + out).contains("Orchard"))
    assert_false(state.contains("leaked"))
  })
}

///|
/// Starts `on` with an owner's command that never answers, and sends the
/// binary `signal` once it waits for that as an administrator, or once
/// `ready` where given. What it answered.
async fn ended_by(
  signal : String,
  mac : @mac.Mac,
  exe : String,
  permissions~ : Array[String] = ["--accessibility"],
  ready~ : async () -> Bool = () => @fs.exists("\{mac.dir}/asked"),
) -> (Int32, String) {
  mac.write(
    "password",
    "#!/bin/sh\ntouch '\{mac.dir}/asked'\nexec sleep 20\n",
    0o700,
  )
  let mut code = -1
  @async.with_task_group(group => {
    let started = @process.spawn(
      group,
      "/bin/sh",
      [
        "-c",
        "echo $$ >'\{mac.dir}/pid'; exec \"$@\" >'\{mac.dir}/out'",
        "sh",
        exe,
        "--json",
        "on",
        mac.app(),
        ..permissions,
      ],
      extra_env=environment(Some(mac)),
      accepted_exit_code=_ => true,
    )
    @async.with_timeout(40000, () => {
      while !ready() {
        @async.sleep(20)
      }
    })
    assert_eq(mac.state()["admin"], 1)
    let pid = @fs.read_text("\{mac.dir}/pid").trim().to_owned()
    @process.run("/bin/kill", ["-\{signal}", pid]) |> ignore
    code = started.wait()
  })
  (code, @fs.read_text("\{mac.dir}/out"))
}

///|
async test "a signal midway: the right is given back, the question cancelled, and it is said" {
  let exe = binary()
  @mac.on_a_mac({}, mac => {
    let (code, out) = ended_by("TERM", mac, exe)
    let state = mac.state()
    assert_eq((state["admin"], state["sheet"]), (0, Json::null()))
    assert_eq(code, 40)
    guard! @json.parse(out)
      is {
        "changed": False,
        "permissions": [{ "after": "absent", "why": String(why), .. }],
        ..
      }
    assert_eq(why, "a signal ended the run")
  })
}

///|
async test "a signal while the file panel is up: the panel is closed" {
  let exe = binary()
  @mac.on_a_mac(
    {
      "deaf_panel": 1,
      "recent": [],
      "scr": [{ "name": "Alpha Notes", "on": 0 }],
    },
    mac => {
      let (code, out) = ended_by(
        "TERM",
        mac,
        exe,
        permissions=["--screen-recording", "--accessibility"],
        // It pressed a key in the panel: the panel is its own, and open.
        ready=() => mac.times(tool="press_key") > 0,
      )
      let state = mac.state()
      assert_eq((state["admin"], state["sheet"]), (0, Json::null()))
      assert_eq(code, 40)
      // What was done before the signal is not told as cut short.
      guard! @json.parse(out)
        is {
          "permissions": [
            { "after": "on", "why": "", .. },
            { "after": "absent", "why": "a signal ended the run", .. },
          ],
          ..
        }
    },
  )
}

///|
async test "killed outright, the guard still gives the right back" {
  let exe = binary()
  @mac.on_a_mac({}, mac => {
    ended_by("KILL", mac, exe) |> ignore
    @async.with_timeout(20000, () => {
      while mac.state()["admin"] != 0 {
        @async.sleep(20)
      }
    })
  })
}

///|
async test "--version names the binary and its stamped version" {
  let (code, out, err) = run(["--version"], words=true)
  assert_eq((code, err), (0, ""))
  assert_true(out.has_prefix("\{@core.binary} 0.1.0"), msg=out)
}

///|
async test "--help answers the manual's index" {
  let (code, out, err) = run(["--help"])
  assert_eq((code, err), (0, ""))
  assert_eq(out, manual().index())
}

///|
async test "a command there is not is refused: usage, exit 2" {
  let (code, out, err) = run(["nosuch"])
  assert_eq((code, err), (2, ""))
  let answer : @core.Answer = @json.from_json(@json.parse(out))
  guard answer is Refused(faults~, ..) && faults.length() == 1 else {
    fail("not one fault: \{out}")
  }
  assert_eq(faults[0].code, Usage)
  assert_eq(
    faults[0].fix,
    "run `\{@core.binary} --help`, then the command with what it takes",
  )
}

///|
async test "a command given an argument it does not take is refused: its own --help, in message and fix" {
  let (code, out, err) = run(["help", "--bogus"])
  assert_eq((code, err), (2, ""))
  let answer : @core.Answer = @json.from_json(@json.parse(out))
  guard answer is Refused(faults~, ..) && faults.length() == 1 else {
    fail("not one fault: \{out}")
  }
  let help = "run `\{@core.binary} help --help`"
  assert_eq(faults[0].code, Usage)
  assert_eq(faults[0].fix, "\{help}, then the command with what it takes")
  assert_true(faults[0].message.contains(help), msg=out)
}

///|
test "argv is the command it names with what it was given; anything else is refused, with where its help is" {
  let manual = manual()
  guard! manual.parse(["--json", "on", "/A.app", "--screen-recording"])
    is Run(On, args)
  assert_eq(value(args, "app"), "/A.app")
  assert_true(args.flags.get("screen-recording") is Some(true))
  assert_false(args.flags.get("accessibility") is Some(true))
  // After `--` nothing is a flag, nor asks for help or JSON.
  guard! manual.parse(["status", "--", "--help"]) is Run(Status, args)
  assert_eq(value(args, "app"), "--help")
  for
    one in [
      (["nosuch"], "macpermit"),
      (["on"], "macpermit on"),
      (["off", "/A.app", "--bogus"], "macpermit off"),
      (["status", "/A.app", "/B.app"], "macpermit status"),
    ] {
    guard! manual.parse(one.0) is Refused(why)
    assert_true(why.has_suffix("; run `\{one.1} --help`"), msg=why)
  }
  guard! manual.parse(["on", "--help"]) is Answer(page)
  assert_eq(page, manual.command_help("on"))
  guard! manual.parse(["-h"]) is Answer(page)
  assert_eq(page, manual.index())
  // A refused argv is answered in JSON too, where it asks for it.
  assert_true(manual.json(["on", "/A.app", "--json"]))
  assert_true(manual.json(["nosuch", "--json"]))
  assert_false(manual.json(["on", "/A.app"]))
  assert_false(manual.json(["nosuch", "--", "--json"]))
}

///|
test "a command's request holds what its arguments were given, and names one it lacks" {
  let manual = manual()
  let asked = fn(argv : Array[String]) -> Result[Json, String] {
    guard! manual.parse(argv) is Run(command, args)
    manual.request(command, args)
  }
  for
    one in [
      (["status"], @core.Request::Status(app=None)),
      (["status", "/A.app"], Status(app=Some("/A.app"))),
      (["doctor"], Doctor),
      (
        ["on", "/A.app", "--accessibility", "--dry-run"],
        On(
          app="/A.app",
          accessibility=true,
          screen_recording=false,
          dry_run=true,
        ),
      ),
      (
        ["off", "/A.app", "--screen-recording"],
        Off(
          app="/A.app",
          accessibility=false,
          screen_recording=true,
          dry_run=false,
        ),
      ),
    ] {
    guard! asked(one.0) is Ok(json)
    assert_eq(@json.from_json(json), one.1)
  }
  // An app given as nothing is no app.
  guard! asked(["on", "", "--accessibility"]) is Err(why)
  assert_eq(why, "`macpermit on` takes `<app>`")
}

///|
test "help answers a command's page, the whole manual or a refusal that names what there is" {
  let manual = manual()
  let page = manual.command_help("on")
  assert_true(page.has_prefix("# `macpermit on`\n"), msg=page)
  assert_true(page.contains("\nmacpermit on [OPTIONS] <app>\n"), msg=page)
  for
    listed in [
      "\n- `<app>`: The one app: ", "\n- `--accessibility`: Turn on Accessibility: ",
      "\n- `--screen-recording`: Turn on Screen Recording: ", "\n- `--dry-run`: Answer what would be done; press nothing.\n",
      "\n- `--json`: ",
    ] {
    assert_true(page.contains(listed), msg=page)
  }
  let whole = manual.topic_help("all")
  assert_eq(whole, manual.manual())
  for command in ["status", "on", "off", "doctor", "help"] {
    assert_true(whole.contains("\n#### `macpermit \{command}`\n"), msg=command)
  }
  // The flag every command takes is listed once, on the tool's own page, and a
  // line before the commands says each takes it.
  assert_eq(whole.split("\n- `--json`: ").count(), 2)
  assert_true(
    whole.contains(
      "\n## Commands\n\nEach command takes the arguments of `macpermit` above too; ",
    ),
    msg=whole,
  )
  let refused = fn(page : () -> String raise @help.Faults) {
    page() catch {
      Faults(faults) => faults.join("; ")
    }
  }
  assert_eq(
    refused(() => manual.command_help("nosuch")),
    "no command `nosuch`; commands are `status`, `on`, `off`, `doctor`, `help`",
  )
  assert_eq(
    refused(() => manual.topic_help("nosuch")),
    "no topic `nosuch`; topics are none",
  )
}

///|
test "the manual is whole" {
  @help.check(manual())
}

///|
/// The core's `Request`, as committed: generated from the manual, whose one
/// writer is the test below.
let request_path : String = "core/request.mbt"

///|
/// The command that writes `core/request.mbt` again from the manual.
let rewrite : String = "MACPERMIT_REQUEST=write moon test --target native -p macpermit/cmd/main"

///|
async test "core/request.mbt is what the manual generates" {
  let generated = manual().request_source(rewrite~)
  if @env.get_env_var("MACPERMIT_REQUEST") == Some("write") {
    @fs.write_text(request_path, generated)
  }
  // The skeleton's header, while it heads the file, is the skeleton's own
  // line, not the manual's.
  let committed = @fs.read_text(request_path)
  let committed = match committed.split_once("\n\n") {
    Some((first, rest)) if first.has_prefix("// tide-cli skeleton ") &&
      !first.contains("\n") => rest.to_owned()
    _ => committed
  }
  assert_true(
    committed == generated,
    msg="\{request_path} is not what the manual generates: run `\{rewrite}`",
  )
}
