///|
test "task store tracks active task, notes and summary" {
  let store = TaskStore::new()
  assert_eq(store.summary(), "none")
  let first = store.add("open browser")
  let second = store.add("type hello")
  assert_eq(first.id, 1)
  assert_eq(second.id, 2)
  store.note_active("hello from kb")
  assert_eq(store.active_notes(), ["hello from kb"])
  let activate = Command::new("task", "task activate 1", 0)
  activate.op = "activate"
  activate.id = 1
  assert_eq(store.apply(activate), "activated task #1")
  assert_eq(store.active_notes(), [])
  assert_true(store.summary().contains("#1 [active, active] open browser"))
  assert_true(store.summary().contains("#2 [open] type hello"))
  let finish = Command::new("task", "task done 2", 0)
  finish.op = "done"
  finish.id = 2
  assert_eq(store.apply(finish), "task #2 done")
  assert_true(store.summary().contains("#2 [done] type hello"))
}

///|
test "join_recent_semicolon keeps the last items" {
  assert_eq(join_recent_semicolon(["a", "b", "c", "d", "e"], 3), "c; d; e")
  assert_eq(join_recent_semicolon([], 4), "")
  assert_eq(join_recent_semicolon(["only"], 4), "only")
}
