"""Regression coverage for the manual Lean domain consolidation planner."""

import unittest


class MergeLeanDomainTests(unittest.TestCase):
    def test_merge_lean_describe_line_boundary(self):
        from merge_lean_domains import explicit_describe, describe_names
        source = """namespace ParserProofs.Runtime.Alpha
def run : UInt64 := 1
end ParserProofs.Runtime.Alpha
section
-- @describe scalar
end
"""
        expected = """namespace ParserProofs.Runtime.Alpha
def run : UInt64 := 1
end ParserProofs.Runtime.Alpha
section
-- @describe scalar ParserProofs.Runtime.Alpha.run
end
"""
        assert explicit_describe(source, "Alpha") == expected, explicit_describe(source, "Alpha")
        assert describe_names(source, "Alpha") == describe_names(expected, "Alpha")
        assert explicit_describe(expected, "Merged") == expected
        print("Implicit Lean binding directives are confined to their own source line")

    def test_merge_lean_domain_decl_literals(self):
        from merge_lean_domains import scan_decls
        source = '''
namespace Alpha
def note := "/- not a comment"
def real := 1
def raw := r#"
namespace Ghost
def phantom := 0
end Ghost
"#
def/- separator -/finalValue := 2
end Alpha
'''
        expected = {(("Alpha",), name) for name in ("note", "real", "raw", "finalValue")}
        assert scan_decls(source) == expected, scan_decls(source)
        other = '''
namespace Beta
def raw := r#"
end Beta
def anotherPhantom := 1
"#
def real := 2
end Beta
'''
        assert scan_decls(other) == {(("Beta",), "raw"), (("Beta",), "real")}
        # Preserve every character offset and LF, including CR, Unicode separators,
        # nested comments, escaped literals, and adjacent declaration tokens.
        import tracemalloc
        from merge_lean_domains import strip_comments, ScanError
        opaque = [
            "/- nested /- 😀\r\n-/π\u2028\x85 -/",
            'r#"raw\nnamespace Ghost\r\u2029"#',
            '"escaped \\" quote\n\r😀"',
            "'π'",
            "-- line\r\u2028\x85",
        ]
        for token in opaque:
            source="prefix "+token+"\nsuffix"
            expected="prefix "+"".join("\n" if c=="\n" else " " for c in token)+"\nsuffix"
            assert strip_comments(source)==expected,(repr(source),repr(strip_comments(source)))
            assert len(strip_comments(source))==len(source)
        for source, message in (
            ("/- unterminated\n", "unterminated Lean block comment"),
            ('r#"unterminated\n', "unterminated Lean raw string"),
            ('"unterminated\n', "unterminated Lean string"),
        ):
            try:strip_comments(source)
            except ScanError as error:assert str(error)==message
            else:raise AssertionError("accepted malformed literal/comment")
            assert scan_decls(source) is None
        source="/-"+"x"*500000+"-/\nnamespace Real"
        expected=" "*(500004)+"\nnamespace Real"
        tracemalloc.start()
        assert strip_comments(source)==expected
        _,peak=tracemalloc.get_traced_memory()
        tracemalloc.stop()
        assert peak<2*1024*1024,peak
        print("Lean merge declaration scan keeps actual names and ignores literal contents")

    def test_merge_lean_domain_describe_reuse(self):
        from unittest.mock import patch
        import merge_lean_domains as planner

        def source(stem, text):
            return planner.Source(f"ParserProofs/Runtime/{stem}.lean", text, True)

        first = source("First", "namespace First\n-- @describe word\ndef run := 1\nend First\n")
        second = source("Second", "namespace Second\n-- @describe scalar\ndef run := 2\nend Second\n")
        left = source("MergeLeft", "namespace MergeLeft\n-- @describe word\ndef run := 3\nend MergeLeft\n")
        right = source("MergeRight", "namespace MergeRight\n-- @describe scalar\ndef run := 4\nend MergeRight\n")
        merged = planner.Bin([left, right], "MergeBoth")
        bins = [planner.Bin([first], first.stem), merged, planner.Bin([second], second.stem)]
        sources = [first, second, left, right]
        mapping = planner.module_map_for(bins)
        rendered = {merged.rel: planner.render(merged, mapping)}
        with patch.object(planner, "describe_names", wraps=planner.describe_names) as scan:
            planner.check_plan(sources, bins, mapping, rendered)
            calls = [call.args for call in scan.call_args_list]
            assert calls.count((first.text, first.stem)) == 1, calls
            assert calls.count((second.text, second.stem)) == 1, calls
            assert calls.count((rendered[merged.rel], merged.name)) == 1, calls
            assert calls.index((first.text, first.stem)) < calls.index((second.text, second.stem))
        # A different singleton stem changes its implicit directive name; the
        # original verification must still reject that change with its diagnosis.
        renamed = planner.Bin([first], "Renamed")
        with patch.object(planner, "describe_names", wraps=planner.describe_names) as scan:
            try:
                planner.check_plan([first], [renamed], planner.module_map_for([renamed]), {})
            except SystemExit as error:
                assert str(error) == ("resolved @describe set changed lost=['word ParserProofs.Runtime.First.run'] "
                                      "gained=['word ParserProofs.Runtime.Renamed.run']"), error
            else:
                raise AssertionError("renamed implicit directive accepted")
            assert (first.text, "Renamed") in [call.args for call in scan.call_args_list]
        # A singleton not present in the source inventory has no stored list.
        # Even an empty source must retain the original fallback scan.
        empty = source("Empty", "")
        empty_bin = planner.Bin([empty], empty.stem)
        with patch.object(planner, "describe_names", wraps=planner.describe_names) as scan:
            planner.check_plan([], [empty_bin], planner.module_map_for([empty_bin]), {})
            assert [call.args for call in scan.call_args_list] == [(empty.text, empty.stem)]
        print("Lean runtime singleton describe lists reused; rendered and renamed paths still scanned")

    def test_merge_lean_domain_import_reuse(self):
        from unittest.mock import patch
        import merge_lean_domains as planner

        def source(name, text):
            return planner.Source(f"ParserProofs/{name}.lean", text, False)

        def singleton(value):
            return planner.Bin([value], value.stem)

        first = source("First", "import Init\nimport ParserProofs.Second\nimport Init\ndef first := 1\n")
        second = source("Second", "def second := 2\n")
        left = source("MergeLeft", "namespace Alpha\ndef left := 1\nend Alpha\n")
        right = source("MergeRight", "namespace Beta\ndef right := 2\nend Beta\n")
        merged = planner.Bin([left, right], "MergeBoth")
        bins = [singleton(first), singleton(second), merged]
        mapping = planner.module_map_for(bins)
        rendered = {merged.rel: planner.render(merged, mapping)}
        assert first.imports == ["Init", "ParserProofs.Second", "Init"]
        with patch.object(planner, "import_mods", wraps=planner.import_mods) as scan:
            planner.check_plan([first, second, left, right], bins, mapping, rendered)
            assert [call.args[0] for call in scan.call_args_list] == [rendered[merged.rel]], scan.call_args_list

        # Missing singleton imports must still fail in the original source order,
        # even though their stored import list avoids a second tokenization.
        missing = source("Missing", "import ParserProofs.AbsentFirst\nimport ParserProofs.AbsentSecond\ndef missing := 0\n")
        def expect_missing(sources, bins, rendered, diagnostic):
            try:
                planner.check_plan(sources, bins, planner.module_map_for(bins), rendered)
            except SystemExit as error:
                assert str(error) == diagnostic, error
            else:
                raise AssertionError("missing import accepted")
        expect_missing([missing], [singleton(missing)], {},
                       "ParserProofs/Missing.lean imports missing module ParserProofs.AbsentFirst")
        # Rendered merged output can introduce a missing import without changing its
        # declaration payload. It must still be scanned, not taken from a donor list.
        changed = {merged.rel: "import ParserProofs.AbsentRendered\n" + rendered[merged.rel]}
        expect_missing([first, second, left, right], bins, changed,
                       "ParserProofs/MergeBoth.lean imports missing module ParserProofs.AbsentRendered")
        print("Lean domain singleton imports reused; missing and rendered imports still checked")

    def test_merge_lean_domain_mask_runs(self):
        import random
        import tracemalloc
        from merge_lean_domains import ScanError, scan_decls, strip_comments

        def mask(value):
            return "".join("\n" if char == "\n" else " " for char in value)

        # Build expected masks from known lexical spans, not from the implementation.
        opaque = [
            '-- line α\r', '/- nested /- child -/ end -/', '/-\nα\r\u2028\n-/',
            '"escaped \\" quote /-"', 'r##"raw \n -- \r\u2028 "# /-"##', "'x'", "'\\n'",
        ]
        ordinary = ["def value := ", "\tα «β» +native := ", "\n\r\u2028", "end Alpha", "123 + (x)"]
        rng = random.Random(71)
        for _ in range(300):
            parts = [(rng.choice(ordinary), False)]
            for __ in range(rng.randrange(1, 20)):
                item = rng.choice(opaque)
                # End a line comment before the next known fragment. Separate raw
                # literals/identifiers so this constructed lexer oracle is unambiguous.
                parts += [(" ", False), (item, True), ("\n ", False), (rng.choice(ordinary), False)]
            text = "".join(value for value, _ in parts)
            expected = "".join(mask(value) if hidden else value for value, hidden in parts)
            assert strip_comments(text) == expected, repr(text)
        # Adjacent block comments act as token separators even with no spaces.
        assert strip_comments("def/-α-/value") == "def" + mask("/-α-/") + "value"
        assert strip_comments("\t  plain\r\u2028\n") == "\t  plain\r\u2028\n"
        assert scan_decls('namespace Alpha\n/- def hidden := 0 -/\ndef value := "def hidden"\nend Alpha\n') == {(('Alpha',), 'value')}
        for text, error in (("plain /- unterminated", "unterminated Lean block comment"),
                            ('plain "unterminated', "unterminated Lean string"),
                            ('plain r##"unterminated"#', "unterminated Lean raw string")):
            try:
                strip_comments(text)
            except ScanError as actual:
                assert str(actual) == error, actual
            else:
                raise AssertionError("malformed source accepted")
        # A large unmasked run should not retain one list entry per ordinary token.
        # The result and the source are already present; only temporary allocations
        # during masking are measured. Leave a generous bound for interpreter noise.
        plain = "def value := (f 1 + 2)\n" * 12000
        tracemalloc.start()
        try:
            result = strip_comments(plain)
            _, peak = tracemalloc.get_traced_memory()
        finally:
            tracemalloc.stop()
        assert result == plain
        assert peak < len(plain) * 2, (peak, len(plain))
        print("Lean declaration masks preserve offsets and avoid ordinary token fragments")

    def test_merge_lean_domain_open_scope(self):
        from merge_lean_domains import Source, Bin, build_plan, pack, project_deps, quotient_has_cycle, scan_decls
        # Lean accepts implicitly closed namespaces/sections at EOF of a standalone
        # module, but appending another source under an explicit wrapper leaks scope.
        open_namespace = "namespace Alpha\ndef value := 1\n"
        open_section = "section\nvariable (n : Nat)\ndef value := n\n"
        balanced_a = "namespace Alpha\ndef value := 1\nend Alpha\n"
        balanced_b = "namespace Beta\ndef value := 2\nend Beta\n"
        assert scan_decls(open_namespace) is None
        assert scan_decls(open_section) is None
        assert scan_decls(balanced_a) == {(("Alpha",), "value")}
        assert scan_decls(balanced_b) == {(("Beta",), "value")}
        def source(name, text):
            return Source(f"ParserProofs/{name}.lean", text, False)
        assert len(pack([source("AlphaOpen", open_namespace), source("Beta", balanced_b)], {})) == 2
        assert len(pack([source("AlphaSection", open_section), source("Beta", balanced_b)], {})) == 2
        assert len(pack([source("Alpha", balanced_a), source("Beta", balanced_b)], {})) == 1
        # The real planner uses pack's namespace gate, including namespace prefixes,
        # imports and unscannable declarations; these must never need a later ejection.
        cohort = [
            source("DomainAlpha", balanced_a),
            source("DomainBeta", balanced_b),
            source("DomainDuplicate", balanced_a),
            source("DomainOpen", open_namespace),
            source("DomainPrefix", "namespace Alpha.Nested\ndef other := 3\nend Alpha.Nested\n"),
            source("DomainImport", "import Init\n" + balanced_b),
        ]
        assert cohort[4].decls == {(("Alpha", "Nested"), "other")}
        bins, notes = build_plan(cohort)
        assert not notes, notes
        actual = sorted(tuple(item.stem for item in bin.files) for bin in bins)
        assert actual == [
            ("DomainAlpha", "DomainBeta"),
            ("DomainDuplicate",),
            ("DomainImport",),
            ("DomainOpen",),
            ("DomainPrefix",),
        ], actual
        a, b = cohort[:2]
        singletons = [Bin([a], a.stem), Bin([b], b.stem)]
        assert not quotient_has_cycle(project_deps([a, b]), singletons)
        assert quotient_has_cycle({a.module: {b.module}, b.module: {a.module}}, singletons)
        assert not quotient_has_cycle({a.module: {b.module}, b.module: set()}, singletons)
        print("Unclosed standalone Lean scopes stay isolated during domain merges")

    def test_merge_lean_domain_payload(self):
        from merge_lean_domains import COMMENT, import_mods, body_without_header, rewrite_imports, payload, Source, Bin, render, check_plan, module_map_for
        source = f'''import Init
set_option warningAsError true
{COMMENT}
/-
import ParserProofs.Comment
-/
def sample := r#"
import ParserProofs.Fake
set_option warningAsError true
{COMMENT}
"#
'''
        assert import_mods(source) == ["Init"], import_mods(source)
        body = body_without_header(source)
        literal = f'''r#"
import ParserProofs.Fake
set_option warningAsError true
{COMMENT}
"#'''
        assert literal in body
        assert "import ParserProofs.Comment" in body
        assert body.count(COMMENT) == 1
        assert body.count("set_option warningAsError true") == 1
        new = rewrite_imports(source, {"Init": "Std", "ParserProofs.Fake": "Wrong", "ParserProofs.Comment": "Wrong"}, None)
        assert new.startswith("import Std\n")
        assert literal in new and "import ParserProofs.Comment" in new
        counts = payload(source, "Sample", False)
        assert counts["import ParserProofs.Fake"] == 1
        assert counts["set_option warningAsError true"] == 1
        assert counts[COMMENT] == 1
        assert counts["import ParserProofs.Comment"] == 1
        # An already-wrapped source keeps its existing sections without receiving
        # another wrapper. Payload validation must subtract only newly added wrappers.
        wrapped = Source("ParserProofs/NestedAlready.lean", """
section
section
namespace Alpha
def value := 1
end Alpha
end
end
""", False)
        ordinary = Source("ParserProofs/NestedOrdinary.lean", """
namespace Beta
def value := 2
end Beta
""", False)
        merged = Bin([wrapped, ordinary], "NestedBoth")
        mapping = module_map_for([merged])
        text = render(merged, mapping)
        assert text.splitlines().count("section") == 3
        assert "set_option warningAsError true" not in text
        check_plan([wrapped, ordinary], [merged], mapping, {merged.rel: text})
        # Losing a real source section still must be rejected.
        try:
            check_plan([wrapped, ordinary], [merged], mapping,
                       {merged.rel: text.replace("section\nsection\n", "section\n", 1)})
        except SystemExit as error:
            assert "payload mismatch" in str(error), error
        else:
            raise AssertionError("missing original wrapper was accepted")
        print("Lean domain planner preserves imports and options appearing in literal/body text")

    def test_merge_lean_domain_payload_reuse(self):
        from unittest.mock import patch
        import merge_lean_domains as planner

        def source(stem, text, runtime=False):
            directory = "ParserProofs/Runtime" if runtime else "ParserProofs"
            return planner.Source(f"{directory}/{stem}.lean", text, runtime)

        def singleton(value, name=None):
            return planner.Bin([value], name or value.stem)

        first = source("First", "def first := 1\n")
        second = source("Second", "def second := 2\n")
        left = source("MergeLeft", "namespace Alpha\ndef left := 3\nend Alpha\n")
        right = source("MergeRight", "namespace Beta\ndef right := 4\nend Beta\n")
        merged = planner.Bin([left, right], "MergeBoth")
        sources = [first, second, left, right]
        # Different output order, including a renamed singleton, retains the
        # original payload stem and must not skip the recomputed rendered body.
        bins = [singleton(second), merged, singleton(first, "Renamed")]
        mapping = planner.module_map_for(bins)
        rendered = {merged.rel: planner.render(merged, mapping)}
        with patch.object(planner, "payload", wraps=planner.payload) as scan:
            planner.check_plan(sources, bins, mapping, rendered)
            assert [call.args for call in scan.call_args_list] == [
                (item.text, item.stem, False) for item in sources
            ] + [(rendered[merged.rel], merged.name, False)], scan.call_args_list

        def expect_mismatch(sources, bins, rendered, expected):
            try:
                planner.check_plan(sources, bins, planner.module_map_for(bins), rendered)
            except SystemExit as error:
                assert str(error) == expected, error
            else:
                raise AssertionError("payload mismatch accepted")

        # A rendered output change preserves the original missing/added diagnostics.
        changed = {merged.rel: rendered[merged.rel].replace("def left := 3", "def changed := 9")}
        expect_mismatch(sources, bins, changed,
                        "payload mismatch missing=1 ['def left := 3'] added=1 ['def changed := 9']")
        # A singleton absent from the source inventory retains the original scan.
        with patch.object(planner, "payload", wraps=planner.payload) as scan:
            expect_mismatch([first], [singleton(second)], {},
                            "payload mismatch missing=1 ['def first := 1'] added=1 ['def second := 2']")
            assert (second.text, second.stem, False) in [call.args for call in scan.call_args_list]
        # If a direct checker caller supplies a different runtime flag, use the
        # original payload transform for that flag instead of the stored result.
        runtime = source("Runtime", "-- @describe word\ndef run := 1\n", True)
        changed_flag = singleton(runtime)
        changed_flag.layer = "proof"
        with patch.object(planner, "payload", wraps=planner.payload) as scan:
            expect_mismatch([runtime], [changed_flag], {},
                            "payload mismatch missing=1 ['-- @describe word ParserProofs.Runtime.Runtime.run'] "
                            "added=1 ['-- @describe word']")
            assert (runtime.text, runtime.stem, False) in [call.args for call in scan.call_args_list]
        # Pop the stored counter at its use; even a duplicate bin must still compare
        # all output payload, retaining the original added-line diagnostic.
        expect_mismatch([first], [singleton(first), singleton(first)], {},
                        "payload mismatch missing=0 [] added=1 ['def first := 1']")
        print("Lean domain payload singleton scans reused; merged and fallback diagnostics preserved")

    def test_merge_lean_domain_wrapper_count(self):
        from merge_lean_domains import Source, Bin, module_map_for, render, check_plan

        a = Source("ParserProofs/DomainA.lean", """section
section
def wrappedValue : Nat := 42
end
end
""", False)
        b = Source("ParserProofs/DomainB.lean", "def siblingValue : Nat := 13\n", False)
        merged = Bin([a, b], "Domain")
        mapping = module_map_for([merged])
        output = render(merged, mapping)
        assert output.splitlines().count("section") == 3
        assert output.splitlines().count("end") == 3
        check_plan([a, b], [merged], mapping, {merged.rel: output})
        try:
            check_plan([a, b], [merged], mapping, {
                merged.rel: output.replace("def wrappedValue : Nat := 42", "def wrappedValue : Nat := 43"),
            })
        except SystemExit as error:
            assert "payload mismatch" in str(error)
        else:
            raise AssertionError("changed definition was not detected")
        print("Lean domain wrapper accounting passed")

    def test_merge_lean_domain_zero_wrapper_counts(self):
        from merge_lean_domains import Source, Bin, module_map_for, render, check_plan

        a = Source("ParserProofs/DomainA.lean", "def first := 1\n", False)
        b = Source("ParserProofs/DomainB.lean", "def second := 2\n", False)
        singleton = Bin([a], a.stem)
        check_plan([a], [singleton], module_map_for([singleton]), {})
        merged = Bin([a, b], "Domain")
        mapping = module_map_for([merged])
        output = render(merged, mapping)
        check_plan([a, b], [merged], mapping, {merged.rel: output})
        # Missing inserted wrappers underflow the accounting. Normalizing
        # positive counts only (e.g. unary +Counter) would conceal this error.
        without_wrappers = "\n".join(
            line for line in output.splitlines() if line not in ("section", "end")
        ) + "\n"
        with self.assertRaisesRegex(SystemExit, r"payload mismatch missing=4 .* added=0"):
            check_plan([a, b], [merged], mapping, {merged.rel: without_wrappers})

    def test_merge_lean_domains_active_describes(self):
        from merge_lean_domains import describe_names, explicit_describe

        source = '''namespace ParserProofs.Runtime.Fixture
def payload : String := r#"
-- @describe word
more literal text
"#
/-
/- nested -/
-- @describe scalar
more comment text
-/
def run : Nat := 42
  -- @describe scalar
-- @describe word
end ParserProofs.Runtime.Fixture
-- @describe scalar ParserProofs.Runtime.Other.run
'''

        assert describe_names(source, "Fixture") == [
            "word ParserProofs.Runtime.Fixture.run",
            "scalar ParserProofs.Runtime.Other.run",
        ]
        expected = source.replace(
            "-- @describe word\nend ParserProofs.Runtime.Fixture",
            "-- @describe word ParserProofs.Runtime.Fixture.run\nend ParserProofs.Runtime.Fixture",
        )
        assert explicit_describe(source, "Fixture") == expected
        assert explicit_describe(source.rstrip("\n"), "Fixture") == expected.rstrip("\n")
        print("Lean domain active describe directives passed")

    def test_merge_lean_named_sections(self):
        from merge_lean_domains import scan_decls, Source, Bin, pack, estimate, render, BUDGET, check_plan, module_map_for
        source = """
namespace Alpha
section Shared
variable (n : Nat)
def value := n
namespace Nested
section Inner
def inner := 1
end Inner
end Nested
end Shared
end Alpha
"""
        expected = {(("Alpha",), "value"), (("Alpha", "Nested"), "inner")}
        assert scan_decls(source) == expected, scan_decls(source)
        assert scan_decls(source.replace("end Inner", "end Wrong")) is None
        other = "namespace Beta\ndef value := 1\nend Beta\n"
        assert len(pack([Source("ParserProofs/Alpha.lean", source, False),
                         Source("ParserProofs/Beta.lean", other, False)], {})) == 1
        # A header-only file still occupies three rendered lines. At the boundary,
        # the initial packing must enforce the actual upper bound, not add then eject.
        empty = Source("ParserProofs/BudgetEmpty.lean", "import Init\n", False)
        def boundary(lines):
            body = "namespace Alpha\n" + "-- filler\n" * (lines - 3) + "def value := 1\nend Alpha\n"
            return Source("ParserProofs/BudgetAlpha.lean", "import Init\n" + body, False)
        fits = boundary(BUDGET - 10)
        over = boundary(BUDGET - 9)
        for item, count in [(fits, BUDGET), (over, BUDGET + 1)]:
            merged = Bin([item, empty], "BudgetBoth")
            mapping = module_map_for([merged])
            text = render(merged, mapping)
            assert len(text.splitlines()) == count
            assert estimate([item, empty]) == count
            bins = pack([item, empty], {})
            assert len(bins) == (1 if count == BUDGET else 2)
            if count > BUDGET:
                try:
                    check_plan([item, empty], [merged], mapping, {merged.rel: text})
                except SystemExit as error:
                    assert "is 1001 lines" in str(error), error
                else:
                    raise AssertionError("final line budget check did not reject over-budget output")
        # Conditional wrapper elision and mapped/deduplicated imports preserve the bound.
        nested = Source("ParserProofs/BudgetNested.lean", "import Init\nsection\nsection\nnamespace Beta\ndef value := 2\nend Beta\nend\nend\n", False)
        merged = Bin([nested, empty], "BudgetShorter")
        assert len(render(merged, {"Init": merged.module}).splitlines()) < estimate([nested, empty])
        print("Balanced named Lean sections remain mergeable and do not become namespaces")

    def test_merge_lean_nested_section_wrappers(self):
        from merge_lean_domains import body_is_wrapped_sections, Source, Bin, render, module_map_for
        nested = """section
section
namespace Alpha
def value := 1
end Alpha
end
end
"""
        assert body_is_wrapped_sections(nested)
        assert body_is_wrapped_sections(nested + "-- trailing comment\n")
        assert not body_is_wrapped_sections(nested + "def outside := 2\n")
        assert not body_is_wrapped_sections("section\ndef raw := r#\"\nsection\nend\n\"#\nend\n")
        assert not body_is_wrapped_sections("section\nsection\ndef broken := 1\nend\n")
        other = "namespace Beta\ndef value := 2\nend Beta\n"
        a = Source("ParserProofs/Alpha.lean", nested + "-- trailing comment\n", False)
        b = Source("ParserProofs/Beta.lean", other, False)
        bin = Bin([a,b], "AlphaBeta")
        merged = render(bin, module_map_for([bin]))
        assert "\nsection\nsection\nsection\n" not in merged
        assert "\nsection\nsection\nnamespace Alpha\n" in merged
        print("Redundant wrapper omitted only for an already balanced nested section body")


if __name__ == "__main__":
    unittest.main(verbosity=2)
