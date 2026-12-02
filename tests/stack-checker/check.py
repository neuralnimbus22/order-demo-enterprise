#!/usr/bin/env python3
"""Config-driven stack checker.

Every check is a data entry in checks.json. This file is the only logic: it
calls each URL, judges the answer, prints one line per check, and writes
results.json plus a JUnit report. Exits 1 if any check fails.

Usage:
    python3 check.py [checks.json] [--out DIR]

Standard library only, so any python:3 image can run it.
"""
import argparse
import datetime
import json
import os
import sys
import time
import urllib.error
import urllib.request
from xml.etree import ElementTree as ET


def run_check(check, services, timeout):
    url = services[check["service"]].rstrip("/") + check["path"]
    expected = check.get("expect_status", 200)
    status, body, error = None, b"", None
    started = time.monotonic()
    try:
        request = urllib.request.Request(url, headers={"Accept": "application/json"})
        with urllib.request.urlopen(request, timeout=timeout) as response:
            status, body = response.status, response.read()
    except urllib.error.HTTPError as http_error:  # 4xx and 5xx still carry a status and a body
        status, body = http_error.code, http_error.read()
    except Exception as other:  # refused, DNS, timeout
        error = f"{type(other).__name__}: {other}"
    elapsed_ms = round((time.monotonic() - started) * 1000)

    problems = []
    if error:
        problems.append(error)
    elif status != expected:
        problems.append(f"expected HTTP {expected}, got {status}")
    elif "expect_json" in check or check.get("expect_non_empty_list"):
        try:
            parsed = json.loads(body or b"null")
        except ValueError:
            parsed, problems = None, ["the body is not JSON"]
        if not problems:
            for key, value in check.get("expect_json", {}).items():
                if not isinstance(parsed, dict) or parsed.get(key) != value:
                    problems.append(f'expected "{key}": "{value}" in the body')
            if check.get("expect_non_empty_list") and not (isinstance(parsed, list) and parsed):
                problems.append("expected a non-empty JSON list")

    return {
        "name": check["name"],
        "url": url,
        "expected_status": expected,
        "status": status,
        "ms": elapsed_ms,
        "passed": not problems,
        "problem": "; ".join(problems) or None,
    }


def write_junit(results, path):
    failed = [r for r in results["checks"] if not r["passed"]]
    suite = ET.Element(
        "testsuite",
        name="stack-checker",
        tests=str(len(results["checks"])),
        failures=str(len(failed)),
        time=f'{sum(r["ms"] for r in results["checks"]) / 1000:.3f}',
        timestamp=results["checked_at"],
    )
    for r in results["checks"]:
        case = ET.SubElement(suite, "testcase", classname="stack-checker", name=r["name"], time=f'{r["ms"] / 1000:.3f}')
        if not r["passed"]:
            failure = ET.SubElement(case, "failure", message=r["problem"])
            failure.text = f'GET {r["url"]}'
    root = ET.Element("testsuites", name="stack-checker")
    root.append(suite)
    ET.ElementTree(root).write(path, encoding="utf-8", xml_declaration=True)


def main():
    parser = argparse.ArgumentParser(description="Run the checks in a config file.")
    parser.add_argument("config", nargs="?", default="checks.json")
    parser.add_argument("--out", default="results", help="folder for results.json and junit.xml")
    args = parser.parse_args()

    with open(args.config) as handle:
        config = json.load(handle)
    timeout = config.get("timeout_seconds", 5)

    checks = [run_check(check, config["services"], timeout) for check in config["checks"]]
    passed = sum(1 for c in checks if c["passed"])
    results = {
        "checked_at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "status": "passed" if passed == len(checks) else "failed",
        "passed": passed,
        "failed": len(checks) - passed,
        "checks": checks,
    }

    width = max(len(c["name"]) for c in checks)
    for c in checks:
        mark = "PASS" if c["passed"] else "FAIL"
        code = str(c["status"]) if c["status"] is not None else "---"
        line = f'{mark}  {c["name"]:<{width}}  {code:>3}  {c["ms"]:>5} ms'
        print(line + (f'  {c["problem"]}' if c["problem"] else ""))
    print(f'\n{passed} of {len(checks)} checks passed')

    os.makedirs(args.out, exist_ok=True)
    with open(os.path.join(args.out, "results.json"), "w") as handle:
        json.dump(results, handle, indent=2)
    write_junit(results, os.path.join(args.out, "junit.xml"))
    return 0 if results["status"] == "passed" else 1


if __name__ == "__main__":
    sys.exit(main())
