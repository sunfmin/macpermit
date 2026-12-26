///|
/// The languages of System Settings this package reads.
#derive(Eq, Debug)
pub(all) enum Lang {
  English
  Chinese
}

///|
/// The words System Settings shows where no identifier tells a thing, as
/// macOS 27's own string tables have them (SecurityPrivacyExtension's
/// Localizable, coreautha's UIAgent).
priv struct Words {
  accessibility : String
  screen_recording : String
  full : String
  not_allowed : String
  add : String
  remove : String
  cancel : String
  choose_app : String
  choose : (String, String)
  override_all : String
  review : (String, String)
  ok : String
  allow : String
  use_password : String
  /// What a question to allow says: the word before the app's name, and all
  /// that follows it. macOS puts "System Settings is trying to" before.
  ask_allow : (String, String)
  ask_remove : (String, String)
  /// The question before any change of the page, by the right
  /// `system.preferences`.
  unlock : String
  quit_first : FixedArray[(String, String)]
}

///|
fn Lang::words(self : Lang) -> Words {
  match self {
    English =>
      {
        accessibility: "System & App Protection Override",
        screen_recording: "Screen & System Audio Recording",
        full: "Control your entire Mac and all apps",
        not_allowed: "Not Allowed",
        add: "Add",
        remove: "Remove",
        cancel: "Cancel",
        choose_app: "Choose App…",
        choose: ("Choose Apps for “", "” to Control"),
        override_all: "Override System Protections",
        review: (
          "Your Mac will not be able to protect your data from “", "”.",
        ),
        ok: "OK, ",
        allow: "Allow System & App Protection Override",
        use_password: "Use Password…",
        ask_allow: (
          "allow “", "” to override system protections so it can control your Mac and apps",
        ),
        ask_remove: ("remove “", "” from System & App Protection Override"),
        unlock: "Privacy & Security is trying to modify your system settings",
        quit_first: [
          (
            "“", "” may not be able to record the contents of your screen until it is quit.",
          ),
          (
            "“", "” will be able to record the contents of your screen until it is quit.",
          ),
        ],
      }
    Chinese =>
      {
        accessibility: "系统与App保护覆盖",
        screen_recording: "录屏与系统录音",
        full: "控制整台Mac和所有App",
        not_allowed: "不允许",
        add: "添加",
        remove: "移除",
        cancel: "取消",
        choose_app: "选取App…",
        choose: ("选取“", "”可控制的App"),
        override_all: "覆盖系统保护",
        review: ("Mac将无法保护你的数据不被“", "”访问。"),
        ok: "好，",
        allow: "允许系统与App保护覆盖",
        use_password: "使用密码…",
        ask_allow: ("允许“", "”覆盖系统保护以控制Mac和App"),
        ask_remove: ("从“系统与App保护覆盖”移除“", "”"),
        unlock: "“隐私与安全性”正在尝试修改你的系统设置",
        quit_first: [
          ("“", "”将无法录制屏幕内容，直至退出。"),
          ("“", "”将可录制屏幕内容，直至退出。"),
        ],
      }
  }
}

///|
/// The title of `permission`'s page.
pub fn title(permission : @settings.Permission, lang : Lang) -> String {
  match permission {
    Accessibility => lang.words().accessibility
    ScreenRecording => lang.words().screen_recording
  }
}

///|
/// The language in which `text` is the title of `permission`'s page, if it
/// is one this package reads.
pub fn language(permission : @settings.Permission, text : String) -> Lang? {
  [Lang::English, Chinese]
  .iter()
  .find_first(lang => title(permission, lang) == text)
}
