///|
extern "js" fn arg_count() -> Int32 = "() => process.argv.length - 2"

///|
extern "js" fn arg(index : Int32) -> String = "(index) => process.argv[index + 2]"

///|
extern "js" fn set_exit(code : Int32) -> Unit = "(code) => { process.exitCode = code }"

///|
extern "js" fn stderr(message : String) -> Unit = "(message) => console.error(message)"

///|
extern "js" fn scan(root : String) -> String = "(root) => globalThis.moonMoveHost.scan(root)"

///|
extern "js" fn layout(root : String) -> String = "(root) => globalThis.moonMoveHost.layout(root)"

///|
extern "js" fn read_text(file : String) -> String = "(file) => globalThis.moonMoveHost.readText(file)"

///|
extern "js" fn write_text(file : String, text : String) -> Unit = "(file, text) => globalThis.moonMoveHost.writeText(file, text)"

///|
extern "js" fn prepare_repair(
  source : String,
  target : String,
  profile : String,
) -> Unit = "(...args) => globalThis.moonMoveHost.prepareRepair(...args)"

///|
extern "js" fn check_write_profile(profile : String) -> Unit = "(profile) => globalThis.moonMoveHost.checkWriteProfile(profile)"

///|
extern "js" fn repair_directory(root : String, relative : String) -> String = "(...args) => globalThis.moonMoveHost.ensureDirectory(...args)"

///|
extern "js" fn copy_one(
  source : String,
  source_path : String,
  destination : String,
  target_path : String,
  size : String,
  hash : String,
) -> String = "(...args) => globalThis.moonMoveHost.copyOne(...args)"

///|
let usage : String =
  #|moonmovecheck scan SOURCE INVENTORY.json
  #|moonmovecheck plan INVENTORY.json windows|fat32|posix DRAFT.json [--html REVIEW.html]
  #|moonmovecheck preview PLAN.json REVIEW.html
  #|moonmovecheck approve DRAFT.json APPROVED.json [--inventory INVENTORY.json]
  #|moonmovecheck preflight PLAN.json TARGET
  #|moonmovecheck verify APPROVED.json TARGET [--html REPORT.html]
  #|moonmovecheck repair APPROVED.json SOURCE TARGET [--html REPORT.html]
  #|moonmovecheck fill APPROVED.json TARGET [--html REPORT.html]
  #|moonmovecheck recover APPROVED.json SOURCE TARGET RECOVERY
  #|moonmovecheck compare SOURCE TARGET [--html REPORT.html]

///|
fn read_inventory(root : String) -> @move.Inventory raise {
  @move.Inventory::decode(scan(root))
}

///|
fn show_verification(report : @move.Report, html : String?) -> Unit {
  if html is Some(file) {
    write_text(file, report.to_html())
  }
  println(@json.ToJson::to_json(report).stringify(indent=2))
  if !report.complete {
    set_exit(1)
  }
}

///|
fn repair(
  plan : @move.MovePlan,
  source : String?,
  target : String,
) -> @move.Report raise {
  match source {
    Some(root) => prepare_repair(root, target, plan.profile)
    None => check_write_profile(plan.profile)
  }
  let report = @move.audit(plan, read_inventory(target))
  if report.complete {
    return report
  }
  let issues : Array[@move.ScanIssue] = []
  let blocked : Set[String] = Set(
    report.target_conflicts.map(issue => issue.path)[:],
  )
  for directory in report.missing_directories {
    if !blocked.contains(directory) {
      let issue = repair_directory(target, directory)
      if issue != "" {
        issues.push({ path: directory, reason: issue, })
      }
    }
  }
  for index, file in report.files {
    if file.status != "missing" && file.status != "elsewhere" {
      continue
    }
    let expected = plan.files[index].source
    let candidates = if source is Some(_) {
      [expected.path]
    } else {
      file.candidates
    }
    let mut failure = ""
    for candidate in candidates {
      let issue = copy_one(
        source.unwrap_or(target),
        candidate,
        target,
        file.target,
        expected.size,
        expected.sha256,
      )
      if issue == "" {
        failure = ""
        break
      }
      failure = "\{candidate}: \{issue}"
    }
    if failure != "" {
      issues.push({ path: file.target, reason: failure, })
    }
  }
  { ..@move.audit(plan, read_inventory(target)), repair_issues: issues, }
}

///|
fn run(args : Array[String]) -> Unit raise {
  let (arguments, html) = match args[:] {
    [.. initial, "--html", report] if [
        "plan", "verify", "repair", "fill", "compare",
      ].contains(args[0]) => (initial, Some(report))
    _ => (args[:], None)
  }
  match arguments {
    ["scan", source, output] =>
      write_text(
        output,
        @json.ToJson::to_json(read_inventory(source)).stringify(indent=2),
      )
    ["plan", input, profile, output] => {
      let source = @move.Inventory::decode(read_text(input))
      let draft = @move.build_plan(source, profile)
      write_text(output, @json.ToJson::to_json(draft).stringify(indent=2))
      if html is Some(file) {
        write_text(file, draft.review_html())
      }
      for directory in draft.directories {
        if directory.source != directory.target {
          println("\{directory.source} -> \{directory.target}")
        }
      }
      for file in draft.files {
        if file.source.path != file.target {
          println("\{file.source.path} -> \{file.target}")
        }
      }
    }
    ["approve", input, output] => {
      let approved = @move.MovePlan::decode(read_text(input)).approve()
      write_text(output, @json.ToJson::to_json(approved).stringify(indent=2))
    }
    ["preview", input, output] =>
      write_text(output, @move.MovePlan::decode(read_text(input)).review_html())
    ["approve", input, output, "--inventory", inventory] => {
      let snapshot = @move.Inventory::decode(read_text(inventory))
      let approved = @move.MovePlan::decode(read_text(input)).approve_against(
        snapshot,
      )
      write_text(output, @json.ToJson::to_json(approved).stringify(indent=2))
    }
    ["preflight", input, target] => {
      let plan = @move.MovePlan::decode(read_text(input))
      let result = @move.preflight(
        plan,
        @move.TargetLayout::decode(layout(target)),
      )
      println(@json.ToJson::to_json(result).stringify(indent=2))
      if !result.ready {
        set_exit(1)
      }
    }
    ["verify", input, target] =>
      show_verification(
        @move.audit(
          @move.MovePlan::decode(read_text(input)),
          read_inventory(target),
        ),
        html,
      )
    ["repair", input, source, target] =>
      show_verification(
        repair(@move.MovePlan::decode(read_text(input)), Some(source), target),
        html,
      )
    ["fill", input, target] =>
      show_verification(
        repair(@move.MovePlan::decode(read_text(input)), None, target),
        html,
      )
    ["recover", input, source, target, recovery] =>
      recover(
        @move.MovePlan::decode(read_text(input)),
        source,
        target,
        recovery,
      )
    ["compare", source, target] => {
      let plan = @move.build_plan(read_inventory(source), "posix").approve()
      show_verification(@move.audit(plan, read_inventory(target)), html)
    }
    [] | ["--help"] | ["-h"] => println(usage)
    _ => {
      stderr(usage)
      set_exit(2)
    }
  }
}

///|
fn main {
  let args = Array::makei(arg_count(), arg)
  run(args) catch {
    error => {
      stderr(error.to_string())
      set_exit(2)
    }
  }
}
