///|
/// Line-command grammar, incremental parser and validation.
/// Ported from freefall/commands.py (text/pointer commands; no accessibility
/// element table and no drawing verbs in this build).
let max_type_chars : Int32 = 2000

///|
let max_point_chars : Int32 = 200

///|
let max_open_chars : Int32 = 200

///|
let max_label_chars : Int32 = 120

///|
let max_wait_ms : Int32 = 10000

///|
let min_copy_px : Int32 = 8

///|
let max_element_id : Int32 = 100000

///|
pub let grid_size : Int32 = 1000

///|
pub let pixels_space : String = "pixels"

///|
pub let norm1000_space : String = "norm1000"

///|
let verb_set : Array[String] = [
  "move", "click", "double", "drag", "scroll", "type", "press", "hold", "release",
  "wait", "inspect", "say", "done", "task", "note", "point", "focus", "open", "copy",
]

///|
pub fn is_known_verb(verb : String) -> Bool {
  verb_set.contains(verb)
}

///|
fn alias_verb(v : String) -> String {
  match v {
    "doubleclick" | "double_click" | "dblclick" => "double"
    "rightclick" | "right_click" => "click"
    "mouse_move" | "hover" => "move"
    "key" | "hotkey" | "keypress" => "press"
    "sleep" => "wait"
    "finish" => "done"
    "write" => "type"
    other => other
  }
}
