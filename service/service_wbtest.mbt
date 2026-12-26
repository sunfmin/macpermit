///|
/// The password of the stand-in's user, invented.
const SECRET : String = "Orchard-7 \"plum\" é"

///|
/// The SHA-256 of `SECRET` in UTF-8, by `shasum -a 256`: all the stand-in is
/// told of it.
const SECRET_SHA : String = "2c8297bfaad806cefec08b9f9387eb6b0214c59449eab4d16d4f061d1ca12270"

///|
/// A Mac of stand-ins, in a scratch directory.
priv struct Mac {
  dir : String
  host : Host
}

///|
fn entry(name : String, detail : String) -> Json {
  { "name": name, "detail": detail }
}

///|
const FULL : String = "Control your entire Mac and all apps"

///|
/// Runs `body` on a Mac whose System Settings, users and driver are the
/// stand-ins, holding `state` beside what every test needs.
async fn on_a_mac(
  state : Map[String, Json],
  body : async (Mac) -> Unit,
  password~ : String = SECRET,
  configured~ : Bool = true,
) -> Unit {
  @scratch.with_dir("mac", dir => {
    let dir = @fs.realpath(dir)
    let app = "\{dir}/Alpha Notes.app"
    @fs.mkdir("\{app}/Contents", recursive=true, permission=0o755)
    @fs.write_text(
      "\{app}/Contents/Info.plist",
      (
        #|<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>test.alpha.notes</string></dict></plist>
      ),
      create_mode=CreateOrTruncate,
    )
    let all : Map[String, Json] = {
      "lang": "en",
      "page": Json::null(),
      "admin": 0,
      "secret": SECRET_SHA,
      "faults": {},
      "log": [],
      "acc": [entry("Beta", FULL), entry("Gamma", "No apps")],
      "scr": [{ "name": "Beta", "on": 1 }],
      "audio": [{ "name": "Alpha Notes", "on": 1 }],
      "recent": ["Alpha Notes"],
      "apps": [
        { "bundle_id": "test.alpha.notes", "launch_path": app },
        { "bundle_id": "test.beta", "launch_path": "/Applications/Beta.app" },
      ],
    }
    for key, value in state {
      all[key] = value
    }
    write(dir, "state.json", Json::object(all).stringify(), 0o600)
    write(dir, "password", "#!/bin/sh\nprintf '%s\\n' '\{password}'\n", 0o700)
    if configured {
      write(
        dir,
        "config.json",
        ({ "password_command": ["\{dir}/password"] } : Json).stringify(),
        0o600,
      )
    }
    let root = @fs.realpath("tests/standins") catch {
      _ => @fs.realpath("../tests/standins")
    }
    body({
      dir,
      host: {
        path: "\{root}:/usr/bin:/bin:/usr/sbin:/sbin",
        env: { "MACPERMIT_STANDIN": "\{dir}/state.json" },
        config: "\{dir}/config.json",
        limits: {
          read: 5000,
          admin: 5000,
          password: 5000,
          step: 2500,
          accept: 700,
          settle: 250,
          pause: 10,
          change: 15000,
        },
      },
    })
  })
}

///|
async fn write(
  dir : String,
  name : String,
  text : String,
  permission : Int32,
) -> Unit {
  @fs.write_text(
    "\{dir}/\{name}",
    text,
    create_mode=CreateOrTruncate,
    permission~,
  )
}

///|
async fn Mac::state(self : Mac) -> Map[String, Json] {
  guard! @json.parse(@fs.read_text("\{self.dir}/state.json")) is Object(state)
  state
}

///|
fn Mac::app(self : Mac) -> String {
  "\{self.dir}/Alpha Notes.app"
}

///|
async fn Mac::on(
  self : Mac,
  accessibility~ : Bool = false,
  screen_recording~ : Bool = false,
  dry_run~ : Bool = false,
) -> @core.Answer {
  handle(
    On(app=self.app(), accessibility~, screen_recording~, dry_run~),
    host=self.host,
  )
}

///|
async fn Mac::off(
  self : Mac,
  accessibility~ : Bool = false,
  screen_recording~ : Bool = false,
  dry_run~ : Bool = false,
) -> @core.Answer {
  handle(
    Off(app=self.app(), accessibility~, screen_recording~, dry_run~),
    host=self.host,
  )
}

///|
/// The names and lines of the stand-in's Accessibility list.
async fn Mac::accessibility(self : Mac) -> Json {
  self.state()["acc"]
}

///|
/// How often `program` was run with `argv`, or the driver's `tool` called.
async fn Mac::times(
  self : Mac,
  program? : String,
  tool? : String,
  first? : String,
) -> Int32 {
  guard! self.state()["log"] is Array(log)
  log
  .iter()
  .filter(line => {
    guard line is Object(line) else { return false }
    let argv = if line.get("argv") is Some(Array([String(word), ..])) {
      word
    } else {
      ""
    }
    program.map_or(true, name => line.get("program") == Some(Json::string(name))) &&
    tool.map_or(true, name => line.get("tool") == Some(Json::string(name))) &&
    first.map_or(true, word => argv == word)
  })
  .count()
}

///|
/// Everything a run may never do, whatever it was asked: press what is not
/// its own, keep the admin right, or show the password.
async fn Mac::clean(self : Mac, answer : @core.Answer) -> Unit {
  let state = self.state()
  assert_true(state.get("wrong_press") is None)
  let shown = ToJson::to_json(answer).stringify() +
    answer.words() +
    @fs.read_text("\{self.dir}/state.json")
  assert_false(shown.contains("Orchard"))
  assert_false(shown.contains("plum"))
}

///|
/// What became of the first permission of an answer.
fn change(answer : @core.Answer) -> @core.Change raise {
  guard answer is Changed(permissions~, ..) && permissions.length() > 0 else {
    fail("not an answer of a change: \{answer.words()}")
  }
  permissions[0]
}

///|
fn refusal(answer : @core.Answer) -> String {
  match ToJson::to_json(answer) {
    { "faults": [{ "code": String(code), .. }, ..], .. } => code
    other => other.stringify()
  }
}

///|
async test "on gives an app full Accessibility, and gives the admin right back" {
  on_a_mac({ "faults": { "touch": 1, "empty_user": 1, "lost_add": 1 } }, mac => {
    let answer = mac.on(accessibility=true)
    let one = change(answer)
    assert_eq((one.why, one.before, one.after), ("", "absent", "on"))
    assert_eq(one.allows.length(), 5)
    assert_eq(answer.exit_code().get(), 0)
    assert_eq(mac.accessibility(), [
      entry("Beta", FULL),
      entry("Gamma", "No apps"),
      entry("Alpha Notes", FULL),
    ])
    let state = mac.state()
    assert_eq(state["submitted"], ["right"])
    assert_eq(state["admin"], 0)
    guard! answer is Changed(admin=Some(admin), taking_back~, app~, ..)
    assert_true(admin.has_suffix("is a standard user again"))
    assert_eq(taking_back.undo, ["macpermit off '\{mac.app()}' --accessibility"])
    assert_eq(
      (app.bundle_id, app.signature.signed),
      ("test.alpha.notes", false),
    )
    // The company's log is told what is done, and for which app.
    guard! state["log"] is Array(log)
    let reasons = log
      .iter()
      .filter_map(line => {
        if line is { "argv": ["--add", "--reason", String(reason)], .. } {
          Some(reason)
        } else {
          None
        }
      })
      .collect()
    assert_eq(reasons, [
      "Turn on Accessibility (full control of this Mac) for Alpha Notes (test.alpha.notes) in System Settings, with macpermit",
    ])
    mac.clean(answer)
  })
}

///|
async test "on again does nothing, and says so" {
  on_a_mac({ "acc": [entry("Alpha Notes", FULL)] }, mac => {
    let answer = mac.on(accessibility=true)
    guard! answer is Changed(admin=None, taking_back~, permissions~, ..)
    assert_eq(taking_back.undo.length(), 0)
    assert_eq((permissions[0].before, permissions[0].after), ("on", "on"))
    assert_eq(permissions[0].did.length(), 0)
    assert_eq(answer.exit_code().get(), 0)
    assert_eq(mac.times(tool="click"), 0)
    assert_eq(mac.times(program="PrivilegesCLI"), 0)
    guard! ToJson::to_json(answer) is { "changed": False, .. }
  })
}

///|
async test "off removes the app's entry alone" {
  let acc : Json = [
    entry("Beta", FULL),
    entry("Alpha Notes", FULL),
    entry("Gamma", "No apps"),
  ]
  on_a_mac({ "acc": acc, "chosen": 0 }, mac => {
    let answer = mac.off(accessibility=true)
    let one = change(answer)
    assert_eq((one.why, one.before, one.after), ("", "on", "absent"))
    assert_eq(mac.accessibility(), [
      entry("Beta", FULL),
      entry("Gamma", "No apps"),
    ])
    mac.clean(answer)
  })
}

///|
async test "a limited entry is removed and added again, a question each" {
  on_a_mac({ "acc": [entry("Alpha Notes", "Beta")] }, mac => {
    let answer = mac.on(accessibility=true)
    let one = change(answer)
    assert_eq((one.why, one.before, one.after), ("", "limited", "on"))
    assert_eq(mac.state()["submitted"], ["right", "right"])
    guard! answer is Changed(taking_back~, ..)
    assert_true(taking_back.irreversible != "")
    mac.clean(answer)
  })
}

///|
async test "an app System Settings does not offer is added by its path" {
  on_a_mac({ "recent": ["Beta"] }, mac => {
    let answer = mac.on(accessibility=true, screen_recording=true)
    guard! answer is Changed(permissions~, ..)
    assert_eq(permissions.map(one => (one.permission, one.why, one.after)), [
      ("screen_recording", "", "on"),
      ("accessibility", "", "on"),
    ])
    assert_true(permissions[0].restart)
    assert_true(permissions[0].left.contains("quit and reopen Alpha Notes"))
    mac.clean(answer)
  })
}

///|
async test "Screen Recording is its switch, the app never quit for it" {
  let scr : Json = [
    { "name": "Beta", "on": 1 },
    { "name": "Alpha Notes", "on": 0 },
  ]
  on_a_mac({ "scr": scr, "faults": { "stale": 2, "user_busy": 2 } }, mac => {
    let answer = mac.on(screen_recording=true)
    let one = change(answer)
    assert_eq(
      (one.why, one.before, one.after, one.restart),
      ("", "off", "on", true),
    )
    mac.clean(answer)
    let answer = mac.off(screen_recording=true)
    assert_eq((change(answer).why, change(answer).after), ("", "off"))
    assert_eq(mac.state()["scr"], scr)
    assert_eq(mac.state()["admin"], 0)
    assert_eq(mac.times(tool="type_text"), 0)
    mac.clean(answer)
  })
}

///|
async test "a dry run answers the plan and presses nothing" {
  on_a_mac({ "acc": [entry("Alpha Notes", "No apps")] }, mac => {
    let answer = mac.on(accessibility=true, screen_recording=true, dry_run=true)
    guard! answer is Planned(plan~, app~, ..)
    assert_eq(app.name, "Alpha Notes")
    assert_eq(plan.map(plan => (plan.now, plan.steps.length())), [
      ("absent", 1),
      ("limited", 2),
    ])
    assert_eq(mac.times(tool="click"), 0)
    assert_eq(mac.times(program="PrivilegesCLI"), 0)
  })
}

///|
async test "a question about anything else stops the run, nothing pressed" {
  for fault in ["foreign", "other_app"] {
    on_a_mac(
      { "faults": Json::object(Map([(fault, 1)])), "others_name": "Beta" },
      mac => {
        let answer = mac.on(accessibility=true)
        let one = change(answer)
        assert_true(one.why.has_prefix("something else is asked"))
        assert_true(
          one.why.contains(
            if fault == "foreign" {
              "wants to manage"
            } else {
              "“Beta”"
            },
          ),
        )
        assert_eq((one.after, answer.exit_code().get()), ("absent", 40))
        assert_true(one.left.has_prefix("answer or cancel what is open"))
        let state = mac.state()
        assert_eq(state["admin"], 0)
        assert_eq(mac.times(tool="type_text"), 0)
        // It still stands there for its owner.
        guard! state["sheet"] is Object(_)
        mac.clean(answer)
      },
    )
  }
}

///|
async test "a refused password is given once, and the question cancelled" {
  on_a_mac({}, password="Orchard-8", mac => {
    let answer = mac.on(accessibility=true)
    let one = change(answer)
    assert_eq(one.why, "the password was not accepted, and is not tried again")
    assert_eq(mac.times(tool="type_text"), 1)
    let state = mac.state()
    assert_eq(state["submitted"], ["wrong"])
    assert_eq((state["sheet"], state["admin"]), (Json::null(), 0))
    assert_eq(answer.exit_code().get(), 40)
    mac.clean(answer)
  })
}

///|
async test "a recording that starts midway keeps the password back" {
  on_a_mac({ "faults": { "starts_recording": 1 } }, mac => {
    let answer = mac.on(accessibility=true)
    assert_true(change(answer).why.contains("began to record"))
    assert_eq(mac.times(tool="type_text"), 0)
    assert_eq(mac.state()["admin"], 0)
    mac.clean(answer)
  })
}

///|
async test "a password command that fails says nothing of what it printed" {
  on_a_mac({}, mac => {
    write(
      mac.dir,
      "password",
      "#!/bin/sh\necho Orchard; echo plum >&2; exit 3\n",
      0o700,
    )
    let answer = mac.on(accessibility=true)
    assert_eq(change(answer).why, "the password command failed, exit 3")
    assert_eq(mac.state()["admin"], 0)
    mac.clean(answer)
  })
}

///|
async test "an administrator is left one" {
  on_a_mac({ "admin": 1 }, mac => {
    let answer = mac.on(accessibility=true)
    assert_eq(change(answer).why, "")
    assert_eq(mac.state()["admin"], 1)
    assert_eq(mac.times(program="PrivilegesCLI"), 0)
  })
}

///|
async test "an admin right that stays is said" {
  on_a_mac({ "faults": { "stays_admin": 1 } }, mac => {
    guard! mac.on(accessibility=true) is Changed(admin=Some(admin), ..)
    assert_true(admin.contains("STILL an administrator"))
  })
}

///|
async test "no admin right: nothing is pressed" {
  on_a_mac({ "faults": { "no_admin": 1 } }, mac => {
    let answer = mac.on(accessibility=true)
    assert_true(change(answer).why.contains("did not make"))
    assert_eq(mac.times(tool="click"), 0)
  })
}

///|
async test "a run that is ended midway answers, and gives the right back" {
  on_a_mac({ "faults": { "foreign": 1 } }, mac => {
    let host = { ..mac.host, limits: { ..mac.host.limits, settle: 60000, }, }
    let mut answer : @core.Answer? = None
    @async.with_timeout_opt(2500, () => {
      answer = Some(
        handle(
          On(
            app=mac.app(),
            accessibility=true,
            screen_recording=false,
            dry_run=false,
          ),
          host~,
        ),
      )
    })
    |> ignore
    guard! answer is Some(answer)
    assert_eq(change(answer).why, "a signal ended the run")
    assert_eq(change(answer).after, "absent")
    assert_eq(mac.state()["admin"], 0)
    mac.clean(answer)
  })
}

///|
async test "what cannot go well is refused before anything is pressed" {
  let cases : Array[(Map[String, Json], Bool, String)] = [
    ({ "faults": { "no_permission": 1 } }, true, "no_driver"),
    ({ "recording": 1 }, true, "recording"),
    ({}, false, "no_password"),
    ({ "sheet": { "kind": "foreign" } }, true, "busy"),
    (
      { "acc": [entry("Alpha Notes", FULL), entry("Alpha Notes", "Beta")] },
      true,
      "two_entries",
    ),
    ({ "lang": "fr" }, true, "unreadable"),
    (
      {
        "apps": [
          {
            "bundle_id": "test.impostor",
            "launch_path": "/elsewhere/Alpha Notes.app",
          },
        ],
      },
      true,
      "ambiguous_app",
    ),
  ]
  for one in cases {
    on_a_mac(one.0, configured=one.1, mac => {
      let answer = mac.on(accessibility=true)
      assert_eq(refusal(answer), one.2)
      assert_eq(mac.times(tool="click"), 0)
      assert_eq(mac.times(program="PrivilegesCLI"), 0)
      assert_eq(mac.times(tool="type_text"), 0)
    })
  }
  on_a_mac({}, mac => {
    assert_eq(refusal(mac.on()), "usage")
    for app in ["/nowhere/None.app", "test.*", "test.none", mac.dir] {
      let answer = handle(Status(app=Some(app)), host=mac.host)
      assert_eq(refusal(answer), "no_app")
    }
    @fs.chmod(mac.host.config, 0o666)
    assert_eq(refusal(mac.on(accessibility=true)), "no_password")
  })
}

///|
async test "status reads both lists, in English and in Chinese" {
  on_a_mac({}, mac => {
    guard! handle(Status(app=None), host=mac.host) is Lists(lists~)
    let told = lists.map(list => {
      (list.permission, list.entries.map(one => (one.name, one.state)))
    })
    assert_eq(told, [
      ("accessibility", [("Beta", "on"), ("Gamma", "limited")]),
      ("screen_recording", [("Beta", "on")]),
    ])
    assert_eq(mac.times(tool="click"), 0)
  })
  let acc : Json = [entry("Alpha Notes", "控制整台Mac和所有App")]
  on_a_mac({ "lang": "zh", "acc": acc }, mac => {
    let answer = handle(Status(app=Some("test.alpha.notes")), host=mac.host)
    guard! answer is Held(permissions~, ..)
    assert_eq(permissions.map(one => (one.listed, one.state)), [
      (true, "on"),
      (false, "absent"),
    ])
    assert_eq(change(mac.off(accessibility=true)).why, "")
    assert_eq(change(mac.on(accessibility=true)).why, "")
    assert_eq(change(mac.on(screen_recording=true)).why, "")
  })
}

///|
async test "doctor names what is missing, and never runs the password command" {
  on_a_mac({}, mac => {
    write(mac.dir, "password", "#!/bin/sh\ntouch '\{mac.dir}/ran'\n", 0o700)
    let findings = mac.host.doctor()
    assert_eq(
      findings
      .iter()
      .filter(one => !one.finding.contains("this is macOS"))
      .count(),
      0,
    )
    assert_false(@fs.exists("\{mac.dir}/ran"))
  })
  on_a_mac(
    { "faults": { "no_permission": 1 }, "recording": 1 },
    configured=false,
    mac => {
      let said = mac.host.doctor().map(one => one.finding).join("\n")
      assert_true(said.contains("lacks its own Accessibility"))
      assert_true(said.contains("is recording"))
      assert_true(said.contains("no password command is configured"))
    },
  )
}
