// Generated from the manual by `MACPERMIT_REQUEST=write moon test --target native -p macpermit/cmd/main`: never edit it by hand.

///|
/// A command, as data: what the binary parsed, one variant per command of
/// the manual, each field declared by an argument of the command.
#derive(Eq, Debug)
pub(all) enum Request {
  /// `status`, as `--help` says.
  Status(app~ : String?)
  /// `on`, as `--help` says.
  On(app~ : String, accessibility~ : Bool, screen_recording~ : Bool, dry_run~ : Bool)
  /// `off`, as `--help` says.
  Off(app~ : String, accessibility~ : Bool, screen_recording~ : Bool, dry_run~ : Bool)
  /// `doctor`, as `--help` says.
  Doctor
}

///|
/// The request as JSON: its command under `command`, its verb under `verb`,
/// its fields beside them, an optional field `null` when `None`.
pub impl ToJson for Request with fn to_json(self) {
  match self {
    Status(app~) => @help.tagged("status", [("app", @help.nullable(app))])
    On(app~, accessibility~, screen_recording~, dry_run~) =>
      @help.tagged("on", [("app", ToJson::to_json(app)), ("accessibility", ToJson::to_json(accessibility)), ("screen_recording", ToJson::to_json(screen_recording)), ("dry_run", ToJson::to_json(dry_run))])
    Off(app~, accessibility~, screen_recording~, dry_run~) =>
      @help.tagged("off", [("app", ToJson::to_json(app)), ("accessibility", ToJson::to_json(accessibility)), ("screen_recording", ToJson::to_json(screen_recording)), ("dry_run", ToJson::to_json(dry_run))])
    Doctor => @help.tagged("doctor", [])
  }
}

///|
/// The request `json` holds, every key known: what [ToJson] writes, an
/// optional field or a flag also left out.
pub impl @json.FromJson for Request with fn from_json(json, path) {
  let fields = @help.Fields::new(json, path)
  let request : Request = match (fields.command(), fields.verb()) {
    ("status", None) => Status(app=fields.optional("app"))
    ("on", None) =>
      On(app=fields.need("app"), accessibility=fields.or("accessibility", false), screen_recording=fields.or("screen_recording", false), dry_run=fields.or("dry_run", false))
    ("off", None) =>
      Off(app=fields.need("app"), accessibility=fields.or("accessibility", false), screen_recording=fields.or("screen_recording", false), dry_run=fields.or("dry_run", false))
    ("doctor", None) => Doctor
    (command, verb) => raise fields.unknown(command, verb)
  }
  fields.end()
  request
}
