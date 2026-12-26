///|
/// The password of the stand-in's user, invented.
pub const SECRET : String = "Orchard-7 \"plum\" é"

///|
/// The SHA-256 of `SECRET` in UTF-8, by `shasum -a 256`: all the stand-in is
/// told of it.
pub const SECRET_SHA : String = "2c8297bfaad806cefec08b9f9387eb6b0214c59449eab4d16d4f061d1ca12270"

///|
/// A Mac of stand-ins, in a scratch directory.
pub struct Mac {
  dir : String
  /// The stand-ins, then macOS's own programs: nothing of Homebrew's or an
  /// app's.
  path : String
  /// What a program finds the stand-ins' Mac by.
  env : Map[String, String]
}

///|
pub fn entry(name : String, detail : String) -> Json {
  { "name": name, "detail": detail }
}

///|
pub const FULL : String = "Control your entire Mac and all apps"

///|
/// Runs `body` on a Mac whose System Settings, users and driver are the
/// stand-ins, holding `state` beside what every test needs.
pub async fn on_a_mac(
  state : Map[String, Json],
  body : async (Mac) -> Unit,
  password~ : String = SECRET,
  configured~ : Bool = true,
) -> Unit {
  @scratch.with_dir("mac", dir => {
    let dir = @fs.realpath(dir)
    let standins = @fs.realpath("tests/standins")
    let mac = {
      dir,
      path: "\{standins}:/usr/bin:/bin:/usr/sbin:/sbin",
      env: { "MACPERMIT_STANDIN": "\{dir}/state.json" },
    }
    let app = mac.app()
    @fs.mkdir("\{dir}/macpermit", permission=0o700)
    @fs.mkdir("\{app}/Contents", recursive=true, permission=0o755)
    @fs.write_text(
      "\{app}/Contents/Info.plist",
      (
        #|<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>test.alpha.notes</string></dict></plist>
      ),
      create_mode=CreateOrTruncate,
    )
    let all : Map[String, Json] = {
      "lang": "en",
      "page": Json::null(),
      "admin": 0,
      "secret": SECRET_SHA,
      "faults": {},
      "log": [],
      "acc": [entry("Beta", FULL), entry("Gamma", "No apps")],
      "scr": [{ "name": "Beta", "on": 1 }],
      "audio": [{ "name": "Alpha Notes", "on": 1 }],
      "recent": ["Alpha Notes"],
      "apps": [
        { "bundle_id": "test.alpha.notes", "launch_path": app },
        { "bundle_id": "test.beta", "launch_path": "/Applications/Beta.app" },
      ],
    }
    for key, value in state {
      all[key] = value
    }
    mac.write("state.json", Json::object(all).stringify(), 0o600)
    mac.write("password", "#!/bin/sh\nprintf '%s\\n' '\{password}'\n", 0o700)
    if configured {
      mac.write(
        "macpermit/config.json",
        ({ "password_command": ["\{dir}/password"] } : Json).stringify(),
        0o600,
      )
    }
    body(mac)
  })
}

///|
pub async fn Mac::write(
  self : Mac,
  name : String,
  text : String,
  permission : Int32,
) -> Unit {
  @fs.write_text(
    "\{self.dir}/\{name}",
    text,
    create_mode=CreateOrTruncate,
    permission~,
  )
}

///|
pub async fn Mac::state(self : Mac) -> Map[String, Json] {
  guard! @json.parse(@fs.read_text("\{self.dir}/state.json")) is Object(state)
  state
}

///|
pub fn Mac::app(self : Mac) -> String {
  "\{self.dir}/Alpha Notes.app"
}

///|
/// How often `program` was run with `argv`, or the driver's `tool` called.
pub async fn Mac::times(
  self : Mac,
  program? : String,
  tool? : String,
  first? : String,
) -> Int32 {
  guard! self.state()["log"] is Array(log)
  log
  .iter()
  .filter(line => {
    guard line is Object(line) else { return false }
    let argv = if line.get("argv") is Some(Array([String(word), ..])) {
      word
    } else {
      ""
    }
    program.map_or(true, name => line.get("program") == Some(Json::string(name))) &&
    tool.map_or(true, name => line.get("tool") == Some(Json::string(name))) &&
    first.map_or(true, word => argv == word)
  })
  .count()
}
