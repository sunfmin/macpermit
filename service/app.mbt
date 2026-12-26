///|
/// Why a command is refused, before anything is pressed.
priv suberror Refuse {
  Refuse(@core.Refusal, String, String)
}

///|
/// The one app `given` names: the path of its bundle, or its bundle
/// identifier. System Settings shows a name alone, so another app of the
/// same file name is refused rather than mistaken for it.
async fn Driver::app(self : Driver, given : String) -> @core.App {
  let how = "give the path of the app, such as /Applications/Name.app, or its bundle identifier"
  let apps = self.apps()
  let path = if given.contains("/") || given.has_suffix(".app") {
    @fs.realpath(given) catch {
      _ => raise Refuse(NoApp, "there is nothing at `\{given}`", how)
    }
  } else {
    let paths = []
    for app in apps {
      if app.bundle_id == given && !paths.contains(app.path) {
        paths.push(app.path)
      }
    }
    match paths {
      [path] => path
      [] =>
        raise Refuse(NoApp, "no app here has the identifier `\{given}`", how)
      _ =>
        raise Refuse(
          AmbiguousApp,
          "several apps have the identifier `\{given}`: \{paths.join(", ")}",
          "give the path of the one you mean",
        )
    }
  }
  let path = path.trim_end(chars="/").to_owned()
  let plist = self.host.run(
    "plutil",
    [
      "-extract",
      "CFBundleIdentifier",
      "raw",
      "-o",
      "-",
      "\{path}/Contents/Info.plist",
    ],
    self.host.limits.read,
  )
  guard path.has_suffix(".app") && plist.code == 0 else {
    raise Refuse(NoApp, "`\{path}` is not an app with a bundle identifier", how)
  }
  let bundle_id = plist.out.trim().to_owned()
  let file = file_name(path)
  let twins = apps
    .iter()
    .filter(app => file_name(app.path) == file && app.bundle_id != bundle_id)
    .map(app => "\{app.path} (\{app.bundle_id})")
    .collect()
  if !twins.is_empty() {
    raise Refuse(
      AmbiguousApp,
      "`\{file}` is also the name of \{twins.join(", ")}",
      "rename or remove the other, or change this permission by hand",
    )
  }
  {
    name: file.strip_suffix(".app").unwrap_or(file[:]).to_owned(),
    path,
    bundle_id,
    signature: self.host.signature(path),
  }
}

///|
fn file_name(path : String) -> String {
  path.split("/").last().map_or("", name => name.to_owned())
}

///|
/// What follows `key` on a line of `text`.
fn after(text : String, key : String) -> String {
  text
  .split("\n")
  .filter_map(line => line.strip_prefix(key))
  .next()
  .map_or("", rest => rest.trim().to_owned())
}

///|
/// The code signature of the app at `path`, by `codesign`, and whether
/// Apple notarized it, by Gatekeeper's `spctl`. Neither runs the app.
async fn Host::signature(self : Host, path : String) -> @core.Signature {
  let signed = self.run(
    "codesign",
    ["-dv", "--verbose=2", path],
    self.limits.read,
  )
  let judged = self.run(
    "spctl",
    ["-a", "-vv", "-t", "exec", path],
    self.limits.read,
  )
  let team = after(signed.err, "TeamIdentifier=")
  let source = after(judged.err + judged.out, "source=")
  {
    signed: signed.code == 0,
    identifier: after(signed.err, "Identifier="),
    team: if team == "not set" {
      ""
    } else {
      team
    },
    notarized: judged.code == 0 &&
    source is ("Notarized Developer ID" | "Mac App Store" | "Apple System"),
    source,
  }
}

///|
/// The names System Settings may show `app` under: its file's, and the one
/// Finder shows for it in the system's language.
async fn Host::names(self : Host, app : @core.App) -> FixedArray[String] {
  let names = [app.name]
  let shown = self.run(
    "mdls",
    ["-name", "kMDItemDisplayName", "-raw", app.path],
    self.limits.read,
  ).out.trim()
  let shown = shown.strip_suffix(".app").unwrap_or(shown).to_owned()
  if shown != "" &&
    shown != "(null)" &&
    !shown.contains("could not find") &&
    !names.contains(shown) {
    names.push(shown)
  }
  FixedArray::from_array(names)
}
