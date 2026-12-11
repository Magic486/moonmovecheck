///|
fn join_path(parent : String, name : String) -> String {
  if parent == "" {
    name
  } else {
    parent + "/" + name
  }
}

///|
fn components(path : String) -> Array[String] {
  path.split("/").map(part => part.to_owned()).to_array()
}

///|
fn valid_relative(path : String) -> Bool {
  components(path).all(part => {
    part != "" && part != "." && part != ".." && !part.contains("\u{0000}")
  })
}

///|
fn file_identity(file : FileEntry) -> String {
  file.size + ":" + file.sha256
}

///|
fn valid_fingerprint(file : FileEntry) -> Bool {
  file.size.length() > 0 &&
  (file.size == "0" || !file.size.has_prefix("0")) &&
  file.size.iter().all(c => c >= '0' && c <= '9') &&
  file.sha256.length() == 64 &&
  file.sha256.iter().all(c => (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))
}

///|
fn windows_name(name : String) -> String {
  let clean = StringBuilder()
  for char in name {
    match char {
      '<' | '>' | ':' | '"' | '\\' | '|' | '?' | '*' => clean.write_char('_')
      _ =>
        if char < '\u{0020}' {
          clean.write_char('_')
        } else {
          clean.write_char(char)
        }
    }
  }
  let chars = clean.to_string().iter().to_array()
  while chars.last() is Some('.') || chars.last() is Some(' ') {
    ignore(chars.pop())
  }
  let result = if chars.is_empty() {
    "_"
  } else {
    String::from_iter(chars.iter())
  }
  let stem = result
    .split(".")
    .next()
    .unwrap_or(result[:])
    .trim_end()
    .to_owned()
    .to_upper()
  match stem {
    "CON"
    | "PRN"
    | "AUX"
    | "NUL"
    | "CLOCK$"
    | "CONIN$"
    | "CONOUT$"
    | "COM1"
    | "COM2"
    | "COM3"
    | "COM4"
    | "COM5"
    | "COM6"
    | "COM7"
    | "COM8"
    | "COM9"
    | "LPT1"
    | "LPT2"
    | "LPT3"
    | "LPT4"
    | "LPT5"
    | "LPT6"
    | "LPT7"
    | "LPT8"
    | "LPT9"
    | "COM¹"
    | "COM²"
    | "COM³"
    | "LPT¹"
    | "LPT²"
    | "LPT³" => "_" + result
    _ => result
  }
}

///|
fn key(path : String, profile : String) -> String {
  if profile == "posix" {
    path
  } else {
    path.to_upper()
  }
}

///|
fn parent_path(path : String) -> String {
  let pieces = components(path)
  pieces[:pieces.length() - 1].join("/")
}

///|
fn leaf(path : String) -> String {
  let parts = components(path)
  parts[parts.length() - 1]
}

///|
fn compatible_name(name : String, profile : String) -> Bool {
  profile == "posix" || (name.length() <= 255 && windows_name(name) == name)
}

///|
fn validate_inventory(
  inv : Inventory,
  allow_issues : Bool,
) -> Unit raise MoveError {
  if !allow_issues && !inv.issues.is_empty() {
    let first = inv.issues[0]
    raise InvalidInventory(
      "incomplete source inventory at \{first.path}: \{first.reason}",
    )
  }
  for file in inv.files {
    guard valid_fingerprint(file) else {
      raise InvalidInventory("invalid fingerprint: " + file.path)
    }
  }
  validate_paths(inv.files.map(file => file.path), inv.directories)
}

///|
fn validate_paths(
  files : Array[String],
  directories : Array[String],
) -> Unit raise MoveError {
  let paths : Map[String, Bool] = Map([])
  for name in directories {
    guard valid_relative(name) && !paths.contains(name) else {
      raise InvalidInventory("invalid or repeated directory: " + name)
    }
    paths[name] = true
  }
  for path in files {
    guard valid_relative(path) && !paths.contains(path) else {
      raise InvalidInventory("invalid or repeated file: " + path)
    }
    paths[path] = false
  }
  for path, _ in paths {
    let parent = parent_path(path)
    guard parent == "" || paths.get(parent) == Some(true) else {
      raise InvalidInventory("missing parent directory for: " + path)
    }
  }
}

///|
fn is_profile(profile : String) -> Bool {
  profile == "windows" || profile == "fat32" || profile == "posix"
}

///|
fn check_size(file : FileEntry, profile : String) -> Unit raise MoveError {
  if profile == "fat32" &&
    (
      file.size.length() > 10 ||
      (file.size.length() == 10 && file.size > "4294967295")
    ) {
    raise InvalidPlan(
      "FAT32 cannot store this file at its current size: " + file.path,
    )
  }
}

///|
fn validate_plan(plan : MovePlan) -> Unit raise MoveError {
  guard plan.version == 1 && is_profile(plan.profile) else {
    raise InvalidPlan("unsupported plan version or target profile")
  }
  validate_inventory(
    {
      files: plan.files.map(entry => entry.source),
      directories: plan.directories.map(entry => entry.source),
      issues: [],
    },
    false,
  )
  let used : Set[String] = Set([])
  let directory_targets : Map[String, String] = { "": "" }
  for entry in plan.directories {
    directory_targets[entry.source] = entry.target
  }
  let validate_target = fn(source : String, target : String) raise MoveError {
    let target_key = key(target, plan.profile)
    guard valid_relative(target) &&
      components(target).all(part => compatible_name(part, plan.profile)) &&
      !used.contains(target_key) else {
      raise InvalidPlan("invalid or colliding target: " + target)
    }
    guard directory_targets.get(parent_path(source)) ==
      Some(parent_path(target)) else {
      raise InvalidPlan(
        "target must retain the mapped parent directory: " + target,
      )
    }
    used.insert(target_key)
  }
  for entry in plan.directories {
    validate_target(entry.source, entry.target)
  }
  for entry in plan.files {
    check_size(entry.source, plan.profile)
    validate_target(entry.source.path, entry.target)
  }
}

///|
fn suffixed(name : String, count : Int32, directory : Bool) -> String {
  let parts = name.split(".").map(part => part.to_owned()).to_array()
  if directory || parts.length() == 1 || (parts.length() == 2 && parts[0] == "") {
    name + "-\{count}"
  } else {
    let last = parts.length() - 1
    parts[:last].join(".") + "-\{count}." + parts[last]
  }
}

///|
pub fn build_plan(
  source : Inventory,
  profile : String,
) -> MovePlan raise MoveError {
  guard is_profile(profile) else {
    raise InvalidPlan("unknown target profile: " + profile)
  }
  validate_inventory(source, false)
  let paths : Map[String, FileEntry?] = Map([])
  let order : Array[String] = []
  for directory in source.directories {
    paths[directory] = None
    order.push(directory)
  }
  for file in source.files {
    check_size(file, profile)
    paths[file.path] = Some(file)
    order.push(file.path)
  }
  order.sort()
  // Preserve an original compatible spelling before allocating renamed siblings.
  let preferred : Map[String, String] = Map([])
  for path in order {
    let name = leaf(path)
    let identity = join_path(parent_path(path), key(name, profile))
    if compatible_name(name, profile) && !preferred.contains(identity) {
      preferred[identity] = path
    }
  }
  let directory_targets : Map[String, String] = { "": "" }
  let reserved : Set[String] = Set([])
  let dirs : Array[DirectoryMove] = []
  let files : Array[FileMove] = []
  for path in order {
    let original = leaf(path)
    let file = paths[path]
    let source_parent = parent_path(path)
    let parent = directory_targets[source_parent]
    let identity = join_path(source_parent, key(original, profile))
    let mut entry = join_path(parent, original)
    if preferred.get(identity) != Some(path) {
      let clean = windows_name(original)
      let name = if clean.length() <= 240 {
        clean
      } else {
        windows_name(String::from_iter(clean.iter().take(120)))
      }
      let mut proposal = name
      let mut suffix = 2
      while preferred.contains(join_path(source_parent, key(proposal, profile))) ||
            reserved.contains(key(join_path(parent, proposal), profile)) {
        proposal = suffixed(name, suffix, file is None)
        suffix += 1
      }
      entry = join_path(parent, proposal)
    }
    reserved.insert(key(entry, profile))
    match file {
      None => {
        directory_targets[path] = entry
        dirs.push({ source: path, target: entry, })
      }
      Some(source) => files.push({ source, target: entry, })
    }
  }
  let plan : MovePlan = {
    version: 1,
    profile,
    approved: false,
    directories: dirs,
    files,
  }
  validate_plan(plan)
  plan
}
