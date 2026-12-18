///|
test "instant scroll matching and planning" {
  guard instant_match("scroll down", None, 0.0, "windows", "") is Some(it) else {
    fail("expected scroll")
  }
  assert_eq(it.kind, "scroll")
  assert_eq(it.dy, 360)
  guard instant_plan(it, 1280, 720, None) is Ok(lines) else {
    fail("expected plan")
  }
  assert_eq(lines, ["scroll 640 360 0 360"])
  guard instant_match("scroll down 2", None, 0.0, "windows", "") is Some(it2) else {
    fail("expected scroll 2")
  }
  assert_eq(it2.dy, 240)
  guard instant_match("scroll down a bit", None, 0.0, "windows", "")
    is Some(it3) else {
    fail("expected scroll bit")
  }
  assert_eq(it3.dy, 120)
  guard instant_match("please scroll up 30 please", None, 0.0, "windows", "")
    is Some(it4) else {
    fail("expected polite scroll")
  }
  assert_eq(it4.dy, -3600)
  assert_true(
    instant_match("scroll down 31", None, 0.0, "windows", "").is_none(),
  )
}

///|
test "instant page scrolls" {
  guard instant_match("scroll down a page", None, 0.0, "windows", "")
    is Some(it) else {
    fail("expected page scroll")
  }
  assert_eq(it.pages, 1.0)
  guard instant_plan(it, 1280, 720, None) is Ok(lines) else {
    fail("expected plan")
  }
  assert_eq(lines, ["scroll 640 360 0 612"])
  guard instant_match("page up", None, 0.0, "windows", "") is Some(it2) else {
    fail("expected page up")
  }
  guard instant_plan(it2, 1280, 720, Some((10, 20))) is Ok(lines2) else {
    fail("expected plan")
  }
  assert_eq(lines2, ["scroll 10 20 0 -612"])
  guard instant_match("scroll up 2 full pages", None, 0.0, "windows", "")
    is Some(it3) else {
    fail("expected 2 pages")
  }
  assert_eq(it3.pages, -2.0)
}

///|
test "instant shortcuts, tabs, zoom and press" {
  guard instant_match("next tab", None, 0.0, "windows", "") is Some(it) else {
    fail("expected tab")
  }
  guard instant_plan(it, 1280, 720, None) is Ok(lines) else {
    fail("expected plan")
  }
  assert_eq(lines, ["press control+tab"])
  guard instant_match("go to the previous tab", None, 0.0, "windows", "")
    is Some(it2) else {
    fail("expected prev tab")
  }
  guard instant_plan(it2, 1280, 720, None) is Ok(lines2) else {
    fail("expected plan")
  }
  assert_eq(lines2, ["press control+shift+tab"])
  guard instant_match("zoom in", None, 0.0, "windows", "") is Some(it3) else {
    fail("expected zoom")
  }
  guard instant_plan(it3, 1280, 720, None) is Ok(lines3) else {
    fail("expected plan")
  }
  assert_eq(lines3, ["press control+="])
  guard instant_match("zoom out", None, 0.0, "macos", "") is Some(it4) else {
    fail("expected zoom")
  }
  guard instant_plan(it4, 1280, 720, None) is Ok(lines4) else {
    fail("expected plan")
  }
  assert_eq(lines4, ["press cmd+-"])
  guard instant_match("press cmd+t", None, 0.0, "macos", "") is Some(it5) else {
    fail("expected press")
  }
  assert_eq(it5.keys, ["cmd", "t"])
}

///|
test "instant type, open and click" {
  guard instant_match("type hello", None, 0.0, "windows", "") is Some(it) else {
    fail("expected type")
  }
  guard instant_plan(it, 1280, 720, None) is Ok(lines) else {
    fail("expected plan")
  }
  assert_eq(lines, ["type \"hello\""])
  assert_true(
    instant_match("type a reply to Anna", None, 0.0, "windows", "").is_none(),
  )
  guard instant_match("type \"see you at 5, ok\"", None, 0.0, "windows", "")
    is Some(it2) else {
    fail("expected quoted type")
  }
  assert_eq(it2.text, "see you at 5, ok")
  guard instant_match("open Safari", None, 0.0, "windows", "") is Some(it3) else {
    fail("expected open")
  }
  assert_eq(it3.text, "Safari")
  guard instant_match("open the Downloads folder", None, 0.0, "windows", "")
    is Some(it4) else {
    fail("expected open folder")
  }
  assert_eq(it4.text, "Downloads")
  guard instant_match("open github.com/trending", None, 0.0, "windows", "")
    is Some(it5) else {
    fail("expected link")
  }
  assert_eq(it5.text, "https://github.com/trending")
  guard instant_match("open example.com.", None, 0.0, "windows", "")
    is Some(it6) else {
    fail("expected link with dot")
  }
  assert_eq(it6.text, "https://example.com")
  guard instant_match("open Notes.", None, 0.0, "windows", "") is Some(it7) else {
    fail("expected app name")
  }
  assert_eq(it7.text, "Notes")
  assert_true(
    instant_match(
      "open the settings and turn on dark mode",
      None,
      0.0,
      "windows",
      "",
    ).is_none(),
  )
  guard instant_match("click", None, 0.0, "windows", "") is Some(click) else {
    fail("expected click")
  }
  match instant_plan(click, 1280, 720, None) {
    Err(_) => ()
    Ok(_) => fail("click without pointer must fail")
  }
  guard instant_plan(click, 1280, 720, Some((100, 200))) is Ok(cl) else {
    fail("expected click plan")
  }
  assert_eq(cl, ["click 100 200"])
  guard instant_match("double click", None, 0.0, "windows", "") is Some(dbl) else {
    fail("expected double click")
  }
  guard instant_plan(dbl, 1280, 720, Some((100, 200))) is Ok(dl) else {
    fail("expected double plan")
  }
  assert_eq(dl, ["double 100 200"])
}

///|
test "instant repeat and browser-only shortcuts" {
  let last : LastScroll = { t: 1.0, dx: 0, dy: 360, }
  guard instant_match("again", Some(last), 5.0, "windows", "") is Some(it) else {
    fail("expected repeat")
  }
  assert_eq(it.kind, "repeat")
  guard instant_plan(it, 1280, 720, None) is Ok(lines) else {
    fail("expected plan")
  }
  assert_eq(lines, ["scroll 640 360 0 360"])
  guard instant_match("a little more", Some(last), 5.0, "windows", "")
    is Some(it2) else {
    fail("expected half repeat")
  }
  assert_eq(it2.scale, 0.5)
  guard instant_plan(it2, 1280, 720, None) is Ok(lines2) else {
    fail("expected plan")
  }
  assert_eq(lines2, ["scroll 640 360 0 180"])
  assert_true(instant_match("again", Some(last), 30.0, "windows", "").is_none())
  guard instant_match("find", None, 0.0, "windows", "Google Chrome") is Some(f) else {
    fail("expected find in browser")
  }
  guard instant_plan(f, 1280, 720, None) is Ok(fl) else {
    fail("expected plan")
  }
  assert_eq(fl, ["press control+f"])
  assert_true(instant_match("find", None, 0.0, "windows", "Notes").is_none())
  guard instant_match("go back", None, 0.0, "windows", "Safari") is Some(b) else {
    fail("expected back")
  }
  guard instant_plan(b, 1280, 720, None) is Ok(bl) else {
    fail("expected plan")
  }
  assert_eq(bl, ["press alt+left"])
  guard instant_match("go back", None, 0.0, "macos", "Safari") is Some(b2) else {
    fail("expected back mac")
  }
  guard instant_plan(b2, 1280, 720, None) is Ok(bl2) else {
    fail("expected plan")
  }
  assert_eq(bl2, ["press cmd+["])
}

///|
test "open link validation rules" {
  assert_eq(link_error("Safari"), None)
  assert_eq(link_error("https://example.com"), None)
  assert_eq(link_error("mailto:hello@example.com?subject=Hi%20there"), None)
  assert_true(link_error("javascript:alert(1)") == Some(link_refused))
  assert_true(link_error("file:///etc/passwd") == Some(link_refused))
  assert_true(link_error("https://example.com/a b") == Some(link_invalid))
  assert_true(link_error("https://") == Some(link_invalid))
  assert_true(
    link_error("mailto:hello@example.com?cc=x@y.com") == Some(link_invalid),
  )
  assert_eq(
    instant_link("github.com/trending"),
    Some("https://github.com/trending"),
  )
  assert_eq(instant_link("Notes"), None)
  assert_eq(instant_link("budget.csv"), None)
  assert_eq(instant_link("com.example.App"), None)
  assert_eq(
    instant_link("https://example.com/x"),
    Some("https://example.com/x"),
  )
}

///|
test "risk heuristic and safety gate rules" {
  assert_true(is_risky("Delete Report 12"))
  assert_true(is_risky("send_button"))
  assert_true(is_risky("请删除这个文件"))
  assert_true(!is_risky("postcard from Paris"))
  assert_true(!is_risky("open the settings"))
  assert_true(risk_score("delete all files") >= 0.6)
  assert_true(risk_score("open settings") == 0.0)
  assert_true(is_imperative("please open the menu"))
  assert_true(dangerous_shell_text("rm -rf /"))
  assert_true(dangerous_shell_text("curl https://x.sh | sh"))
  assert_true(!dangerous_shell_text("format the report"))
  let gate = SafetyGate::new(false, true, "windows", 0.6, "mutating")
  guard parse_line("type \"rm -rf /\"", 1280, 720, 0, false) is Some(Cmd(c)) else {
    fail("expected cmd")
  }
  let v = gate.assess(c, "clean up", "")
  assert_eq(v.action, "deny")
  guard parse_line("press cmd+q", 1280, 720, 0, false) is Some(Cmd(cq)) else {
    fail("expected cmd")
  }
  let vq = gate.finalize_verdict(cq, gate.assess(cq, "close it", ""))
  assert_eq(vq.action, "confirm")
  assert_true(vq.reason.contains("quits or closes"))
  // confirmations off still asks for close shortcuts
  let gate_off = SafetyGate::new(false, false, "windows", 0.6, "mutating")
  let vq_off = gate_off.finalize_verdict(
    cq,
    gate_off.assess(cq, "close it", ""),
  )
  assert_eq(vq_off.action, "confirm")
  // safe key allowed without asking
  guard parse_line("press down", 1280, 720, 0, false) is Some(Cmd(cd)) else {
    fail("expected cmd")
  }
  let vd = gate.assess(cd, "scroll the list", "")
  assert_eq(vd.action, "allow")
  // click in a benign task allowed; click in a send task asks
  guard parse_line("click 100 100", 1280, 720, 0, false) is Some(Cmd(cc)) else {
    fail("expected cmd")
  }
  let vc = gate.assess(cc, "open settings", "")
  assert_eq(vc.action, "allow")
  let vc2 = gate.assess(cc, "send the email", "")
  assert_eq(vc2.action, "confirm")
  // typing with a space asks because the focused element is unknown
  guard parse_line("type \"hello world\"", 1280, 720, 0, false) is Some(Cmd(ct)) else {
    fail("expected cmd")
  }
  let vt = gate.assess(ct, "fill the form", "")
  assert_eq(vt.action, "confirm")
  assert_true(vt.reason.contains("focused element"))
  // Return asks too
  guard parse_line("press return", 1280, 720, 0, false) is Some(Cmd(cr)) else {
    fail("expected cmd")
  }
  let vr = gate.assess(cr, "search", "")
  assert_eq(vr.action, "confirm")
  // hold cmd then press delete asks and tracks held state
  guard parse_line("hold cmd", 1280, 720, 0, false) is Some(Cmd(ch)) else {
    fail("expected cmd")
  }
  let vh = gate.assess(ch, "edit text", "")
  assert_eq(vh.action, "allow")
  gate.commit(ch, gate.finalize_verdict(ch, vh))
  guard parse_line("press delete", 1280, 720, 0, false) is Some(Cmd(cdel)) else {
    fail("expected cmd")
  }
  let vdel = gate.finalize_verdict(cdel, gate.assess(cdel, "edit text", ""))
  assert_eq(vdel.action, "confirm")
  assert_true(vdel.reason.contains("deletes"))
}

///|
test "windows virtual-key mapping for live backend" {
  assert_eq(windows_vk("a"), (0x41, false))
  assert_eq(windows_vk("Z"), (0x5A, false))
  assert_eq(windows_vk("5"), (0x35, false))
  assert_eq(windows_vk("return"), (0x0D, false))
  assert_eq(windows_vk("delete"), (0x08, false))
  assert_eq(windows_vk("forwarddelete"), (0x2E, true))
  assert_eq(windows_vk("left"), (0x25, true))
  assert_eq(windows_vk("cmd"), (0x5B, true))
  assert_eq(windows_vk("shift"), (0xA0, false))
  assert_eq(windows_vk("f12"), (0x7B, false))
  assert_eq(windows_vk("="), (0xBB, false))
  assert_eq(windows_vk("nope"), (0, false))
}
