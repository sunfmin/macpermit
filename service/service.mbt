///|
/// Answers every command: the one function the binary carries a `Request`
/// to. `host` is this Mac; a test gives one with stand-ins.
pub async fn handle(
  request : @core.Request,
  host~ : Host = Host::here(),
) -> @core.Answer {
  let driver = {
    host,
    session: "\{@core.binary}-\{@async.now()}",
    found: None,
    left: [],
    asked: [],
  }
  let answer = try {
    match request {
      Doctor =>
        @core.Answer::Doctor(findings=FixedArray::from_array(host.doctor()))
      Status(app~) => driver.status(app)
      On(app~, accessibility~, screen_recording~, dry_run~) =>
        driver.change(
          app,
          TurnOn,
          asked("on", accessibility, screen_recording),
          dry_run,
        )
      Off(app~, accessibility~, screen_recording~, dry_run~) =>
        driver.change(
          app,
          TurnOff,
          asked("off", accessibility, screen_recording),
          dry_run,
        )
    }
  } catch {
    Refuse(code, message, fix) => @core.Answer::refuse(code, message, fix)
    error =>
      @core.Answer::refuse(
        Unreadable,
        said(error),
        "run `\{@core.binary} doctor`, do each fix it gives, then this again",
      )
  }
  if !(request is Doctor) {
    @async.protect_from_cancel(() => driver.end())
  }
  answer
}

///|
/// The permissions a run was asked about, in the order it takes them: the
/// one that asks no password first.
fn asked(
  command : String,
  accessibility : Bool,
  screen_recording : Bool,
) -> Array[@settings.Permission] raise Refuse {
  let asked = []
  if screen_recording {
    asked.push(@settings.Permission::ScreenRecording)
  }
  if accessibility {
    asked.push(@settings.Permission::Accessibility)
  }
  if asked.is_empty() {
    raise Refuse(
      Usage,
      "no permission is named",
      "add `--accessibility`, `--screen-recording` or both: `\{@core.binary} \{command} --help`",
    )
  }
  asked
}

///|
/// What Cua Driver says of itself: whether it runs, and its own two
/// permissions; or why it cannot be asked.
async fn Host::driver_state(self : Host) -> Result[(Bool, Bool, Bool), String] {
  let ran = self.run(
    "cua-driver",
    ["permissions", "status", "--json"],
    self.limits.read,
  ) catch {
    error => return Err(said(error))
  }
  let json = @json.parse(ran.out) catch {
    _ => return Err("`cua-driver permissions status` answered no JSON")
  }
  guard json is Object(state) else {
    return Err("`cua-driver permissions status` answered no object")
  }
  let yes = key => state.get(key) is Some(True)
  Ok((yes("daemon_running"), yes("accessibility"), yes("screen_recording")))
}

///|
let driver_fix : String = "install it with `brew install --cask cuadriver`, open it once, and let its owner turn on its permissions with `cua-driver permissions grant`"

///|
/// Refuses where the driver cannot read and press.
async fn Driver::ready(self : Driver) -> Unit {
  match self.host.driver_state() {
    Ok((true, true, _)) => ()
    Ok((false, _, _)) =>
      raise Refuse(
        NoDriver,
        "Cua Driver does not run",
        "open it: `open -g -a CuaDriver`",
      )
    Ok(_) =>
      raise Refuse(
        NoDriver,
        "Cua Driver lacks its own Accessibility permission",
        "let its owner turn it on: `cua-driver permissions grant`",
      )
    Err(why) => raise Refuse(NoDriver, why, driver_fix)
  }
}

///|
/// Answers `status`.
async fn Driver::status(self : Driver, given : String?) -> @core.Answer {
  self.ready()
  self.notice()
  let both = [@settings.Permission::Accessibility, ScreenRecording]
  match given {
    None => {
      let lists = []
      for permission in both {
        let page = self.open(permission, [], "") catch {
          Refuse(Busy, _, _) => {
            lists.push(
              (
                {
                  permission: @core.permission_name(permission),
                  read: false,
                  entries: [],
                } : @core.List),
            )
            continue
          }
          error => raise error
        }
        lists.push(
          (
            {
              permission: @core.permission_name(permission),
              read: true,
              entries: page.entries.map(entry => {
                name: entry.name,
                state: @core.state_name(entry.state),
                detail: entry.detail,
              }),
            } : @core.List),
        )
      }
      Lists(lists=FixedArray::from_array(lists), open=self.open_before())
    }
    Some(given) => {
      let app = self.app(given)
      let names = self.host.names(app)
      let permissions = []
      for permission in both {
        let page = self.open(permission, names, app.path) catch {
          Refuse(Busy, _, _) => {
            permissions.push(
              (
                {
                  permission: @core.permission_name(permission),
                  listed: false,
                  state: "unknown",
                  detail: "not read",
                } : @core.Holding),
            )
            continue
          }
          error => raise error
        }
        one_entry(page, app, permission)
        let entry = page.entry(names)
        permissions.push(
          (
            {
              permission: @core.permission_name(permission),
              listed: entry is Some(_),
              state: @core.state_name(state_on(page, names)),
              detail: entry.map_or("", entry => entry.detail),
            } : @core.Holding),
        )
      }
      Held(
        app~,
        permissions=FixedArray::from_array(permissions),
        open=self.open_before(),
      )
    }
  }
}

///|
/// Refuses a page that lists the app's name twice.
fn one_entry(
  page : @page.Page,
  app : @core.App,
  permission : @settings.Permission,
) -> Unit raise Refuse {
  if page.mine > 1 {
    raise Refuse(
      TwoEntries,
      "\{@core.permission_name(permission)} lists \{page.mine} entries named `\{app.name}`",
      "remove the one that is not this app in System Settings, by hand",
    )
  }
}

///|
/// Answers `on` and `off`: looks at each page first, refuses what cannot
/// go well before anything is pressed, changes only what is not as wanted,
/// and reads each page again after.
async fn Driver::change(
  self : Driver,
  given : String,
  wanted : @settings.Goal,
  asked : Array[@settings.Permission],
  dry_run : Bool,
) -> @core.Answer {
  self.ready()
  self.notice()
  let host = self.host
  let app = self.app(given)
  let names = host.names(app)
  let wents : Array[Went] = []
  for permission in asked {
    let page = self.open(permission, names, app.path)
    one_entry(page, app, permission)
    let before = state_on(page, names)
    if !dry_run && !(page.sight is Bare(..)) {
      raise Refuse(
        Busy,
        "something is open on the page of \{@core.permission_name(permission)} already: \{page.says}",
        "answer or cancel it in System Settings, then run this again",
      )
    }
    wents.push({
      permission,
      before,
      after: Some(before),
      did: [],
      saw: [],
      restart: false,
      why: "",
      open: "",
      by_hand: false,
      begun: false,
      added: false,
      coming: false,
    })
  }
  let end : @settings.State = match wanted {
    TurnOn => On
    TurnOff => Off
  }
  if dry_run {
    let plan = wents.map(went => {
      (
        {
          permission: @core.permission_name(went.permission),
          now: @core.state_name(went.before),
          wanted: @core.state_name(end),
          steps: @core.steps(went.permission, wanted, went.before),
          allows: allowed(wanted, went.permission),
        } : @core.Plan)
    })
    let changed = wents
      .iter()
      .filter(went => !@settings.satisfied(went.permission, wanted, went.before))
      .map(went => (went.permission, went.before, end))
      .collect()
    return Planned(
      app~,
      plan=FixedArray::from_array(plan),
      taking_back=@core.taking_back(app.path, changed),
      open=self.open_before(),
    )
  }
  let missing = wents
    .iter()
    .filter(went => !@settings.satisfied(went.permission, wanted, went.before))
    .collect()
  if wanted is TurnOn && !missing.is_empty() && !self.left.is_empty() {
    // Adding an app needs a file panel of this run's own.
    raise Refuse(
      Busy,
      self.open_before(),
      "press Cancel in the file panel in System Settings, then run this again",
    )
  }
  let admin = if missing.is_empty() {
    None
  } else {
    Some(self.carry_out(app, names, wanted, missing))
  }
  let permissions = wents.map(went => change_of(went, app, wanted, end))
  let changed = wents
    .iter()
    .filter_map(went => {
      went.after.map(after => (went.permission, went.before, after))
    })
    .collect()
  @core.Answer::changed(
    app,
    FixedArray::from_array(permissions),
    admin,
    @core.taking_back(app.path, changed),
    open=self.open_before(),
  )
}

///|
fn allowed(
  wanted : @settings.Goal,
  permission : @settings.Permission,
) -> FixedArray[String] {
  match wanted {
    TurnOn => @core.allows(permission)
    TurnOff => []
  }
}

///|
/// Refuses what cannot go well before anything is pressed; then changes each of `missing`, an administrator
/// for that long, and says what became of the admin right.
async fn Driver::carry_out(
  self : Driver,
  app : @core.App,
  names : FixedArray[String],
  wanted : @settings.Goal,
  missing : Array[Went],
) -> String {
  let host = self.host
  if self.records() {
    raise Refuse(
      Recording,
      "Cua Driver is recording what it does",
      "stop it: `cua-driver recording stop`",
    )
  }
  if missing.iter().any(went => went.permission is Accessibility) &&
    host.password_command() is Err(why) {
    raise Refuse(NoPassword, why, password_fix(host))
  }
  let (user, _) = host.user()
  if !host.is_admin(user) && host.find("PrivilegesCLI") is None {
    raise Refuse(
      NoAdmin,
      "\{user} is a standard user, and Privileges.app is not here",
      "run this as an administrator, or install SAP's Privileges.app",
    )
  }
  let run = { driver: self, app, names, }
  let what = missing
    .map(went => {
      match went.permission {
        Accessibility => "Accessibility (full control of this Mac)"
        ScreenRecording => "Screen Recording"
      }
    })
    .join(" and ")
  let verb = if wanted is TurnOn { "Turn on" } else { "Turn off" }
  let mut admin = ""
  let ended = @async.handle_cancellation(() => {
    admin = host.as_admin(
      user,
      "\{verb} \{what} for \{app.name} (\{app.bundle_id}) in System Settings, with \{@core.binary}",
      () => {
        for went in missing {
          if missing.iter().any(other => other.open != "") {
            went.why = "not begun, as the run stopped at another question"
          } else {
            self.host.run(
              "open",
              ["-g", address(went.permission)],
              host.limits.read,
            )
            |> ignore
            went.begun = true
            run.bring(wanted, went)
            if went.why != "" {
              // What it leaves open would keep the next page from opening.
              run.settle(went)
            }
          }
        }
      },
    )
  }) catch {
    error => {
      for went in missing {
        if went.why == "" {
          went.why = said(error)
        }
      }
      Some(())
    }
  }
  // A signal cancels the run, and still gets a true answer.
  @async.protect_from_cancel(() => {
    if admin == "" {
      let still = host.is_admin(user) catch { _ => true }
      admin = if still {
        "\{user} may still be an administrator: run `PrivilegesCLI --status`"
      } else {
        "\{user} is a standard user"
      }
    }
    // The last one begun first: its page is the one shown, and a file panel
    // it left open keeps System Settings from going to another.
    let begun = missing.iter().filter(went => went.begun).collect()
    let rest = missing.iter().filter(went => !went.begun)
    for went in [..begun.rev(), ..rest] {
      ignore(
        host.run("open", ["-g", address(went.permission)], host.limits.read),
      ) catch {
        _ => ()
      }
      went.after = None
      run.settle(went)
      if went.why == "" &&
        !(went.after is Some(after) &&
        @settings.satisfied(went.permission, wanted, after)) {
        went.why = if ended is None {
          "a signal ended the run"
        } else {
          "it was done, and the page does not show it"
        }
      }
    }
  })
  admin
}

///|
/// `went` as the answer tells it.
fn change_of(
  went : Went,
  app : @core.App,
  wanted : @settings.Goal,
  end : @settings.State,
) -> @core.Change {
  let command = if wanted is TurnOn { "on" } else { "off" }
  let flag = if went.permission is Accessibility {
    "--accessibility"
  } else {
    "--screen-recording"
  }
  let left = if went.why == "" {
    if went.restart {
      "quit and reopen \{app.name}: until then it goes on as before"
    } else {
      ""
    }
  } else {
    let again = "run `\{@core.binary} \{command} \{app.bundle_id} \{flag}` again: it goes on from what the page shows"
    if went.by_hand {
      match went.permission {
        // Only a new entry raises it: the switch of one in the list does not.
        ScreenRecording if went.before is Absent =>
          "a second run stops at the same. This tool turns Screen Recording on for an app already in the list; \{app.name} is not in it. A person adds it by hand: \{@core.adding_by_hand}, choose \{app.path}. In the list, `\{@core.binary} on \{app.bundle_id} --screen-recording` turns its switch"
        _ =>
          "a second run stops at the same: a person makes this change in System Settings by hand"
      }
    } else if went.open == "" {
      again
    } else {
      "answer or cancel what is open in System Settings, then \{again}"
    }
  }
  {
    permission: @core.permission_name(went.permission),
    before: @core.state_name(went.before),
    wanted: @core.state_name(end),
    after: went.after.map_or("unknown", after => @core.state_name(after)),
    did: FixedArray::from_array(went.did),
    saw: if went.why == "" {
      []
    } else {
      FixedArray::from_array(went.saw)
    },
    allows: allowed(wanted, went.permission),
    restart: went.restart,
    why: went.why,
    left,
  }
}
