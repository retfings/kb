///|
fn print_usage() -> Unit {
  println(
    (
      #|kb (Klein Bottle) — a MoonBit port of the Freefall agent core.
      #|
      #|Usage:
      #|  kb run --text "..." [options]        run the planner loop (dry-run by default)
      #|  kb doctor [--ping]                   check DeepSeek key, config and provider lock
      #|  kb replay [run.jsonl|runs/]          print a recorded run with its timing table
      #|  kb instant "scroll down"             match and plan an instant command (no model)
      #|  kb parse 'click 10 20'               parse one command line
      #|  kb providers                        list enabled and disabled LLM providers
      #|  kb version                           print the version
      #|
      #|run options:
      #|  --provider deepseek:<model>|fake:demo|fake:<name>   (default deepseek:deepseek-flash)
      #|  --decider local                                     (only offline local is enabled)
      #|  --text TEXT             task text (required unless --text-file)
      #|  --text-file FILE        read task text from a UTF-8 file (used by the MoUI app)
      #|  --dry-run               plan and print OS events, inject nothing (default)
      #|  --max-turns N           turn limit (default 6)
      #|  --max-tokens N          planner max_tokens per turn (default 600)
      #|  --max-seconds S         wall-clock limit (default 120)
      #|  --runs-dir DIR          where JSONL timing logs are written (default runs)
      #|  --viewport WxH          virtual screenshot size (default 1280x720)
      #|  --image FILE            attach a JPEG/PNG as the screen frame
      #|  --platform PLATFORM     windows|macos|linux
      #|  --coordinate-space S    auto|pixels|norm1000
      #|  --quiet                 hide mapped OS events
      #|  --no-confirm            allow risky commands without asking (still refuses denies)
      #|
      #|Provider lock: only DeepSeek (DEEPSEEK_API_KEY) and the offline fake provider
      #|are enabled. OpenAI, Anthropic, Gemini, OpenRouter and every other LLM API
      #|are disabled to prevent unexpected charges.
    ),
  )
}

///|
fn flag_parts(a : String) -> (String, String?) {
  if a.has_prefix("--") {
    match a.find("=") {
      Some(i) => (a.substring(start=0, end=i), Some(a.substring(start=i + 1)))
      None => (a, None)
    }
  } else {
    (a, None)
  }
}

///|
fn take_value(
  flag : String,
  eq : String?,
  args : Array[String],
  i : Int32,
) -> (String, Int32) {
  match eq {
    Some(v) => (v, i + 1)
    None =>
      if i + 1 < args.length() {
        (args[i + 1], i + 2)
      } else {
        println("error: " + flag + " needs a value")
        @env.exit(2)
      }
  }
}

///|
fn parse_int_arg(flag : String, s : String) -> Int32 {
  @string.parse_int(s) catch {
    _ => {
      println("error: " + flag + " expects an integer, got '" + s + "'")
      @env.exit(2)
    }
  }
}

///|
fn parse_double_arg(flag : String, s : String) -> Double {
  @string.parse_double(s) catch {
    _ => {
      println("error: " + flag + " expects a number, got '" + s + "'")
      @env.exit(2)
    }
  }
}

///|
fn parse_viewport(s : String, cfg : @kb.Config) -> Unit {
  let low = s.to_lower()
  match low.find("x") {
    Some(i) => {
      cfg.viewport_w = parse_int_arg("--viewport", s.substring(start=0, end=i))
      cfg.viewport_h = parse_int_arg("--viewport", s.substring(start=i + 1))
      if cfg.viewport_w <= 0 || cfg.viewport_h <= 0 {
        println("error: --viewport needs positive WxH")
        @env.exit(2)
      }
    }
    None => {
      println("error: --viewport expects WxH, e.g. 1280x720")
      @env.exit(2)
    }
  }
}

///|
fn args_without_program() -> Array[String] {
  let all = @env.args()
  let out : Array[String] = []
  if all.length() > 1 {
    for i in 1..<all.length() {
      out.push(all[i])
    }
  }
  out
}

///|
fn print_providers() -> Unit {
  println("kb provider lock")
  println("  enabled:")
  println(
    "    deepseek:<model>   DeepSeek Chat Completions (needs DEEPSEEK_API_KEY)",
  )
  println(
    "    fake:demo          offline scripted dry run (no key, no network)",
  )
  println("    fake:<name>        offline scripted provider")
  println("  disabled (to prevent unexpected LLM charges):")
  println("    " + @kb.disabled_vendors_note)
  println("")
  for line in @kb.realtime_catalog_lines() {
    println(line)
  }
}

///|
fn join_words(words : Array[String]) -> String {
  let sb = StringBuilder()
  for j in 0..<words.length() {
    if j > 0 {
      sb.write_char(' ')
    }
    sb.write_string(words[j])
  }
  sb.to_string()
}
