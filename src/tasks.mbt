///|
/// Task list kept in memory for the run (ported from freefall/tasks).
pub struct TaskItem {
  id : Int32
  text : String
  mut status : String
  notes : Array[String]
}

///|
pub struct TaskStore {
  items : Array[TaskItem]
  mut next_id : Int32
  mut active_id : Int32?
}

///|
pub fn TaskStore::new() -> TaskStore {
  { items: [], next_id: 0, active_id: None, }
}

///|
pub fn TaskStore::add(self : TaskStore, text : String) -> TaskItem {
  self.next_id += 1
  let item : TaskItem = { id: self.next_id, text, status: "active", notes: [], }
  // Previous active task becomes open; done tasks stay done.
  for it in self.items {
    if it.status == "active" {
      it.status = "open"
    }
  }
  self.items.push(item)
  self.active_id = Some(item.id)
  item
}

///|
fn TaskStore::activate(self : TaskStore, id : Int32) -> Bool {
  let mut found = false
  for it in self.items {
    if it.id == id {
      if it.status == "done" {
        it.status = "active"
      } else {
        it.status = "active"
      }
      found = true
    } else if it.status == "active" {
      it.status = "open"
    }
  }
  if found {
    self.active_id = Some(id)
  }
  found
}

///|
fn TaskStore::done(self : TaskStore, id : Int32) -> Bool {
  let mut found = false
  for it in self.items {
    if it.id == id {
      it.status = "done"
      found = true
    }
  }
  if found {
    match self.active_id {
      Some(a) => if a == id { self.active_id = None }
      None => ()
    }
  }
  found
}

///|
pub fn TaskStore::note_active(self : TaskStore, text : String) -> Unit {
  match self.active_id {
    Some(id) =>
      for it in self.items {
        if it.id == id {
          it.notes.push(text)
        }
      }
    None => ()
  }
}

///|
pub fn TaskStore::active_notes(self : TaskStore) -> Array[String] {
  let out : Array[String] = []
  match self.active_id {
    Some(id) =>
      for it in self.items {
        if it.id == id && it.status != "done" {
          for n in it.notes {
            out.push(n)
          }
        }
      }
    None => ()
  }
  out
}

///|
pub fn TaskStore::summary(self : TaskStore) -> String {
  if self.items.is_empty() {
    return "none"
  }
  let sb = StringBuilder()
  let mut first = true
  for it in self.items {
    if !first {
      sb.write_char('\n')
    }
    first = false
    let active = match self.active_id {
      Some(a) => a == it.id
      None => false
    }
    sb.write_string(
      "- #\{it.id} [" +
      it.status +
      (if active { ", active" } else { "" }) +
      "] " +
      it.text,
    )
  }
  sb.to_string()
}

///|
pub fn TaskStore::apply(self : TaskStore, cmd : Command) -> String {
  match cmd.op {
    "add" => {
      let it = self.add(cmd.text)
      "added task #\{it.id}"
    }
    "activate" =>
      if self.activate(cmd.id) {
        "activated task #\{cmd.id}"
      } else {
        "no task #\{cmd.id}"
      }
    "done" =>
      if self.done(cmd.id) {
        "task #\{cmd.id} done"
      } else {
        "no task #\{cmd.id}"
      }
    other => "unknown task op \{other}"
  }
}
