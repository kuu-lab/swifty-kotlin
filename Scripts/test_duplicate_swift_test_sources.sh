#!/usr/bin/env bash
# Detect exact duplicate test sources before a full Swift test-target build.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

python3 - <<'PY'
from collections import defaultdict
from pathlib import Path
from tempfile import TemporaryDirectory
import sys

sys.path.insert(0, "Scripts")
from resolve_ci_test_sources import package_targets, REPO_ROOT


def duplicates(root, targets):
    problems = []
    for target in targets:
        if target["type"] != "test":
            continue
        name = target["name"]
        directory = root / (target.get("path") or f"Tests/{name}")
        excluded = [directory / path for path in target.get("exclude", [])]
        excluded += [directory / resource["path"] for resource in target.get("resources", [])]
        sources = target.get("sources")
        locations = [directory] if sources is None else [directory / path for path in sources]
        files = set()
        for location in locations:
            files.update(location.rglob("*.swift") if location.is_dir() else [location])

        by_bytes = defaultdict(list)
        for path in sorted(files):
            if (path.suffix != ".swift" or not path.is_file()
                    or any(path == item or item in path.parents for item in excluded)):
                continue
            content = path.read_bytes()
            if content.strip():
                by_bytes[content].append(path.relative_to(directory).as_posix())
        for paths in by_bytes.values():
            if len(paths) > 1:
                problems.append((name, paths))
    return problems


# Same source in different test modules is legal; excluded fixtures, empty
# files, and files outside an explicit source list are not compiled duplicates.
with TemporaryDirectory() as temporary:
    root = Path(temporary)
    text = "struct Example {}\n"
    for relative, content in {
        "Tests/A/Original.swift": text,
        "Tests/A/Nested/Copy.swift": text,
        "Tests/A/Excluded/Copy.swift": text,
        "Tests/A/Resources/Fixture.swift": text,
        "Tests/A/Empty.swift": "",
        "Tests/A/AnotherEmpty.swift": "",
        "CustomB/Original.swift": text,
        "CustomB/Unselected.swift": text,
    }.items():
        file = root / relative
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(content)
    targets = [
        {"type": "test", "name": "A", "exclude": ["Excluded"],
         "resources": [{"path": "Resources"}]},
        {"type": "test", "name": "B", "path": "CustomB",
         "sources": ["Original.swift"]},
    ]
    assert duplicates(root, targets) == [("A", ["Nested/Copy.swift", "Original.swift"])]
    (root / "Tests/A/Nested/Copy.swift").unlink()
    assert duplicates(root, targets) == []


problems = duplicates(REPO_ROOT, package_targets(REPO_ROOT))
for target, paths in problems:
    print(f"Duplicate Swift test sources in {target}: {', '.join(paths)}", file=sys.stderr)
if problems:
    sys.exit(1)
print("No identical nonempty Swift sources within a test target.")
PY
