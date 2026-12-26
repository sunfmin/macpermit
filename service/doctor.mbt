///|
fn password_fix(host : Host) -> String {
  "a person makes the change in System Settings and enters it there; or name the command that prints it in `\{host.config}`, a file only you may write (chmod 600): {\"password_command\": [\"/path/to/a/program\", \"its-argument\"]}"
}

///|
/// Everything this Mac lacks for the tool, each with its fix. Reads only:
/// the password command is looked at, never run.
async fn Host::doctor(self : Host) -> Array[@core.Finding] {
  let findings : Array[@core.Finding] = []
  let find = (finding, fix) => findings.push({ finding, fix, })
  match self.driver_state() {
    Err(why) => find("Cua Driver cannot be asked: \{why}", driver_fix)
    Ok((runs, accessibility, screen_recording)) => {
      if !runs {
        find("Cua Driver does not run", "open it: `open -g -a CuaDriver`")
      }
      for
        one in [
          (accessibility, "Accessibility"),
          (screen_recording, "Screen Recording"),
        ] {
        if !one.0 {
          find(
            "Cua Driver lacks its own \{one.1} permission",
            "let its owner turn it on: `cua-driver permissions grant`",
          )
        }
      }
      let driver = {
        host: self,
        session: "\{@core.binary}-doctor",
        found: None,
        left: [],
        asked: [],
      }
      if runs && (driver.records() catch { _ => false }) {
        find(
          "Cua Driver is recording: `on` and `off` refuse, as a recording keeps what is typed",
          "stop it: `cua-driver recording stop`",
        )
      }
      if runs {
        driver.end()
      }
    }
  }
  match self.password_command() {
    Err(why) => find(why, password_fix(self))
    Ok(command) =>
      if self.find(command[0]) is None {
        find(
          "the password command's program `\{command[0]}` is not on this Mac",
          "install it, or name another in `\{self.config}`",
        )
      }
  }
  let (user, _) = self.user()
  if !self.is_admin(user) && self.find("PrivilegesCLI") is None {
    find(
      "\{user} is a standard user, and Privileges.app is not here to make them an administrator",
      "run the tool as an administrator, or install SAP's Privileges.app",
    )
  }
  let version = self.run("sw_vers", ["-productVersion"], self.limits.read).out
  let major = version
    .split(".")
    .next()
    .map_or("", part => part.trim().to_owned())
  if major != "27" {
    find(
      "this is macOS \{version.trim()}: the tool knows the pages of macOS 27",
      "run `\{@core.binary} status` and see whether it reads them before any `on` or `off`",
    )
  }
  findings
}
