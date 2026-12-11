"""Reproduce the case-collision migration from a separate Linux host to Windows."""

import argparse
import json
import os
import re
import subprocess
import tarfile
import uuid
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SSH_FLAGS = ["-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes", "-o", "ConnectTimeout=8"]
EXPECTED = {"Report.pdf": "Report.pdf", "report.pdf": "report-2.pdf"}


def run(*command, cwd=ROOT, status=0):
    result = subprocess.run(command, cwd=cwd, text=True, encoding="utf-8", errors="replace",
                            capture_output=True, timeout=120)
    if result.returncode != status:
        raise RuntimeError(f"{command[0]} exited {result.returncode}: {result.stderr}\n{result.stdout}")
    return result.stdout.strip()


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def save_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def roundtrip(host):
    work = ROOT / "_build" / f"ssh-roundtrip-{uuid.uuid4().hex[:8]}"
    checkout = work / "release-source"
    target = work / "windows-target"
    checkout.mkdir(parents=True)
    target.mkdir()
    commit = run("git", "rev-parse", "HEAD")
    snapshot = work / "source.tar"
    run("git", "archive", "--format=tar", f"--output={snapshot}", commit)
    with tarfile.open(snapshot) as source:
        source.extractall(checkout, filter="data")
    run("moon", "build", "--target", "js", "--deny-warn", cwd=checkout)
    bundle = work / "runner.tar.gz"
    with tarfile.open(bundle, "w:gz") as payload:
        for name in ["bin/filesystem.cjs", "bin/moonmovecheck.cjs", "_build/js/debug/build/cmd/main/main.js"]:
            payload.add(checkout / name, arcname=name)

    def ssh(command):
        return run("ssh", *SSH_FLAGS, host, command)

    def copy(source, destination):
        run("scp", "-q", *SSH_FLAGS, source, destination)

    def cli(*args, status=0):
        return run("node", str(checkout / "bin" / "moonmovecheck.cjs"), *args, status=status)

    remote = ssh("mktemp -d /tmp/moonmovecheck-e2e.XXXXXXXX")
    if not re.fullmatch(r"/tmp/moonmovecheck-e2e\.[A-Za-z0-9]+", remote):
        raise RuntimeError("Unexpected remote fixture location")
    try:
        copy(str(bundle), f"{host}:{remote}/runner.tar.gz")
        linux = ssh(
            f"set -eu; cd {remote}; tar -xzf runner.tar.gz; mkdir originals mapped; "
            "test $(uname -s) = Linux; uname -sm; node --version; stat -f -c '%T' .; "
            "printf 'UPPER Linux original\\n' > originals/Report.pdf; "
            "printf 'lower Linux original\\n' > originals/report.pdf; "
            "test $(find originals -type f | wc -l) -eq 2; "
            "sha256sum originals/* > source-sha256.txt; "
            "node bin/moonmovecheck.cjs scan originals source.json; "
            "node bin/moonmovecheck.cjs plan source.json windows draft.json"
        ).splitlines()
        for name in ("source.json", "draft.json", "source-sha256.txt"):
            copy(f"{host}:{remote}/{name}", str(work / name))
        draft = read_json(work / "draft.json")
        assert not draft["approved"]
        assert {entry["source"]["path"]: entry["target"] for entry in draft["files"]} == EXPECTED
        cli("preview", str(work / "draft.json"), str(work / "review.html"))

        # The existing same-name directory must be reported before any transfer.
        blocker = target / "Report.pdf"
        blocker.mkdir()
        preflight = json.loads(cli("preflight", str(work / "draft.json"), str(target), status=1))
        assert not preflight["ready"]
        assert [issue["path"] for issue in preflight["conflicts"]] == ["Report.pdf"]
        assert blocker.is_dir()
        blocker.rmdir()
        assert json.loads(cli("preflight", str(work / "draft.json"), str(target)))["ready"]
        cli("approve", str(work / "draft.json"), str(work / "approved.json"),
            "--inventory", str(work / "source.json"))
        copy(str(work / "approved.json"), f"{host}:{remote}/approved.json")
        prepared = json.loads(ssh(f"cd {remote} && node bin/moonmovecheck.cjs repair approved.json originals mapped"))
        assert prepared["complete"] and prepared["matched"] == len(EXPECTED)
        for name in EXPECTED.values():
            copy(f"{host}:{remote}/mapped/{name}", str(target / name))

        result = json.loads(cli("verify", str(work / "approved.json"), str(target),
                                "--html", str(work / "report.html")))
        assert (target / "REPORT.PDF").exists()
        assert result["complete"] and result["matched"] == len(EXPECTED)
        native = run("pwsh", "-NoProfile", "-Command", f"(Get-Volume -DriveLetter '{target.drive[0]}').FileSystem")
        assert native == "NTFS", native
        source_hashes = {name.split("/")[-1]: digest for digest, name in
                         (line.split() for line in (work / "source-sha256.txt").read_text().splitlines())}
        assert len(set(source_hashes.values())) == len(EXPECTED)
        for source, destination in EXPECTED.items():
            path = str(target / destination).replace("'", "''")
            digest = run("pwsh", "-NoProfile", "-Command", f"(Get-FileHash -LiteralPath '{path}' -Algorithm SHA256).Hash")
            assert digest.lower() == source_hashes[source]
        save_json(work / "report.json", result)
        save_json(work / "evidence.json", {
            "commit": commit,
            "linux_platform": linux[0], "linux_node": linux[1], "linux_filesystem": linux[2],
            "windows_node": run("node", "--version"), "windows_filesystem": native,
            "target_case_insensitive": True, "blocked_preflight": preflight["conflicts"],
            "approved_mapping": EXPECTED, "matched": result["matched"],
            "independent_sha256_match": True,
        })
        print(f"Cross-host fixture passed: {result['matched']} files; independent SHA-256 matched.")
        print(work)
    finally:
        ssh(f"rm -r -- {remote}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", required=True, help="Configured and trusted Linux SSH alias")
    args = parser.parse_args()
    if os.name != "nt" or not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]*", args.host):
        parser.error("requires Windows and a valid SSH alias")
    roundtrip(args.host)
