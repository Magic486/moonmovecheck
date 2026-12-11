///|
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct FileEntry {
  path : String
  size : String
  sha256 : String
}

///|
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct ScanIssue {
  path : String
  reason : String
}

///|
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct Inventory {
  files : Array[FileEntry]
  directories : Array[String]
  issues : Array[ScanIssue]
}

///|
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct DirectoryMove {
  source : String
  target : String
}

///|
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct FileMove {
  source : FileEntry
  target : String
}

///|
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct MovePlan {
  version : Int32
  profile : String
  approved : Bool
  directories : Array[DirectoryMove]
  files : Array[FileMove]
}

///|
#derive(Debug)
pub suberror MoveError {
  InvalidInventory(String)
  InvalidPlan(String)
  Unapproved
}

///|
pub fn Inventory::decode(text : String) -> Inventory raise {
  @json.from_json(@json.parse(text, reject_duplicate_keys=true))
}

///|
pub fn MovePlan::decode(text : String) -> MovePlan raise {
  let plan : MovePlan = @json.from_json(
    @json.parse(text, reject_duplicate_keys=true),
  )
  validate_plan(plan)
  plan
}

///|
pub fn MovePlan::approve(self : MovePlan) -> MovePlan raise MoveError {
  validate_plan(self)
  { ..self, approved: true, }
}
