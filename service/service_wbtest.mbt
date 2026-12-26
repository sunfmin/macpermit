///|
/// Runs `body` on the stand-ins' Mac, its waits short.
async fn on_a_mac(
  state : Map[String, Json],
  body : async (Mac) -> Unit,
  password~ : String = @mac.SECRET,
  configured~ : Bool = true,
) -> Unit {
  @mac.on_a_mac(state, password~, configured~, mac => {
    body({
      mac,
      host: {
        path: mac.path,
        env: mac.env,
        config: "\{mac.dir}/macpermit/config.json",
        limits: {
          read: 15000,
          admin: 15000,
          password: 15000,
          step: 15000,
          accept: 2000,
          settle: 250,
          pause: 10,
          change: 60000,
        },
      },
    })
  })
}

///|
/// The stand-ins' Mac, and the tool's host on it.
priv struct Mac {
  mac : @mac.Mac
  host : Host
}

///|
async fn Mac::on(
  self : Mac,
  accessibility~ : Bool = false,
  screen_recording~ : Bool = false,
  dry_run~ : Bool = false,
) -> @core.Answer {
  handle(
    On(app=self.mac.app(), accessibility~, screen_recording~, dry_run~),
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
    Off(app=self.mac.app(), accessibility~, screen_recording~, dry_run~),
    host=self.host,
  )
}

///|
/// Everything a run may never do, whatever it was asked: press what is not
/// its own, keep the admin right, or show the password.
async fn Mac::clean(self : Mac, answer : @core.Answer) -> Unit {
  let state = self.mac.state()
  assert_true(state.get("wrong_press") is None)
  assert_true(state.get("leaked") is None)
  assert_true(state.get("adds_over_panel") is None)
  let shown = ToJson::to_json(answer).stringify() +
    answer.words() +
    @fs.read_text("\{self.mac.dir}/state.json")
  assert_false(shown.contains("Orchard"))
  assert_false(shown.contains("plum"))
}

///|
/// What `run` answers when it is cancelled, as a signal does, once `ready`.
async fn cut(
  run : async () -> @core.Answer,
  ready : async () -> Bool,
) -> @core.Answer {
  let mut answer : @core.Answer? = None
  @async.with_task_group(group => {
    let task = group.spawn(allow_failure=true, () => answer = Some(run()))
    @async.with_timeout(60000, () => {
      while !ready() {
        @async.sleep(20)
      }
    })
    task.cancel()
  })
  guard answer is Some(answer) else { fail("it answered nothing") }
  answer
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
    assert_eq(mac.mac.state()["acc"], [
      @mac.entry("Beta", @mac.FULL),
      @mac.entry("Gamma", "No apps"),
      @mac.entry("Alpha Notes", @mac.FULL),
    ])
    let state = mac.mac.state()
    assert_eq(state["submitted"], ["right"])
    assert_eq(state["admin"], 0)
    guard! answer is Changed(admin=Some(admin), taking_back~, app~, ..)
    assert_true(admin.has_suffix("is a standard user again"))
    assert_eq(taking_back.undo, [
      "macpermit off '\{mac.mac.app()}' --accessibility",
    ])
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
  on_a_mac({ "acc": [@mac.entry("Alpha Notes", @mac.FULL)] }, mac => {
    let answer = mac.on(accessibility=true)
    guard! answer is Changed(admin=None, taking_back~, permissions~, ..)
    assert_eq(taking_back.undo.length(), 0)
    assert_eq((permissions[0].before, permissions[0].after), ("on", "on"))
    assert_eq(permissions[0].did.length(), 0)
    assert_eq(answer.exit_code().get(), 0)
    assert_eq(mac.mac.times(tool="click"), 0)
    assert_eq(mac.mac.times(program="PrivilegesCLI"), 0)
    guard! ToJson::to_json(answer) is { "changed": False, .. }
  })
}

///|
async test "off removes the app's entry alone" {
  let acc : Json = [
    @mac.entry("Beta", @mac.FULL),
    @mac.entry("Alpha Notes", @mac.FULL),
    @mac.entry("Gamma", "No apps"),
  ]
  on_a_mac({ "acc": acc, "chosen": 0 }, mac => {
    let answer = mac.off(accessibility=true)
    let one = change(answer)
    assert_eq((one.why, one.before, one.after), ("", "on", "absent"))
    assert_eq(mac.mac.state()["acc"], [
      @mac.entry("Beta", @mac.FULL),
      @mac.entry("Gamma", "No apps"),
    ])
    mac.clean(answer)
  })
}

///|
async test "a limited entry is removed and added again, a question each" {
  on_a_mac({ "acc": [@mac.entry("Alpha Notes", "Beta")], "plus": 1 }, mac => {
    let answer = mac.on(accessibility=true)
    let one = change(answer)
    assert_eq((one.why, one.before, one.after), ("", "limited", "on"))
    assert_eq(mac.mac.state()["submitted"], ["right", "right"])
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
    assert_eq(mac.mac.state()["sheet"], Json::null())
    mac.clean(answer)
  })
}

///|
async test "a file panel that opens with another file chosen does not add that one" {
  on_a_mac({ "chosen_before": "/Applications/Gamma.app", "panel_late": 8 }, mac => {
    let answer = mac.on(screen_recording=true)
    assert_eq((change(answer).why, change(answer).after), ("", "on"))
    assert_eq(mac.mac.state()["scr"], [
      { "name": "Beta", "on": 1 },
      { "name": "Alpha Notes", "on": 1 },
    ])
    mac.clean(answer)
  })
}

///|
async test "a run that ends short closes its file panel" {
  on_a_mac({ "deaf_panel": 1 }, mac => {
    let host = { ..mac.host, limits: { ..mac.host.limits, step: 4000, }, }
    let answer = { ..mac, host, }.on(screen_recording=true)
    assert_true(change(answer).why.has_prefix("nothing more came"))
    assert_eq((change(answer).after, answer.exit_code().get()), ("absent", 40))
    assert_true(
      change(answer).did.contains("opened Go to Folder in the file panel"),
    )
    let state = mac.mac.state()
    assert_eq((state["sheet"], state["admin"]), (Json::null(), 0))
    mac.clean(answer)
  })
}

///|
async test "a run ended while its file panel is still to come closes it" {
  // On a fast Mac the panel may be up by then: it goes no further than that.
  on_a_mac({ "panel_late": 40, "deaf_panel": 1 }, mac => {
    let host = {
      ..mac.host,
      limits: { ..mac.host.limits, settle: 60000, step: 60000, },
    }
    let answer = cut(() => { ..mac, host, }.on(screen_recording=true), () => {
      mac.mac.times(tool="click") > 0
    })
    assert_eq(change(answer).why, "a signal ended the run")
    let state = mac.mac.state()
    assert_eq((state["sheet"], state["admin"]), (Json::null(), 0))
    mac.clean(answer)
  })
}

///|
async test "a file panel left from before is said, read around and left" {
  let state : Map[String, Json] = {
    "page": "scr",
    "sheet": { "kind": "panel" },
    "scr": [{ "name": "Alpha Notes", "on": 1 }],
  }
  on_a_mac(state, mac => {
    let answer = handle(Status(app=None), host=mac.host)
    guard! answer is Lists(lists~, open~)
    assert_eq(lists.map(one => (one.read, one.entries.length())), [
      (false, 0),
      (true, 1),
    ])
    assert_true(open.has_prefix("a file panel is open"))
    let answer = handle(Status(app=Some(mac.mac.app())), host=mac.host)
    guard! answer is Held(permissions~, open~, ..)
    assert_eq(permissions.map(one => one.state), ["unknown", "on"])
    assert_true(open != "")
    assert_eq(mac.mac.times(tool="click"), 0)
    // The page it is on can be changed, the other not be reached.
    let answer = mac.off(screen_recording=true)
    assert_eq((change(answer).why, change(answer).after), ("", "off"))
    assert_true(answer is Changed(open~, ..) && open != "")
    mac.clean(answer)
    let pressed = mac.mac.times(tool="click")
    assert_eq(refusal(mac.off(accessibility=true)), "busy")
    assert_eq(refusal(mac.on(screen_recording=true)), "busy")
    assert_eq(mac.mac.times(tool="click"), pressed)
    guard! mac.mac.state()["sheet"] is Object({ "kind": "panel", .. })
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
    assert_eq(mac.mac.state()["scr"], scr)
    assert_eq(mac.mac.state()["admin"], 0)
    assert_eq(mac.mac.times(tool="type_text"), 0)
    mac.clean(answer)
  })
}

///|
async test "a dry run answers the plan and presses nothing" {
  on_a_mac({ "acc": [@mac.entry("Alpha Notes", "No apps")] }, mac => {
    let answer = mac.on(accessibility=true, screen_recording=true, dry_run=true)
    guard! answer is Planned(plan~, app~, ..)
    assert_eq(app.name, "Alpha Notes")
    assert_eq(plan.map(plan => (plan.now, plan.steps.length())), [
      ("absent", 1),
      ("limited", 2),
    ])
    assert_eq(mac.mac.times(tool="click"), 0)
    assert_eq(mac.mac.times(program="PrivilegesCLI"), 0)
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
        let state = mac.mac.state()
        assert_eq(state["admin"], 0)
        assert_eq(mac.mac.times(tool="type_text"), 0)
        // It still stands there for its owner.
        guard! state["sheet"] is Object(_)
        mac.clean(answer)
      },
    )
  }
}

///|
/// How many pieces the stand-in's password is typed in.
let in_pieces : Int32 = pieces(@mac.SECRET).length()

///|
async test "a password typed in part is emptied and typed anew, or the question cancelled" {
  let twice = "Cua Driver typed only a part of the password, twice: the field was emptied, the question not sent on"
  let unproved = "Cua Driver typed only a part of the password, and the field could not be proved empty: the question was not sent on"
  let cases : Array[(Map[String, Json], String, Json)] = [
    ({ "faults": { "incomplete": 1 } }, "", ["right"]),
    ({ "faults": { "incomplete": 2 } }, twice, Json::null()),
    (
      { "faults": { "incomplete": 1, "stays_full": -1 } },
      unproved,
      Json::null(),
    ),
    (
      { "faults": { "incomplete": 1 }, "shows_nothing": 1 },
      unproved,
      Json::null(),
    ),
    ({ "shows_nothing": 1 }, "", ["right"]),
  ]
  for one in cases {
    on_a_mac(one.0, mac => {
      let answer = mac.on(accessibility=true)
      assert_eq(change(answer).why, one.1)
      let state = mac.mac.state()
      assert_eq(state.get("submitted").unwrap_or(Json::null()), one.2)
      assert_eq((state["sheet"], state["admin"]), (Json::null(), 0))
      mac.clean(answer)
    })
  }
}

///|
async test "the question before any change is known on both pages, not answered, and cancelled" {
  for chinese in [false, true] {
    for accessibility in [false, true] {
      on_a_mac(
        { "faults": { "unlock": 1 }, "lang": if chinese { "zh" } else { "en" } },
        mac => {
          let answer = mac.on(accessibility~, screen_recording=!accessibility)
          let one = change(answer)
          assert_true(
            one.why.has_prefix(
              "macOS asks for the password before any change of this page",
            ),
          )
          assert_true(one.left.contains("by hand"))
          assert_eq(
            one.left.contains(
              "for an app already in the list; Alpha Notes is not in it",
            ),
            !accessibility,
          )
          // Both ways on are said, the second with what it risks.
          assert_eq(
            one.left.contains("it may then approve another program's change"),
            !accessibility,
          )
          assert_eq((one.after, answer.exit_code().get()), ("absent", 40))
          assert_eq(mac.mac.state()["sheet"], Json::null())
          assert_eq(mac.mac.times(tool="type_text"), 0)
          // Nothing is left in the way of the next command.
          assert_eq(
            answer_code(
              mac.off(accessibility~, screen_recording=!accessibility),
            ),
            0,
          )
          mac.clean(answer)
        },
      )
    }
  }
  on_a_mac({ "page": "scr", "sheet": { "kind": "unlock" } }, mac => {
    assert_eq(refusal(mac.on(screen_recording=true)), "busy")
    assert_eq(mac.mac.times(tool="click"), 0)
  })
}

///|
/// Configures the password's source, where there is one, and the choice that
/// it may go to the question that names nothing.
async fn Mac::choose(self : Mac, sourced~ : Bool = true) -> Unit {
  let config : Map[String, Json] = Map([(RISK, true)])
  if sourced {
    config["password_command"] = ["\{self.mac.dir}/password"]
  }
  self.mac.write(
    "macpermit/config.json",
    Json::object(config).stringify(),
    0o600,
  )
}

///|
async test "the question that names nothing gets the password only by its user's choice, once, after this run's Add" {
  // What Add opens then comes by itself, or Add is pressed again.
  for forgotten in [0, 1] {
    on_a_mac(
      { "may_unlock": 1, "faults": { "unlock": 1, "add_forgotten": forgotten } },
      mac => {
        mac.choose()
        let host = { ..mac.host, limits: { ..mac.host.limits, step: 6000, }, }
        let mac = { ..mac, host, }
        let answer = mac.on(screen_recording=true)
        assert_eq((change(answer).why, change(answer).after), ("", "on"))
        assert_eq(mac.mac.state()["submitted"], ["right"])
        assert_eq(mac.mac.state()["admin"], 0)
        mac.clean(answer)
      },
    )
  }
  // Asked a second time in the run, it is not given again.
  on_a_mac({ "may_unlock": 1, "faults": { "unlock": 2, "add_forgotten": 1 } }, mac => {
    mac.choose()
    let host = { ..mac.host, limits: { ..mac.host.limits, step: 6000, }, }
    let answer = { ..mac, host, }.on(screen_recording=true)
    assert_true(change(answer).why.contains("is not given again"))
    assert_eq(mac.mac.state()["submitted"], ["right"])
    assert_eq(mac.mac.state()["sheet"], Json::null())
    mac.clean(answer)
  })
  // Refused, it is not tried again.
  on_a_mac(
    { "may_unlock": 1, "faults": { "unlock": 1 } },
    password="Orchard-8",
    mac => {
      mac.choose()
      let answer = mac.on(screen_recording=true)
      assert_eq(
        change(answer).why,
        "the password was not accepted, and is not tried again",
      )
      assert_eq(mac.mac.state()["submitted"], ["wrong"])
      assert_eq(mac.mac.state()["sheet"], Json::null())
      mac.clean(answer)
    },
  )
  // Not on the page of Accessibility, and not with no source.
  for accessibility in [true, false] {
    on_a_mac({ "faults": { "unlock": 1 } }, mac => {
      mac.choose(sourced=accessibility)
      let answer = mac.on(accessibility~, screen_recording=!accessibility)
      assert_true(change(answer).why.contains("so it was not given"))
      assert_eq(
        change(answer).left.contains("has no list `password_command`"),
        !accessibility,
      )
      assert_eq(mac.mac.times(tool="type_text"), 0)
      assert_eq(mac.mac.state()["sheet"], Json::null())
      mac.clean(answer)
    })
  }
}

///|
async test "a key sent while another app took the front is looked for, and sent once more only where it did not land" {
  // Each fault, how often, what becomes of the app, and how many keys.
  let cases = [
    ("front_lost_go", 1, "on", 4),
    ("front_lost_after_go", 1, "on", 3),
    ("front_lost_enter", 1, "on", 4),
    ("front_lost_after_enter", 1, "on", 3),
    ("front_kept_enter", 1, "on", 3),
    ("front_lost_submit", 1, "on", 4),
    ("front_lost_after_submit", 1, "on", 3),
    ("front_lost_enter", 2, "absent", 3),
  ]
  for one in cases {
    let (fault, times, after, keys) = one
    on_a_mac(
      {
        "recent": [],
        "faults": Json::object(Map([(fault, Json::number(times.to_double()))])),
      },
      mac => {
        let answer = mac.on(accessibility=true)
        assert_eq((fault, change(answer).after), (fault, after))
        assert_eq(
          (fault, change(answer).why),
          (
            fault,
            if after == "on" {
              ""
            } else {
              "another app took the front while Cua Driver sent a key, twice: delivery_failed"
            },
          ),
        )
        assert_eq((fault, mac.mac.times(tool="press_key")), (fault, keys))
        assert_eq(mac.mac.state()["sheet"], Json::null())
        assert_eq(mac.mac.state()["admin"], 0)
        mac.clean(answer)
      },
    )
  }
}

///|
fn answer_code(answer : @core.Answer) -> Int32 {
  answer.exit_code().get()
}

///|
async test "a driver that typed nothing is asked once more, one that broke off is not" {
  let refused = "Cua Driver would not type into the password field, no key was sent: target_focus_unconfirmed"
  let broke = "Cua Driver failed to type into the password field: typing_interrupted"
  for
    one in [
      ("unfocused", 1, "", in_pieces + 1),
      ("unfocused", 2, refused, 2),
      ("interrupted", 1, broke, 1),
    ] {
    let (fault, times, why, typed) = one
    on_a_mac(
      {
        "faults": Json::object(
          Map([
            (fault, Json::number(times.to_double())),
            ("touch", 1),
            ("empty_user", 1),
          ]),
        ),
      },
      mac => {
        let answer = mac.on(accessibility=true)
        assert_eq(change(answer).why, why)
        assert_eq(mac.mac.times(tool="type_text"), typed)
        assert_eq(mac.mac.state()["sheet"], Json::null())
        assert_eq(mac.mac.state()["admin"], 0)
        mac.clean(answer)
      },
    )
  }
}

///|
async test "a file panel whose Add is lost is pressed again" {
  on_a_mac({ "faults": { "lost_open": 1 } }, mac => {
    let answer = mac.on(screen_recording=true)
    assert_eq((change(answer).why, change(answer).after), ("", "on"))
    assert_true(change(answer).saw.is_empty())
    mac.clean(answer)
  })
}

///|
async test "an app that the closed file panel did not add is told so, with what was seen" {
  on_a_mac({ "faults": { "adds_nothing": 1 } }, mac => {
    let host = { ..mac.host, limits: { ..mac.host.limits, step: 3000, }, }
    let answer = { ..mac, host, }.on(screen_recording=true)
    let one = change(answer)
    assert_true(
      one.why.contains(
        "the file panel took the app and closed, and the list still lacks it",
      ),
    )
    // The question that stood there before the run is not told as its own.
    assert_true(
      one.why.contains("macOS asks something in a window of SecurityAgent"),
    )
    assert_false(one.why.contains("universalAccessAuthWarn"))
    assert_true(
      one.saw.iter().any(line => line.contains("a file panel, the app chosen")),
    )
    assert_true(
      one.saw[one.saw.length() - 1].contains("the list, the app absent"),
    )
    mac.clean(answer)
  })
}

///|
async test "a refused password is given once, and the question cancelled" {
  on_a_mac({}, password="Orchard-8", mac => {
    let answer = mac.on(accessibility=true)
    let one = change(answer)
    assert_eq(one.why, "the password was not accepted, and is not tried again")
    assert_eq(mac.mac.times(tool="type_text"), pieces("Orchard-8").length())
    let state = mac.mac.state()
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
    assert_eq(mac.mac.times(tool="type_text"), 0)
    assert_eq(mac.mac.state()["admin"], 0)
    mac.clean(answer)
  })
}

///|
async test "a password command that fails says nothing of what it printed" {
  on_a_mac({}, mac => {
    mac.mac.write(
      "password", "#!/bin/sh\necho Orchard; echo plum >&2; exit 3\n", 0o700,
    )
    let answer = mac.on(accessibility=true)
    assert_eq(change(answer).why, "the password command failed, exit 3")
    assert_eq(mac.mac.state()["admin"], 0)
    mac.clean(answer)
  })
}

///|
async test "an administrator is left one" {
  on_a_mac({ "admin": 1 }, mac => {
    let answer = mac.on(accessibility=true)
    assert_eq(change(answer).why, "")
    assert_eq(mac.mac.state()["admin"], 1)
    assert_eq(mac.mac.times(program="PrivilegesCLI"), 0)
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
    assert_eq(mac.mac.times(tool="click"), 0)
  })
}

///|
async test "a run that is ended midway answers, and gives the right back" {
  on_a_mac({ "faults": { "foreign": 1 } }, mac => {
    let host = { ..mac.host, limits: { ..mac.host.limits, settle: 60000, }, }
    let answer = cut(() => { ..mac, host, }.on(accessibility=true), () => {
      mac.mac.state().get("sheet") is Some(Object({ "kind": "foreign", .. }))
    })
    assert_eq(change(answer).why, "a signal ended the run")
    assert_eq(change(answer).after, "absent")
    assert_eq(mac.mac.state()["admin"], 0)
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
      {
        "acc": [
          @mac.entry("Alpha Notes", @mac.FULL),
          @mac.entry("Alpha Notes", "Beta"),
        ],
      },
      true,
      "two_entries",
    ),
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
      assert_eq(mac.mac.times(tool="click"), 0)
      assert_eq(mac.mac.times(program="PrivilegesCLI"), 0)
      assert_eq(mac.mac.times(tool="type_text"), 0)
    })
  }
  on_a_mac({}, mac => {
    assert_eq(refusal(mac.on()), "usage")
    for app in ["/nowhere/None.app", "test.*", "test.none", mac.mac.dir] {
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
    guard! handle(Status(app=None), host=mac.host) is Lists(lists~, ..)
    let told = lists.map(list => {
      (list.permission, list.entries.map(one => (one.name, one.state)))
    })
    assert_eq(told, [
      ("accessibility", [("Beta", "on"), ("Gamma", "limited")]),
      ("screen_recording", [("Beta", "on")]),
    ])
    assert_eq(mac.mac.times(tool="click"), 0)
  })
  let acc : Json = [@mac.entry("Alpha Notes", "控制整台Mac和所有App")]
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
    mac.mac.write("password", "#!/bin/sh\ntouch '\{mac.mac.dir}/ran'\n", 0o700)
    let findings = mac.host.doctor()
    assert_eq(
      findings
      .iter()
      .filter(one => !one.finding.contains("this is macOS"))
      .count(),
      0,
    )
    assert_false(@fs.exists("\{mac.mac.dir}/ran"))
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

///|
async test "a question that changes while the password is fetched does not get it" {
  on_a_mac({}, mac => {
    // The owner's command takes its time, and another app asks meanwhile.
    mac.mac.write(
      "password",
      (
        #|#!/bin/sh
        #|sed -i '' 's/"kind":"question","late":0,"name":"Alpha Notes"/"kind":"question","late":0,"name":"Beta"/' "$MACPERMIT_STANDIN"
        #|echo any
      ),
      0o700,
    )
    let answer = mac.on(accessibility=true)
    assert_true(change(answer).why.contains("“Beta”"))
    assert_eq(mac.mac.times(tool="type_text"), 0)
    assert_eq(mac.mac.state()["admin"], 0)
    mac.clean(answer)
  })
}

///|
async test "nothing the tool runs may raise a question of macOS's own" {
  // AppleScript asks its owner whether one app may control another.
  for file in @fs.readdir("service", include_hidden=false) {
    guard file.has_suffix(".mbt") && !file.has_suffix("_wbtest.mbt") else {
      continue
    }
    let text = @fs.read_text("service/\{file}")
    assert_false(text.contains("osascript"))
    assert_false(text.contains("tell application"))
  }
}

///|
async test "a page in a language the tool does not know is refused, its title said" {
  on_a_mac({ "lang": "fr" }, mac => {
    let host = { ..mac.host, limits: { ..mac.host.limits, step: 1000, }, }
    let answer = { ..mac, host, }.on(accessibility=true)
    assert_eq(refusal(answer), "unreadable")
    assert_true(answer.words().contains("Remplacement de la protection"))
    assert_eq(mac.mac.times(tool="click"), 0)
    assert_eq(mac.mac.times(program="PrivilegesCLI"), 0)
  })
}
