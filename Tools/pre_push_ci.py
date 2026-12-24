#!/usr/bin/env python3
"""Is CI on the commit a push to `main` builds on actually green? The decision behind `.githooks/pre-push`.

The hook used to ask GitHub for the *completed* runs of the target commit and refuse only on a failure.
Everything else passed: no runs at all (GitHub had disabled the fork's workflows, AGENT_RULES), runs still
queued or in progress, runs parked at `action_required`, runs that had not registered yet. That is the
"failures == 0" poll AGENTS.md forbids (I18N_CI_PLAN T9). Now a commit is green only when

1. every workflow a push of that commit to `main` starts has a run: the roster is read from the
   workflows' own `on.push` triggers and path filters at that commit, against the files the commit
   changed (first parent), so it is a floor for exactly the paths touched;
2. every run of the commit on `main`, expected or not, has completed with `success`;
3. a second poll a few seconds later shows the same runs, so a roster that is still registering is not
   mistaken for a finished one.

"No runs", "still running", "cancelled", "skipped" and "action_required" are findings of their own, never
green. So is not being able to ask (no `gh`, no network, the commit not fetched): the hook says which.

Limit, said so whoever holds a failure can tell whose it is: GitHub evaluates path filters over the whole
push that created the commit, which this cannot see; the roster uses the commit's own first-parent diff,
so it can be smaller than what really ran. Every run that did start is still checked.

Usage:
    pre_push_ci.py --repo OWNER/NAME --sha SHA [--branch main] [--settle SECONDS]
Exit 0 green, 1 not green, 2 not verifiable. The settle time defaults to $NOOP_PRE_PUSH_SETTLE_SECONDS or 5.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path

import ci_workflows as cw

PENDING_STATUSES = {"queued", "in_progress", "waiting", "requested", "pending"}
RED_CONCLUSIONS = {"failure", "timed_out", "startup_failure"}


@dataclass
class Verdict:
    green: bool
    headline: str
    findings: list[str] = field(default_factory=list)
    run_ids: frozenset = frozenset()


def expected_workflows(tree: cw.Tree, changed: list[str], branch: str = "main") -> dict[str, str]:
    """{workflow path: name} for every workflow a push of `changed` to `branch` starts."""
    return {path: wf.name for path, wf in sorted(cw.load_workflows(tree).items())
            if wf.runs_on_push(branch, changed)}


def _workflow_path(run: dict) -> str:
    return str(run.get("path") or run.get("name") or "?").split("@", 1)[0]


def latest_runs(runs: list[dict], sha: str, branch: str) -> dict[str, dict]:
    """The newest run per workflow for this commit on this branch."""
    out: dict[str, dict] = {}
    for run in runs:
        if run.get("head_sha") != sha or run.get("head_branch") != branch:
            continue
        key = _workflow_path(run)
        if key not in out or int(run.get("id", 0)) > int(out[key].get("id", 0)):
            out[key] = run
    return out


def evaluate(expected: dict[str, str], runs: list[dict], sha: str, branch: str = "main") -> Verdict:
    latest = latest_runs(runs, sha, branch)
    ids = frozenset(int(r.get("id", 0)) for r in latest.values())
    if not latest:
        if not expected:
            return Verdict(True, "no workflow starts on a push of these paths", run_ids=ids)
        return Verdict(False, "GitHub shows no workflow runs at all for this commit; Actions may be "
                              "disabled on the fork (docs/fork/AGENT_RULES.md, 'Do not assume a push ran CI')",
                       [f"no run: {name} ({path})" for path, name in expected.items()], ids)

    red, pending, other, missing = [], [], [], []
    for path, name in expected.items():
        if path not in latest:
            missing.append(f"no run registered: {name} ({path}), which a push of this commit starts")
    for path, run in sorted(latest.items()):
        label = f"{run.get('name') or path}"
        url = run.get("html_url") or ""
        status, conclusion = run.get("status"), run.get("conclusion")
        if status != "completed":
            pending.append(f"{label}: {status}" + (f"  {url}" if url else ""))
        elif conclusion in RED_CONCLUSIONS:
            red.append(f"{label}: {conclusion}" + (f"  {url}" if url else ""))
        elif conclusion != "success":
            other.append(f"{label}: {conclusion or 'no conclusion'}" + (f"  {url}" if url else ""))

    findings = red + missing + pending + other
    if red:
        headline = "CI is red"
    elif missing:
        headline = "runs are missing for workflows this commit starts"
    elif pending:
        headline = "CI has not finished; a run that has not finished is not a pass"
    elif other:
        headline = "runs ended without success (cancelled, skipped or waiting for approval)"
    else:
        return Verdict(True, f"{len(latest)} run(s) completed with success", run_ids=ids)
    return Verdict(False, headline, findings, ids)


def settle(first: Verdict, second: Verdict, seconds: float) -> Verdict:
    """Green only when the second poll is green and shows the same runs as the first."""
    if not second.green:
        return second
    if first.run_ids != second.run_ids:
        return Verdict(False, f"the runs changed between two polls {seconds:g} s apart; they are still "
                              "registering", [f"first poll {len(first.run_ids)} run(s), second "
                                              f"{len(second.run_ids)}"], second.run_ids)
    return second


# --- GitHub ------------------------------------------------------------------------------------------------

class Unverifiable(Exception):
    pass


def fetch_runs(repo: str, sha: str) -> list[dict]:
    if shutil.which("gh") is None:
        raise Unverifiable("gh is not installed, so the CI state of main cannot be checked")
    runs: list[dict] = []
    page = 1
    while True:
        proc = subprocess.run(["gh", "api", f"repos/{repo}/actions/runs?head_sha={sha}&per_page=100&page={page}"],
                              capture_output=True, text=True)
        if proc.returncode != 0:
            first = (proc.stderr.strip().splitlines() or ["no output"])[0]
            raise Unverifiable(f"could not ask GitHub for the runs ({first})")
        try:
            body = json.loads(proc.stdout)
        except json.JSONDecodeError as e:
            raise Unverifiable(f"GitHub answered something that is not JSON ({e})")
        batch = body.get("workflow_runs") or []
        runs.extend(batch)
        if not batch or len(runs) >= int(body.get("total_count", 0)):
            return runs
        page += 1


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    ap.add_argument("--repo", required=True)
    ap.add_argument("--sha", required=True)
    ap.add_argument("--branch", default="main")
    ap.add_argument("--settle", type=float,
                    default=float(os.environ.get("NOOP_PRE_PUSH_SETTLE_SECONDS", "5")))
    args = ap.parse_args(argv)
    short = args.sha[:9]

    root = Path(subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True,
                               check=True).stdout.strip())
    try:
        try:
            tree = cw.GitTree(root, args.sha)
            parents = subprocess.run(["git", "rev-list", "--parents", "-n", "1", args.sha], cwd=root,
                                     check=True, capture_output=True, text=True).stdout.split()[1:]
        except subprocess.CalledProcessError:
            raise Unverifiable(f"{short} is not in this clone; `git fetch` first, so the workflows it "
                               "starts can be read")
        changed = cw.changed_paths(root, parents[0], args.sha) if parents else tree.files()
        expected = expected_workflows(tree, changed, args.branch)
        first = evaluate(expected, fetch_runs(args.repo, args.sha), args.sha, args.branch)
        verdict = first
        if first.green and args.settle > 0:
            time.sleep(args.settle)
            verdict = settle(first, evaluate(expected, fetch_runs(args.repo, args.sha), args.sha,
                                             args.branch), args.settle)
    except Unverifiable as e:
        print(f"pre-push: CI on {args.branch} ({short}) NOT VERIFIED: {e}. Not being able to look is not "
              "a pass.", file=sys.stderr)
        return 2

    if verdict.green:
        print(f"pre-push: CI on {args.branch} ({short}) is green: {verdict.headline}.", file=sys.stderr)
        return 0
    print(f"\n  ✖ CI on {args.branch} ({short}) is not green: {verdict.headline}.\n", file=sys.stderr)
    for line in verdict.findings:
        print(f"      • {line}", file=sys.stderr)
    print(f"\n    Look:  gh run list --repo {args.repo} --branch {args.branch} --commit {args.sha}",
          file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
