///|
async fn main {
  let argv = args_without_program()
  if argv.length() == 0 {
    print_usage()
    return
  }
  let cmd = argv[0]
  if cmd == "--version" || cmd == "version" {
    println("kb " + @kb.version())
    return
  }
  if cmd == "--help" || cmd == "-h" || cmd == "help" {
    print_usage()
    return
  }
  let rest : Array[String] = []
  if argv.length() > 1 {
    for i in 1..<argv.length() {
      rest.push(argv[i])
    }
  }
  if cmd == "providers" {
    print_providers()
  } else if cmd == "doctor" {
    cmd_doctor(rest)
  } else if cmd == "replay" {
    let path = if rest.length() > 0 { rest[0] } else { "runs" }
    let code = @kb.cmd_replay(path)
    if code != 0 {
      @env.exit(code)
    }
  } else if cmd == "run" {
    cmd_run(rest)
  } else if cmd == "instant" {
    cmd_instant(rest)
  } else if cmd == "parse" {
    cmd_parse(rest)
  } else {
    println("error: unknown command '" + cmd + "'")
    print_usage()
    @env.exit(2)
  }
}
