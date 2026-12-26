///|
/// The machine a request is answered on: where its programs and the owner's
/// configuration are, and how long each wait may take, in milliseconds. A
/// test gives its own, with stand-ins first on `path`.
pub(all) struct Host {
  path : String
  /// What every program the tool runs has in its environment beside the
  /// tool's own.
  env : Map[String, String]
  config : String
  limits : Limits
}

///|
/// The longest each wait takes, in milliseconds.
pub(all) struct Limits {
  /// One answer of a program that only reads.
  read : Int32
  /// `PrivilegesCLI`, which asks its daemon.
  admin : Int32
  /// The owner's password command.
  password : Int32
  /// The page, after it was opened, and any next step that does not come.
  step : Int32
  /// The question, after the password was given.
  accept : Int32
  /// How long the page must show what is wanted before it is believed.
  settle : Int32
  /// Between two looks at the page.
  pause : Int32
  /// Everything pressed for one permission.
  change : Int32
}

///|
/// Where the programs are that a shell's `PATH` may lack.
let elsewhere : String = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:/Applications/CuaDriver.app/Contents/MacOS:/Applications/Privileges.app/Contents/MacOS"

///|
/// This machine, as the environment names it. An admin right that
/// Privileges.app gives lasts five minutes: two permissions fit in it.
pub fn Host::here() -> Host {
  let env = @env.get_env_vars()
  let config = match env.get("XDG_CONFIG_HOME") {
    Some(dir) if dir != "" => dir
    _ => env.get("HOME").unwrap_or("") + "/.config"
  }
  {
    path: env.get("PATH").unwrap_or("") + ":" + elsewhere,
    env: Map([]),
    config: "\{config}/\{@core.binary}/config.json",
    limits: {
      read: 15000,
      admin: 40000,
      password: 30000,
      step: 15000,
      accept: 10000,
      settle: 1500,
      pause: 200,
      change: 110000,
    },
  }
}

///|
/// Why a program gave no answer, or one that says it did not do it: in
/// words that hold nothing of what it was fed.
priv suberror Failed {
  Failed(String)
}

///|
/// The first `program` on the host's path; one named by a path, itself.
async fn Host::find(self : Host, program : String) -> String? {
  if program.contains("/") {
    return if @fs.exists(program) { Some(program) } else { None }
  }
  for dir in self.path.split(":") {
    let file = "\{dir}/\{program}"
    if dir != "" && @fs.exists(file) && @fs.can_execute(file) {
      return Some(file)
    }
  }
  None
}

///|
/// What a program answered.
priv struct Ran {
  code : Int32
  out : String
  err : String
}

///|
/// Runs `program`, ended after `limit` ms, `fed` on its stdin: the one way
/// a secret reaches a program, as argv and environment show in `ps`.
async fn Host::run(
  self : Host,
  program : String,
  args : Array[String],
  limit : Int32,
  fed? : String,
) -> Ran {
  guard self.find(program) is Some(file) else {
    raise Failed("there is no `\{program}` on this Mac")
  }
  let mut answer : Ran? = None
  let run = async fn(stdin : @process.ProcessInput) {
    let ran = @process.run(
      file,
      args,
      extra_env=self.env,
      stdin~,
      stdout=Collect,
      stderr=Collect,
      cancel_handler=@process.graceful_cancel(timeout=1000),
      accepted_exit_code=_ => true,
    )
    answer = Some({
      code: ran.exit_code,
      out: ran.stdout_text(),
      err: ran.stderr_text(),
    })
  }
  @async.with_timeout_opt(limit, () => {
    match fed {
      None => run(Empty)
      Some(fed) => {
        let (input, writer) = @process.write_to_process()
        @async.with_task_group(group => {
          group.spawn_bg(no_wait=true, allow_failure=true, () => {
            defer writer.close()
            writer.write(@utf8.encode(fed))
          })
          defer input.close()
          run(Shared(input))
        })
      }
    }
  })
  |> ignore
  match answer {
    Some(ran) => ran
    None => raise Failed("`\{program}` did not answer in \{limit / 1000} s")
  }
}
