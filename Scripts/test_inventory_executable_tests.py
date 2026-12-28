#!/usr/bin/env python3
"""Focused regression tests: exact Git snapshot, conservative classification, receipts."""
import copy
import json
import os
import subprocess
import sys
import tempfile
import unittest
import zlib
from unittest.mock import patch
from pathlib import Path

from inventory_executable_tests import MARKERS, audit_file, inventory, methods, read_blobs, record, sha, swift_mask

SWIFT = '''@Suite
struct Examples {
    @Test
    func literal() throws {
        let source = """
        fun main() { println(42) }
        """
        try assertKotlinOutput(source, moduleName: "Literal", expected: "42\\n")
    }

    @Test func shared() throws {
        let source = try diffCaseSource("shared.kt", file: #filePath)
        try assertKotlinOutput(source, moduleName: "Fixture", expected: "42\\n")
    }

    @Test
    func sourceOnly() throws {
        let source = """
        fun main() { println(42) }
        """
        try assertKotlinOutput(source, moduleName: "SourceOnly", expected: "42\\n", allowDefaultStdlibLibrary: false)
    }

    @Test(arguments: [0, 2])
    func matrix(opt: Int) throws {
        try assertKotlinOutput("fun main() {}", moduleName: "Matrix", expected: "")
    }

    @Test
    func mixed() throws {
        let source = try diffCaseSource("shared.kt")
        try assertKotlinOutput(source, moduleName: "Fixture", expected: "42\\n")
        #expect(abiCalls.contains("example"))
    }

    @Test
    func missingFixture() throws {
        let source = try diffCaseSource("missing.kt")
        try assertKotlinOutput(source, moduleName: "Fixture", expected: "42\\n")
    }

    @Test
    func missingModuleName() throws {
        let source = try diffCaseSource("shared.kt")
        try assertKotlinOutput(source, expected: "42\\n")
    }

    @Test
    func ignored() {
        // assertKotlinOutput("example")
        let string = "diffCaseSource"
        /* runRuntimeParity */
    }

    @Test
    func multilineExpected() throws {
        try assertKotlinOutput(
            """
            fun main() { println(42) }
            """,
            moduleName: "Multiline",
            expected: """
            42
            """ + "\\n"
        )
    }
}
'''
ROOT = "Tests/CompilerBackendTests/Examples.swift"
FIXTURE = "Tests/SharedFixtures/Kotlin/shared.kt"
DESTINATION = "Scripts/diff_cases/test.kt"
KOTLIN = "fun main() { println(42) }"


class InventoryTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.repo = Path(self.tmp.name)
        self.git("init", "-q")
        self.write(ROOT, SWIFT)
        self.write(FIXTURE, KOTLIN)
        self.write(DESTINATION, KOTLIN)
        self.write("Tests/CompilerBackendTests/Fixtures/not_a_test.swift", SWIFT)
        self.write("Tests/CompilerCoreTests/Contract.swift", SWIFT)
        self.git("add", ".")
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.invalid", "commit", "-qm", "fixture")
        self.pin = self.git("rev-parse", "HEAD").strip()

    def git(self, *args):
        return subprocess.check_output(["git", "-C", str(self.repo), *args], text=True)

    def write(self, path, body):
        target = self.repo / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(body, encoding="utf-8")

    def audit(self, receipts=()):
        return inventory(str(self.repo), self.pin, receipts)

    def test_read_blobs_streams_exact_sorted_deduplicated_git_objects(self):
        contents = ["", "first\nsecond\n", "π🚋\n"]
        oids = [subprocess.check_output(["git", "-C", str(self.repo), "hash-object",
                                        "-w", "--stdin"], input=text.encode()).decode().strip()
                for text in contents]
        actual_popen = subprocess.Popen
        processes, requests = [], []

        def observe(*args, **kwargs):
            requests.append(kwargs["stdin"])
            process = actual_popen(*args, **kwargs)
            processes.append(process)
            return process

        with patch("inventory_executable_tests.subprocess.Popen", side_effect=observe):
            result = read_blobs(str(self.repo), [oids[2], oids[0], oids[1], oids[2]])
        self.assertEqual(result, dict(zip(oids, contents)))
        self.assertEqual(list(result), sorted(oids))
        self.assertEqual(len(processes), 1)
        self.assertEqual(processes[0].returncode, 0)
        self.assertTrue(processes[0].stdout.closed)
        self.assertNotEqual(requests[0], subprocess.PIPE)
        self.assertTrue(requests[0].closed)
        with self.assertRaises(ValueError):
            read_blobs(str(self.repo), [oids[0], "0" * 40])

    def test_content_oid_matches_real_git_in_both_object_formats(self):
        for object_format in ("sha1", "sha256"):
            with self.subTest(object_format=object_format), tempfile.TemporaryDirectory() as owned:
                repo = Path(owned)
                def git(*args):
                    return subprocess.check_output(["git", "-C", str(repo), *args])
                git("init", "-q", "--object-format=" + object_format)
                marker_free = "Tests/CompilerCoreTests/Ordinary.swift"
                originals = {ROOT: SWIFT, FIXTURE: KOTLIN, DESTINATION: KOTLIN,
                             marker_free: "// ordinary source without wrappers\n"}
                for name, text in originals.items():
                    path = repo / name
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text(text, encoding="utf-8")
                git("add", ".")
                git("-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                    "commit", "-qm", "owned fixture")
                pin = git("rev-parse", "HEAD").decode().strip()
                before = inventory(str(repo), pin, [])
                literal = next(row for row in before["records"]
                               if row["path"] == ROOT and row["method"] == "literal")
                self.assertEqual(literal["status"], "needs-receipt")

                for name, corrupt in ((ROOT, SWIFT.replace("42", "43")),
                                      (marker_free, originals[marker_free].replace("ordinary", "tampered"))):
                    original = originals[name].encode("utf-8")
                    data = corrupt.encode("utf-8")
                    self.assertNotEqual(data, original)
                    self.assertEqual(len(data), len(original))
                    oid = git("rev-parse", "HEAD:" + name).decode().strip()
                    self.assertEqual(read_blobs(str(repo), [oid]), {oid: originals[name]})
                    obj = repo / ".git" / "objects" / oid[:2] / oid[2:]
                    self.assertTrue(obj.is_file())
                    # The owned loose object is normally read-only. Replace
                    # only its fixture pathname with a corrupt compressed
                    # blob under the original OID; never touch a caller repo.
                    replacement = obj.with_name("test-replacement")
                    replacement.write_bytes(zlib.compress(
                        f"blob {len(data)}\0".encode("ascii") + data))
                    replacement.replace(obj)
                    # Current Git cat-file trusts this loose object pathname.
                    # Future Git versions may reject it themselves; either
                    # way the inventory must never return the corrupt data.
                    batch = subprocess.run(
                        ["git", "-C", str(repo), "cat-file", "--batch"],
                        input=(oid + "\n").encode("ascii"), capture_output=True)
                    wrong_blob = f"{oid} blob {len(data)}\n".encode("ascii") + data + b"\n"
                    if batch.returncode:
                        rejected = lambda: self.assertRaises(subprocess.CalledProcessError)
                    elif batch.stdout == wrong_blob:
                        rejected = lambda: self.assertRaisesRegex(
                            ValueError, "Git blob content does not match requested OID")
                    else:
                        # A batch reader may report a per-object error with
                        # process exit zero. The audit must still fail closed.
                        rejected = lambda: self.assertRaises(ValueError)
                    with rejected():
                        read_blobs(str(repo), [oid])
                    with patch("inventory_executable_tests.has_raw_marker") as retain:
                        with rejected():
                            read_blobs(str(repo), [oid], retain=lambda _oid, text: retain(text))
                        retain.assert_not_called()
                    self.assertEqual((repo / name).read_bytes(), original)
                with self.assertRaises((ValueError, subprocess.CalledProcessError)):
                    inventory(str(repo), pin, [])

    def test_read_blobs_reaps_and_drains_malformed_producer(self):
        oid = subprocess.check_output(["git", "-C", str(self.repo), "hash-object", "--stdin"],
                                      input=b"abc").decode().strip()
        header = (oid + " blob ").encode()
        good = header + b"3\nabc\n"
        cases = [
            (good, 0, None, False),
            (header + b"3\nxyz\n", 0, ValueError, False),
            (header + b"3\nxyz\n", 7, subprocess.CalledProcessError, True),
            (b"", 0, ValueError, False),
            ((oid + " missing\n").encode(), 0, ValueError, False),
            (b"b" * 40 + b" blob 0\n\n", 0, ValueError, False),
            ((oid + " tree 0\n\n").encode(), 0, ValueError, False),
            (header + b"-1\n", 0, ValueError, False),
            (header + b"10000000000000000000000000000000000000000\nabc", 0, ValueError, False),
            (header + b"3\nab", 0, ValueError, False),
            (header + b"1\n\xff\n", 0, UnicodeDecodeError, False),
            (header + b"3\nabc!", 0, ValueError, False),
            (good + b"trailing", 0, ValueError, True),
            (b"x" * 300, 0, ValueError, True),
            (good, 7, subprocess.CalledProcessError, False),
            (header + b"-1\n", 7, subprocess.CalledProcessError, True),
        ]
        actual_popen = subprocess.Popen
        for payload, exit_code, error, large_tail in cases:
            for discard in (False, True):
                with self.subTest(payload=payload[:80], exit_code=exit_code, large_tail=large_tail, discard=discard):
                    processes, requests = [], []
                    # Actual child fills a pipe beyond capacity after malformed
                    # output. A parser that waits without draining deadlocks.
                    script = ("import sys; assert sys.stdin.buffer.read() == " + repr((oid + "\n").encode())
                              + "; sys.stdout.buffer.write(" + repr(payload) + ")"
                              + ("; sys.stdout.buffer.write(b'x' * (2 * 1024 * 1024))" if large_tail else "")
                              + "; sys.exit(" + str(exit_code) + ")")

                    def spawn(command, **kwargs):
                        self.assertEqual(command, ["git", "--no-replace-objects", "-C", str(self.repo), "cat-file", "--batch"])
                        requests.append(kwargs["stdin"])
                        process = actual_popen([sys.executable, "-c", script], **kwargs)
                        processes.append(process)
                        return process

                    with patch("inventory_executable_tests.subprocess.Popen", side_effect=spawn):
                        kwargs = {"retain": lambda oid, text: False} if discard else {}
                        if error is None:
                            self.assertEqual(read_blobs(str(self.repo), [oid], **kwargs), {} if discard else {oid: "abc"})
                        else:
                            with self.assertRaises(error) as caught:
                                read_blobs(str(self.repo), [oid], **kwargs)
                            if error is subprocess.CalledProcessError:
                                self.assertEqual(caught.exception.returncode, exit_code)
                    self.assertEqual(len(processes), 1)
                    self.assertEqual(processes[0].returncode, exit_code)
                    self.assertTrue(processes[0].stdout.closed)
                    self.assertTrue(requests[0].closed)

    def test_inventory_releases_only_validated_marker_free_swift(self):
        import inventory_executable_tests as module

        free = "Tests/CompilerBackendTests/MarkerFree.swift"
        shared = "Tests/CompilerBackendTests/SharedOID.swift"
        hidden = "Tests/CompilerBackendTests/HiddenMarker.swift"
        adjacent = "Tests/CompilerBackendTests/AdjacentMarker.swift"
        unused = "Tests/SharedFixtures/Kotlin/unused.kt"
        self.write(free, "let ordinary = 42")
        self.write(shared, KOTLIN)  # Same exact OID as fixture and destination.
        self.write(hidden, "// assertKotlinOutput hidden by masking")
        self.write(adjacent, "let xassertKotlinOutput = 1")  # Raw substring, not a marker boundary.
        self.write(unused, "fun unused() {}")
        self.git("add", ".")
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.invalid", "commit", "-qm", "retention")
        self.pin = self.git("rev-parse", "HEAD").strip()
        files = module.tree(str(self.repo), self.pin)
        original = module.read_blobs
        requested, retained = [], []

        def observe(repo, oids, **kwargs):
            requested.append(set(oids))
            result = original(repo, oids, **kwargs)
            retained.append(set(result))
            return result

        with patch.object(module, "read_blobs", side_effect=observe):
            report = self.audit()
        expected_paths = {ROOT, FIXTURE, DESTINATION, "Tests/CompilerCoreTests/Contract.swift",
                          free, shared, hidden, adjacent, unused}
        self.assertEqual(requested, [{files[path] for path in expected_paths}])
        self.assertEqual(retained, [{files[path] for path in expected_paths - {free}}])
        self.assertEqual(files[shared], files[FIXTURE])
        self.assertEqual(report["swift_files_scanned"], 6)
        self.assertFalse(any(row["path"] in {free, shared, hidden, adjacent} for row in report["records"]))
        self.assertEqual(self.rows(report)["shared"]["fixture_path"], FIXTURE)
        # Default read helper keeps all decoded blobs, even marker-free.
        self.assertEqual(original(str(self.repo), [files[free]]), {files[free]: "let ordinary = 42"})

    def test_discarded_blob_still_requires_utf8_and_exact_frame(self):
        import io
        import inventory_executable_tests as module

        valid = subprocess.check_output(["git", "-C", str(self.repo), "hash-object",
                                         "-w", "--stdin"], input=b"ordinary").decode().strip()
        invalid = subprocess.check_output(["git", "-C", str(self.repo), "hash-object",
                                           "-w", "--stdin"], input=b"\xff").decode().strip()
        with patch.object(module, "has_raw_marker", wraps=module.has_raw_marker) as retain:
            self.assertEqual(read_blobs(str(self.repo), [valid],
                                       retain=lambda oid, text: retain(text)), {})
            retain.assert_called_once_with("ordinary")
        with self.assertRaises(UnicodeDecodeError):
            read_blobs(str(self.repo), [valid, invalid], retain=lambda oid, text: False)
        with self.assertRaises(ValueError):
            read_blobs(str(self.repo), [valid, "0" * 40], retain=lambda oid, text: False)
        with patch.object(module, "has_raw_marker", wraps=module.has_raw_marker) as retain:
            wrong_frame = io.BytesIO((valid + " blob 3\nabc!").encode())
            with self.assertRaises(ValueError):
                module.read_blob_stream(wrong_frame, [valid], retain=lambda oid, text: retain(text))
            retain.assert_not_called()

    def test_nested_comment_search_skips_non_delimiter_spans(self):
        class ObservedSource(str):
            checks = 0

            def startswith(self, prefix, *args):
                if prefix in ("/*", "*/"):
                    self.checks += 1
                return super().startswith(prefix, *args)

        payload = "π🚋 / * normal assertKotlinOutput " * 1000
        for comment, suffix in (
            ("/*" + payload + "/* nested */ end */", " tail"),
            ("/*" + payload + "/*/", ""),  # overlapping close cannot close the nested opener
            ("/*" + payload + "*/", "/*adjacent*/ tail"),
            ("/*" + payload + "**/"," tail"),
            ("/*" + payload + "/* nested", ""),
        ):
            source = ObservedSource("prefix " + comment + suffix)
            suffix_mask = " " * len("/*adjacent*/") + " tail" if suffix.startswith("/*") else suffix
            expected = "prefix " + "".join(chr(10) if c == chr(10) else " " for c in comment) + suffix_mask
            self.assertEqual(swift_mask(source), expected)
            self.assertLessEqual(source.checks, 2)

    def test_mask_opener_preserves_non_opener_spans(self):
        from inventory_executable_tests import swift_mask

        pieces = [
            ("π🚋 / /x # ## # ", False),
            ('"quoted // /* #"', True),
            (" /not-a-comment ", False),
            ('/* "nested" /* # */ */', True),
            (" #/ ", False),
            ('// "line-comment"\n', True),
            (" ## # ", False),
            ('##"raw // /* # quote"##', True),
            (" / end", False),
        ]
        source = "".join(text for text, _ in pieces)
        masked = "".join("".join("\n" if c == "\n" else " " for c in text)
                         if blank else text for text, blank in pieces)
        self.assertEqual(swift_mask(source), masked)

    def rows(self, report):
        return {row["method"]: row for row in report["records"] if row["path"] == ROOT}

    def test_raw_string_search_uses_first_exact_closing_delimiter(self):
        class ObservedSource(str):
            close_checks = 0
            close_searches = []

            def startswith(self, prefix, *args):
                if prefix.endswith("#"):
                    self.close_checks += 1
                return super().startswith(prefix, *args)

            def find(self, needle, *args):
                if needle.endswith("#"):
                    self.close_searches.append(needle)
                return super().find(needle, *args)

        body = ("π🚋 " + chr(92) + chr(34) + " # / * " + chr(10)) * 1000
        for hashes in ("#", "##", "####"):
            for quote in ('"', '"""'):
                opening = hashes + quote
                close = quote + hashes
                # Short hash runs and partial quote delimiters cannot close.
                content = body.replace(quote, "") + "\n" + quote + hashes[:-1]
                literal = opening + content + close
                # One extra hash is outside the first matching delimiter.
                for suffix in ("# tail", ""):
                    source = ObservedSource("prefix " + literal + suffix)
                    source.close_searches = []
                    expected = "prefix " + "".join("\n" if c == "\n" else " " for c in literal) + suffix
                    self.assertEqual(swift_mask(source), expected)
                    self.assertEqual(source.close_checks, 0)
                    self.assertEqual(source.close_searches, [close])
                incomplete = opening + content
                source = ObservedSource(incomplete)
                source.close_searches = []
                self.assertEqual(swift_mask(source), "".join("\n" if c == "\n" else " " for c in incomplete))
                self.assertEqual(source.close_searches, [close])
                self.assertEqual(source.close_checks, 0)

    def test_ascii_mask_uses_byte_offsets_and_retains_unicode_path(self):
        from unittest.mock import patch

        # Every ASCII codepoint, including NUL, CR, LF, and DEL. A block
        # comment masks all but LF; outside the comment bytes are untouched.
        with patch("inventory_executable_tests.bytearray", wraps=bytearray, create=True) as buffer:
            for codepoint in range(128):
                char = chr(codepoint)
                literal = "/* " + char * 3 + " */"
                expected = "".join("\n" if c == "\n" else " " for c in literal)
                self.assertEqual(swift_mask("prefix " + literal + " tail"), "prefix " + expected + " tail")
                self.assertEqual(swift_mask("π🚋 " + literal + " tail"), "π🚋 " + expected + " tail")
            # Empty input, ordinary source, and str subclasses keep exact semantics.
            self.assertEqual(swift_mask(""), "")
            self.assertEqual(swift_mask("plain source"), "plain source")
            class ObservedSource(str):
                pass
            self.assertEqual(swift_mask(ObservedSource("/*masked*/")), " " * 10)
            self.assertEqual(buffer.call_count, 130)

    def test_quote_mask_preserves_original_offsets(self):
        from inventory_executable_tests import swift_mask

        prefix, suffix = "π🚋 code ", " tail"
        for literal in ('"a\\"b"', '#"raw \\" quote"#', '##"""multi\nline"""##',
                        '/* nested /* comment */ end */', '// comment\n'):
            masked = "".join("\n" if c == "\n" else " " for c in literal)
            self.assertEqual(swift_mask(prefix + literal + suffix), prefix + masked + suffix)
        for incomplete in ('"unfinished', '##"unfinished#', '/* nested /* unfinished'):
            self.assertEqual(swift_mask(prefix + incomplete), prefix + " " * len(incomplete))

    def test_direct_test_tag_matches_full_prefix_for_unusual_lines(self):
        import itertools
        import re
        from inventory_executable_tests import has_direct_test_tag

        lines = ("", " ", "\t", "@Test", " @Test ", "@Test(arguments: [0])",
                 "x @Test", "// @Test", "@Test\r", "\r", "🚋 @Test", "\v", "\u2028")
        pattern = re.compile(r"(?m)^[ \t]*@Test[ \t]*(?:\n[ \t]*)?\Z")
        for a, b, c in itertools.product(lines, repeat=3):
            source = "\n".join((a, b, c)) + "func example()"
            for start in range(len(source) + 1):
                self.assertEqual(has_direct_test_tag(source, start),
                                 pattern.search(source[:start]) is not None,
                                 (source, start))

    def test_narrow_tag_search_reads_only_adjacent_lines(self):
        import re
        from inventory_executable_tests import narrow_source

        method = '''func example() throws { try assertKotlinOutput("""
fun main() { println(42) }
""", moduleName: "Example", expected: "42\\n") }'''
        source = ("irrelevant line\n" * 1000) + "@Test\n" + method
        start = len(source) - len(method)
        with patch("inventory_executable_tests.re.search", wraps=re.search) as search:
            result = narrow_source(ROOT, source, start, method, lambda _: None)
        self.assertIsNotNone(result)
        self.assertEqual(result["module_name"], "Example")
        tag_searches = [call.args[1] for call in search.call_args_list
                        if isinstance(call.args[0], str) and call.args[0].startswith("(?m)^") and "@Test" in call.args[0]]
        self.assertEqual(tag_searches, ["@Test\n"])

    def test_exact_commit_inventory_ignores_git_replacement_views(self):
        import os

        script = Path(__file__).with_name("inventory_executable_tests.py")
        receipt_path = self.repo / "supplied-replacement-receipt.json"
        env = dict(os.environ)
        env.pop("GIT_NO_REPLACE_OBJECTS", None)

        def cli(ref, with_receipt=False):
            args = [sys.executable, str(script), "--repo", str(self.repo), "--ref", ref]
            if with_receipt:
                args += ["--receipts", str(receipt_path)]
            result = subprocess.run(args, env=env, capture_output=True, text=True, timeout=5)
            self.assertEqual(result.returncode, 0, result.stderr)
            return json.loads(result.stdout)

        pristine = cli(self.pin)
        self.git("branch", "original-branch", self.pin)
        self.git("tag", "original-lightweight", self.pin)
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                 "tag", "-a", "original-annotated", self.pin, "-m", "original")
        modified = SWIFT.replace('moduleName: "Literal"', 'moduleName: "ReplacedLiteral"')
        self.write(ROOT, modified)
        self.git("add", ROOT)
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                 "commit", "-qm", "replacement")
        second = self.git("rev-parse", "HEAD").strip()
        replacement = cli(second)
        self.assertEqual(self.rows(replacement)["literal"]["module_name"], "ReplacedLiteral")
        self.assertNotEqual(self.rows(pristine)["literal"]["method_sha256"],
                            self.rows(replacement)["literal"]["method_sha256"])
        # Model a supplied receipt based on the replacement view labelled
        # with the original commit, not an actual executed parity claim.
        row = next(row for row in audit_file(self.pin, ROOT, modified,
                    lambda path: KOTLIN if path in (FIXTURE, DESTINATION) else None)
                   if row["method"] == "literal")
        receipt = self.receipt(row)
        receipt_path.write_text(json.dumps([receipt]), encoding="utf-8")
        originals = (self.pin, self.git("rev-parse", self.pin + "^{tree}").strip(),
                     self.git("rev-parse", self.pin + ":" + ROOT).strip())
        substitutes = (second, self.git("rev-parse", second + "^{tree}").strip(),
                       self.git("rev-parse", second + ":" + ROOT).strip())
        for kind, original, substitute in zip(("commit", "tree", "blob"), originals, substitutes):
            with self.subTest(kind=kind):
                self.git("replace", original, substitute)
                try:
                    refs = self.git("show-ref")
                    config = (self.repo / ".git/config").read_bytes()
                    for ref in (self.pin, "original-branch", "original-lightweight", "original-annotated"):
                        self.assertEqual(cli(ref), pristine)
                    self.assertEqual(cli(second), replacement)
                    supplied = cli(self.pin, with_receipt=True)
                    self.assertEqual(self.rows(supplied)["literal"]["status"], "needs-receipt")
                    self.assertEqual(supplied["unmatched_receipt_ids"], [receipt["id"]])
                    self.assertEqual(self.git("show-ref"), refs)
                    self.assertEqual((self.repo / ".git/config").read_bytes(), config)
                finally:
                    self.git("replace", "-d", original)

    def test_snapshot_and_narrow_cases(self):
        original = self.audit()
        self.write(ROOT, "worktree changed but not committed")
        self.assertEqual(original, self.audit())
        rows = self.rows(original)
        self.assertEqual(set(rows), {"literal", "shared", "sourceOnly", "matrix", "mixed", "missingFixture", "missingModuleName", "multilineExpected"})
        self.assertEqual(original["swift_files_scanned"], 2)
        for name in ("literal", "shared", "multilineExpected"):
            self.assertEqual(rows[name]["status"], "needs-receipt")
            self.assertEqual(rows[name]["kotlin_source_sha256"], sha(KOTLIN))
            self.assertEqual(rows[name]["expected_stdout_sha256"], sha("42\n"))
        self.assertEqual(rows["shared"]["fixture_path"], FIXTURE)
        self.assertIsNone(rows["literal"]["fixture_path"])
        self.assertEqual(rows["literal"]["module_name"], "Literal")
        self.assertEqual(rows["literal"]["stdlib_profile"], "compiler-default-unresolved")
        self.assertEqual(rows["shared"]["module_name"], "Fixture")
        self.assertEqual(rows["multilineExpected"]["module_name"], "Multiline")
        for name in ("sourceOnly", "matrix", "mixed", "missingFixture", "missingModuleName"):
            self.assertEqual(rows[name]["status"], "retain-review")
        for row in original["records"]:
            if row["target"] != "CompilerBackendTests":
                self.assertEqual(row["status"], "retain-review")

    def test_methods_matches_original_per_open_brace_scan(self):
        import itertools
        import re
        from inventory_executable_tests import FUNCTION

        def original(masked):
            for match in FUNCTION.finditer(masked):
                start = match.start()
                open_at = masked.find("{", match.end())
                if open_at < 0 or re.search(r"\bfunc\b|\}|;", masked[match.end():open_at]):
                    continue
                depth, end = 1, open_at + 1
                while end < len(masked) and depth:
                    if masked[end] == "{":
                        depth += 1
                    elif masked[end] == "}":
                        depth -= 1
                    end += 1
                if not depth:
                    yield match.group(1), start, end, masked[start:end]

        chunks = ("", "{", "}", "func first()", "func second();", "func third() throws ",
                  "func fourth() {", "func fifth() }", " text ", "();")
        for parts in itertools.product(chunks, repeat=4):
            masked = " ".join(parts)
            self.assertEqual(list(methods(masked)), list(original(masked)), masked)
        for source in (
            "} { func outer() { func inner() { /* } */ assertKotlinOutput() }",
            'func a() { let x = """{ ignored }""" ; func b() {} } } func c() {}',
            "func missing() { func complete() { } func alsoMissing() {",
            "protocol P { func requirement(); func present() {} }",
        ):
            masked = swift_mask(source)
            self.assertEqual(list(methods(masked)), list(original(masked)), source)

    def test_nested_methods_do_not_rescan_body_characters(self):
        class TrackedMasked(str):
            def __new__(cls, text):
                obj = super().__new__(cls, text)
                obj.char_reads = 0
                return obj

            def __getitem__(self, key):
                if isinstance(key, int):
                    self.char_reads += 1
                return super().__getitem__(key)

        text = "".join(f"func nested{i}() {{ " for i in range(50)) + "a" * 2000 + "}" * 50
        masked = TrackedMasked(text)
        result = list(methods(masked))
        self.assertEqual(len(result), 50)
        self.assertEqual([name for name, _, _, _ in result], [f"nested{i}" for i in range(50)])
        self.assertEqual(masked.char_reads, 0)

    def test_audit_file_masks_source_once(self):
        # Raw marker names require masking even when all occurrences are hidden.
        for source in (SWIFT, "// assertKotlinOutput()"):
            with patch("inventory_executable_tests.swift_mask", wraps=swift_mask) as mask:
                rows = audit_file(self.pin, ROOT, source, lambda _: None)
                mask.assert_called_once_with(source)
            self.assertEqual(bool(rows), source == SWIFT)

    def test_audit_file_skips_mask_only_without_raw_marker_names(self):
        # False positives (comments, strings, embedded identifiers) still
        # require the existing mask and boundary matcher.
        for source in ("", "func ordinary() {}", "assert/* x */KotlinOutput()",
                       "/* unfinished π🚋", '#"unfinished ordinary', "diffCase\nSource"):
            with self.subTest(source=source):
                with patch("inventory_executable_tests.swift_mask", wraps=swift_mask) as mask:
                    self.assertEqual(audit_file(self.pin, ROOT, source, lambda _: None), [])
                    mask.assert_not_called()
        for marker in ("assertKotlinOutput", "assertKotlinExecutableOutput", "diffCaseSource",
                       "runRuntimeParity", "compileAndRunKotlin", "runKotlinExecutable"):
            for source in (f"// {marker}", f'"{marker}"', f"prefix{marker}Suffix",
                           f"/* ignored */{marker}()", f"π{marker}()", f'#"unfinished {marker}'):
                with self.subTest(source=source):
                    with patch("inventory_executable_tests.swift_mask", wraps=swift_mask) as mask:
                        audit_file(self.pin, ROOT, source, lambda _: None)
                        mask.assert_called_once_with(source)
            rows = audit_file(self.pin, ROOT, f"/* ignored */{marker}()", lambda _: None)
            self.assertEqual([row["markers"] for row in rows], [[marker]])

    def test_marker_ranges_preserve_nested_methods_and_leftovers(self):
        source = """
// ignored assertKotlinOutput
func outer() {
    assertKotlinOutput()
    func inner() { diffCaseSource() }
    runRuntimeParity()
}
func empty() {}
func next() { compileAndRunKotlin() }
runKotlinExecutable()
"""
        # Reference the original membership scan, including an overlapping
        # outer and inner range and a marker outside every method.
        masked = swift_mask(source)
        uses = [(m.start(), m.group()) for m in MARKERS.finditer(masked)]
        covered, expected = set(), []
        for name, start, end, _ in methods(masked):
            marks = [(pos, marker) for pos, marker in uses if start <= pos < end]
            if marks:
                covered.update(pos for pos, _ in marks)
                expected.append(record(self.pin, ROOT, source, name, start, end,
                                       [marker for _, marker in marks], lambda _: None))
        leftover = [marker for pos, marker in uses if pos not in covered]
        if leftover:
            expected.append(record(self.pin, ROOT, source, None, 0, len(source),
                                   leftover, lambda _: None))
        actual = audit_file(self.pin, ROOT, source, lambda _: None)
        self.assertEqual(actual, expected)
        self.assertEqual([row["method"] for row in actual], ["outer", "inner", "next", None])
        self.assertEqual(actual[0]["markers"], ["assertKotlinOutput", "diffCaseSource", "runRuntimeParity"])
        self.assertEqual(actual[1]["markers"], ["diffCaseSource"])
        self.assertEqual(actual[-1]["markers"], ["runKotlinExecutable"])

    def test_audit_hashes_marker_positive_source_only_once(self):
        source = "@Suite struct Cases {" + "\n".join(
            f"func example{i}() {{ assertKotlinOutput() }}" for i in range(30)) + "}"
        with patch("inventory_executable_tests.sha", wraps=sha) as hashing:
            rows = audit_file(self.pin, ROOT, source, lambda _: None)
            self.assertEqual(sum(call.args == (source,) for call in hashing.call_args_list), 1)
        self.assertEqual(len(rows), 30)
        self.assertEqual({row["source_file_sha256"] for row in rows}, {sha(source)})
        with patch("inventory_executable_tests.sha", wraps=sha) as hashing:
            self.assertEqual(audit_file(self.pin, ROOT, "// assertKotlinOutput()", lambda _: None), [])
            hashing.assert_not_called()

    def test_line_prefix_count_reuses_disjoint_ranges(self):
        class TrackedSource(str):
            def __new__(cls, text):
                obj = super().__new__(cls, text)
                obj.spans = []
                return obj

            def count(self, needle, start=0, end=None):
                if needle == "\n":
                    self.spans.append((start, end))
                return super().count(needle, start) if end is None else super().count(needle, start, end)

        plain = ("// 🚋 comment\r\nfunc declaration();\r\n\r\n"
                 "func outer() {\r\n assertKotlinOutput()\r\n"
                 " func inner() { diffCaseSource() }\r\n runRuntimeParity()\r\n}\r\n"
                 "func empty() {}\r\nfunc next() { compileAndRunKotlin() }\r\n"
                 "runKotlinExecutable()\r\n")
        source = TrackedSource(plain)
        lookup = lambda _: None
        rows = audit_file(self.pin, ROOT, source, lookup)
        starts = [plain.index("func " + name) for name in ("outer", "inner", "next")]
        self.assertEqual([r["method"] for r in rows], ["outer", "inner", "next", None])
        self.assertEqual([r["line"] for r in rows], [plain.count("\n", 0, start) + 1 for start in starts] + [1])
        self.assertEqual(source.spans, [(0, starts[0]), (starts[0], starts[1]), (starts[1], starts[2])])

        # Direct record() users still get the old line and row-ID semantics.
        for name, start, end, _ in methods(swift_mask(plain)):
            existing = next((r for r in rows if r["method"] == name), None)
            if existing is not None:
                self.assertEqual(record(self.pin, ROOT, plain, name, start, end,
                                        existing["markers"], lookup), existing)

        absent = TrackedSource("// assertKotlinOutput()")
        self.assertEqual(audit_file(self.pin, ROOT, absent, lookup), [])
        self.assertEqual(absent.spans, [])
        leftover = TrackedSource("runKotlinExecutable()")
        self.assertEqual(audit_file(self.pin, ROOT, leftover, lookup)[0]["line"], 1)
        self.assertEqual(leftover.spans, [])

    def receipt(self, row):
        receipt = {k: row[k] for k in ("id", "commit", "method_sha256", "kotlin_source_sha256", "expected_stdout_sha256", "module_name")}
        receipt.update(destination=DESTINATION, destination_sha256=sha(KOTLIN),
                       owner="reviewed fixture", backend="native", stock_version="2.4.20",
                       jdk_major=21, compiler_commit=row["commit"], target_triple="x86_64-unknown-linux",
                       destination_case="main", stdlib_profile="full",
                       compiler_sha256="a" * 64, stdlib_artifact_sha256="b" * 64,
                       stock_compiler_sha256="c" * 64, stock_runtime_sha256="d" * 64)
        receipt["runs"] = []
        for lane in ("stock", "original", "destination"):
            for opt in (0, 2):
                receipt["runs"].append(dict(lane=lane, optimization=opt, exit=0, compile_exit=0,
                                            case_stdout_sha256=sha("42\n"), stderr_sha256=sha(""),
                                            stdlib_mode="artifact", stdlib_profile="full", module_name=row["module_name"], stdlib_artifact_sha256="b" * 64,
                                            whole_suite_passed=True, destination_case="main",
                                            target_triple="x86_64-unknown-linux",
                                            compiler_sha256=("c" if lane == "stock" else "a") * 64,
                                            runtime_sha256="d" * 64))
        return receipt

    def test_receipt_accepts_exact_canonical_linux_host_targets(self):
        row = self.rows(self.audit())["literal"]
        accepted = ("x86_64-unknown-linux-gnu", "aarch64-unknown-linux-gnu",
                    "x86_64-unknown-linux", "arm64-apple-macosx")
        for target in accepted:
            with self.subTest(target=target):
                receipt = self.receipt(row)
                receipt["target_triple"] = target
                for run in receipt["runs"]:
                    run["target_triple"] = target
                self.assertEqual(self.rows(self.audit([receipt]))["literal"]["status"], "receipt-matched")
                for lane in ("original", "destination"):
                    invalid = copy.deepcopy(receipt)
                    run = next(r for r in invalid["runs"] if r["lane"] == lane)
                    run["target_triple"] = ("x86_64-unknown-linux-gnu" if target == "aarch64-unknown-linux-gnu"
                                            else "aarch64-unknown-linux-gnu")
                    self.assertEqual(self.rows(self.audit([invalid]))["literal"]["status"], "needs-receipt")

        for target in ("x86_64-unknown-linux-musl", "other-unknown-linux-gnu",
                       "aarch64-unknown-linux-gnu-extra", "x86_64--linux-gnu",
                       "x86_64-unknown-linux-gnu ", None, []):
            with self.subTest(target=target):
                receipt = self.receipt(row)
                receipt["target_triple"] = target
                for run in receipt["runs"]:
                    run["target_triple"] = target
                self.assertEqual(self.rows(self.audit([receipt]))["literal"]["status"], "needs-receipt")

    def test_cli_rejects_wasm_arch_for_native_receipts(self):
        row = self.rows(self.audit())["literal"]
        script = Path(__file__).with_name("inventory_executable_tests.py")
        receipts = self.repo / "target-receipts.json"
        targets = {
            "wasm32-unknown-wasi": "needs-receipt",
            "wasm32-unknown-js": "needs-receipt",
            "wasm64-unknown-wasi": "needs-receipt",
            "x86_64-unknown-linux-gnu": "receipt-matched",
            "aarch64-unknown-linux-gnu": "receipt-matched",
            "arm64-apple-macosx": "receipt-matched",
            "riscv64-unknown-linux": "receipt-matched",
        }
        for target, expected in targets.items():
            with self.subTest(target=target):
                receipt = self.receipt(row)
                receipt["target_triple"] = target
                for run in receipt["runs"]:
                    run["target_triple"] = target
                receipts.write_text(json.dumps([receipt]), encoding="utf-8")
                result = subprocess.run(
                    [sys.executable, str(script), "--repo", str(self.repo),
                     "--ref", self.pin, "--receipts", str(receipts)],
                    capture_output=True, text=True, timeout=5, check=False)
                self.assertEqual(result.returncode, 0, result.stderr)
                report = json.loads(result.stdout)
                rows = self.rows(report)
                self.assertEqual(rows["literal"]["status"], expected)
                if expected == "needs-receipt":
                    self.assertEqual(rows["literal"]["reason"],
                                     "supplied receipt missing or invalid; retain original")
                self.assertEqual(report, self.audit([receipt]))

    def test_receipts_fail_closed(self):
        row = self.rows(self.audit())["literal"]
        receipt = self.receipt(row)
        self.assertEqual(self.rows(self.audit([receipt]))["literal"]["status"], "receipt-matched")
        for key in ("commit", "method_sha256", "kotlin_source_sha256", "expected_stdout_sha256",
                    "destination_sha256", "compiler_sha256", "stock_runtime_sha256", "owner",
                    "compiler_commit", "jdk_major", "target_triple", "destination_case", "module_name", "stdlib_profile"):
            invalid = copy.deepcopy(receipt)
            invalid[key] = ""
            self.assertNotEqual(self.rows(self.audit([invalid]))["literal"]["status"], "receipt-matched", key)
        for key, value in (("exit", 1), ("compile_exit", 1), ("stderr_sha256", sha("failure")), ("stdlib_artifact_sha256", "e" * 64),
                           ("whole_suite_passed", False), ("stdlib_mode", "source"), ("optimization", 1),
                           ("compiler_sha256", "e" * 64), ("target_triple", "arm64-apple-darwin"),
                           ("destination_case", "other"), ("stdlib_profile", "minimal")):
            invalid = copy.deepcopy(receipt)
            invalid["runs"][-1][key] = value
            self.assertNotEqual(self.rows(self.audit([invalid]))["literal"]["status"], "receipt-matched", key)
        invalid = copy.deepcopy(receipt)
        invalid["runs"][2]["module_name"] = "DifferentModule"
        self.assertNotEqual(self.rows(self.audit([invalid]))["literal"]["status"], "receipt-matched")
        invalid = copy.deepcopy(receipt)
        invalid["runs"][2]["stdlib_profile"] = "minimal"
        self.assertNotEqual(self.rows(self.audit([invalid]))["literal"]["status"], "receipt-matched")
        invalid = copy.deepcopy(receipt)
        invalid["runs"].pop()
        self.assertNotEqual(self.rows(self.audit([invalid]))["literal"]["status"], "receipt-matched")
        with self.assertRaisesRegex(ValueError, "duplicate receipt"):
            self.audit([receipt, receipt])
        invalid = copy.deepcopy(receipt)
        invalid["id"] = "absent"
        self.assertEqual(self.audit([invalid])["unmatched_receipt_ids"], ["absent"])

    def test_cli_rejects_duplicate_decoded_receipt_keys(self):
        row = self.rows(self.audit())["literal"]
        receipt = self.receipt(row)
        receipts = self.repo / "supplied-receipts.json"
        script = Path(__file__).with_name("inventory_executable_tests.py")
        def run(raw):
            receipts.write_text(raw, encoding="utf-8")
            return subprocess.run(
                [sys.executable, str(script), "--repo", str(self.repo),
                 "--ref", self.pin, "--receipts", str(receipts)],
                capture_output=True, text=True, check=False)

        valid = json.dumps([receipt])
        normal = run(valid)
        self.assertEqual(normal.returncode, 0, normal.stderr)
        expected = json.loads(normal.stdout)
        self.assertEqual(self.rows(expected)["literal"]["status"], "receipt-matched")
        self.assertEqual(expected, self.audit([receipt]))
        # Required final destination outcome: the contradictory first
        # value must not disappear behind the later true value.
        before, field, after = valid.rpartition('"whole_suite_passed": true')
        self.assertTrue(field)
        invalid = run(before + '"whole_suite_passed": false' + after)
        self.assertEqual(invalid.returncode, 0, invalid.stderr)
        self.assertEqual(self.rows(json.loads(invalid.stdout))["literal"]["status"], "needs-receipt")
        variants = [
            (before + '"whole_suite_passed": false, ' + field + after, "whole_suite_passed"),
            (before + '"whole_suite_passed": false, "whole_suite_\\u0070assed": true' + after, "whole_suite_passed"),
            (valid.replace('"stock_version":', '"stock_version": "wrong", "stock_version":', 1), "stock_version"),
            (valid.replace('"stock_version":', '"stock_version": "2.4.20", "stock_version":', 1), "stock_version"),
            (valid.replace('"stock_version":', '"stock_\\u0076ersion": "wrong", "stock_version":', 1), "stock_version"),
        ]
        for raw, key in variants:
            with self.subTest(key=key, raw=raw[:80]):
                rejected = run(raw)
                self.assertEqual(rejected.returncode, 2, rejected.stderr)
                self.assertEqual(rejected.stdout, "")
                self.assertIn(f"duplicate receipt key: {key}", rejected.stderr)
        escaped = run(valid.replace('"stock_version":', '"stock_\\u0076ersion":', 1))
        self.assertEqual(escaped.returncode, 0, escaped.stderr)
        self.assertEqual(escaped.stdout, normal.stdout)

    def test_cli_receipts_require_regular_file(self):
        row = self.rows(self.audit())["literal"]
        receipt = self.receipt(row)
        script = Path(__file__).with_name("inventory_executable_tests.py")
        def run(path):
            try:
                return subprocess.run(
                    [sys.executable, str(script), "--repo", str(self.repo),
                     "--ref", self.pin, "--receipts", str(path)],
                    capture_output=True, text=True, check=False, timeout=5)
            except subprocess.TimeoutExpired:
                self.fail("inventory blocked reading a non-regular receipt")

        valid = self.repo / "valid-receipt.json"
        valid.write_text(json.dumps([receipt]), encoding="utf-8")
        normal = run(valid)
        self.assertEqual(normal.returncode, 0, normal.stderr)
        self.assertEqual(json.loads(normal.stdout), self.audit([receipt]))
        linked = self.repo / "linked-receipt.json"
        linked.symlink_to(valid)
        linked_result = run(linked)
        self.assertEqual((linked_result.returncode, linked_result.stdout), (0, normal.stdout))

        malformed = self.repo / "malformed-receipt.json"
        malformed.write_text("{", encoding="utf-8")
        for path, diagnostic in (
            (self.repo / "missing-receipt.json", "No such file or directory"),
            (self.repo, "Is a directory"),
            (malformed, "JSONDecodeError"),
        ):
            result = run(path)
            self.assertEqual(result.returncode, 1, result.stderr)
            self.assertEqual(result.stdout, "")
            self.assertIn(diagnostic, result.stderr)

        fifo = self.repo / "receipt.fifo"
        os.mkfifo(fifo)
        fifo_link = self.repo / "linked-receipt.fifo"
        fifo_link.symlink_to(fifo)
        for path in (fifo, fifo_link):
            result = run(path)
            self.assertEqual(result.returncode, 2, result.stderr)
            self.assertEqual(result.stdout, "")
            self.assertIn("receipts must be a regular file", result.stderr)
        restored = run(valid)
        self.assertEqual((restored.returncode, restored.stdout), (0, normal.stdout))

    def test_receipt_wrong_type_lane_retains_row(self):
        row = self.rows(self.audit())["literal"]
        receipt = self.receipt(row)
        valid = self.rows(self.audit([receipt]))
        self.assertEqual(valid["literal"]["status"], "receipt-matched")

        for lane in ([], ["stock"], {}, {"lane": "stock"}, None, True, False, 0, 1.5, "unknown"):
            with self.subTest(lane=lane):
                invalid = copy.deepcopy(receipt)
                invalid["runs"][0]["lane"] = lane
                rows = self.rows(self.audit([invalid]))
                self.assertEqual(rows["literal"]["status"], "needs-receipt")
                self.assertEqual(rows["literal"]["reason"], "supplied receipt missing or invalid; retain original")
                self.assertEqual(rows["shared"], valid["shared"])
        with self.assertRaisesRegex(ValueError, "duplicate receipt"):
            self.audit([receipt, receipt])


if __name__ == "__main__":
    unittest.main()
