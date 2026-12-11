///|
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct FileResult {
  source : String
  target : String
  status : String
  candidates : Array[String]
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
}

///|
pub fn audit(plan : MovePlan, target : Inventory) -> Report raise MoveError {
  validate_plan(plan)
  guard plan.approved else { raise Unapproved }
  validate_inventory(target, true)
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
  let expected : Set[String] = Set([])
  let directories : Set[String] = Set(target.directories[:])
  let issues : Set[String] = Set(target.issues.map(issue => issue.path)[:])
  let mut matched = 0
  let files = plan.files.map(fn(entry) {
    expected.insert(entry.target)
    let identity = file_identity(entry.source)
    let status = match by_path.get(entry.target) {
      Some(actual) if file_identity(actual) == identity => {
        matched += 1
        "matched"
      }
      Some(_) => "different"
      None if directories.contains(entry.target) => "blocked"
      None if issues.contains(entry.target) => "unreadable"
      None if by_identity.contains(identity) => "elsewhere"
      None => "missing"
    }
    let candidates = if status == "elsewhere" {
      let found = by_identity[identity].copy()
      found.sort()
      found
    } else {
      []
    }
    { source: entry.source.path, target: entry.target, status, candidates, }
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
    target.issues.is_empty(),
    matched,
    files,
    missing_directories,
    extra_files,
    scan_issues: target.issues.copy(),
  }
}
