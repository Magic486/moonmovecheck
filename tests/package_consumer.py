"""Exercise the delivered files from a real archive or registry dependency."""

import argparse
import re
import subprocess
import tempfile
from pathlib import Path
from zipfile import ZipFile


PROJECT = Path(__file__).resolve().parents[1]
MODULE = "Magic486/moonmovecheck"
VERSION = re.search(r'^version\s*=\s*"([^"]+)"', (PROJECT / "moon.mod").read_text(encoding="utf-8"), re.M)[1]
CONSUMER_TEST = '''
test "consumer can approve and audit a relocated file" {
  let upper : @move.FileEntry = { path: "Report.pdf", size: "1", sha256: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }
  let lower : @move.FileEntry = { path: "report.pdf", size: "1", sha256: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" }
  let inventory : @move.Inventory = { files: [lower, upper], directories: [], issues: [] }
  let draft = @move.build_plan(inventory, "windows")
  assert_true(draft.review_html().contains("report-2.pdf"))
  let blocked = @move.preflight(draft, { files: [], directories: ["Report.pdf"], issues: [] })
  assert_false(blocked.ready)
  assert_eq(blocked.conflicts[0].path, "Report.pdf")
  let plan = draft.approve_against(inventory)
  let report = @move.audit(plan, { files: [upper, { ..lower, path: "report-2.pdf" }], directories: [], issues: [] })
  assert_true(report.complete)
  assert_eq(report.matched, 2)
  assert_true(report.to_html().contains("report-2.pdf"))
}
'''


def run(*args, root):
    subprocess.run(args, cwd=root, check=True)


def archive_consumer(root):
    run("moon", "package", root=PROJECT)
    archive = PROJECT / f"_build/publish/Magic486-moonmovecheck-{VERSION}.zip"
    library = root / "library"
    library.mkdir()
    with ZipFile(archive) as package:
        names = set(package.namelist())
        required = {
            "moon.mod", "moon.pkg", "pkg.generated.mbti", "model.mbt", "plan.mbt",
            "verify.mbt", "html.mbt", "preflight.mbt", "cmd/main/main.mbt",
            "cmd/main/recovery.mbt", "bin/filesystem.cjs",
            "bin/moonmovecheck.cjs", "README.md", "LICENSE",
        }
        assert required <= names, required - names
        excluded = {".git", ".github", ".local", ".moon", "_build", "credentials.json", "node_modules"}
        for name in names:
            assert (library / name).resolve().is_relative_to(library), name
            assert excluded.isdisjoint(Path(name).parts), name
        package.extractall(library)
    run("moon", "build", "--target", "js", "--deny-warn", root=library)
    run("node", "tests/e2e.cjs", root=library)
    (root / "moon.work").write_text('members = ["library", "consumer"]\n', encoding="utf-8")
    print(f"Checked {len(names)} archive entries and ran the packaged CLI.", flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--registry", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="moonmovecheck-consumer-") as temporary:
        root = Path(temporary).resolve()
        consumer = root / "consumer"
        consumer.mkdir()
        config = consumer / "moon.mod"
        config.write_text('name = "consumer/relocation-check"\n', encoding="utf-8")
        if args.registry:
            run("moon", "add", f"{MODULE}@{VERSION}", root=consumer)
            assert f'"{MODULE}@{VERSION}"' in config.read_text(encoding="utf-8")
        else:
            archive_consumer(root)
            with config.open("a", encoding="utf-8") as handle:
                handle.write(f'import {{ "{MODULE}@{VERSION}" }}\n')
        (consumer / "moon.pkg").write_text(f'import {{ "{MODULE}" @move }} for "test"\n', encoding="utf-8")
        (consumer / "consumer_test.mbt").write_text(CONSUMER_TEST, encoding="utf-8")
        run("moon", "test", "--target", "js", "--deny-warn", root=consumer)
        source = "Mooncakes registry" if args.registry else "local distribution archive"
        print(f"Independent consumer passed for {MODULE}@{VERSION} from {source}.")


if __name__ == "__main__":
    main()
