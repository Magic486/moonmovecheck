///|
fn escape(value : String) -> String {
  value
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
  .replace_all(old="\"", new="&quot;")
}

///|
fn path_section(
  out : StringBuilder,
  heading : String,
  paths : Array[String],
) -> Unit {
  if paths.is_empty() {
    return
  }
  out.write_string("<h2>\{heading}</h2><ul>")
  for path in paths {
    out.write_string("<li><code>\{escape(path)}</code></li>")
  }
  out.write_string("</ul>")
}

///|
fn issue_section(
  out : StringBuilder,
  heading : String,
  issues : Array[ScanIssue],
) -> Unit {
  if issues.is_empty() {
    return
  }
  out.write_string("<h2>\{heading}</h2><ul>")
  for issue in issues {
    out.write_string(
      "<li><code>\{escape(issue.path)}</code> \{escape(issue.reason)}</li>",
    )
  }
  out.write_string("</ul>")
}

///|
pub fn Report::to_html(self : Report) -> String {
  let out = StringBuilder()
  out.write_string(
    (
      #|<!doctype html>
      #|<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>文件搬家验收</title>
      #|<style>body{font:16px system-ui,sans-serif;max-width:68rem;margin:2rem auto;padding:0 1rem;color:#18273b;background:#f7f9fc}table{width:100%;border-collapse:collapse;background:#fff}th,td{text-align:left;vertical-align:top;padding:.65rem;border-bottom:1px solid #dce4ee}code{overflow-wrap:anywhere;white-space:pre-wrap}.ok{color:#155e41}.attention{color:#963515}summary{cursor:pointer;margin:1rem 0}</style>
      #|<main><h1>文件搬家验收</h1>
    ),
  )
  let state = if self.complete {
    "验收通过"
  } else {
    "还有文件需要处理"
  }
  let color = if self.complete { "ok" } else { "attention" }
  out.write_string(
    "<p class=\"\{color}\"><strong>\{state}</strong> · \{self.matched} / \{self.files.length()} 份文件内容一致</p>",
  )
  if !self.files.is_empty() {
    out.write_string(
      "<details\{if self.complete { "" } else { " open" }}><summary>逐份查看文件</summary><table><thead><tr><th>源文件<th>预期目标<th>结果<th>相同内容的位置</thead><tbody>",
    )
    for entry in self.files {
      let status = match entry.status {
        "matched" => "一致"
        "different" => "内容不一致"
        "blocked" => "目标名称或位置被占用"
        "unreadable" => "未能读取"
        "elsewhere" => "相同内容在其他位置"
        "missing" => "缺失"
        _ => entry.status
      }
      let candidates = entry.candidates.join("\n")
      let omitted = entry.candidate_count - entry.candidates.length()
      let remainder = if omitted > 0 { "\n还有 \{omitted} 项" } else { "" }
      out.write_string(
        "<tr><td><code>\{escape(entry.source)}</code><td><code>\{escape(entry.target)}</code><td>\{escape(status)}<td><code>\{escape(candidates + remainder)}</code></tr>",
      )
    }
    out.write_string("</tbody></table></details>")
  }
  path_section(out, "缺失目录", self.missing_directories)
  path_section(out, "目标盘上的额外文件", self.extra_files)
  issue_section(out, "读取问题", self.scan_issues)
  issue_section(out, "目标路径冲突", self.target_conflicts)
  issue_section(out, "补拷问题", self.repair_issues)
  out.write_string("</main></html>")
  out.to_string()
}
