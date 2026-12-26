///|
/// What System Settings' file panel and its "Go to folder" are called, in
/// every language: each is a window of its own beside the page's.
const PANEL : String = "open-panel"

///|
const GO_TO : String = "GoToWindow"

///|
/// The identifier of the window itself.
fn Tree::id(self : Tree) -> String {
  self.nodes
  .iter()
  .find_first(node => node.parent < 0)
  .map_or("", node => node.id)
}

///|
/// Whether this window is a file panel, or its "Go to folder". Never told
/// by its title, which is in the system's language.
pub fn Tree::is_panel(self : Tree) -> Bool {
  let id = self.id()
  id == PANEL || id == GO_TO
}

///|
/// This page with the file panel `panels` in front of it, each window with
/// its number, for the app under one of `names` that lies at `path`.
/// Something on the page that is not known still counts before it.
pub fn Page::under(
  self : Page,
  panels : Array[(Int32, Tree)],
  names : FixedArray[String],
  path : String,
) -> Page {
  if panels.is_empty() || self.sight is (Foreign | Unlock(..) | Question(..)) {
    return self
  }
  let (window, front) = match
    panels.iter().find_first(panel => panel.1.id() == GO_TO) {
    Some((window, tree)) => (window, tree.go_to(path))
    None => (panels[0].0, panels[0].1.panel(self.lang.words(), names, path))
  }
  {
    ..self,
    sight: front.sight,
    says: front.says,
    controls: FixedArray::from_array(front.controls),
    leave: front.leave,
    user: None,
    secure: "",
    typed: 0,
    window,
  }
}

///|
/// Reads "Go to folder". Its first button clears the field, and pressed
/// again closes it.
fn Tree::go_to(self : Tree, path : String) -> Front {
  let nodes = self.nodes.iter().collect()
  let field = nodes.iter().find_first(node => node.id == "PathTextField")
  let token = field.map_or("", node => node.token)
  Front::new(
    GoTo(filled=field is Some(node) && node.value == path),
    "the file panel's Go to Folder",
    button(nodes, node => node.role == "AXButton"),
    controls=[(FillPath, token), (EnterPath, token)],
  )
}

///|
/// Reads the file panel. It is ready only when it names the app: it may
/// open with another file chosen, from the time before.
fn Tree::panel(
  self : Tree,
  words : Words,
  names : FixedArray[String],
  path : String,
) -> Front {
  let nodes = self.nodes.iter().collect()
  let over = nodes.iter().find_first(node => node.role == "AXSheet")
  match over {
    // Its own window comes a moment later than this shows.
    Some(node) if node.id == GO_TO => return Front::new(Blank, "", "")
    Some(node) => return sheet(self.within(node.index), words, names)
    None => ()
  }
  let file = path.split("/").last().map_or("", part => part.to_owned())
  let named = nodes
    .iter()
    .any(node => {
      node.role == "AXStaticText" &&
      (
        node.text == file ||
        names.iter().any(name => same_name(node.text, name))
      )
    })
  let open = button(nodes, node => node.id == "OKButton")
  // The panel hears keys only through a field of its own.
  let field = nodes
    .iter()
    .find_first(node => node.id == "Search")
    .map_or("", node => node.token)
  Front::new(
    Panel(ready=open != "" && named),
    "a file panel",
    button(nodes, node => node.id == "CancelButton"),
    controls=[(OpenFile, open), (GoToFolder, field)],
  )
}
