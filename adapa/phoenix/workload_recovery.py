#!/usr/bin/env python3
"""ADAPA workload recovery adapter for the existing Sober Machine Kilo inventory.

Default mode is an offline plan. Execution requires a selected workload, a
PHOENIX receipt and explicit authorization to clone/build third-party code.
It never deletes a working directory, rewrites a Dockerfile, or pushes a commit.
"""
from __future__ import annotations
import argparse
import csv
import hashlib
import json
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
from fix_failed_deployments import FAILED_APPS, run_cmd  # existing repository

APPS = {app.name: app for app in FAILED_APPS}

def plan(app: str | None = None) -> dict:
    selected = [APPS[app]] if app else list(APPS.values())
    return {
        "schema": "adapa.workload-recovery/1",
        "mode": "plan",
        "targets": [a.name for a in selected],
        "tools": {name: bool(shutil.which(name)) for name in ("git", "docker")},
        "stages": ["preflight", "fresh-clone", "authorized-build", "review-log", "manual-fix"],
        "network": False,
        "notes": "Legacy Dockerfile rewrites and fallback dependency guesses are not automatic.",
    }

def gate(receipt: Path) -> dict:
    raw = receipt.read_bytes()
    with receipt.with_name("SHA256.csv").open(encoding="utf-8-sig", newline="") as f:
        matches = [row for row in csv.DictReader(f) if row["File"] == receipt.name]
    if len(matches) != 1 or hashlib.sha256(raw).hexdigest().lower() != matches[0]["SHA256"].lower():
        raise ValueError("receipt hash mismatch")
    r = json.loads(raw.decode("utf-8-sig"))
    if r.get("schema") != "adapa.phoenix.preflight/1" or r.get("mode") != "Audit":
        raise ValueError("fresh audit receipt required")
    if r.get("actions") or r.get("readiness", {}).get("status") != "PREFLIGHT_PASS":
        raise ValueError("preflight is not PASS")
    from datetime import datetime, timezone, timedelta
    now = datetime.now(timezone.utc)
    stamp = datetime.fromisoformat(r["utc"].replace("Z", "+00:00"))
    if not timedelta(0) <= now-stamp <= timedelta(hours=2):
        raise ValueError("audit must be recent")
    if any(not shutil.which(x) for x in ("git", "docker")):
        raise ValueError("git and docker are required")
    return r

def diagnose(text: str) -> list[str]:
    low = text.lower()
    notes = []
    if "module not found" in low or "no module named" in low:
        notes.append("Inspect actual imports and existing dependency manifests; do not guess packages.")
    if "permission denied" in low:
        notes.append("Inspect entrypoint executable bits and user permissions.")
    if any(s in low for s in ("out of memory", "oom", "killed")):
        notes.append("Reduce concurrent builds; inspect cgroup and memory limits before rebuilding.")
    if "no space left on device" in low:
        notes.append("Inspect host and Docker volume free space; do not prune automatically.")
    return notes or ["Review the build log manually; no automatic source rewrite."]

def execute(app: str, receipt: Path, parent: Path, timeout: int, authorized: bool) -> dict:
    if not authorized:
        raise ValueError("explicit --authorize-external-build required")
    gate(receipt)
    parent.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="adapa-recovery-", dir=parent))
    checkout = work / "source"
    selected = APPS[app]
    result = {"schema":"adapa.workload-recovery/1","mode":"diagnose","app":app,"status":"HOLD"}
    clone = run_cmd(["git","clone","--depth","1","--",selected.url,str(checkout)], timeout=timeout)
    (work / "clone.log").write_text(clone.stdout+"\n"+clone.stderr,encoding="utf-8")
    if clone.ok:
        # Docker build runs code from a third-party repository; use a disposable
        # isolated builder/VM without secrets, not the host's production Docker.
        tag = "adapa-debug-" + app + ":" + work.name.rsplit("-",1)[-1]
        build = run_cmd(["docker","build","--network=none","-t",tag,"."],cwd=checkout,timeout=timeout)
        (work / "build.log").write_text(build.stdout+"\n"+build.stderr,encoding="utf-8")
        result.update(status="BUILD_PASS" if build.ok else "BUILD_REVIEW",image=tag,
                      notes=[] if build.ok else diagnose(build.stdout+"\n"+build.stderr))
    else:
        result["notes"]=["Clone failed. Review private local log."]
    (work / "receipt.json").write_text(json.dumps(result,indent=2),encoding="utf-8")
    result["report_dir"]=str(work)
    return result

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--app",choices=sorted(APPS))
    p.add_argument("--execute",action="store_true")
    p.add_argument("--authorize-external-build",action="store_true",help="confirm use of disposable isolated builder; external code runs")
    p.add_argument("--receipt",type=Path)
    p.add_argument("--workdir",type=Path,default=Path("tmp_adapa_recovery"))
    p.add_argument("--timeout",type=int,default=300)
    a=p.parse_args()
    try:
        if a.execute:
            if not a.app or not a.receipt or not 1<=a.timeout<=3600:
                raise ValueError("select one --app, --receipt and valid timeout")
            r=execute(a.app,a.receipt,a.workdir,a.timeout,a.authorize_external_build)
        else:
            r=plan(a.app)
        print(json.dumps(r,indent=2))
        return 0 if r.get("status","BUILD_PASS")=="BUILD_PASS" else 3
    except (ValueError,OSError,KeyError,TypeError) as exc:
        print(json.dumps({"status":"HOLD","reason":str(exc)}))
        return 3

if __name__=="__main__":
    raise SystemExit(main())
