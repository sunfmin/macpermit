///|
/// An app's entry in a permission's list. `name` is as the list shows it.
#derive(Eq, Debug)
pub(all) struct Entry {
  name : String
  state : @settings.State
  /// What the list says under the name, empty where it says nothing.
  detail : String
}

///|
/// A page read: its entries, what is in front, and the control for each
/// step the tool may take on it.
pub struct Page {
  lang : Lang
  entries : FixedArray[Entry]
  /// How many entries bear the app's name.
  mine : Int32
  sight : @settings.Sight
  /// What the thing in front says, for the answer of a run that stops.
  says : String
  priv controls : FixedArray[(@settings.Control, String)]
  /// Each control that leaves what is in front without changing anything.
  leave : String
  /// The user name field of a password question and what it holds.
  user : (String, String)?
  secure : String
}

///|
/// What presses `control` on this page, if it is there.
pub fn Page::token(self : Page, control : @settings.Control) -> String? {
  self.controls
  .iter()
  .find_first(pair => pair.0 == control && pair.1 != "")
  .map(pair => pair.1)
}

///|
/// Whether `shown` is `name`, with or without the `.app` that Finder's
/// settings may add.
fn same_name(shown : String, name : String) -> Bool {
  shown == name || shown == "\{name}.app"
}

///|
/// Whether `text` holds `around` with one of `names` between.
fn holds(
  text : String,
  around : (String, String),
  names : FixedArray[String],
) -> Bool {
  names
  .iter()
  .any(name => {
    text.contains("\{around.0}\{name}\{around.1}") ||
    text.contains("\{around.0}\{name}.app\{around.1}")
  })
}

///|
/// Whether `text` asks this, in System Settings' own words, of one of
/// `names`. The words before the name are matched in either case: macOS
/// puts "System Settings is trying to" before them.
fn asks(
  text : String,
  around : (String, String),
  names : FixedArray[String],
) -> Bool {
  let capital = match around.0.get_char(0) {
    Some('a'..<='z' as c) =>
      (c.to_int() - 32).unsafe_to_char().to_string() + around.0[1:].to_owned()
    _ => around.0
  }
  holds(text, around, names) || holds(text, (capital, around.1), names)
}

///|
/// The entries of the Accessibility page, each with its row's token and
/// whether it is selected.
fn Tree::accessibility(
  self : Tree,
  words : Words,
) -> Array[(Entry, String, Bool)] {
  let found = []
  for node in self.nodes {
    guard node.id.strip_suffix("_Title") is Some(name) &&
      self.sheet_of(node) == -1 else {
      continue
    }
    // The row is the nearest control that holds the name.
    let mut row = self.at(node.parent)
    while row is Some(above) && above.role != "AXRow" {
      row = self.at(above.parent)
    }
    guard row is Some(row) else { continue }
    let detail = self.nodes
      .iter()
      .find_first(other => {
        other.parent == node.parent &&
        other.role == "AXStaticText" &&
        other.id == "" &&
        other.text != ""
      })
      .map_or("", other => other.text)
    let state : @settings.State = if detail == words.full {
      On
    } else if detail == words.not_allowed {
      Off
    } else {
      Limited
    }
    found.push(
      ({ name: name.to_owned(), state, detail, }, row.token, row.selected),
    )
  }
  found
}

///|
/// The entries of the Screen Recording page's first list, screen and audio:
/// those before its first `Add`. The second list is audio alone.
fn Tree::screen_recording(
  self : Tree,
  words : Words,
) -> Array[(Entry, String, Bool)] raise Unreadable {
  let found = []
  for node in self.nodes {
    guard self.sheet_of(node) == -1 else { continue }
    if node.role == "AXButton" && node.text == words.add {
      return found
    }
    if node.id.strip_suffix("_Toggle") is Some(name) {
      let state : @settings.State = match node.value {
        "1" => On
        "0" => Off
        other =>
          raise Unreadable(
            "the switch of `\{name}` is neither on nor off: `\{other}`",
          )
      }
      found.push(
        ({ name: name.to_owned(), state, detail: "", }, node.token, false),
      )
    }
  }
  raise Unreadable("the page has no `\{words.add}` under its list")
}

///|
/// What stands in front of the page, as the decision sees it; what it says;
/// and its controls.
priv struct Front {
  sight : @settings.Sight
  says : String
  controls : Array[(@settings.Control, String)]
  leave : String
  user : (String, String)?
  secure : String
}

///|
fn Front::new(
  sight : @settings.Sight,
  says : String,
  leave : String,
  controls~ : Array[(@settings.Control, String)] = [],
  user? : (String, String),
  secure~ : String = "",
) -> Front {
  { sight, says, controls, leave, user, secure, }
}

///|
/// The button in `nodes` that `is` picks, if it can be pressed.
fn button(nodes : Array[Node], is_it : (Node) -> Bool) -> String {
  nodes
  .iter()
  .find_first(node => node.token != "" && node.enabled && is_it(node))
  .map_or("", node => node.token)
}

///|
/// Reads one sheet, whose things are `nodes`. What it does not know, or
/// what names another app, is `Foreign`.
fn sheet(
  nodes : Array[Node],
  words : Words,
  names : FixedArray[String],
  path : String,
) -> Front {
  let texts = nodes
    .iter()
    .filter(node => node.role != "AXSheet" && node.text != "")
    .collect()
  let said = texts.iter().filter(node => node.role != "AXButton")
  let buttons = texts.iter().filter(node => node.role == "AXButton")
  let says = said.map(node => node.text).join(" / ") +
    " [" +
    buttons.map(node => node.text).join("] [") +
    "]"
  let cancel = button(nodes, node => {
    node.id == "CancelButton" || node.text == words.cancel
  })
  let id = nodes
    .iter()
    .find_first(node => node.role == "AXSheet")
    .map_or("", node => node.id)
  if id == "GoToWindow" {
    let field = nodes.iter().find_first(node => node.id == "PathTextField")
    let token = field.map_or("", node => node.token)
    return Front::new(
      GoTo(filled=field is Some(node) && node.value == path),
      "Go to folder",
      button(nodes, node => node.role == "AXButton"),
      controls=[(FillPath, token), (EnterPath, token)],
    )
  }
  if id == "open-panel" {
    let open = button(nodes, node => node.id == "OKButton")
    return Front::new(Panel(ready=open != ""), "the file panel", cancel, controls=[
      (OpenFile, open),
      (GoToFolder, "the panel"),
    ])
  }
  if texts.is_empty() {
    return Front::new(Blank, "", cancel)
  }
  let one = around => texts.iter().any(node => holds(node.text, around, names))
  let secure = nodes
    .iter()
    .find_first(node => node.subrole == "AXSecureTextField")
  let touch = button(nodes, node => node.text == words.use_password)
  if secure is Some(_) || touch != "" {
    let ask = around => texts.iter().any(node => asks(node.text, around, names))
    let action : @settings.Action = match
      (ask(words.ask_allow), ask(words.ask_remove)) {
      (true, false) => Allow
      (false, true) => Remove
      _ => return Front::new(Foreign, says, "")
    }
    let user = nodes
      .iter()
      .find_first(node => node.role == "AXTextField" && node.subrole == "")
      .map(node => (node.token, node.value))
    return Front::new(
      Question(action~, touch=secure is None),
      says,
      cancel,
      controls=[(UsePassword, touch)],
      user?,
      secure=secure.map_or("", node => node.token),
    )
  }
  if one(words.choose) {
    return Front::new(Choose, says, cancel, controls=[
      (Override, button(nodes, node => node.text == words.override_all)),
    ])
  }
  if one(words.review) {
    let oks = nodes
      .iter()
      .filter(node => {
        node.role == "AXButton" &&
        node.enabled &&
        node.text.has_prefix(words.ok)
      })
      .collect()
    return Front::new(Review(left=oks.length()), says, cancel, controls=[
      (Ok, if oks.is_empty() { "" } else { oks[0].token }),
      (AllowOverride, button(nodes, node => node.text == words.allow)),
    ])
  }
  if words.quit_first.iter().any(around => one(around)) {
    let later = button(nodes, node => node.id == "action-button-2")
    return Front::new(Restart, says, later, controls=[(Later, later)])
  }
  Front::new(Foreign, says, "")
}

///|
/// Reads `permission`'s page from `tree`, for the app that the page shows
/// under one of `names` and that lies at `path`. No names: the list alone.
pub fn Page::read(
  tree : Tree,
  permission : @settings.Permission,
  names : FixedArray[String],
  path : String,
) -> Page raise Unreadable {
  guard language(permission, tree.title) is Some(lang) else {
    raise Unreadable(
      "the window is titled “\{tree.title}”, which is not this page's title in English or Simplified Chinese",
    )
  }
  let words = lang.words()
  let rows = match permission {
    Accessibility => tree.accessibility(words)
    ScreenRecording => tree.screen_recording(words)
  }
  let mine = rows
    .iter()
    .filter(row => names.iter().any(name => same_name(row.0.name, name)))
    .collect()
  let outside = tree.within(-1)
  let sheets = tree.nodes
    .iter()
    .filter(node => node.role == "AXSheet")
    .map(node => sheet(tree.within(node.index), words, names, path))
    .collect()
  let items = tree.nodes
    .iter()
    .filter(node => node.role == "AXMenuItem" && node.text != "" && node.enabled)
    .collect()
  let front = if front_of(sheets) is Some(front) {
    front
  } else if !items.is_empty() {
    let asked = items
      .iter()
      .filter(item => names.iter().any(name => same_name(item.text, name)))
      .collect()
    let menu = tree.nodes
      .iter()
      .find_first(node => node.role == "AXMenu")
      .map_or("", node => node.token)
    if asked.length() > 1 {
      Front::new(Foreign, "two entries of this name under `Add`", menu)
    } else {
      Front::new(Menu(offers=asked.length() == 1), "the menu of `Add`", menu, controls=[
        (Requested, if asked.is_empty() { "" } else { asked[0].token }),
        (ChooseApp, button(items, item => item.text == words.choose_app)),
      ])
    }
  } else {
    let (state, token) = match mine {
      [] => (@settings.State::Absent, "")
      [first, ..] => (first.0.state, first.1)
    }
    let chosen = rows.iter().filter(row => row.2).collect()
    let add = match permission {
      Accessibility =>
        // Its identifier `plus` is there on one opening, gone on another.
        button(outside, node => {
          node.role == "AXMenuButton" &&
          (node.id == "plus" || node.text == words.add)
        })
      ScreenRecording =>
        button(outside, node => {
          node.role == "AXButton" && node.text == words.add
        })
    }
    Front::new(
      Bare(
        state~,
        chosen=token != "" && chosen.length() == 1 && chosen[0].1 == token,
      ),
      "",
      "",
      controls=[
        (Add, add),
        (Row, token),
        (Toggle, token),
        (
          RemoveRow,
          button(outside, node => {
            node.role == "AXButton" && node.text == words.remove
          }),
        ),
      ],
    )
  }
  {
    lang,
    entries: FixedArray::from_array(rows.map(row => row.0)),
    mine: mine.length(),
    sight: front.sight,
    says: front.says,
    controls: FixedArray::from_array(front.controls),
    leave: front.leave,
    user: front.user,
    secure: front.secure,
  }
}

///|
/// Which of several sheets counts, one over the other: one that is not
/// known before all, then a question, then the one the driver lists last,
/// which stands in front.
fn front_of(sheets : Array[Front]) -> Front? {
  let first = kind => sheets.iter().find_first(kind)
  match first(front => front.sight is Foreign) {
    Some(front) => Some(front)
    None =>
      match first(front => front.sight is Question(..)) {
        Some(front) => Some(front)
        None => sheets.last()
      }
  }
}

///|
/// The app's entry, when it has exactly one.
pub fn Page::entry(self : Page, names : FixedArray[String]) -> Entry? {
  guard self.mine == 1 else { return None }
  self.entries
  .iter()
  .find_first(entry => names.iter().any(name => same_name(entry.name, name)))
}
