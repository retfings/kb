///|
/// A text delta that says where it belongs: offset in the reply text for this
/// attempt. Plain transport chunks don't use it; tests and reconnecting
/// providers can.
pub struct Delta {
  text : String
  offset : Int32
  attempt : Int32
}

///|
pub fn Delta::new(text : String, offset : Int32, attempt : Int32) -> Delta {
  { text, offset, attempt, }
}

///|
/// Run each streamed line once (ported from freefall/brain/stream_guard.py).
pub struct StreamGuard {
  mut text : String
  mut attempt : Int32
  mut got : String
  pending : Map[Int32, String]
  mut repeats : Int32
  mut reordered : Int32
  mut restarts : Int32
  mut diverged : String?
}

///|
pub let max_pending_chunks : Int32 = 256

///|
pub fn StreamGuard::new() -> StreamGuard {
  {
    text: "",
    attempt: 0,
    got: "",
    pending: Map::new(),
    repeats: 0,
    reordered: 0,
    restarts: 0,
    diverged: None,
  }
}

///|
pub fn StreamGuard::missing(self : StreamGuard) -> Int32 {
  self.pending.length()
}

///|
/// Plain string chunks carry no position and pass through unchanged.
pub fn StreamGuard::feed_plain(self : StreamGuard, chunk : String) -> String {
  if self.diverged is Some(_) {
    return ""
  }
  self.got = self.got + chunk
  self.emit()
}

///|
pub fn StreamGuard::feed(self : StreamGuard, chunk : Delta) -> String {
  match self.diverged {
    Some(_) => return ""
    None => ()
  }
  if chunk.attempt < self.attempt {
    self.repeats += 1
    return ""
  }
  if chunk.attempt > self.attempt {
    self.attempt = chunk.attempt
    self.restarts += 1
    self.got = ""
    self.pending.clear()
  }
  let o = chunk.offset
  let s = chunk.text
  if o < 0 {
    return self.stop("a chunk with a negative offset")
  }
  let end = o + s.length()
  let have = self.got.length()
  if end <= have {
    if self.got.substring(start=o, end~) != s {
      return self.stop("the same part of the reply arrived with different text")
    }
    self.repeats += 1
    return ""
  }
  if o > have {
    match self.pending.get(o) {
      Some(existing) =>
        if existing != s {
          return self.stop(
            "the same part of the reply arrived with different text",
          )
        } else {
          self.repeats += 1
          return ""
        }
      None => ()
    }
    if self.pending.length() >= max_pending_chunks {
      return self.stop("too many chunks out of order")
    }
    self.pending[o] = s
    self.reordered += 1
    return ""
  }
  if self.got.substring(start=o) != s.substring(start=0, end=have - o) {
    return self.stop("the same part of the reply arrived with different text")
  }
  self.got = self.got + s.substring(start=have - o)
  self.drain()
  self.emit()
}

///|
fn StreamGuard::drain(self : StreamGuard) -> Unit {
  while self.pending.length() > 0 {
    let have = self.got.length()
    // Find the smallest pending offset <= have.
    let mut ready : Int32? = None
    for k in self.pending.keys() {
      if k <= have {
        match ready {
          None => ready = Some(k)
          Some(cur) => if k < cur { ready = Some(k) }
        }
      }
    }
    let o = match ready {
      Some(v) => v
      None => return
    }
    let s = match self.pending.get(o) {
      Some(v) => v
      None => ""
    }
    self.pending.remove(o)
    if o + s.length() <= self.got.length() {
      if self.got.substring(start=o, end=o + s.length()) != s {
        let _ = self.stop(
          "the same part of the reply arrived with different text",
        )
        return
      }
      continue
    }
    if self.got.substring(start=o) !=
      s.substring(start=0, end=self.got.length() - o) {
      let _ = self.stop(
        "the same part of the reply arrived with different text",
      )
      return
    }
    self.got = self.got + s.substring(start=self.got.length() - o)
  }
}

///|
fn StreamGuard::emit(self : StreamGuard) -> String {
  match self.diverged {
    Some(_) => return ""
    None => ()
  }
  let n = self.text.length()
  if self.got.length() <= n {
    if self.text.substring(start=0, end=self.got.length()) != self.got {
      return self.stop("the model started its reply over with different lines")
    }
    return ""
  }
  if self.got.substring(start=0, end=n) != self.text {
    return self.stop("the model started its reply over with different lines")
  }
  let new = self.got.substring(start=n)
  self.text = self.got
  new
}

///|
fn StreamGuard::stop(self : StreamGuard, why : String) -> String {
  self.diverged = Some(why)
  self.pending.clear()
  ""
}

///|
pub fn StreamGuard::diverged_reason(self : StreamGuard) -> String? {
  self.diverged
}
