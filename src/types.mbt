///|
/// Shared value types for the kb agent core.
#derive(Eq, Show)
pub struct Message {
  role : String
  content : String
}

///|
pub fn system_message(content : String) -> Message {
  { role: "system", content, }
}

///|
pub fn user_message(content : String) -> Message {
  { role: "user", content, }
}

///|
/// One attached frame. `image_b64` is optional: text-only runs have none.
pub(all) struct Frame {
  width : Int32
  height : Int32
  t : Double
  seq : Int32
  mut image_b64 : String?
  mut mime : String
}

///|
pub fn Frame::new(
  width : Int32,
  height : Int32,
  t : Double,
  seq : Int32,
) -> Frame {
  { width, height, t, seq, image_b64: None, mime: "image/jpeg", }
}

///|
pub fn Frame::describe(self : Frame) -> String {
  "Screenshot: \{self.width}x\{self.height} px, captured at t=\{self.t}"
}

///|
pub(all) struct Command {
  verb : String
  mut raw : String
  index : Int32
  mut text : String
  // coordinates
  mut x : Int32
  mut y : Int32
  mut w : Int32
  mut h : Int32
  mut x1 : Int32
  mut y1 : Int32
  mut x2 : Int32
  mut y2 : Int32
  mut dx : Int32
  mut dy : Int32
  // click / hold
  mut button : String
  mut count : Int32
  mut key : String
  mut keys : Array[String]
  mut modifier : Bool
  // other
  mut ms : Int32
  mut id : Int32
  mut label : String
  mut op : String
}

///|
pub fn Command::new(verb : String, raw : String, index : Int32) -> Command {
  {
    verb,
    raw,
    index,
    text: "",
    x: 0,
    y: 0,
    w: 0,
    h: 0,
    x1: 0,
    y1: 0,
    x2: 0,
    y2: 0,
    dx: 0,
    dy: 0,
    button: "left",
    count: 1,
    key: "",
    keys: [],
    modifier: false,
    ms: 0,
    id: 0,
    label: "",
    op: "",
  }
}

///|
#derive(Eq, Show)
pub(all) struct Rejected {
  raw : String
  reason : String
  index : Int32
}

///|
pub(all) enum Parsed {
  Cmd(Command)
  Rej(Rejected)
}

///|
pub fn Parsed::raw(self : Parsed) -> String {
  match self {
    Cmd(c) => c.raw
    Rej(r) => r.raw
  }
}

///|
/// "allow" | "confirm" | "deny"
pub struct Verdict {
  action : String
  reason : String
  mut risk : Double?
  mut risk_ms : Double
  mut backend : String
  fast : Bool
}

///|
pub fn Verdict::new(action : String, reason : String) -> Verdict {
  { action, reason, risk: None, risk_ms: 0.0, backend: "", fast: false, }
}

///|
pub fn Verdict::allow(reason : String) -> Verdict {
  {
    action: "allow",
    reason,
    risk: None,
    risk_ms: 0.0,
    backend: "",
    fast: false,
  }
}

///|
pub fn Verdict::confirm(reason : String) -> Verdict {
  {
    action: "confirm",
    reason,
    risk: None,
    risk_ms: 0.0,
    backend: "",
    fast: false,
  }
}

///|
pub fn Verdict::deny(reason : String) -> Verdict {
  {
    action: "deny",
    reason,
    risk: None,
    risk_ms: 0.0,
    backend: "",
    fast: false,
  }
}
