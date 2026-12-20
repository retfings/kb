///|
/// Instant commands: a small grammar matched before any model call.
/// Ported from freefall/instant.py (English phrases and common shortcuts).
let repeat_window_s : Double = 15.0

///|
let notch_px : Int32 = 120

///|
let default_notches : Int32 = 3

///|
let max_notches : Int32 = 30

///|
let max_instant_open_chars : Int32 = 60

///|
let page_fraction : Double = 0.85

///|
let max_pages : Int32 = 10

///|
pub struct Intent {
  kind : String
  mut text : String
  mut keys : Array[String]
  mut dx : Int32
  mut dy : Int32
  mut button : String
  mut count : Int32
  mut scale : Double
  mut pages : Double
}

///|
fn intent(kind : String) -> Intent {
  {
    kind,
    text: "",
    keys: [],
    dx: 0,
    dy: 0,
    button: "left",
    count: 1,
    scale: 1.0,
    pages: 0.0,
  }
}

///|
pub struct LastScroll {
  t : Double
  dx : Int32
  dy : Int32
}
