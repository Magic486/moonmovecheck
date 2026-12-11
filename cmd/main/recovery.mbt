///|
fn recovery_plan(
  plan : @move.MovePlan,
  target : @move.Report,
) -> @move.MovePlan {
  let conflicts : Set[String] = Set(
    target.target_conflicts.map(issue => issue.path)[:],
  )
  let needed_directories : Set[String] = Set([])
  for directory in plan.directories {
    if conflicts.contains(directory.target) {
      remember_parents(directory.source, needed_directories)
    }
  }
  let files = []
  for index, entry in target.files {
    if entry.status == "different" ||
      entry.status == "blocked" ||
      entry.status == "unreadable" {
      let file = plan.files[index]
      files.push(file)
      remember_parents(parent(file.source.path), needed_directories)
    }
  }
  {
    ..plan,
    files,
    directories: plan.directories.filter(entry => {
      needed_directories.contains(entry.source)
    }),
  }
}

///|
fn parent(path : String) -> String {
  match path.rev_find("/") {
    Some(index) => path[:index].to_owned()
    None => ""
  }
}

///|
fn remember_parents(path : String, needed : Set[String]) -> Unit {
  let mut current = path
  while current != "" && !needed.contains(current) {
    needed.insert(current)
    current = parent(current)
  }
}

///|
fn recover(
  plan : @move.MovePlan,
  source : String,
  target : String,
  recovery : String,
) -> Unit raise {
  prepare_repair(target, recovery, plan.profile)
  let destination = @move.audit(plan, read_inventory(target))
  let recovery = repair(
    recovery_plan(plan, destination),
    Some(source),
    recovery,
  )
  println(
    Json::object({
      "destination": @json.ToJson::to_json(destination),
      "recovery": @json.ToJson::to_json(recovery),
    }).stringify(indent=2),
  )
  if !recovery.complete {
    set_exit(1)
  }
}
