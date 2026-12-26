///|
/// The user this process runs as: the short name and the full one.
async fn Host::user(self : Host) -> (String, String) {
  let short = self.run("id", ["-un"], self.limits.read).out.trim().to_owned()
  let full = self.run("id", ["-F"], self.limits.read).out.trim().to_owned()
  (short, full)
}

///|
/// Whether `user` is an administrator now.
async fn Host::is_admin(self : Host, user : String) -> Bool {
  let ran = self.run(
    "dseditgroup",
    ["-o", "checkmember", "-m", user, "admin"],
    self.limits.read,
  )
  if ran.code == 0 && ran.out.has_prefix("yes ") {
    true
  } else if ran.out.has_prefix("no ") {
    false
  } else {
    raise Failed(
      "`dseditgroup` did not say whether \{user} is an administrator",
    )
  }
}

///|
/// Waits for the tool's end on its stdin, and gives the admin right up
/// where the tool was killed before it did: the pipe closes with the
/// process, however it ends. In a process group of its own, so what ends
/// the tool's does not end it.
let guard_script : String =
  #|exec 3<&0
  #|set -m
  #|(
  #|  trap '' HUP INT TERM
  #|  read -r said <&3
  #|  [ "$said" = done ] || "$1" --remove
  #|) >/dev/null 2>&1 &

///|
/// Runs `body` as an administrator, and answers what became of the right.
/// A user who is one already is left as they are. One this made an
/// administrator is a standard user again at its end, whatever that is: an
/// answer, an error, a signal, or a kill (the guard's part).
async fn Host::as_admin(
  self : Host,
  user : String,
  reason : String,
  body : async () -> Unit,
) -> String {
  if self.is_admin(user) {
    body()
    return "\{user} was an administrator already, and is left so"
  }
  guard self.find("PrivilegesCLI") is Some(cli) else {
    raise Failed("\{user} is a standard user, and Privileges.app is not here")
  }
  let watch = @process.spawn_orphan(
    "/bin/sh",
    ["-c", guard_script, "sh", cli],
    extra_env=self.env,
    stdin=FeedFromParent,
    stdout=Discard,
    stderr=Discard,
  )
  let mut kept = true
  let mut problem : Error? = None
  {
    defer @async.protect_from_cancel(() => {
      kept = !self.give_up_admin(user)
      if !kept {
        watch.stdin.write(b"done\n") catch {
          _ => ()
        }
      }
      watch.close()
    })
    try {
      let ran = self.run(
        "PrivilegesCLI",
        ["--add", "--reason", reason],
        self.limits.admin,
      )
      let mut admin = self.is_admin(user)
      // The daemon answers before the directory does.
      for _ in 0..<25 {
        if admin || ran.code != 0 {
          break
        }
        @async.sleep(self.limits.pause)
        admin = self.is_admin(user)
      }
      guard admin else {
        raise Failed(
          "PrivilegesCLI did not make \{user} an administrator, exit \{ran.code}",
        )
      }
      body()
    } catch {
      error => problem = Some(error)
    }
  }
  if problem is Some(error) {
    raise error
  }
  if kept {
    "\{user} is STILL an administrator: run `\{cli} --remove`"
  } else {
    "\{user} was made an administrator for this, and is a standard user again"
  }
}

///|
/// Takes the admin right from `user`; whether it is gone.
async fn Host::give_up_admin(self : Host, user : String) -> Bool noraise {
  for _ in 0..<3 {
    ignore(self.run("PrivilegesCLI", ["--remove"], self.limits.admin)) catch {
      _ => ()
    }
    let admin = self.is_admin(user) catch { _ => true }
    if !admin {
      return true
    }
    @async.sleep(self.limits.pause)
  }
  false
}

///|
/// The command that prints the owner's password, from the configuration:
/// its words, the program first; or why there is none to run.
async fn Host::password_command(self : Host) -> Result[Array[String], String] {
  if !@fs.exists(self.config) {
    return Err(
      "no password command is configured: there is no `\{self.config}`",
    )
  }
  let mode = self.run("stat", ["-f", "%Lp", self.config], self.limits.read).out
  let mode = mode.trim().to_owned()
  let others = mode.iter().collect()
  let writable = c => c is ('2' | '3' | '6' | '7')
  if others.length() < 3 ||
    writable(others[others.length() - 1]) ||
    writable(others[others.length() - 2]) {
    return Err(
      "others may write `\{self.config}` (mode \{mode}), so its command is not run",
    )
  }
  let json = @json.parse(@fs.read_text(self.config)) catch {
    _ => return Err("`\{self.config}` is not JSON")
  }
  guard json is Object(config) &&
    config.get("password_command") is Some(Array(words)) else {
    return Err("`\{self.config}` has no list `password_command`")
  }
  let command = words
    .iter()
    .filter_map(word => if word is String(word) { Some(word) } else { None })
    .collect()
  if command.is_empty() || command.length() != words.length() {
    return Err("`password_command` in `\{self.config}` is not a list of words")
  }
  Ok(command)
}

///|
/// The owner's password, as their command prints it on one line. Nothing it
/// prints is told in an error.
async fn Host::password(self : Host) -> String {
  let command = match self.password_command() {
    Ok(command) => command
    Err(why) => raise Failed(why)
  }
  let ran = self.run(command[0], command[1:].to_owned(), self.limits.password)
  if ran.code != 0 {
    raise Failed("the password command failed, exit \{ran.code}")
  }
  let password = ran.out.trim_end(chars="\r\n").to_owned()
  if password == "" || password.contains("\n") {
    raise Failed("the password command did not print one line")
  }
  password
}
