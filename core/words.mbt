///|
/// The answer in words: what a command prints without `--json`, made to be
/// read as it is. A kind with no arm of its own prints its fields, as
/// `@help.words` writes any JSON; give it one where a sentence reads better,
/// such as for an empty list.
pub fn Answer::words(self : Answer) -> String {
  match self {
    Doctor(findings~) if findings.length() == 0 => "nothing to fix"
    Lists(lists~, open~) =>
      lists.map(list_words).iter().join("\n\n") + still_open(open)
    Held(app~, permissions~, open~) =>
      app.words() +
      "\n" +
      permissions
      .map(one => "\{one.permission}: \{one.state}\{aside(one.detail)}")
      .iter()
      .join("\n") +
      still_open(open)
    _ => @help.words(ToJson::to_json(self))
  }
}

///|
/// `detail` in brackets, nothing where there is none.
fn aside(detail : String) -> String {
  if detail == "" {
    ""
  } else {
    " (\{detail})"
  }
}

///|
/// What is open in System Settings and was left so, as a last line.
fn still_open(open : String) -> String {
  if open == "" {
    ""
  } else {
    "\n\n\{open}"
  }
}

///|
fn list_words(list : List) -> String {
  if !list.read {
    return "\{list.permission}: not read"
  }
  let entries = list.entries
    .map(one => "  \{one.name}: \{one.state}\{aside(one.detail)}")
    .iter()
    .join("\n")
  if entries == "" {
    "\{list.permission}: no app is listed"
  } else {
    "\{list.permission}:\n\{entries}"
  }
}

///|
/// The app and who signed it.
fn App::words(self : App) -> String {
  let signature = self.signature
  let signed = if !signature.signed {
    "not signed"
  } else {
    let team = if signature.team == "" {
      "no team"
    } else {
      "team \{signature.team}"
    }
    let notarized = if signature.notarized {
      "notarized"
    } else {
      "not notarized"
    }
    "signed as \{signature.identifier}, \{team}, \{notarized}"
  }
  "\{self.name} (\{self.bundle_id}) at \{self.path}, \{signed}"
}
