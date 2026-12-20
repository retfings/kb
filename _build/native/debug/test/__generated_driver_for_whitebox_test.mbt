// #region Define traits with default implementations

///|
/// is_being_cancelled may be unused if there's no async test
#warnings("-unused_value")
trait MoonBit_Async_Test_Driver {
  fn run_async_tests(@moonbitlang/core/prelude.Array[async () -> Unit]) -> Unit = _
  fn is_being_cancelled() -> Bool = _
}

///|
impl MoonBit_Async_Test_Driver with fn run_async_tests(_) {
  ()
}

///|
impl MoonBit_Async_Test_Driver with fn is_being_cancelled() {
  false
}

///|
trait MoonBit_Test_Driver {
  /// returns if the test is found and executed
  fn run_test(
    @moonbitlang/core/prelude.Array[async () -> Unit],
    String,
    Int32,
    () -> Unit,
    (String) -> Unit,
    (MoonBitTestDriverFailure) -> Unit,
  ) -> Bool raise MoonBitTestDriverInternalUnsupported = _
}

///|
impl MoonBit_Test_Driver with fn run_test(_, _, _, _, _, _) {
  false
}

// #endregion
// #region Define abstract types for namespace with implementation declarations

///|
priv type MoonBit_Test_Driver_Internal_No_Args

///|
impl MoonBit_Test_Driver for MoonBit_Test_Driver_Internal_No_Args

///|
priv type MoonBit_Test_Driver_Internal_With_Args

///|
impl MoonBit_Test_Driver for MoonBit_Test_Driver_Internal_With_Args

///|
priv type MoonBit_Test_Driver_Internal_Async_No_Args

///|
impl MoonBit_Test_Driver for MoonBit_Test_Driver_Internal_Async_No_Args

///|
priv type MoonBit_Test_Driver_Internal_Async_With_Args

///|
impl MoonBit_Test_Driver for MoonBit_Test_Driver_Internal_Async_With_Args

///|
priv type MoonBit_Test_Driver_Internal_With_Bench_Args

///|
impl MoonBit_Test_Driver for MoonBit_Test_Driver_Internal_With_Bench_Args

///|
priv type MoonBit_Async_Test_Driver_Impl

///|
/// A WasmGC driver with only synchronous tests has no scheduler calls.
#warnings("-unused_value")
impl MoonBit_Async_Test_Driver for MoonBit_Async_Test_Driver_Impl

///|
extend MoonBit_Test_Driver_Internal_No_Args with MoonBit_Test_Driver::{run_test}

///|
extend MoonBit_Test_Driver_Internal_With_Args with MoonBit_Test_Driver::{
  run_test,
}

///|
extend MoonBit_Test_Driver_Internal_Async_No_Args with MoonBit_Test_Driver::{
  run_test,
}

///|
extend MoonBit_Test_Driver_Internal_Async_With_Args with MoonBit_Test_Driver::{
  run_test,
}

///|
extend MoonBit_Test_Driver_Internal_With_Bench_Args with MoonBit_Test_Driver::{
  run_test,
}

///|
#cfg(not(target="wasm-gc"))
extend MoonBit_Async_Test_Driver_Impl with MoonBit_Async_Test_Driver::{
  run_async_tests,
}

// #endregion

// #region Utility Types

///|
/// Empty drivers have no test map initializer.
#warnings("-unused_constructor")
priv struct MoonBitTestDriverInternalTestMap[F](
  @moonbitlang/core/prelude.Map[
    String,
    @moonbitlang/core/prelude.Map[Int32, (F, String)],
  ],
)

///|
priv suberror MoonBitTestDriverInternalUnsupported

///|
/// Only the JS driver constructs Panicked. Moonrun reports Wasm traps directly.
#warnings("-unused_constructor")
priv enum MoonBitTestDriverFailure {
  Raised(Error)
  Panicked(String)
}

///|
/// A missing entry lets dispatch try the next map. An unsupported entry ends
/// dispatch before the body starts or is queued for async execution.
#warnings("-unused_value-unnecessary_annotation")
fn[F] MoonBitTestDriverInternalTestMap::runnable(
  self : MoonBitTestDriverInternalTestMap[F],
  filename : String,
  index : Int32,
  is_async~ : Bool,
) -> (F, String)? raise MoonBitTestDriverInternalUnsupported {
  if self.0.get(filename) is @moonbitlang/core/builtin.Some(tests) &&
    tests.get(index) is @moonbitlang/core/builtin.Some(entry) {
    if is_async && !MOONBIT_TEST_DRIVER_INTERNAL_SUPPORTS_ASYNC {
      raise MoonBitTestDriverInternalUnsupported
    }
    @moonbitlang/core/builtin.Some(entry)
  } else {
    @moonbitlang/core/builtin.None
  }
}

// #endregion
///|
fn moonbit_test_driver_internal_error_to_string(x : Error) -> String = "%error.to_string"

///|
// The shared driver must also compile in core's builtin and whitebox tests
// without importing JSON. Use builtin operations rather than MoonBit
// string-literal escaping. Copy unescaped runs in bulk; ASCII escape boundaries
// cannot split a UTF-16 surrogate pair.
fn moonbit_test_driver_internal_escape_json(value : String) -> String {
  let buf = @moonbitlang/core/prelude.StringBuilder(
    capacity=value.length() * 2 + 4,
  )
  buf.write_char('"')
  let mut start = 0
  for i in 0..<value.length() {
    let code = value[i]
    if code == '"' || code == '\\' || code < 0x20 {
      buf.write_substring(value, start, i - start)
      match code {
        '"' => buf.write_string("\\\"")
        '\\' => buf.write_string("\\\\")
        '\b' => buf.write_string("\\b")
        '\t' => buf.write_string("\\t")
        '\n' => buf.write_string("\\n")
        '\u{c}' => buf.write_string("\\f")
        '\r' => buf.write_string("\\r")
        _ => {
          buf.write_string("\\u00")
          buf.write_char(if code < 0x10 { '0' } else { '1' })
          buf.write_substring("0123456789abcdef", code.to_int() & 0xf, 1)
        }
      }
      start = i + 1
    }
  }
  buf.write_substring(value, start, value.length() - start)
  buf.write_char('"')
  buf.to_string()
}

///|
#cfg(target="native")
fn string_get(s : String, index : Int32) -> Int32 = "%string_get"

///|
#cfg(not(target="js"))
fn moonbit_unsafe_char_from_int(x : Int32) -> Char = "%identity"

///|
#cfg(target="native")
const MOONBIT_TEST_DRIVER_INTERNAL_IS_NATIVE = true

///|
#cfg(not(target="native"))
const MOONBIT_TEST_DRIVER_INTERNAL_IS_NATIVE = false

///|
#cfg(target="wasm-gc")
const MOONBIT_TEST_DRIVER_INTERNAL_SUPPORTS_ASYNC = false

///|
#cfg(not(target="wasm-gc"))
const MOONBIT_TEST_DRIVER_INTERNAL_SUPPORTS_ASYNC = true

///|
#cfg(all(target="native", platform="windows"))
priv struct MoonBitTestDriverInternalOsString(String)

///|
#cfg(all(target="native", not(platform="windows")))
priv struct MoonBitTestDriverInternalOsString(Bytes)

///|
#cfg(all(target="native", platform="windows"))
fn MoonBitTestDriverInternalOsString::to_string(
  self : MoonBitTestDriverInternalOsString,
) -> String {
  self.0
}

///|
#cfg(all(target="native", not(platform="windows")))
fn MoonBitTestDriverInternalOsString::to_string(
  self : MoonBitTestDriverInternalOsString,
) -> String {
  let bytes = self.0
  let res = @moonbitlang/core/prelude.StringBuilder()
  let len = bytes.length()
  let mut i = 0
  while i < len {
    let mut c = bytes[i].to_int()
    if c < 0x80 {
      res.write_char(moonbit_unsafe_char_from_int(c))
      i += 1
    } else if c < 0xE0 {
      if i + 1 >= len {
        break
      }
      c = ((c & 0x1F) << 6) | (bytes[i + 1].to_int() & 0x3F)
      res.write_char(moonbit_unsafe_char_from_int(c))
      i += 2
    } else if c < 0xF0 {
      if i + 2 >= len {
        break
      }
      c = ((c & 0x0F) << 12) |
        ((bytes[i + 1].to_int() & 0x3F) << 6) |
        (bytes[i + 2].to_int() & 0x3F)
      res.write_char(moonbit_unsafe_char_from_int(c))
      i += 3
    } else {
      if i + 3 >= len {
        break
      }
      c = ((c & 0x07) << 18) |
        ((bytes[i + 1].to_int() & 0x3F) << 12) |
        ((bytes[i + 2].to_int() & 0x3F) << 6) |
        (bytes[i + 3].to_int() & 0x3F)
      c -= 0x10000
      res.write_char(moonbit_unsafe_char_from_int((c >> 10) + 0xD800))
      res.write_char(moonbit_unsafe_char_from_int((c & 0x3FF) + 0xDC00))
      i += 4
    }
  }
  res.to_string()
}

// =========================================================
// ================== BEGIN WASM SPECIFIC ==================
// =========================================================

///|
#cfg(any(target="wasm", target="wasm-gc"))
fn moonbit_test_driver_internal_get_file_name(
  file_name : MoonbitTestDriverInternalExternString,
) -> String {
  moonbit_test_driver_internal_string_from_extern(file_name)
}

///|
#cfg(any(target="wasm", target="wasm-gc"))
#external
type MoonbitTestDriverInternalStringReadHandle

///|
#cfg(any(target="wasm", target="wasm-gc"))
#external
type MoonbitTestDriverInternalExternString

///|
#cfg(any(target="wasm", target="wasm-gc"))
fn moonbit_test_driver_internal_begin_read_string(
  s : MoonbitTestDriverInternalExternString,
) -> MoonbitTestDriverInternalStringReadHandle = "__moonbit_fs_unstable" "begin_read_string"

///|
#cfg(any(target="wasm", target="wasm-gc"))
fn moonbit_test_driver_internal_string_read_char(
  handle : MoonbitTestDriverInternalStringReadHandle,
) -> Int32 = "__moonbit_fs_unstable" "string_read_char"

///|
#cfg(any(target="wasm", target="wasm-gc"))
fn moonbit_test_driver_internal_finish_read_string(
  handle : MoonbitTestDriverInternalStringReadHandle,
) = "__moonbit_fs_unstable" "finish_read_string"

///|
#cfg(any(target="wasm", target="wasm-gc"))
fn fixedarray_to_bytes(arr : FixedArray[Byte]) -> Bytes = "%identity"

///|
#cfg(any(target="wasm", target="wasm-gc"))
fn moonbit_test_driver_internal_string_from_extern(
  e : MoonbitTestDriverInternalExternString,
) -> String {
  let buf = FixedArray::make(512, b'\x00')
  let mut len = 0
  let handle = moonbit_test_driver_internal_begin_read_string(e)
  while true {
    let ch = moonbit_test_driver_internal_string_read_char(handle)
    if ch == -1 {
      break
    } else {
      let written_bytes_len = buf.set_utf16le_char(
        len,
        moonbit_unsafe_char_from_int(ch),
      )
      len += written_bytes_len
    }
  }
  moonbit_test_driver_internal_finish_read_string(handle)
  fixedarray_to_bytes(buf).to_unchecked_string(offset=0, len~).to_string()
}

// =========================================================
// =================== END WASM SPECIFIC ===================
// =========================================================

// =========================================================
// ============== BEGIN NATIVE/LLVM SPECIFIC ===============
// =========================================================

///|
#cfg(target="native")
fn moonbit_test_driver_internal_native_parse_args() -> @moonbitlang/core/prelude.Array[
  (String, Int32),
] {
  fn moonbit_test_driver_internal_parse_int_(s : String) -> Int32 {
    let mut res = 0
    let len = s.length()
    for i in 0..<len {
      res = res * 10 + (string_get(s, i) - '0')
    }
    res
  }

  fn moonbit_test_driver_internal_split_mbt_string(
    s : String,
    sep : Char,
  ) -> @moonbitlang/core/prelude.Array[String] {
    let res = []
    let mut i = 0
    let mut start = 0
    while i < s.length() {
      if moonbit_unsafe_char_from_int(string_get(s, i)) == sep {
        res.push(s.unsafe_substring(start~, end=i))
        start = i + 1
      }
      i += 1
    }
    if start < s.length() {
      res.push(s.unsafe_substring(start~, end=s.length()))
    }
    res
  }

  let file_and_index = []
  let cli_args = moonbit_test_driver_internal_get_cli_args_ffi()
  let test_args = moonbit_test_driver_internal_split_mbt_string(
    cli_args[1].to_string(),
    '/',
  )
  for arg in test_args {
    // Only the last colon separates ranges from a possibly colon-containing name.
    let mut colon = arg.length() - 1
    while colon >= 0 && string_get(arg, colon) != ':' {
      colon -= 1
    }
    let file = arg.unsafe_substring(start=0, end=colon)
    let ranges = arg.unsafe_substring(start=colon + 1, end=arg.length())
    for range in moonbit_test_driver_internal_split_mbt_string(ranges, ',') {
      let start_and_end = moonbit_test_driver_internal_split_mbt_string(
        range, '-',
      )
      let start = moonbit_test_driver_internal_parse_int_(start_and_end[0])
      let end = moonbit_test_driver_internal_parse_int_(start_and_end[1])
      for i in start..<end {
        file_and_index.push((file, i))
      }
    }
  }
  file_and_index
}

///|
#cfg(target="native")
extern "C" fn moonbit_test_driver_internal_get_cli_args_ffi() -> FixedArray[
  MoonBitTestDriverInternalOsString,
] = "moonbit_rt_get_cli_args"

// =========================================================
// =============== END NATIVE/LLVM SPECIFIC ================
// =========================================================

// =========================================================
// -================== BEGIN JS SPECIFIC ===================
// =========================================================

///|
#cfg(target="js")
#external
type MoonBitTestDriverInternalTestEntry

///|
#cfg(target="js")
extern "js" fn MoonBitTestDriverInternalTestEntry::filename(
  self : Self,
) -> String =
  #| (entry) => entry[0]

///|
#cfg(target="js")
extern "js" fn MoonBitTestDriverInternalTestEntry::index(self : Self) -> Int32 =
  #| (entry) => entry[1]

///|
/// Maybe unused if there's no tests
#cfg(target="js")
#warnings("-unused_value-unnecessary_annotation")
fn moonbit_test_driver_internal_catch_error(
  f : () -> Unit raise,
  on_ok~ : () -> Unit,
  on_err~ : (MoonBitTestDriverFailure) -> Unit,
) -> Unit {
  // Only exceptions escaping the body count as panics. Report its result
  // after the JS catch so a reporter failure cannot satisfy a panic test.
  let failure = moonbit_test_driver_internal_js_catch(
    () => {
      try f() catch {
        err => @moonbitlang/core/builtin.Some(Raised(err))
      } noraise {
        _ => @moonbitlang/core/builtin.None
      }
    },
    message => @moonbitlang/core/builtin.Some(Panicked(message)),
  )
  match failure {
    @moonbitlang/core/builtin.Some(err) => on_err(err)
    @moonbitlang/core/builtin.None => on_ok()
  }
}

///|
#cfg(target="js")
extern "js" fn moonbit_test_driver_internal_js_catch(
  f : () -> MoonBitTestDriverFailure?,
  on_panic : (String) -> MoonBitTestDriverFailure?,
) -> MoonBitTestDriverFailure? =
  #| (f, on_panic) => {
  #|   try {
  #|     return f()
  #|   } catch (err) {
  #|     let message
  #|     try { message = String(err?.stack ?? err) }
  #|     catch { message = "JavaScript threw a value that could not be formatted" }
  #|     return on_panic(message)
  #|   }
  #| }

///|
/// Maybe unused if there's no tests
#cfg(not(target="js"))
#warnings("-unused_value")
fn moonbit_test_driver_internal_catch_error(
  f : () -> Unit raise,
  on_ok~ : () -> Unit,
  on_err~ : (MoonBitTestDriverFailure) -> Unit,
) -> Unit {
  try f() catch {
    err => on_err(Raised(err))
  } noraise {
    _ => on_ok()
  }
}

// =========================================================
// -=================== END JS SPECIFIC ====================
// =========================================================
// This file is introduced when tests without args is needed

///|
let moonbit_test_driver_internal_no_args_tests : MoonBitTestDriverInternalTestMap[
  () -> Unit raise,
] = {
  "tasks_wbtest.mbt": {
    0: (__test_7461736b735f7762746573742e6d6274_0, "task store tracks active task, notes and summary"),
    1: (__test_7461736b735f7762746573742e6d6274_1, "join_recent_semicolon keeps the last items"),
  },
  "providers_wbtest.mbt": {
    0: (__test_70726f7669646572735f7762746573742e6d6274_0, "provider registry: chat, realtime and fake presets"),
    1: (__test_70726f7669646572735f7762746573742e6d6274_1, "decider lockdown: only local is enabled"),
    2: (__test_70726f7669646572735f7762746573742e6d6274_2, "base64, base url split and redaction"),
    3: (__test_70726f7669646572735f7762746573742e6d6274_3, "deepseek payload carries grid prompt, disabled thinking and image parts"),
    4: (__test_70726f7669646572735f7762746573742e6d6274_4, "fake script split strips BOM and separates turns"),
    5: (__test_70726f7669646572735f7762746573742e6d6274_5, "blip retry and next-step hints"),
    6: (__test_70726f7669646572735f7762746573742e6d6274_6, "realtime registry covers all 8 products and protocols"),
  },
  "instant_wbtest.mbt": {
    0: (__test_696e7374616e745f7762746573742e6d6274_0, "instant scroll matching and planning"),
    1: (__test_696e7374616e745f7762746573742e6d6274_1, "instant page scrolls"),
    2: (__test_696e7374616e745f7762746573742e6d6274_2, "instant shortcuts, tabs, zoom and press"),
    3: (__test_696e7374616e745f7762746573742e6d6274_3, "instant type, open and click"),
    4: (__test_696e7374616e745f7762746573742e6d6274_4, "instant repeat and browser-only shortcuts"),
    5: (__test_696e7374616e745f7762746573742e6d6274_5, "open link validation rules"),
    6: (__test_696e7374616e745f7762746573742e6d6274_6, "risk heuristic and safety gate rules"),
    7: (__test_696e7374616e745f7762746573742e6d6274_7, "windows virtual-key mapping for live backend"),
  },
  "commands_wbtest.mbt": {
    0: (__test_636f6d6d616e64735f7762746573742e6d6274_0, "parse click with options and function-call form"),
    1: (__test_636f6d6d616e64735f7762746573742e6d6274_1, "parser accepts bullets, numbering, backticks, smart quotes and aliases"),
    2: (__test_636f6d6d616e64735f7762746573742e6d6274_2, "parser rejects out-of-bounds and malformed lines"),
    3: (__test_636f6d6d616e64735f7762746573742e6d6274_3, "prose is ignored (None) rather than rejected"),
    4: (__test_636f6d6d616e64735f7762746573742e6d6274_4, "press, hold, release and task lines"),
    5: (__test_636f6d6d616e64735f7762746573742e6d6274_5, "open validates links"),
    6: (__test_636f6d6d616e64735f7762746573742e6d6274_6, "element lines are rejected without an element table"),
    7: (__test_636f6d6d616e64735f7762746573742e6d6274_7, "LineParser streams across chunk boundaries and fences"),
    8: (__test_636f6d6d616e64735f7762746573742e6d6274_8, "norm1000 grid conversion"),
    9: (__test_636f6d6d616e64735f7762746573742e6d6274_9, "StreamGuard drops repeats, orders chunks and detects divergence"),
    10: (__test_636f6d6d616e64735f7762746573742e6d6274_10, "StreamGuard orders out-of-order chunks"),
  },
}


///|
#warnings("-unnecessary_annotation")
impl MoonBit_Test_Driver for MoonBit_Test_Driver_Internal_No_Args with fn run_test(
  _,
  filename,
  index,
  handle_start,
  handle_result,
  handle_error,
) {
  if moonbit_test_driver_internal_no_args_tests.runnable(
      filename,
      index,
      is_async=false,
    )
    is @moonbitlang/core/builtin.Some((f, _)) {
    handle_start()
    moonbit_test_driver_internal_catch_error(
      f,
      on_ok=() => handle_result(""),
      on_err=handle_error,
    )
    true
  } else {
    false
  }
}
// This file is included if async test is needed
// This also introduces the dependency on async package

///|
extend MoonBit_Async_Test_Driver_Impl with MoonBit_Async_Test_Driver::{
  is_being_cancelled,
}

///|
#cfg(not(target="wasm-gc"))
impl MoonBit_Async_Test_Driver for MoonBit_Async_Test_Driver_Impl with fn run_async_tests(
  tests,
) {
  let moonbit_test_driver_internal_max_concurrent_tests : Int32 = 10
  @moonbitlang/async.run_async_main(() => {
    @moonbitlang/async.with_task_group(group => {
      let mut i = 0
      for _ in 0..<moonbit_test_driver_internal_max_concurrent_tests {
        group.spawn_bg(() => {
          while i < tests.length() {
            let f = tests[i]
            i += 1
            f()
          }
        })
      }
    })
    
  })
}

///|
#cfg(not(target="wasm-gc"))
impl MoonBit_Async_Test_Driver for MoonBit_Async_Test_Driver_Impl with fn is_being_cancelled() {
  @moonbitlang/async.is_being_cancelled()
}
// This file is introduced when tests without args is needed but when async is needed
// This also introduces the dependency on async package

///|
let moonbit_test_driver_internal_async_tests : MoonBitTestDriverInternalTestMap[
  async () -> Unit,
] = {
  "brain_wbtest.mbt": {
    0: (__test_627261696e5f7762746573742e6d6274_0, "brain runs the fake demo to done and logs telemetry"),
    1: (__test_627261696e5f7762746573742e6d6274_1, "brain denies dangerous typed text and keeps going to done"),
    2: (__test_627261696e5f7762746573742e6d6274_2, "brain stops as asked when a turn only says something"),
    3: (__test_627261696e5f7762746573742e6d6274_3, "brain marks risky shortcuts confirm and respects max turns"),
  },
}


///|
#warnings("-unnecessary_annotation")
impl MoonBit_Test_Driver for MoonBit_Test_Driver_Internal_Async_No_Args with fn run_test(
  async_tests,
  filename,
  index,
  handle_start,
  handle_result,
  handle_error,
) {
  if moonbit_test_driver_internal_async_tests.runnable(
      filename,
      index,
      is_async=true,
    )
    is @moonbitlang/core/builtin.Some((f, _)) {
    async_tests.push(() => {
      handle_start()
      try f() catch {
        err if MoonBit_Async_Test_Driver_Impl::is_being_cancelled() => raise err
        err => handle_error(Raised(err))
      } noraise {
        _ => handle_result("")
      }
    })
    true
  } else {
    false
  }
}
///|
#cfg(target="native")
#test_entry
fn main {
  let async_tests = []
  for arg in moonbit_test_driver_internal_native_parse_args() {
    moonbit_test_driver_internal_do_execute(async_tests, arg.0, arg.1)
  }
  MoonBit_Async_Test_Driver_Impl::run_async_tests(async_tests)
}

///|
#cfg(target="js")
#test_entry
fn main {
  let test_params = moonbit_test_driver_js_parse_args()
  moonbit_test_driver_internal_execute(test_params)
  moonbit_test_driver_finish()
}

///|
#cfg(any(target="wasm", target="wasm-gc"))
#test_entry
fn main {
  ()
}

///|
#cfg(target="js")
extern "js" fn moonbit_test_driver_js_parse_args() -> FixedArray[
  MoonBitTestDriverInternalTestEntry,
] =
  #|() => {
  #|  try {
  #|    const input = process.argv[2] ?? ''
  #|    return input === '' ? [] : input.split('/').flatMap(entry => {
  #|      // Metadata contains basenames; a Unix filename may contain colons.
  #|      const colon = entry.lastIndexOf(':')
  #|      const file = entry.slice(0, colon)
  #|      const tests = []
  #|      for (const range of entry.slice(colon + 1).split(',')) {
  #|        const [start, end] = range.split('-').map(Number)
  #|        for (let i = start; i < end; i++) {
  #|          tests.push([file, i])
  #|        }
  #|      }
  #|      return tests
  #|    })
  #|  } catch (error) {
  #|    console.error('failed to parse args: ', error.message)
  #|    process.exit(1)
  #|  }
  #|}

///|
/// Executes selected JavaScript tests from parsed test entries.
#cfg(target="js")
pub fn moonbit_test_driver_internal_execute(
  tests : FixedArray[MoonBitTestDriverInternalTestEntry],
) -> Unit {
  let async_tests = []
  for i in 0..<tests.length() {
    let entry = tests[i]
    moonbit_test_driver_internal_do_execute(
      async_tests,
      entry.filename(),
      entry.index(),
    )
  }
  MoonBit_Async_Test_Driver_Impl::run_async_tests(async_tests)
}

///|
#cfg(target="wasm")
let moonbit_test_driver_internal_wasm_async_tests : Array[async () -> Unit] = []

///|
/// Executes one selected WebAssembly test and stores async work for finalization.
#cfg(target="wasm")
pub fn moonbit_test_driver_internal_execute(
  filename : MoonbitTestDriverInternalExternString,
  index : Int32,
) -> Unit {
  let filename = moonbit_test_driver_internal_get_file_name(filename)
  moonbit_test_driver_internal_do_execute(
    moonbit_test_driver_internal_wasm_async_tests, filename, index,
  )
}

///|
/// Executes one selected WebAssembly GC test. Async cases report unsupported.
#cfg(target="wasm-gc")
pub fn moonbit_test_driver_internal_execute(
  filename : MoonbitTestDriverInternalExternString,
  index : Int32,
) -> Unit {
  let filename = moonbit_test_driver_internal_get_file_name(filename)
  moonbit_test_driver_internal_do_execute([], filename, index)
}

///|
/// Finishes pending WebAssembly async tests and coverage collection.
#cfg(target="wasm")
pub fn moonbit_test_driver_finish() -> Unit {
  MoonBit_Async_Test_Driver_Impl::run_async_tests(
    moonbit_test_driver_internal_wasm_async_tests,
  )
  
}

///|
/// Finishes coverage collection for backends without pending async work.
#cfg(any(target="js", target="wasm-gc"))
pub fn moonbit_test_driver_finish() -> Unit {
  
}

///|
fn moonbit_test_driver_internal_do_execute(
  async_tests : Array[async () -> Unit],
  filename : String,
  index : Int32,
) -> Unit {
  let file = moonbit_test_driver_internal_escape_json(filename)

  fn emit(record : String) {
    moonbit_test_driver_internal_write_event(
      "----- BEGIN MOON TEST RESULT -----\n\{record}\n----- END MOON TEST RESULT -----",
    )
  }

  fn handle_start() {
    emit(
      "{\"type\":\"start\",\"file\":\{file},\"index\":\{index},\"typed_results\":true}",
    )
  }

  fn emit_result(message : String, outcome : String) {
    let message = moonbit_test_driver_internal_escape_json(message)
    emit(
      "{\"type\":\"result\",\"file\":\{file},\"index\":\{index},\"message\":\{message},\"outcome\":\"\{outcome}\"}",
    )
  }

  fn finish(message : String, outcome : String) {
    if MOONBIT_TEST_DRIVER_INTERNAL_IS_NATIVE {
      
    }
    emit_result(message, outcome)
  }

  fn handle_result(message : String) {
    finish(message, "return")
  }

  fn handle_error(failure : MoonBitTestDriverFailure) {
    let err = match failure {
      Panicked(message) => return finish(message, "panic")
      Raised(err) => err
    }
    let message = match err {
      @moonbitlang/core/prelude.Failure::Failure(e)
      | @moonbitlang/core/prelude.InspectError::InspectError(e)
      | @moonbitlang/core/prelude.SnapshotError::SnapshotError(e) => e
      e => moonbit_test_driver_internal_error_to_string(e)
    }
    finish(message, "error")
  }

  try {
    if !(MoonBit_Test_Driver_Internal_No_Args::run_test(
        async_tests, filename, index, handle_start, handle_result, handle_error,
      ) ||
      MoonBit_Test_Driver_Internal_With_Args::run_test(
        async_tests, filename, index, handle_start, handle_result, handle_error,
      ) ||
      MoonBit_Test_Driver_Internal_Async_No_Args::run_test(
        async_tests, filename, index, handle_start, handle_result, handle_error,
      ) ||
      MoonBit_Test_Driver_Internal_Async_With_Args::run_test(
        async_tests, filename, index, handle_start, handle_result, handle_error,
      ) ||
      MoonBit_Test_Driver_Internal_With_Bench_Args::run_test(
        async_tests, filename, index, handle_start, handle_result, handle_error,
      )) {
      // Preserve the result for a direct invocation with an unknown file or index.
      emit_result("skipped test", "error")
    }
  } catch {
    MoonBitTestDriverInternalUnsupported =>
      emit("{\"type\":\"unsupported\",\"file\":\{file},\"index\":\{index}}")
  }
}

///|
#cfg(any(target="native", target="js"))
fn moonbit_test_driver_internal_write_event(section : String) -> Unit {
  @moonbitlang/core/prelude.eprintln(section)
}

///|
#cfg(any(target="wasm", target="wasm-gc"))
fn moonbit_test_driver_internal_write_event(section : String) -> Unit {
  @moonbitlang/core/prelude.println(section)
}
