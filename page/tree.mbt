///|
/// One thing in a window: a control, or a text beside one.
priv struct Node {
  /// Its place in the driver's list; -1 for a text it only observed.
  index : Int32
  /// The place of what holds it; -1 for none.
  parent : Int32
  role : String
  subrole : String
  id : String
  text : String
  value : String
  /// How many letters a password field shows as typed; 0 for anything else.
  /// Kept to check the typing, and never told.
  typed : Int32
  enabled : Bool
  selected : Bool
  /// What the driver presses it by; empty for a text.
  token : String
}

///|
/// A window as the driver read it: its controls in order, then its texts.
pub struct Tree {
  title : String
  priv nodes : FixedArray[Node]
}

///|
/// Why a tree cannot be told: what is wrong, in words.
pub(all) suberror Unreadable {
  Unreadable(String)
}

///|
fn text_of(object : Map[String, Json], key : String) -> String {
  match object.get(key) {
    Some(String(text)) => text
    Some(Number(number, ..)) => number.to_int().to_string()
    Some(True) => "1"
    Some(False) => "0"
    _ => ""
  }
}

///|
fn whole_of(object : Map[String, Json], key : String) -> Int32 {
  match object.get(key) {
    Some(Number(number, ..)) => number.to_int()
    _ => -1
  }
}

///|
/// Reads what `cua-driver call get_window_state` answers with
/// `"tree_format": "elements"`. A tree cut short is refused: what it lacks
/// would read as absent.
pub fn Tree::read(json : Json) -> Tree raise Unreadable {
  guard json is Object(answer) &&
    answer.get("elements") is Some(Array(elements)) else {
    raise Unreadable("the driver answered no elements")
  }
  if answer.get("truncated") is Some(True) {
    raise Unreadable("the driver read only a part of the window")
  }
  let observed = match answer.get("observations") {
    Some(Array(observed)) => observed
    _ => []
  }
  let nodes = []
  for json in [..elements, ..observed] {
    guard json is Object(node) else { continue }
    let value = text_of(node, "value")
    let label = text_of(node, "label")
    let secure = text_of(node, "subrole") == "AXSecureTextField"
    nodes.push({
      index: whole_of(node, "element_index"),
      parent: whole_of(node, "parent_index"),
      role: text_of(node, "role"),
      subrole: text_of(node, "subrole"),
      id: text_of(node, "automation_id"),
      // What a secure field shows is never carried on.
      text: if secure {
        ""
      } else if label == "" {
        value
      } else {
        label
      },
      value: if secure {
        ""
      } else {
        value
      },
      typed: if secure {
        value.length()
      } else {
        0
      },
      enabled: !(node.get("enabled") is Some(False)),
      selected: node.get("selected") is Some(True),
      token: text_of(node, "element_token"),
    })
  }
  {
    title: text_of(answer, "window_title"),
    nodes: FixedArray::from_array(nodes),
  }
}

///|
/// The control at `index`.
fn Tree::at(self : Tree, index : Int32) -> Node? {
  self.nodes.iter().find_first(node => index >= 0 && node.index == index)
}

///|
/// The sheet `node` stands in: the nearest one that holds it, or -1. A
/// sheet stands in itself.
fn Tree::sheet_of(self : Tree, node : Node) -> Int32 {
  let mut here = Some(node)
  // A tree is never deeper than it is long; a loop in it ends too.
  for _ in 0..<self.nodes.length() {
    guard here is Some(node) else { return -1 }
    if node.role == "AXSheet" {
      return node.index
    }
    here = self.at(node.parent)
  }
  -1
}

///|
/// Everything that stands in the sheet at `sheet`, or in none for -1: the
/// menu bar and the sidebar are left out by who asks.
fn Tree::within(self : Tree, sheet : Int32) -> Array[Node] {
  self.nodes.iter().filter(node => self.sheet_of(node) == sheet).collect()
}
