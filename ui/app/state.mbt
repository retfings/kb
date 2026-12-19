///|
/// Skydive-style logo states. `SearchError` is the "Can't find Search" state.
#derive(Eq)
pub(all) enum KbState {
  Idle
  Listening
  Thinking
  Working
  Paused
  SearchError
  Done
}

///|
fn all_states() -> Array[KbState] {
  [Idle, Listening, Thinking, Working, Paused, SearchError, Done]
}

///|
fn state_key(state : KbState) -> String {
  match state {
    Idle => "idle"
    Listening => "listening"
    Thinking => "thinking"
    Working => "working"
    Paused => "paused"
    SearchError => "error"
    Done => "done"
  }
}

///|
fn state_from_key(key : String) -> KbState? {
  match key {
    "idle" => Some(Idle)
    "listening" => Some(Listening)
    "thinking" => Some(Thinking)
    "working" => Some(Working)
    "paused" => Some(Paused)
    "error" => Some(SearchError)
    "done" => Some(Done)
    _ => None
  }
}

///|
fn state_label(state : KbState) -> String {
  match state {
    Idle => "Idle"
    Listening => "Listening"
    Thinking => "Thinking"
    Working => "Working"
    Paused => "Paused"
    SearchError => "Can't find Search"
    Done => "Done"
  }
}

///|
fn state_desc(state : KbState) -> String {
  match state {
    Idle => "Follows your cursor"
    Listening => "Rings follow your voice"
    Thinking => "A light shimmer"
    Working => "Flies, leaves a trail"
    Paused => "Amber and still"
    SearchError => "One shake, plain words"
    Done => "Landed, verified"
  }
}

///|
fn state_base_color(state : KbState) -> @core.Color {
  match state {
    Paused => @core.Color::rgba(r=0.96, g=0.71, b=0.24)
    SearchError => @core.Color::rgba(r=0.94, g=0.29, b=0.47)
    _ => @core.Color::rgba(r=1.0, g=0.415, b=0.27)
  }
}

///|
fn state_tone(state : KbState) -> @views.BadgeTone {
  match state {
    Done => @views.BadgeTone::Success
    SearchError => @views.BadgeTone::Danger
    Paused => @views.BadgeTone::Warning
    Idle => @views.BadgeTone::Neutral
    _ => @views.BadgeTone::Accent
  }
}
