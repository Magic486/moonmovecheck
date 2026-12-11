///|
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct TargetLayout {
  files : Array[String]
  directories : Array[String]
  issues : Array[ScanIssue]
}

///|
pub fn TargetLayout::decode(text : String) -> TargetLayout raise {
  @json.from_json(@json.parse(text, reject_duplicate_keys=true))
}

///|
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct Preflight {
  ready : Bool
  conflicts : Array[ScanIssue]
  scan_issues : Array[ScanIssue]
}

///|
priv struct DestinationEntry {
  path : String
  directory : Bool
}

///|
fn inspect_destination(
  profile : String,
  entries : Map[String, Array[DestinationEntry]],
  target : String,
  directory : Bool,
) -> ScanIssue? {
  let mut path = target
  while path != "" {
    if entries.get(key(path, profile)) is Some(found) {
      for entry in found {
        if entry.path != path {
          return Some({
            path: target,
            reason: "target spelling conflicts with " + entry.path,
          })
        }
        let expect_directory = path != target || directory
        if entry.directory != expect_directory {
          let kind = if entry.directory { "directory" } else { "file" }
          return Some({
            path: target,
            reason: "existing \{kind} at \{entry.path} has the wrong type",
          })
        }
      }
    }
    path = parent_path(path)
  }
  None
}

///|
fn destination_conflicts(
  plan : MovePlan,
  target : TargetLayout,
) -> Array[ScanIssue] {
  let entries : Map[String, Array[DestinationEntry]] = Map([])
  let record = fn(path : String, directory : Bool) {
    let identity = key(path, plan.profile)
    let entry : DestinationEntry = { path, directory, }
    match entries.get(identity) {
      Some(found) => found.push(entry)
      None => entries[identity] = [entry]
    }
  }
  for path in target.directories {
    record(path, true)
  }
  for path in target.files {
    record(path, false)
  }
  let conflicts = []
  for entry in plan.directories {
    if inspect_destination(plan.profile, entries, entry.target, true)
      is Some(issue) {
      conflicts.push(issue)
    }
  }
  for entry in plan.files {
    if inspect_destination(plan.profile, entries, entry.target, false)
      is Some(issue) {
      conflicts.push(issue)
    }
  }
  conflicts
}

///|
/// Find occupied or incompatible target paths before reading or moving file content.
pub fn preflight(
  plan : MovePlan,
  target : TargetLayout,
) -> Preflight raise MoveError {
  validate_plan(plan)
  validate_paths(target.files, target.directories)
  let conflicts = destination_conflicts(plan, target)
  {
    ready: conflicts.is_empty() && target.issues.is_empty(),
    conflicts,
    scan_issues: target.issues.copy(),
  }
}
