#!/usr/bin/env python3
"""Verify that .github/workflows/ci.yml covers every test target and Lean check."""

from __future__ import annotations

import os
import pathlib
import re
import subprocess
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent


def parse_package_test_targets(package_swift: str) -> list[str]:
    return re.findall(r'\.testTarget\s*\(\s*name:\s*"([^"]+)"', package_swift)


def parse_ci_shards(ci_yml: str) -> tuple[list[str], list[str], set[str]]:
    built_targets: list[str] = []
    lean_modules: list[str] = []
    lean_enabled_modules: set[str] = set()

    for match in re.finditer(r'^\s*KSWIFTK_CI_TEST_TARGETS:\s*([^\n#]+)', ci_yml, re.MULTILINE):
        raw = match.group(1).strip().strip('"').strip("'")
        if not raw or raw == "none" or "${{" in raw:
            continue
        built_targets.extend(item.strip() for item in raw.split(",") if item.strip())

    current_targets: list[str] | None = None
    current_modules: list[str] | None = None
    for line in ci_yml.splitlines():
        stripped = line.split("#", 1)[0].strip()
        if stripped.startswith("- name:"):
            current_targets = None
            current_modules = None
        elif stripped.startswith("test_targets:"):
            raw = stripped.split(":", 1)[1].strip().strip('"').strip("'")
            current_targets = [t.strip() for t in raw.split(",") if t.strip()]
        elif stripped.startswith("lean_check_modules:"):
            raw = stripped.split(":", 1)[1].strip().strip('"').strip("'")
            current_modules = [m.strip() for m in raw.split(",") if m.strip()]
        elif stripped.startswith("needs_lean:") and current_targets is not None and current_modules is not None:
            needs_lean = stripped.split(":", 1)[1].strip().lower() == "true"
            built_targets.extend(current_targets)
            lean_modules.extend(current_modules)
            if needs_lean:
                lean_enabled_modules.update(current_modules)
            current_targets = None
            current_modules = None

    return built_targets, lean_modules, lean_enabled_modules


def discover_lean_check_modules() -> tuple[set[str], set[str]]:
    env = os.environ.copy()
    env["LEANCHECK_DRY_RUN"] = "1"
    env["SWIFT_BUILD_SYSTEM"] = "swiftbuild"
    env.pop("LEAN_CHECK_MODULES", None)
    result = subprocess.run(
        ["bash", "Scripts/check_lean.sh", "--skip-build"],
        cwd=REPO_ROOT,
        env=env,
        capture_output=True,
        text=True,
        check=True,
    )
    modules: set[str] = set()
    oracle_modules: set[str] = set()
    for line in result.stdout.splitlines():
        match = re.match(r'^\s*module=(\S+)\s+env=\[(.*?)\]', line)
        if not match:
            continue
        module, env_str = match.group(1), match.group(2)
        modules.add(module)
        if "_ORACLE=" in env_str:
            oracle_modules.add(module)
    return modules, oracle_modules


def find_duplicates(items: list[str]) -> list[str]:
    seen: set[str] = set()
    dups: list[str] = []
    for item in items:
        if item in seen and item not in dups:
            dups.append(item)
        seen.add(item)
    return dups


def main() -> int:
    package_swift = (REPO_ROOT / "Package.swift").read_text(encoding="utf-8")
    ci_yml = (REPO_ROOT / ".github/workflows/ci.yml").read_text(encoding="utf-8")

    package_targets = parse_package_test_targets(package_swift)
    built_targets, ci_lean_modules, lean_enabled_modules = parse_ci_shards(ci_yml)
    required_lean_modules, oracle_modules = discover_lean_check_modules()

    errors: list[str] = []

    dup_built = find_duplicates(built_targets)
    if dup_built:
        errors.append(f"Duplicate CI test targets: {', '.join(dup_built)}")

    missing_targets = sorted(set(package_targets) - set(built_targets))
    if missing_targets:
        errors.append(
            f"Package.swift test targets missing from .github/workflows/ci.yml: {', '.join(missing_targets)}"
        )

    extra_targets = sorted(set(built_targets) - set(package_targets))
    if extra_targets:
        errors.append(
            f"Unknown CI test targets not in Package.swift: {', '.join(extra_targets)}"
        )

    dup_lean = find_duplicates(ci_lean_modules)
    if dup_lean:
        errors.append(f"Duplicate CI LEAN_CHECK_MODULES entries: {', '.join(dup_lean)}")

    missing_lean = sorted(required_lean_modules - set(ci_lean_modules))
    if missing_lean:
        errors.append(
            f"Scripts/lean_checks modules missing from .github/workflows/ci.yml shards: {', '.join(missing_lean)}"
        )

    missing_oracle_lean = sorted(oracle_modules - lean_enabled_modules)
    if missing_oracle_lean:
        errors.append(
            f"Oracle Lean check modules in shards with needs_lean=false: {', '.join(missing_oracle_lean)}"
        )

    if errors:
        for error in errors:
            print(f"ERROR: {error}", file=sys.stderr)
        return 1

    print(
        f"CI test shard coverage OK: {len(built_targets)} test targets, "
        f"{len(required_lean_modules)} Lean check modules "
        f"({len(oracle_modules)} oracle-backed)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
