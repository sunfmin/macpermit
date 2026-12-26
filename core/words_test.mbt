///|
test "an answer in words is to be read as it is: a sentence, or its fields, a refusal its error and fix lines" {
  assert_eq(@core.Answer::Doctor(findings=[]).words(), "nothing to fix")
  // A kind with no words of its own has its fields', and no `\n` escaped.
  assert_eq(
    @core.Answer::Doctor(findings=[{ finding: "two\nlines", fix: "x", }]).words(),
    "findings:\n  - finding:\n      two\n      lines\n    fix: x",
  )
  assert_eq(
    @core.Answer::usage("no command `x`").words(),
    "error: no command `x`\nfix: run `macpermit --help`, then the command with what it takes",
  )
}

///|
let app : @core.App = {
  name: "Alpha",
  path: "/Applications/Alpha's.app",
  bundle_id: "test.alpha",
  signature: {
    signed: true,
    identifier: "test.alpha",
    team: "TEAM000001",
    notarized: true,
    source: "Notarized Developer ID",
  },
}

///|
test "a list and an app's holding in words" {
  let entries : FixedArray[@core.Entry] = [
    { name: "Alpha", state: "limited", detail: "Beta", },
    { name: "Beta", state: "on", detail: "", },
  ]
  assert_eq(
    @core.Answer::Lists(
      lists=[
        { permission: "accessibility", read: true, entries, },
        { permission: "screen_recording", read: true, entries: [], },
      ],
      open="",
    ).words(),
    "accessibility:\n  Alpha: limited (Beta)\n  Beta: on\n\nscreen_recording: no app is listed",
  )
  assert_eq(
    @core.Answer::Lists(
      lists=[{ permission: "accessibility", read: false, entries: [], }],
      open="a file panel is open",
    ).words(),
    "accessibility: not read\n\na file panel is open",
  )
  let held = app => {
    @core.Answer::Held(
      app~,
      permissions=[
        {
          permission: "accessibility",
          listed: false,
          state: "absent",
          detail: "",
        },
      ],
      open="",
    ).words()
  }
  assert_eq(
    held(app),
    "Alpha (test.alpha) at /Applications/Alpha's.app, signed as test.alpha, team TEAM000001, notarized\naccessibility: absent",
  )
  let adhoc = { ..app.signature, team: "", notarized: false, }
  assert_true(
    held({ ..app, signature: adhoc, }).contains(
      "test.alpha, no team, not notarized",
    ),
  )
  assert_true(
    held({ ..app, signature: { ..adhoc, signed: false, }, }).contains(
      ".app, not signed",
    ),
  )
}

///|
/// A change of Accessibility from `before` to `after`, stopped by `why`.
fn changed(before : String, after : String, why : String) -> @core.Answer {
  @core.Answer::changed(
    app,
    [
      {
        permission: "accessibility",
        before,
        wanted: "on",
        after,
        did: ["pressed Add"],
        saw: [],
        allows: ["Read"],
        restart: false,
        why,
        left: "",
      },
    ],
    None,
    @core.taking_back(app.path, [(Accessibility, Limited, On)]),
  )
}

///|
test "a change says how to take it back, a run that fell short exits 40" {
  assert_eq(changed("limited", "on", "").exit_code().get(), 0)
  assert_eq(changed("limited", "absent", "stopped").exit_code().get(), 40)
  let back = @core.taking_back(app.path, [
    (ScreenRecording, Off, On),
    (Accessibility, On, Absent),
    (ScreenRecording, On, On),
  ])
  assert_eq(back.undo, [
    "macpermit on '/Applications/Alpha'\\''s.app' --accessibility", "macpermit off '/Applications/Alpha'\\''s.app' --screen-recording",
  ])
  assert_eq(back.irreversible, "")
  guard! ToJson::to_json(changed("limited", "on", ""))
    is { "changed": True, "irreversible": String(why), "undo": Null, .. }
  assert_true(why.contains("allowed only what was chosen"))
  guard! ToJson::to_json(changed("on", "on", "")) is Object(same)
  assert_true(same.get("undo") is None && same["changed"] == false)
}

///|
test "every kind of answer reads back from its JSON" {
  let plan = @core.Answer::Planned(
    app~,
    plan=[
      {
        permission: "accessibility",
        now: "limited",
        wanted: "on",
        steps: @core.steps(Accessibility, TurnOn, Limited),
        allows: @core.allows(Accessibility),
      },
    ],
    taking_back=@core.taking_back(app.path, [(ScreenRecording, Off, On)]),
    open="",
  )
  let held = @core.Answer::Held(app~, permissions=[], open="left")
  for
    answer in [
      plan,
      held,
      changed("limited", "on", "stopped"),
      @core.Answer::Lists(
        lists=[{ permission: "accessibility", read: true, entries: [], }],
        open="left",
      ),
    ] {
    let back : @core.Answer = @json.from_json(
      @json.parse(ToJson::to_json(answer).stringify()),
    )
    assert_eq(back, answer)
  }
}

///|
test "each refusal has its own code and exit code" {
  let codes = @core.Refusal::all()
    .iter()
    .map(code => @core.Answer::refuse(code, "m", "f").exit_code().get())
    .collect()
  assert_eq(codes, [2, 3, 4, 5, 6, 7, 8, 9, 10, 11])
}
