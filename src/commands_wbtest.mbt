///|
test "parse click with options and function-call form" {
  guard parse_line("click(10, 20, right, x2)", 1280, 720, 0, false)
    is Some(Cmd(c)) else {
    fail("expected click")
  }
  assert_eq(c.verb, "click")
  assert_eq(c.x, 10)
  assert_eq(c.y, 20)
  assert_eq(c.button, "right")
  assert_eq(c.count, 2)
  assert_eq(c.raw, "click 10, 20, right, x2")
  guard parse_line("rightclick 5 6", 1280, 720, 0, false) is Some(Cmd(c2)) else {
    fail("expected right click")
  }
  assert_eq(c2.verb, "click")
  assert_eq(c2.button, "right")
}

///|
test "parser accepts bullets, numbering, backticks, smart quotes and aliases" {
  guard parse_line("- `click 1 2`", 1280, 720, 0, false) is Some(Cmd(c)) else {
    fail("expected command")
  }
  assert_eq(c.verb, "click")
  guard parse_line("1. doubleclick 3 4", 1280, 720, 0, false) is Some(Cmd(c2)) else {
    fail("expected double")
  }
  assert_eq(c2.verb, "double")
  guard parse_line("type “hello”", 1280, 720, 0, false) is Some(Cmd(c3)) else {
    fail("expected type")
  }
  assert_eq(c3.text, "hello")
  guard parse_line("move 10,20", 1280, 720, 0, false) is Some(Cmd(c4)) else {
    fail("expected move")
  }
  assert_eq(c4.x, 10)
  assert_eq(c4.y, 20)
}

///|
test "parser rejects out-of-bounds and malformed lines" {
  match parse_line("click 2000 10", 1280, 720, 0, false) {
    Some(Rej(r)) => assert_eq(r.reason, "point 2000,10 outside screenshot")
    _ => fail("expected rejection")
  }
  match parse_line("click 10", 1280, 720, 0, false) {
    Some(Rej(r)) => assert_eq(r.reason, "click needs X Y")
    _ => fail("expected rejection")
  }
  match parse_line("drag 1 2 3", 1280, 720, 0, false) {
    Some(Rej(r)) => assert_eq(r.reason, "drag needs X1 Y1 X2 Y2")
    _ => fail("expected rejection")
  }
  match parse_line("wait 99999", 1280, 720, 0, false) {
    Some(Rej(r)) => assert_eq(r.reason, "wait must be 0-10000 ms")
    _ => fail("expected rejection")
  }
  match parse_line("copy 1 1 4 4", 1280, 720, 0, false) {
    Some(Rej(r)) => assert_eq(r.reason, "copy needs W and H of at least 8")
    _ => fail("expected rejection")
  }
  match parse_line("type \"unterminated", 1280, 720, 0, false) {
    Some(Rej(r)) => assert_eq(r.reason, "unterminated quoted string")
    _ => fail("expected rejection")
  }
}

///|
test "prose is ignored (None) rather than rejected" {
  assert_true(
    parse_line("Move the mouse to the button", 1280, 720, 0, false).is_none(),
  )
  assert_true(parse_line("this is just prose", 1280, 720, 0, false).is_none())
  assert_true(parse_line("   ", 1280, 720, 0, false).is_none())
  assert_true(parse_line("# a comment", 1280, 720, 0, false).is_none())
}

///|
test "press, hold, release and task lines" {
  guard parse_line("press cmd+shift+t", 1280, 720, 0, false) is Some(Cmd(c)) else {
    fail("expected press")
  }
  assert_eq(c.verb, "press")
  assert_eq(c.keys, ["cmd", "shift", "t"])
  guard parse_line("hold mouse right", 1280, 720, 0, false) is Some(Cmd(c2)) else {
    fail("expected hold mouse")
  }
  assert_eq(c2.key, "mouse")
  assert_eq(c2.button, "right")
  assert_eq(c2.modifier, false)
  guard parse_line("hold shift", 1280, 720, 0, false) is Some(Cmd(c3)) else {
    fail("expected hold shift")
  }
  assert_eq(c3.modifier, true)
  guard parse_line("release all", 1280, 720, 0, false) is Some(Cmd(c4)) else {
    fail("expected release all")
  }
  assert_eq(c4.key, "all")
  guard parse_line("task add \"buy milk\"", 1280, 720, 0, false)
    is Some(Cmd(c5)) else {
    fail("expected task add")
  }
  assert_eq(c5.op, "add")
  assert_eq(c5.text, "buy milk")
  guard parse_line("task done 12", 1280, 720, 0, false) is Some(Cmd(c6)) else {
    fail("expected task done")
  }
  assert_eq(c6.op, "done")
  assert_eq(c6.id, 12)
}

///|
test "open validates links" {
  guard parse_line("open \"Safari\"", 1280, 720, 0, false) is Some(Cmd(c)) else {
    fail("expected open app")
  }
  assert_eq(c.text, "Safari")
  match parse_line("open \"javascript:alert(1)\"", 1280, 720, 0, false) {
    Some(Rej(r)) => assert_true(r.reason.has_prefix("open_scheme_refused"))
    _ => fail("expected scheme refusal")
  }
  match parse_line("open \"https://example.com/a b\"", 1280, 720, 0, false) {
    Some(Rej(r)) => assert_true(r.reason.has_prefix("open_invalid_url"))
    _ => fail("expected invalid url")
  }
}

///|
test "element lines are rejected without an element table" {
  match parse_line("press #3", 1280, 720, 0, false) {
    Some(Rej(r)) =>
      assert_eq(r.reason, "no element table this turn; use coordinates")
    _ => fail("expected element rejection")
  }
  match parse_line("type #2 \"hi\"", 1280, 720, 0, false) {
    Some(Rej(r)) =>
      assert_eq(r.reason, "no element table this turn; use coordinates")
    _ => fail("expected element rejection")
  }
}

///|
test "LineParser streams across chunk boundaries and fences" {
  guard LineParser::new(1000, 500, pixels_space) is Some(p) else {
    fail("expected parser")
  }
  let a = p.feed("cli")
  assert_eq(a.length(), 0)
  let b = p.feed("ck 10 20\nsay \"hi\"\n")
  assert_eq(b.length(), 2)
  let prose = p.feed("```text\nThis is prose, not a command.\n```\n")
  assert_eq(prose.length(), 0)
  assert_eq(p.prose.length(), 1)
  let rest = p.feed("done \"ok\"")
  assert_eq(rest.length(), 0)
  let flushed = p.flush()
  assert_eq(flushed.length(), 1)
  guard flushed[0] is Cmd(c) else { fail("expected cmd") }
  assert_eq(c.verb, "done")
  assert_eq(c.text, "ok")
}

///|
test "norm1000 grid conversion" {
  assert_eq(grid_to_px(0, 1000), 0)
  assert_eq(grid_to_px(999, 1000), 999)
  assert_eq(grid_to_px(1000, 1000), 999)
  assert_eq(grid_to_px(500, 1000), 500)
  assert_eq(grid_to_px(500, 500), 250)
  assert_eq(grid_len_to_px(0, 1000), 1)
  guard LineParser::new(1000, 500, norm1000_space) is Some(p) else {
    fail("expected parser")
  }
  let out = p.feed("click 500 500\n")
  assert_eq(out.length(), 1)
  guard out[0] is Cmd(c) else { fail("expected cmd") }
  assert_eq(c.x, 500)
  assert_eq(c.y, 250)
  assert_eq(c.raw, "click 500 250 left")
}

///|
test "StreamGuard drops repeats, orders chunks and detects divergence" {
  let g = StreamGuard::new()
  assert_eq(g.feed_plain("ab"), "ab")
  assert_eq(g.feed_plain("c"), "c")
  assert_eq(g.text, "abc")
  let d = StreamGuard::new()
  assert_eq(d.feed(Delta::new("hello ", 0, 0)), "hello ")
  assert_eq(d.feed(Delta::new("hello ", 0, 0)), "")
  assert_eq(d.repeats, 1)
  assert_eq(d.feed(Delta::new("world", 6, 0)), "world")
  assert_eq(d.feed(Delta::new("!!", 11, 0)), "!!")
  let r = StreamGuard::new()
  assert_eq(r.feed(Delta::new("cli", 0, 0)), "cli")
  assert_eq(r.feed(Delta::new("ck 1 2\n", 3, 0)), "ck 1 2\n")
  assert_eq(r.restarts, 0)
  assert_eq(r.feed(Delta::new("click ", 0, 1)), "")
  assert_eq(r.restarts, 1)
  assert_eq(r.feed(Delta::new("click 1 2\n", 0, 1)), "")
  assert_eq(r.feed(Delta::new("done \"x\"\n", 10, 1)), "done \"x\"\n")
  let bad = StreamGuard::new()
  assert_eq(bad.feed(Delta::new("click 1 2\n", 0, 0)), "click 1 2\n")
  assert_eq(bad.feed(Delta::new("done \"x\"\n", 0, 1)), "")
  match bad.diverged_reason() {
    Some(_) => ()
    None => fail("expected divergence")
  }
}

///|
test "StreamGuard orders out-of-order chunks" {
  let g = StreamGuard::new()
  assert_eq(g.feed(Delta::new("world", 6, 0)), "")
  assert_eq(g.reordered, 1)
  assert_eq(g.feed(Delta::new("hello ", 0, 0)), "hello world")
  assert_eq(g.missing(), 0)
}
