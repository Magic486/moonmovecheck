///|
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct FileResult {
  source : String
  target : String
  status : String
  candidates : Array[String]
  candidate_count : Int32
}

///|
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct Report {
  complete : Bool
  matched : Int32
  files : Array[FileResult]
  missing_directories : Array[String]
  extra_files : Array[String]
  scan_issues : Array[ScanIssue]
  target_conflicts : Array[ScanIssue]
  repair_issues : Array[ScanIssue]
}

///|
fn has_unreadable_ancestor(path : String, issues : Set[String]) -> Bool {
  let mut ancestor = path
  while ancestor != "" {
    if issues.contains(ancestor) {
      return true
    }
    ancestor = parent_path(ancestor)
  }
  issues.contains("")
}

///|
pub fn audit(plan : MovePlan, target : Inventory) -> Report raise MoveError {
  validate_plan(plan)
  guard plan.approved else { raise Unapproved }
  validate_inventory(target, true)
  let target_conflicts = destination_conflicts(plan, {
    files: target.files.map(file => file.path),
    directories: target.directories,
    issues: target.issues,
  })
  let blocked : Set[String] = Set(target_conflicts.map(issue => issue.path)[:])
  let by_path : Map[String, FileEntry] = Map([])
  let by_identity : Map[String, Array[String]] = Map([])
  for file in target.files {
    by_path[file.path] = file
    let identity = file_identity(file)
    match by_identity.get(identity) {
      Some(paths) => paths.push(file.path)
      None => by_identity[identity] = [file.path]
    }
  }
  for _, paths in by_identity {
    paths.sort()
  }
  let expected : Set[String] = Set([])
  let directories : Set[String] = Set(target.directories[:])
  let issues : Set[String] = Set(target.issues.map(issue => issue.path)[:])
  let mut matched = 0
  let files = plan.files.map(fn(entry) {
    expected.insert(entry.target)
    let identity = file_identity(entry.source)
    let status = match
      (
        blocked.contains(entry.target),
        has_unreadable_ancestor(entry.target, issues),
        by_path.get(entry.target),
      ) {
      (true, _, _) => "blocked"
      (_, true, _) => "unreadable"
      (_, _, Some(actual)) if file_identity(actual) == identity => {
        matched += 1
        "matched"
      }
      (_, _, Some(_)) => "different"
      (_, _, None) if by_identity.contains(identity) => "elsewhere"
      _ => "missing"
    }
    let (candidates, candidate_count) = if status != "matched" &&
      by_identity.contains(identity) {
      let found = by_identity[identity]
      let count = found.length()
      (Array::makei(count.min(8), index => found[index]), count)
    } else {
      ([], 0)
    }
    {
      source: entry.source.path,
      target: entry.target,
      status,
      candidates,
      candidate_count,
    }
  })
  let missing_directories = plan.directories.filter_map(entry => {
    if directories.contains(entry.target) {
      None
    } else {
      Some(entry.target)
    }
  })
  let extra_files = target.files.filter_map(entry => {
    if expected.contains(entry.path) {
      None
    } else {
      Some(entry.path)
    }
  })
  extra_files.sort()
  {
    complete: matched == files.length() &&
    missing_directories.is_empty() &&
    target_conflicts.is_empty() &&
    target.issues.is_empty(),
    matched,
    files,
    missing_directories,
    extra_files,
    scan_issues: target.issues.copy(),
    target_conflicts,
    repair_issues: [],
  }
}
