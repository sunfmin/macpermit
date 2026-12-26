///|
pub impl ToJson for Finding with fn to_json(self) {
  { "finding": ToJson::to_json(self.finding), "fix": ToJson::to_json(self.fix) }
}

///|
pub impl @json.FromJson for Finding with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("finding") is Some(String(finding)) &&
    object.get("fix") is Some(String(fix)) else {
    raise path.error("a finding is `{\"finding\", \"fix\"}`")
  }
  { finding, fix, }
}

///|
pub impl ToJson for Refusal with fn to_json(self) {
  Json::string(@help.Table::code(self))
}

///|
pub impl @json.FromJson for Refusal with fn from_json(json, path) {
  guard json is String(code) else { raise path.error("a code is a string") }
  match
    Refusal::all().search_by(refusal => @help.Table::code(refusal) == code) {
    Some(i) => Refusal::all()[i]
    None => raise path.error("no refusal `\{code}`")
  }
}

///|
pub impl ToJson for Fault with fn to_json(self) {
  {
    "code": ToJson::to_json(self.code),
    "message": ToJson::to_json(self.message),
    "fix": ToJson::to_json(self.fix),
  }
}

///|
pub impl @json.FromJson for Fault with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("code") is Some(code) &&
    object.get("message") is Some(String(message)) &&
    object.get("fix") is Some(String(fix)) else {
    raise path.error("a fault is `{\"code\", \"message\", \"fix\"}`")
  }
  { code: @json.from_json(code, path~), message, fix, }
}

///|
/// An answer prints its fields alone, with no tag naming it.
pub impl ToJson for Answer with fn to_json(self) {
  match self {
    Lists(lists~, open~) =>
      { "lists": ToJson::to_json(lists), "open": Json::string(open) }
    Held(app~, permissions~, open~) =>
      {
        "app": ToJson::to_json(app),
        "holds": ToJson::to_json(permissions),
        "open": Json::string(open),
      }
    Planned(app~, plan~, taking_back~, open~) => {
      let changed = plan.iter().any(plan => plan.steps.length() > 0)
      let fields : Map[String, Json] = {
        "app": ToJson::to_json(app),
        "changed": Json::boolean(changed),
        "plan": ToJson::to_json(plan),
        "open": Json::string(open),
      }
      taking_back.write(fields, changed)
      Json::object(fields)
    }
    Changed(app~, permissions~, met~, admin~, taking_back~, open~) => {
      let changed = permissions
        .iter()
        .any(change => change.before != change.after)
      let fields : Map[String, Json] = {
        "app": ToJson::to_json(app),
        "changed": Json::boolean(changed),
        "met": Json::boolean(met),
        "permissions": ToJson::to_json(permissions),
        "admin": @help.nullable(admin),
        "open": Json::string(open),
      }
      taking_back.write(fields, changed)
      Json::object(fields)
    }
    Doctor(findings~) => { "findings": ToJson::to_json(findings) }
    Refused(error~, faults~) =>
      { "error": ToJson::to_json(error), "faults": ToJson::to_json(faults) }
  }
}

///|
/// Reads the first variant whose fields fit.
pub impl @json.FromJson for Answer with fn from_json(json, path) {
  guard json is Object(object) else {
    raise path.error("an answer is an object")
  }
  let open = match object.get("open") {
    Some(String(open)) => open
    _ => ""
  }
  if object.get("lists") is Some(lists) {
    Lists(lists=@json.from_json(lists, path~), open~)
  } else if object.get("app") is Some(app) &&
    object.get("holds") is Some(permissions) {
    Held(
      app=@json.from_json(app, path~),
      permissions=@json.from_json(permissions, path~),
      open~,
    )
  } else if object.get("app") is Some(app) && object.get("plan") is Some(plan) {
    Planned(
      app=@json.from_json(app, path~),
      plan=@json.from_json(plan, path~),
      taking_back=TakingBack::read(object, path),
      open~,
    )
  } else if object.get("app") is Some(app) &&
    object.get("permissions") is Some(permissions) {
    Answer::changed(
      @json.from_json(app, path~),
      @json.from_json(permissions, path~),
      optional_from(object.get("admin"), path),
      TakingBack::read(object, path),
      open~,
    )
  } else if object.get("findings") is Some(findings) {
    Doctor(findings=@json.from_json(findings, path~))
  } else if object.get("error") is Some(String(error)) &&
    object.get("faults") is Some(faults) {
    Refused(error~, faults=@json.from_json(faults, path~))
  } else {
    raise path.error("no answer has these fields")
  }
}

///|
/// An optional field read back from `@help.nullable`: its value, or `None`
/// for `null` or no field at all. `json` is the object's field, as `get`
/// answers it.
pub fn[T : @json.FromJson] optional_from(
  json : Json?,
  path : @json.JsonPath,
) -> T? raise @json.JsonDecodeError {
  match json {
    None | Some(Null) => None
    Some(json) => Some(@json.from_json(json, path~))
  }
}

///|
/// Writes `undo`, and `irreversible` where something cannot be undone, in
/// the answer of a write that `changed` something.
fn TakingBack::write(
  self : TakingBack,
  fields : Map[String, Json],
  changed : Bool,
) -> Unit {
  guard changed else { return }
  fields["undo"] = if self.undo.length() == 0 {
    Json::null()
  } else {
    ToJson::to_json(self.undo)
  }
  if self.irreversible != "" {
    fields["irreversible"] = Json::string(self.irreversible)
  }
}

///|
fn TakingBack::read(
  object : Map[String, Json],
  path : @json.JsonPath,
) -> TakingBack raise @json.JsonDecodeError {
  let undo : FixedArray[String]? = optional_from(object.get("undo"), path)
  let irreversible : String? = optional_from(object.get("irreversible"), path)
  { undo: undo.unwrap_or([]), irreversible: irreversible.unwrap_or(""), }
}
