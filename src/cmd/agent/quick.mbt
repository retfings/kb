///|
fn quote_url(url : String) -> String {
  @kb.quote_text(url)
}

///|
fn looks_like_url(s : String) -> Bool {
  let low = s.to_lower()
  if low.has_prefix("http://") || low.has_prefix("https://") {
    return true
  }
  !s.contains(" ") && s.contains(".") && !s.contains("\n")
}

///|
fn scroll_step(text : String) -> Int32 {
  let mut n = 1
  for c in text.to_array() {
    if c >= '1' && c <= '9' {
      n = c.to_int() - '1'.to_int() + 1
    } else if c == '两' || c == '二' {
      n = 2
    } else if c == '三' {
      n = 3
    }
  }
  n
}

///|
enum Quick {
  Greeting
  ScreenQuestion
  Lines(Array[String])
  QuickError(String)
  Planner
}

///|
fn kv_get(raw : String, key : String) -> String {
  for line in raw.split("\n").to_array() {
    let l = line.to_owned()
    match l.find("=") {
      Some(i) => {
        let k = clean(l.substring(start=0, end=i))
        if k == key {
          return clean(l.substring(start=i + 1))
        }
      }
      None => ()
    }
  }
  ""
}

///|
fn kv_int(raw : String, key : String, fallback : Int32) -> Int32 {
  let v = kv_get(raw, key)
  if v.is_empty() {
    fallback
  } else {
    @string.parse_int(v) catch {
      _ => fallback
    }
  }
}

///|
fn build_screen_reply(raw : String) -> String {
  if clean(raw).is_empty() {
    return "当前无法读取屏幕/前台窗口信息（本地屏幕信息查询目前仅支持 Windows）。"
  }
  let title = kv_get(raw, "title")
  let process = kv_get(raw, "process")
  let idx = kv_int(raw, "monitor_index", 1)
  let count = kv_int(raw, "monitor_count", 1)
  let width = kv_int(raw, "monitor_width", 0)
  let height = kv_int(raw, "monitor_height", 0)
  let primary = kv_int(raw, "monitor_primary", 1) == 1
  let cursor_idx = kv_int(raw, "cursor_monitor", idx)
  let monitor_label = if count > 1 {
    "第 " + idx.to_string() + "/" + count.to_string() + " 个显示器"
  } else {
    "显示器（共 1 个）"
  }
  let role = if primary { "主显示器" } else { "扩展显示器" }
  let size_text = if width > 0 && height > 0 {
    width.to_string() + "×" + height.to_string()
  } else {
    "尺寸未知"
  }
  let window_title = if title.is_empty() {
    "（无标题窗口）"
  } else {
    title
  }
  let app_name = if process.is_empty() { "未知应用" } else { process }
  let mut reply = "你现在在" +
    monitor_label +
    "上（" +
    size_text +
    "，" +
    role +
    "），前台窗口是「" +
    window_title +
    "」（应用：" +
    app_name +
    "）。"
  if cursor_idx != idx && cursor_idx > 0 {
    reply = reply +
      " 鼠标当前在第 " +
      cursor_idx.to_string() +
      " 个显示器上。"
  }
  reply
}

///|
fn quick_plan(agent : Agent, raw : String) -> Quick {
  let t = clean(raw)
  if t.is_empty() {
    return QuickError("empty request")
  }
  let low = t.to_lower()
  let trimmed = low
    .replace_all(old="。", new="")
    .replace_all(old="！", new="")
    .replace_all(old="？", new="")
    .replace_all(old="!", new="")
    .replace_all(old=".", new="")
  let compact = trimmed
    .replace_all(old=" ", new="")
    .replace_all(old="\t", new="")
    .replace_all(old=",", new="")
    .replace_all(old="，", new="")
  let has_screen_word = compact.contains("屏幕") ||
    compact.contains("显示器") ||
    compact.contains("窗口") ||
    compact.contains("应用") ||
    compact.contains("界面")
  let is_screen_q = compact.contains("哪个屏幕") ||
    compact.contains("哪个显示器") ||
    compact.contains("什么屏幕") ||
    compact.contains("哪个窗口") ||
    compact.contains("什么窗口") ||
    compact.contains("当前窗口") ||
    compact.contains("什么应用") ||
    compact.contains("哪个应用") ||
    compact.contains("什么界面") ||
    compact.contains("哪个界面") ||
    compact.contains("屏幕上面") ||
    compact.contains("在屏幕上") ||
    (
      has_screen_word &&
      (
        compact.contains("我在") ||
        compact.contains("我现在") ||
        compact.contains("当前") ||
        compact.contains("哪个") ||
        compact.contains("什么") ||
        compact.contains("哪根") ||
        compact.contains("在哪") ||
        compact.contains("哪里") ||
        compact.contains("哪儿") ||
        compact.contains("上面")
      )
    )
  if is_screen_q {
    let info = @utf8.decode_lossy(screen_info_ffi()[:])
    if !clean(info).is_empty() {
      return ScreenQuestion
    }
  }
  if trimmed == "你好" ||
    trimmed == "您好" ||
    trimmed == "hello" ||
    trimmed == "hi" ||
    trimmed == "嗨" ||
    (trimmed.has_suffix("你好") && trimmed.length() <= 12) ||
    (trimmed.has_prefix("你好") && trimmed.length() <= 8) {
    return Greeting
  }
  let frame = make_frame(agent)
  let w = frame.width
  let h = frame.height
  // English instant commands (scroll down 2, open github.com/..., type ...).
  match @kb.instant_match(t, None, 0.0, agent.platform, "") {
    Some(intent) =>
      match @kb.instant_plan(intent, w, h, None) {
        Ok(lines) => return Lines(lines)
        Err(e) => return QuickError(e)
      }
    None => ()
  }
  // Raw command lines typed directly (useful for tests and power users).
  let first_word = match low.find(" ") {
    Some(i) => low.substring(start=0, end=i)
    None => low
  }
  let verb_words = [
    "scroll", "click", "double", "move", "drag", "type", "press", "hold", "release",
    "wait", "say", "note", "done", "task", "open",
  ]
  if verb_words.contains(first_word) {
    let lines : Array[String] = []
    for part in t.split("\n").to_array() {
      let l = clean(part.to_owned())
      if !l.is_empty() {
        lines.push(l)
      }
    }
    return Lines(lines)
  }
  // Chinese quick commands.
  if t.contains("向上滚动") ||
    t.contains("往上滚") ||
    t.contains("上滑") ||
    trimmed == "scroll up" {
    let dy = -(h.to_double() * 0.65).round().to_int() * scroll_step(t)
    return Lines(["scroll \{w / 2} \{h / 2} 0 \{dy}"])
  }
  if t.contains("向下滚动") ||
    t.contains("往下滚") ||
    t.contains("下滑") ||
    trimmed == "scroll down" {
    let dy = (h.to_double() * 0.65).round().to_int() * scroll_step(t)
    return Lines(["scroll \{w / 2} \{h / 2} 0 \{dy}"])
  }
  if t.contains("静音") && !t.contains("取消静音") {
    return Lines(["press mute"])
  }
  if t.contains("取消静音") ||
    t.contains("音量增大") ||
    t.contains("大点声") {
    return Lines(["press volumeup"])
  }
  if t.contains("音量减小") || t.contains("小点声") {
    return Lines(["press volumedown"])
  }
  for prefix in ["输入", "打字", "键入"] {
    if clean(t).has_prefix(prefix) {
      let rest = clean(t.substring(start=prefix.length()))
      if rest.is_empty() {
        return QuickError("要输入什么？")
      }
      return Lines(["type " + @kb.quote_text(rest)])
    }
  }
  let type_prefixes = ["type ", "write "]
  for prefix in type_prefixes {
    if low.has_prefix(prefix) {
      let rest = clean(t.substring(start=prefix.length()))
      if rest.is_empty() {
        return QuickError("nothing to type")
      }
      return Lines(["type " + @kb.quote_text(rest)])
    }
  }
  let open_prefixes = ["打开 ", "打开"]
  for prefix in open_prefixes {
    if t.has_prefix(prefix) {
      let rest = clean(t.substring(start=prefix.length()))
      if looks_like_url(rest) {
        return Lines(["open " + quote_url(rest)])
      }
    }
  }
  if low.has_prefix("open ") {
    let rest = clean(t.substring(start=5))
    if looks_like_url(rest) {
      return Lines(["open " + quote_url(rest)])
    }
  }
  // Keyboard shortcuts / keys.
  let key_map : Array[(Array[String], String)] = [
    (
      ["按回车", "回车", "回车键", "press enter", "press return"],
      "press return",
    ),
    (["按退格", "退格", "press backspace"], "press backspace"),
    (["按删除", "删除", "删除它", "press delete"], "press delete"),
    (["按tab", "切换焦点", "press tab"], "press tab"),
    (["按esc", "取消操作", "press escape"], "press escape"),
    (["全屏", "切换全屏", "press f11"], "press f11"),
    (["复制", "复制选中", "press copy", "copy"], "press ctrl+c"),
    (["粘贴", "press paste", "paste"], "press ctrl+v"),
    (["撤销", "undo"], "press ctrl+z"),
    (["保存", "save"], "press ctrl+s"),
    (["新标签页", "新建标签页", "new tab"], "press ctrl+t"),
    (["关闭标签页", "关闭当前标签页", "close tab"], "press ctrl+w"),
    (
      [
        "关闭窗口", "关闭当前窗口", "关掉这个窗口", "close window",
      ],
      "press alt+f4",
    ),
    (["切换窗口", "alt tab"], "press alt+tab"),
    (["显示桌面", "show desktop"], "press win+d"),
    (["开始菜单", "打开开始菜单"], "press win"),
  ]
  for entry in key_map {
    for phrase in entry.0 {
      if low == phrase || (low.contains(phrase) && phrase.length() > 4) {
        return Lines([entry.1])
      }
    }
  }
  Planner
}
