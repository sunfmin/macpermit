///|
/// A privacy permission of an app.
#derive(Eq, Debug)
pub(all) enum Permission {
  Accessibility
  ScreenRecording
}

///|
/// What an app has of a permission, as its page says: all of it, a part
/// (chosen apps only), none though it is in the list, or no entry.
#derive(Eq, Debug)
pub(all) enum State {
  On
  Limited
  Off
  Absent
}

///|
/// What the owner wants of a permission.
#derive(Eq, Debug)
pub(all) enum Goal {
  TurnOn
  TurnOff
}

///|
/// What a password question asks to do.
#derive(Eq, Debug)
pub(all) enum Action {
  Allow
  Remove
  /// Any change of the page: the question names neither app nor action.
  AnyChange
}

///|
/// What is in front on the page, by what the decision needs of it.
#derive(Eq, Debug)
pub(all) enum Sight {
  /// The list with nothing over it. `chosen`: the app's row is selected,
  /// and no other is.
  Bare(state~ : State, chosen~ : Bool)
  /// The menu of `Add`. `offers`: the app is under "Recently Requested".
  Menu(offers~ : Bool)
  /// The sheet that asks between full control and chosen apps.
  Choose
  /// The sheet that lists what full control allows. `left`: how many of
  /// its `OK` are still to press.
  Review(left~ : Int32)
  /// A question for Touch ID or a password that names this app and `action`
  /// in System Settings' own words. `touch`: it offers "Use Password…".
  Question(action~ : Action, touch~ : Bool)
  /// The sheet that says the app must be quit for the change to count.
  Restart
  /// The file panel, a window of its own. `ready`: this app is chosen in it.
  Panel(ready~ : Bool)
  /// The file panel's "Go to folder". `filled`: it holds the app's path.
  GoTo(filled~ : Bool)
  /// The question before any change of the page, for Touch ID or a password.
  /// It names neither an app nor an action, so the password goes to it only
  /// by the user's own choice. `touch`: it offers "Use Password…".
  Unlock(touch~ : Bool)
  /// A sheet that says nothing yet.
  Blank
  /// Anything else that asks something.
  Foreign
}

///|
/// A control the tool presses, or a key it sends.
#derive(Eq, Debug)
pub(all) enum Control {
  Add
  Requested
  ChooseApp
  Override
  Ok
  AllowOverride
  Row
  RemoveRow
  UsePassword
  Later
  Toggle
  GoToFolder
  FillPath
  EnterPath
  OpenFile
}

///|
/// How often each control was pressed in this run, and the password given
/// to each question.
#derive(Eq, Debug)
pub(all) struct Done {
  add : Int32
  requested : Int32
  choose_app : Int32
  override_all : Int32
  ok : Int32
  allow : Int32
  row : Int32
  remove : Int32
  use_password : Int32
  later : Int32
  toggle : Int32
  go_to : Int32
  fill : Int32
  enter : Int32
  open_file : Int32
  gave_allow : Int32
  gave_remove : Int32
  gave_any : Int32
  /// Whether the tool's user chose that the password may go to a question
  /// that names neither app nor action.
  may_any : Bool
}

///|
/// The next step.
#derive(Eq, Debug)
pub(all) enum Step {
  /// The page shows what is wanted, and nothing is over it.
  Finished
  /// Nothing to press: look again.
  Wait
  Press(Control)
  /// Give the password to the question on screen, which asks this.
  Give(Action)
  /// Something else asks: press nothing.
  Halt
}

///|
/// Nothing pressed yet.
pub fn Done::none(may_any~ : Bool = false) -> Done {
  {
    add: 0,
    requested: 0,
    choose_app: 0,
    override_all: 0,
    ok: 0,
    allow: 0,
    row: 0,
    remove: 0,
    use_password: 0,
    later: 0,
    toggle: 0,
    go_to: 0,
    fill: 0,
    enter: 0,
    open_file: 0,
    gave_allow: 0,
    gave_remove: 0,
    gave_any: 0,
    may_any,
  }
}

///|
/// `done` once `control` was pressed again.
pub fn Done::pressed(self : Done, control : Control) -> Done {
  match control {
    Add => { ..self, add: self.add + 1, }
    Requested => { ..self, requested: self.requested + 1, }
    ChooseApp => { ..self, choose_app: self.choose_app + 1, }
    Override => { ..self, override_all: self.override_all + 1, }
    Ok => { ..self, ok: self.ok + 1, }
    AllowOverride => { ..self, allow: self.allow + 1, }
    Row => { ..self, row: self.row + 1, }
    RemoveRow => { ..self, remove: self.remove + 1, }
    UsePassword => { ..self, use_password: self.use_password + 1, }
    Later => { ..self, later: self.later + 1, }
    Toggle => { ..self, toggle: self.toggle + 1, }
    GoToFolder => { ..self, go_to: self.go_to + 1, }
    FillPath => { ..self, fill: self.fill + 1, }
    EnterPath => { ..self, enter: self.enter + 1, }
    OpenFile => { ..self, open_file: self.open_file + 1, }
  }
}

///|
/// `done` once the password went to the question about `action`.
pub fn Done::gave(self : Done, action : Action) -> Done {
  match action {
    Allow => { ..self, gave_allow: self.gave_allow + 1, }
    Remove => { ..self, gave_remove: self.gave_remove + 1, }
    AnyChange => { ..self, gave_any: self.gave_any + 1, }
  }
}

///|
/// How often a press that may not land, and does no harm twice, is tried:
/// opening a menu, selecting a row, the file panel's keys.
const TRIES : Int32 = 4

///|
/// Whether `state` is what `wanted` asks of `permission`.
pub fn satisfied(
  permission : Permission,
  wanted : Goal,
  state : State,
) -> Bool where {
  proof_ensure: result => {
    match (wanted, state) {
      (TurnOn, On) => result
      (TurnOn, _) => !result
      (TurnOff, Absent) => result
      (TurnOff, Off) =>
        match permission {
          ScreenRecording => result
          Accessibility => !result
        }
      (TurnOff, _) => !result
    }
  },
} {
  match (wanted, state) {
    (TurnOn, On) => true
    (TurnOn, _) => false
    (TurnOff, Absent) => true
    (TurnOff, Off) =>
      match permission {
        ScreenRecording => true
        Accessibility => false
      }
    (TurnOff, _) => false
  }
}

///|
/// Whether the password may go to the question on screen, which asks for
/// `action`: only when this run pressed what raises that question, and only
/// the first time.
fn may_give(
  action : Action,
  past : Done,
) -> Bool where {
  proof_ensure: result => {
    match action {
      Allow => result == (past.allow > 0 && past.gave_allow == 0)
      Remove => result == (past.remove > 0 && past.gave_remove == 0)
      AnyChange => !result
    }
  },
} {
  match action {
    Allow => past.allow > 0 && past.gave_allow == 0
    Remove => past.remove > 0 && past.gave_remove == 0
    AnyChange => false
  }
}

///|
/// Whether this run pressed `Add`, once, and nothing after it but "Use
/// Password…".
fn only_added(
  past : Done,
) -> Bool where {
  proof_ensure: result => {
    result ==
    (
      past.add == 1 &&
      past.requested == 0 &&
      past.choose_app == 0 &&
      past.override_all == 0 &&
      past.ok == 0 &&
      past.allow == 0 &&
      past.row == 0 &&
      past.remove == 0 &&
      past.later == 0 &&
      past.toggle == 0 &&
      past.go_to == 0 &&
      past.fill == 0 &&
      past.enter == 0 &&
      past.open_file == 0
    )
  },
} {
  past.add == 1 &&
  past.requested == 0 &&
  past.choose_app == 0 &&
  past.override_all == 0 &&
  past.ok == 0 &&
  past.allow == 0 &&
  past.row == 0 &&
  past.remove == 0 &&
  past.later == 0 &&
  past.toggle == 0 &&
  past.go_to == 0 &&
  past.fill == 0 &&
  past.enter == 0 &&
  past.open_file == 0
}

///|
/// The step on the question that names neither app nor action: the password
/// goes to it only where the tool's user chose so, only to add an app to
/// Screen Recording, only as the first thing after this run's own `Add`, and
/// once a run.
fn on_unlock(
  permission : Permission,
  wanted : Goal,
  touch : Bool,
  past : Done,
) -> Step where {
  proof_ensure: result => {
    match result {
      Give(AnyChange) =>
        !touch &&
        past.may_any &&
        past.gave_any == 0 &&
        past.add == 1 &&
        past.go_to == 0 &&
        past.open_file == 0 &&
        past.toggle == 0 &&
        (match permission {
          ScreenRecording => true
          Accessibility => false
        }) &&
        (match wanted {
          TurnOn => true
          TurnOff => false
        })
      Press(UsePassword) => touch && past.may_any && past.gave_any == 0
      Wait => past.may_any
      Halt => true
      _ => false
    }
  },
} {
  match (permission, wanted) {
    (ScreenRecording, TurnOn) =>
      if past.may_any && only_added(past) {
        if past.gave_any != 0 {
          // Given already: it goes, or the password was refused.
          Wait
        } else if !touch {
          Give(AnyChange)
        } else if past.use_password < 2 {
          Press(UsePassword)
        } else {
          Wait
        }
      } else {
        Halt
      }
    _ => Halt
  }
}

///|
/// The step on an Accessibility list that does not show what is wanted: an
/// entry is removed, once, only while its row alone is selected.
fn on_accessibility(
  state : State,
  chosen : Bool,
  past : Done,
) -> Step where {
  proof_ensure: result => {
    match result {
      Press(Add) => true
      Press(Row) => true
      Press(RemoveRow) => chosen && past.remove == 0
      Wait => true
      _ => false
    }
  },
} {
  match state {
    Absent =>
      // Once the app is chosen, what comes next comes by itself.
      if past.requested == 0 && past.choose_app == 0 && past.add < TRIES {
        Press(Add)
      } else {
        Wait
      }
    _ =>
      if past.remove != 0 {
        Wait
      } else if chosen {
        Press(RemoveRow)
      } else if past.row < TRIES {
        Press(Row)
      } else {
        Wait
      }
  }
}

///|
/// The step on a Screen Recording list that does not show what is wanted:
/// its switch is pressed once.
fn on_screen_recording(
  state : State,
  past : Done,
) -> Step where {
  proof_ensure: result => {
    match result {
      Press(Add) => true
      Press(Toggle) => past.toggle == 0
      Wait => true
      _ => false
    }
  },
} {
  match state {
    Absent =>
      if past.open_file == 0 && past.add < TRIES {
        Press(Add)
      } else {
        Wait
      }
    _ => if past.toggle == 0 { Press(Toggle) } else { Wait }
  }
}

///|
/// The step on a question that names this app: the password goes to it once,
/// and only when this run began what it asks.
fn on_question(
  action : Action,
  touch : Bool,
  past : Done,
) -> Step where {
  proof_ensure: result => {
    match result {
      Give(Allow) => !touch && past.allow > 0 && past.gave_allow == 0
      Give(Remove) => !touch && past.remove > 0 && past.gave_remove == 0
      Press(UsePassword) => touch
      Wait => true
      Halt => true
      _ => false
    }
  },
} {
  if may_give(action, past) {
    if touch {
      if past.use_password < 2 {
        Press(UsePassword)
      } else {
        Wait
      }
    } else {
      match action {
        Allow => Give(Allow)
        Remove => Give(Remove)
        AnyChange => Halt
      }
    }
  } else {
    // Given already, the question goes, or the password was refused; never
    // begun by this run, it is another's.
    match action {
      Allow => if past.gave_allow > 0 { Wait } else { Halt }
      Remove => if past.gave_remove > 0 { Wait } else { Halt }
      AnyChange => Halt
    }
  }
}

///|
/// The step on a menu, sheet or panel that adds the app, which only turning
/// on opens: what grants full control is pressed once, and a file panel is
/// used only once this run pressed `Add`, a file taken only after its path
/// was gone to.
fn on_adding(
  sight : Sight,
  past : Done,
) -> Step where {
  proof_ensure: result => {
    match result {
      Press(Requested) => past.requested == 0
      Press(ChooseApp) => past.choose_app == 0
      Press(Override) => past.override_all == 0
      Press(AllowOverride) => past.allow == 0
      Press(OpenFile) => past.enter > 0 && past.add > 0
      Press(Ok) => true
      Press(GoToFolder) => past.add > 0
      Press(FillPath) => past.add > 0
      Press(EnterPath) => past.add > 0
      Wait => true
      Halt => past.add <= 0
      _ => false
    }
  },
} {
  match sight {
    Menu(offers~) =>
      if offers {
        if past.requested == 0 {
          Press(Requested)
        } else {
          Wait
        }
      } else if past.choose_app == 0 {
        Press(ChooseApp)
      } else {
        Wait
      }
    Choose => if past.override_all == 0 { Press(Override) } else { Wait }
    Review(left~) =>
      if left > 0 {
        if past.ok < 20 {
          Press(Ok)
        } else {
          Wait
        }
      } else if past.allow == 0 {
        Press(AllowOverride)
      } else {
        Wait
      }
    Panel(ready~) =>
      if past.add <= 0 {
        Halt
      } else if ready && past.enter > 0 {
        // The panel is still up: the press before did not land.
        if past.open_file < TRIES {
          Press(OpenFile)
        } else {
          Wait
        }
      } else if past.go_to < TRIES {
        Press(GoToFolder)
      } else {
        Wait
      }
    GoTo(filled~) =>
      if past.add <= 0 {
        Halt
      } else if filled {
        if past.enter < TRIES {
          Press(EnterPath)
        } else {
          Wait
        }
      } else if past.fill < TRIES {
        Press(FillPath)
      } else {
        Wait
      }
    _ => Wait
  }
}

///|
/// The one place that chooses the next step, proved with what it calls:
/// nothing is pressed while something else asks; the password goes only to
/// a question naming this app and an action this run began, once, or to the
/// one that names nothing, by the user's choice and under `on_unlock`; nothing
/// that adds an app is pressed to turn it off; and it is finished only on a
/// list with nothing over it that shows what is wanted.
pub fn decide(
  permission : Permission,
  wanted : Goal,
  sight : Sight,
  past : Done,
) -> Step where {
  proof_ensure: result => {
    match (sight, result) {
      (Foreign, Halt) => true
      (Foreign, _) => false
      (Unlock(_), Halt) => true
      (Unlock(_), Wait) => past.may_any
      (Unlock(touch~), Press(UsePassword)) => touch && past.may_any
      (Unlock(touch~), Give(AnyChange)) =>
        !touch &&
        past.may_any &&
        past.gave_any == 0 &&
        past.add == 1 &&
        past.go_to == 0 &&
        past.open_file == 0 &&
        past.toggle == 0 &&
        (match permission {
          ScreenRecording => true
          Accessibility => false
        }) &&
        (match wanted {
          TurnOn => true
          TurnOff => false
        })
      (Unlock(_), _) => false
      (_, Give(AnyChange)) => false
      (_, Give(Allow)) => past.allow > 0 && past.gave_allow == 0
      (_, Give(Remove)) => past.remove > 0 && past.gave_remove == 0
      (_, Press(AllowOverride)) =>
        match wanted {
          TurnOn => past.allow == 0
          TurnOff => false
        }
      (Bare(chosen~, ..), Press(RemoveRow)) => chosen && past.remove == 0
      (_, Press(RemoveRow)) => false
      (Bare(state=On, ..), Finished) =>
        match wanted {
          TurnOn => true
          TurnOff => false
        }
      (Bare(state=Limited, ..), Finished) => false
      (Bare(..), Finished) =>
        match wanted {
          TurnOn => false
          TurnOff => true
        }
      (_, Finished) => false
      _ => true
    }
  },
} {
  match sight {
    Foreign => Halt
    Unlock(touch~) => on_unlock(permission, wanted, touch, past)
    Blank => Wait
    Restart => if past.later < 2 { Press(Later) } else { Wait }
    Question(action~, touch~) => on_question(action, touch, past)
    Bare(state~, chosen~) =>
      if satisfied(permission, wanted, state) {
        Finished
      } else {
        match permission {
          ScreenRecording => on_screen_recording(state, past)
          Accessibility => on_accessibility(state, chosen, past)
        }
      }
    _ =>
      match wanted {
        TurnOff => Halt
        TurnOn => on_adding(sight, past)
      }
  }
}
