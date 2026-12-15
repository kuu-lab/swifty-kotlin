@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

// MARK: - STDLIB-REGEX-002: Regex sema resolution and KIR lowering
//
// This file verifies:
//   1. Overload selection at call sites (disambiguates the three Regex constructor overloads)
//   2. RegexOption enum member dispatch (static field resolution)
//   3. Method dispatch for every Regex member (matches / containsMatchIn / find /
//      findAll / matchEntire / replace)
//   4. Named-capture-group access chains produce no sema errors and lower to KIR
//   5. toRegex() String extension lowers to __kk_string_toRegex_flat
//   6. String.split(Regex) and String.contains(Regex) lower to the correct KIR callees
//   7. Regex.replace with lambda resolves to the bundled source implementation
//   8. Regex.fromLiteral (companion) lowers to __kk_regex_from_literal_flat in KIR
//
// Scope: sema resolution + KIR lowering only. No runtime edits.
// Does NOT overlap with STDLIB-REGEX-001 (API inventory) or STDLIB-REGEX-003 (runtime).

@Suite
struct RegexSemaLoweringTests {

    private static let sharedSemaSources = [
        #"""
        package sample0
        fun test() {
            val r = Regex("[a-z]+")
            println(r.containsMatchIn("hello"))
        }
        """#,
        #"""
        package sample1
        fun test() {
            val r = Regex("foo", RegexOption.IGNORE_CASE)
            println(r.matches("FOO"))
        }
        """#,
        #"""
        package sample2
        fun test() {
            val r = Regex("bar", setOf(RegexOption.MULTILINE, RegexOption.DOT_MATCHES_ALL))
            println(r.containsMatchIn("bar"))
        }
        """#,
        #"""
        package sample3
        fun test() {
            val opt = RegexOption.IGNORE_CASE
        }
        """#,
        #"""
        package sample4
        fun test() {
            val opt0 = RegexOption.IGNORE_CASE
            val opt1 = RegexOption.MULTILINE
            val opt2 = RegexOption.DOT_MATCHES_ALL
            val opt3 = RegexOption.LITERAL
            val opt4 = RegexOption.UNIX_LINES
            val opt5 = RegexOption.COMMENTS
            val opt6 = RegexOption.CANON_EQ
        }
        """#,
        #"""
        package sample5
        fun test() {
            val r = Regex("^[0-9]+$")
            println(r.matches("42"))
        }
        """#,
        #"""
        package sample6
        fun test() {
            val r = Regex("\\d+")
            val all = r.findAll("abc 1 def 2 ghi 3")
        }
        """#,
        #"""
        package sample7
        fun test() {
            val r = Regex("\\d+")
            val result = r.replace("abc 1 def 2") { m -> "[${m.value}]" }
        }
        """#,
        #"""
        package sample8
        fun test() {
            val r = Regex("(?<year>\\d{4})-(?<month>\\d{2})-(?<day>\\d{2})")
            val m = r.find("2025-04-17")
            val year = m?.groups?.get("year")?.value
            println(year)
        }
        """#,
        #"""
        package sample9
        fun test() {
            val r = Regex("(\\d+)-(\\w+)")
            val m = r.find("123-abc")
            val first = m?.groups?.get(1)?.value
            println(first)
        }
        """#,
        #"""
        package sample10
        fun test() {
            val r = Regex("(\\d+)")
            val m = r.find("42")
            val vals = m?.groupValues
            println(vals)
        }
        """#,
        #"""
        package sample11
        fun parseDate(input: String): String? {
            val r = Regex("(?<year>\\d{4})-(?<month>\\d{2})-(?<day>\\d{2})")
            val m = r.find(input) ?: return null
            val year = m.groups.get("year")?.value ?: "?"
            val month = m.groups.get("month")?.value ?: "?"
            val day = m.groups.get("day")?.value ?: "?"
            return "$year/$month/$day"
        }
        fun main() {
            println(parseDate("2025-04-17"))
        }
        """#,
        #"""
        package sample12
        fun test() {
            val r1 = Regex("hello", RegexOption.IGNORE_CASE)
            val r2 = Regex("world", RegexOption.MULTILINE)
            val r3 = Regex("foo", RegexOption.DOT_MATCHES_ALL)
            val r4 = Regex("bar", RegexOption.LITERAL)
            val r5 = Regex("baz", RegexOption.UNIX_LINES)
            val r6 = Regex("qux", RegexOption.COMMENTS)
            val r7 = Regex("quux", RegexOption.CANON_EQ)
            val rAll = Regex(
                ".*",
                setOf(RegexOption.IGNORE_CASE, RegexOption.MULTILINE,
                      RegexOption.DOT_MATCHES_ALL, RegexOption.LITERAL)
            )
        }
        """#,
    ]

    private static nonisolated(unsafe) var _sharedSema: (CompilationContext, [String])?

    private func sharedSema() throws -> (CompilationContext, [String]) {
        if let cached = Self._sharedSema { return cached }
        var result: (CompilationContext, [String])?
        try withTemporaryFiles(contents: Self.sharedSemaSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            result = (ctx, paths)
        }
        let shared = try #require(result)
        Self._sharedSema = shared
        return shared
    }

    // MARK: - Helpers

    private static nonisolated(unsafe) var _sharedRegexKIRCtx: CompilationContext?

    private func sharedRegexKIRCtx() throws -> CompilationContext {
        if let cached = Self._sharedRegexKIRCtx {
            return cached
        }

        let sources: [String] = [
            """
            package regexcase0

            fun regexCase0() {
                val r = Regex("[a-z]+")
                println(r.matches("hello"))
            }
            """,
            """
            package regexcase1

            fun regexCase1() {
                val r = Regex("foo", RegexOption.IGNORE_CASE)
                println(r.matches("FOO"))
            }
            """,
            """
            package regexcase2

            fun regexCase2() {
                val r = Regex("bar", setOf(RegexOption.MULTILINE, RegexOption.IGNORE_CASE))
                println(r.containsMatchIn("bar"))
            }
            """,
            """
            package regexcase3

            fun regexCase3() {
                val r = Regex("^\\\\d+$")
                println(r.matches("123"))
            }
            """,
            """
            package regexcase4

            fun regexCase4() {
                val r = Regex("[a-z]+")
                println(r.containsMatchIn("hello world"))
            }
            """,
            """
            package regexcase5

            fun regexCase5() {
                val r = Regex("\\\\d+")
                val m = r.find("abc123")
                println(m?.value)
            }
            """,
            """
            package regexcase6

            fun regexCase6() {
                val r = Regex("\\\\d+")
                val ms = r.findAll("a1b2c3")
            }
            """,
            """
            package regexcase7

            fun regexCase7() {
                val r = Regex("[a-z]+")
                val m = r.matchEntire("hello")
                println(m?.value)
            }
            """,
            """
            package regexcase8

            fun regexCase8() {
                val r = Regex("\\\\d+")
                val result = r.replace("abc 1 def 2") { m -> "[${m.value}]" }
                println(result)
            }
            """,
            """
            package regexcase9

            fun regexCase9() {
                val r = "[a-z]+".toRegex()
                println(r.matches("abc"))
            }
            """,
            """
            package regexcase10

            fun regexCase10() {
                val r = "[a-z]+".toRegex(RegexOption.IGNORE_CASE)
                println(r.matches("ABC"))
            }
            """,
            """
            package regexcase11

            fun regexCase11() {
                val r = "[a-z]+".toRegex(setOf(RegexOption.IGNORE_CASE, RegexOption.MULTILINE))
                println(r.matches("ABC"))
            }
            """,
            """
            package regexcase12

            fun regexCase12() {
                val r = Regex("\\\\s+")
                val parts = "hello world  foo".split(r)
                println(parts)
            }
            """,
            """
            package regexcase13

            fun regexCase13() {
                val r = Regex("\\\\d+")
                println("abc123".contains(r))
            }
            """,
            """
            package regexcase14

            fun regexCase14() {
                val r = Regex.fromLiteral("hello.world")
                println(r.matches("hello.world"))
            }
            """,
            """
            package regexcase15

            fun regexCase15() {
                val r = Regex("(?<year>\\\\d{4})-(?<month>\\\\d{2})")
                val m = r.find("2025-04")
                val year = m?.groups?.get("year")?.value
                println(year)
            }
            """,
            """
            package regexcase16

            fun regexCase16() {
                val r = Regex("(\\\\d+)-(\\\\w+)")
                val m = r.find("123-abc")
                val first = m?.groups?.get(1)?.value
                println(first)
            }
            """,
            """
            package regexcase17

            fun regexCase17() {
                val r = Regex("(\\\\w+)")
                val m = r.find("hello")
                val v1 = m?.component1()
                val v2 = m?.component2()
                println(v1)
                println(v2)
            }
            """,
        ]

        let ctx = try kirContext(from: sources, emit: .kirDump, includeStdlib: true)
        Self._sharedRegexKIRCtx = ctx
        return ctx
    }

    @Test(arguments: [0, 1, 2, 3, 4, 8, 9, 10, 11, 12])
    func testRegexSemaSamplesProduceNoErrors(sampleIndex: Int) throws {
        let (ctx, paths) = try sharedSema()
        let fileID = try #require(ctx.sourceManager.fileID(forPath: paths[sampleIndex]))
        let errors = ctx.errorDiagnostics.filter { $0.primaryRange?.start.file == fileID }
        #expect(errors.isEmpty, "sample\(sampleIndex) should have no sema errors: \(errors)")
    }

    @Test(arguments: [
        (5, "matches"),
        (6, "findAll"),
        (7, "replace"),
    ])
    func testRegexMemberBindingResolvesToBundledSource(sampleIndex: Int, memberName: String) throws {
        let (ctx, paths) = try sharedSema()
        let path = paths[sampleIndex]
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callExpr = try #require(
            firstExprID(in: ast, path: path, ctx: ctx) { _, expr in
                guard case let .memberCall(_, callee, _, _, range) = expr else { return false }
                return ctx.interner.resolve(callee) == memberName
                    && ctx.sourceManager.path(of: range.start.file) == path
            },
            "Expected .\(memberName)(...) member call"
        )
        let binding = try #require(sema.bindings.callBinding(for: callExpr))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)
    }

    @Test(arguments: [
        ("regexCase0", runtimeABIName(.regexCreateFlat)),
        ("regexCase1", runtimeABIName(.regexCreateWithOptionFlat)),
        ("regexCase2", runtimeABIName(.regexCreateWithOptionsFlat)),
        ("regexCase3", "matches"),
        ("regexCase4", "containsMatchIn"),
        ("regexCase5", "find"),
        ("regexCase6", "findAll"),
        ("regexCase7", "matchEntire"),
        ("regexCase8", "replace"),
        ("regexCase9", runtimeABIName(.stringToRegexFlat)),
        ("regexCase10", runtimeABIName(.stringToRegexWithOptionFlat)),
        ("regexCase11", runtimeABIName(.stringToRegexWithOptionsFlat)),
        ("regexCase13", runtimeABIName(.stringContainsRegexFlat)),
        ("regexCase14", runtimeABIName(.regexFromLiteralFlat)),
    ])
    func testRegexKIRLoweringEmitsExpectedCallee(functionName: String, expectedCallee: String) throws {
        let ctx = try sharedRegexKIRCtx()
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: functionName, in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(callees.contains(expectedCallee), Comment(rawValue: "\(functionName) must contain \(expectedCallee); found: \(callees)"))
    }

    @Test func testStringSplitWithRegexUsesSourceBackedWrapper() throws {
        let ctx = try sharedRegexKIRCtx()
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "regexCase12", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(callees.contains("split"), Comment(rawValue: "KIR must call the source-backed split wrapper; found: \(callees)"))
        #expect(
            !callees.contains(where: { hasRuntimeABIOperation($0, .stringSplitRegexFlat) }),
            Comment(rawValue: "User KIR should not directly lower split(Regex) to runtime; found: \(callees)")
        )
    }

    @Test(arguments: [
        ("regexCase15", RemovedSemaRuntimeOperation.matchGroupCollectionGet),
        ("regexCase16", RemovedSemaRuntimeOperation.matchGroupCollectionGetAt),
    ])
    func testGroupAccessDispatchesToMatchGroupCollection(functionName: String, removedOp: RemovedSemaRuntimeOperation) throws {
        let ctx = try sharedRegexKIRCtx()
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: functionName, in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        let dispatchedCallees = callees + extractVirtualCallees(from: body, interner: ctx.interner)
        #expect(
            dispatchedCallees.contains("get") && dispatchedCallees.contains("groups"),
            Comment(rawValue: "Group access must dispatch to MatchGroupCollection; found: \(dispatchedCallees)")
        )
        #expect(
            !callees.contains(where: { hasRemovedRuntimeOperation($0, removedOp) }),
            Comment(rawValue: "\(removedOp) must be gone; found: \(callees)")
        )
    }

    @Test func testMatchResultComponent1LowersCorrectly() throws {
        let ctx = try sharedRegexKIRCtx()
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "regexCase17", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(
            callees.contains("component1") && callees.contains("component2"),
            Comment(rawValue: "componentN must dispatch to the Kotlin MatchResult API; found: \(callees)")
        )
        #expect(
            !callees.contains(where: { hasRemovedRuntimeOperation($0, .matchResultComponent1) }),
            Comment(rawValue: "kk_match_result_component1 must be gone; found: \(callees)")
        )
    }

}
