///|
fn fake(path : String, byte : Char, size~ : String = "1") -> FileEntry {
  { path, size, sha256: String::from_iter(Array::make(64, byte).iter()), }
}

///|
test "collision allocation preserves unrelated original names" {
  let source : Inventory = {
    files: [
      fake("report.pdf", 'b'),
      fake("Report.pdf", 'a'),
      fake("report-2.pdf", 'c'),
      fake("aux.txt", 'd'),
    ],
    directories: [],
    issues: [],
  }
  let draft = build_plan(source, "windows")
  assert_false(draft.approved)
  let mapping = Map::from_iter(
    draft.files.iter().map(file => (file.source.path, file.target)),
  )
  assert_eq(mapping["Report.pdf"], "Report.pdf")
  assert_eq(mapping["report.pdf"], "report-3.pdf")
  assert_eq(mapping["report-2.pdf"], "report-2.pdf")
  assert_eq(mapping["aux.txt"], "_aux.txt")
  assert_eq(
    build_plan({ ..source, files: source.files.rev(), }, "windows"),
    draft,
  )
  let invalid = draft.files.copy()
  invalid[0] = { ..invalid[0], target: "REPORT.PDF", }
  let rejected = Ok({ ..draft, files: invalid, }.approve()) catch {
    error => Err(error)
  }
  assert_true(rejected is Err(InvalidPlan(_)))
}

///|
test "directory mappings carry their descendants" {
  let draft = build_plan(
    {
      files: [fake("Backups/A.txt", 'a'), fake("backups/a.txt", 'b')],
      directories: ["backups", "Backups"],
      issues: [],
    },
    "windows",
  )
  assert_eq(draft.directories.map(entry => entry.target), [
    "Backups", "backups-2",
  ])
  assert_eq(draft.files.map(entry => entry.target), [
    "Backups/A.txt", "backups-2/a.txt",
  ])
}

///|
test "FAT32 size is checked before a plan is approved" {
  let source : Inventory = {
    files: [fake("limit.bin", 'a', size="4294967295")],
    directories: [],
    issues: [],
  }
  assert_eq(build_plan(source, "fat32").files.length(), 1)
  let rejected = Ok(
    build_plan(
      { ..source, files: [fake("limit.bin", 'a', size="4294967296")], },
      "fat32",
    ),
  ) catch {
    error => Err(error)
  }
  assert_true(rejected is Err(InvalidPlan(_)))
}

///|
test "a draft or a changed path never counts as verified" {
  let draft = build_plan(
    { files: [fake("a", 'a'), fake("b", 'b')], directories: [], issues: [], },
    "windows",
  )
  let target : Inventory = {
    files: [fake("A", 'a'), fake("b", 'a'), fake("elsewhere", 'b')],
    directories: [],
    issues: [],
  }
  let unchecked = Ok(audit(draft, target)) catch { error => Err(error) }
  assert_true(unchecked is Err(Unapproved))
  let report = audit(draft.approve(), target)
  assert_false(report.complete)
  assert_eq(report.files.map(row => row.status), ["blocked", "different"])
  assert_eq(report.files[1].candidates, ["elsewhere"])
}

///|
test "an unreadable directory cannot become a clean report" {
  let plan = build_plan(
    { files: [fake("parent/a", 'a')], directories: ["parent"], issues: [], },
    "windows",
  ).approve()
  let report = audit(plan, {
    files: [],
    directories: ["parent"],
    issues: [{ path: "parent", reason: "EACCES", }],
  })
  assert_eq(report.files[0].status, "unreadable")
  assert_false(report.complete)
}

///|
test "report HTML treats paths as escaped text" {
  let plan = build_plan(
    { files: [fake("<script>", 'a')], directories: [], issues: [], },
    "windows",
  ).approve()
  let html = audit(plan, { files: [], directories: [], issues: [], }).to_html()
  assert_true(html.contains("&lt;script&gt;"))
  assert_false(html.contains("<script>"))
}

///|
test "preflight catches alias and type conflicts in parent directories" {
  let plan = build_plan(
    {
      files: [fake("photos/year/a", 'a'), fake("notes/a", 'b')],
      directories: ["photos", "photos/year", "notes"],
      issues: [],
    },
    "windows",
  )
  let result = preflight(plan, {
    files: ["notes"],
    directories: ["Photos"],
    issues: [],
  })
  assert_false(result.ready)
  let blocked = Map::from_iter(
    result.conflicts.iter().map(issue => (issue.path, issue.reason)),
  )
  assert_true(blocked["photos/year/a"].contains("Photos"))
  assert_true(blocked["notes/a"].contains("wrong type"))
  let report = audit(plan.approve(), {
    files: [fake("notes", 'b')],
    directories: ["Photos"],
    issues: [],
  })
  assert_eq(report.files.map(item => item.status), ["blocked", "blocked"])
}

///|
test "review shows a renamed directory and its affected descendants" {
  let plan = build_plan(
    {
      files: [fake("<folder>/kept.txt", 'a'), fake("other.txt", 'b')],
      directories: ["<folder>"],
      issues: [],
    },
    "windows",
  )
  let html = plan.review_html()
  assert_true(html.contains("&lt;folder&gt;/kept.txt"))
  assert_true(html.contains("_folder_/kept.txt"))
  assert_true(html.contains("上级目录改名"))
  assert_false(html.contains("other.txt"))
  assert_true(plan.approve().review_html().contains("已确认"))
}
