@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeZeroArgumentOverloadResolutionTests {
    @Test
    func sourceOwnedRangeMarkerCannotInventOperationResults() throws {
        _ = try semaContext(from: """
        package kotlin.ranges
        class IntRange
        fun missingCount(): Any? = (1..3).count()
        fun missingSum(): Any? = (1..3).sum()
        fun missingReverse(): Any? = (1..3).reversed()
        fun missingFirst(): Any? = (1..3).first()
        fun missingLast(): Any? = (1..3).last()
        fun missingForEach(): Any? = (1..3).forEach { }
        fun missingProperty(r: IntRange): Any? = r.toList
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 7)], includeStdlib: false)
    }

    @Test
    func keepsMembersAheadOfExtensionsAndRanksDefaultedOverloads() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class ULongRange {
                fun isEmpty(marker: Int = 0): Boolean = true
                fun isEmpty(): Boolean = false
            }
            fun ULongRange.isEmpty(): Boolean = true
            """,
            """
            private fun ULongRange.isEmpty(compatible: String = "extension"): Boolean = true
            private fun ULongRange.count(marker: String = "default"): String = marker
            private fun ULongRange.count(): Int = 9
            fun callMember(range: ULongRange): Boolean = range.isEmpty()
            fun callSafeMember(range: ULongRange?): Boolean? = range?.isEmpty()
            fun callExtension(range: ULongRange): Int = range.count()
            fun callNullable(range: ULongRange?): Int? = range?.count()
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let isEmpty = ctx.interner.intern("isEmpty")
        let count = ctx.interner.intern("count")
        var seen = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let name: InternedString
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                name = callee
            default:
                continue
            }
            guard name == isEmpty || name == count else { continue }
            let call = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: call))
            let decl = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: decl.id))
            #expect(signature.parameterTypes.isEmpty)
            if name == isEmpty {
                #expect(decl.fqName.map(ctx.interner.resolve) == ["kotlin", "ranges", "ULongRange", "isEmpty"])
            }
            seen += 1
        }
        #expect(seen == 4)
    }

    @Test(arguments: [
        ("bootstrapScalarRangeOperationsRequireADeclarationWhenUnwired", """
        fun intSorted() = (1..3).sorted()
        fun intFirst() = ((1..3) step 2).firstOrNull()
        fun uintCount() = (1u..3u).count()
        fun uintReverse() = (1u..3u).reversed()
        fun ulongSum() = (1uL..3uL).sum()
        fun ulongLast() = (1uL..3uL).lastOrNull()
        """, 6),
        ("bootstrapRangeToListRetainsWiredSignedCallsOnly", """
        fun intRange() = (1..4).toList()
        fun intProgression() = (1..4 step 2).toList()
        fun uintRange() = (1u..4u).toList()
        fun uintProgression() = (1u..4u step 2).toList()
        fun ulongRange() = (1uL..4uL).toList()
        fun ulongProgression() = (1uL..4uL step 2L).toList()
        """, 4),
    ])
    func bootstrapZeroArgumentRangeOperationsRespectWiredDeclarations(caseName: String, source: String, count: Int) throws {
        _ = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-0024", count: count)], includeStdlib: false)
    }

    @Test
    func nominalRangeWithoutToListDoesNotUseBootstrapRangeBox() throws {
        _ = try semaContext(from: [
            "package kotlin.ranges; class IntRange",
            """
            fun missing(range: IntRange): List<Int> = range.toList()
            fun missingSafe(range: IntRange?): List<Int>? = range?.toList()
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0024", containing: "toList", count: 2)], includeStdlib: false)
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange { fun toList(): String = "member" }
            class LongRange
            fun LongRange.toList(): Long = 7L
            """,
            """
            fun member(range: IntRange): String = range.toList()
            fun extensionCall(range: LongRange): Long = range.toList()
            fun safeExtension(range: LongRange?): Long? = range?.toList()
            """,
        ], includeStdlib: false)
        _ = try semaContext(from: """
        fun signed(): List<Int> = (1..3).toList()
        fun wide(): List<Long> = (1L..3L).toList()
        fun chars(): List<Char> = ('a'..'c').toList()
        """, includeStdlib: false)
    }

    @Test
    func nominalRangeWithoutTransformDoesNotUseBootstrapRangeBox() throws {
        _ = try semaContext(from: [
            "package kotlin.ranges; class IntRange",
            """
            fun missingMap(range: IntRange): List<Int> = range.map { it }
            fun missingFold(range: IntRange): Any? = range.fold(0) { acc, _ -> acc }
            fun missingMapIndexed(range: IntRange): List<Int> = range.mapIndexed { _, value -> value }
            fun missingMapNotNull(range: IntRange): List<Int> = range.mapNotNull { it }
            fun missingFoldIndexed(range: IntRange): Any? = range.foldIndexed(0) { _, acc, _ -> acc }
            """,
        ], expecting: [
            .error("KSWIFTK-SEMA-0024", containing: "'map'"),
            .error("KSWIFTK-SEMA-0024", containing: "'fold'"),
            .error("KSWIFTK-SEMA-0024", containing: "'mapIndexed'"),
            .error("KSWIFTK-SEMA-0024", containing: "'mapNotNull'"),
            .error("KSWIFTK-SEMA-0024", containing: "'foldIndexed'"),
        ], includeStdlib: false)
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange { fun map(transform: (Int) -> String): String = transform(1) }
            class LongRange
            fun LongRange.fold(initial: String, operation: (String, Long) -> String): String = operation(initial, 1L)
            """,
            """
            fun member(range: IntRange): String = range.map { "own" }
            fun extensionCall(range: LongRange): String = range.fold("own") { acc, _ -> acc }
            fun safeExtension(range: LongRange?): String? = range?.fold("own") { acc, _ -> acc }
            """,
        ], includeStdlib: false)
        _ = try semaContext(from: """
        fun bareMap(): List<Int> = (1..3).map { it }
        fun bareFold(): Any? = (1..3).fold(0) { acc, _ -> acc }
        """, includeStdlib: false)
    }

    @Test
    func unsignedRangeToListUsesOrdinarySourceDeclarations() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class UIntRange
            class ULongProgression
            fun UIntRange.toList(): String = "range"
            fun ULongProgression.toList(): String = "progression"
            """,
            """
            fun range(value: UIntRange): String = value.toList()
            fun progression(value: ULongProgression?): String? = value?.toList()
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let toList = ctx.interner.intern("toList")
        var seen = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let name: InternedString
            let expected: TypeID
            switch expression {
            case let .memberCall(_, callee, _, _, _):
                name = callee
                expected = sema.types.stringType
            case let .safeMemberCall(_, callee, _, _, _):
                name = callee
                expected = sema.types.makeNullable(sema.types.stringType)
            default:
                continue
            }
            guard name == toList else { continue }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(sema.bindings.exprType(for: id) == expected)
            seen += 1
        }
        #expect(seen == 2)
    }

}

@Suite
struct OpenEndRangeEmptinessDeclarationTests {
    @Test
    func nominalInterfaceCannotInventMissingEmptiness() throws {
        let ctx = try semaContext(from: """
            package kotlin.ranges
            interface OpenEndRange<T>
            fun invalid(r: OpenEndRange<Int>): Boolean = r.isEmpty()
            fun invalidSafe(r: OpenEndRange<Int>?): Boolean? = r?.isEmpty()
            """, expecting: [.error(count: 2)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test
    func declaredAndLexicalEmptinessRetainTheirSelectedReturnTypes() throws {
        for (declaration, owner) in [
            ("interface OpenEndRange<T> { fun isEmpty(): String }", ["kotlin", "ranges", "OpenEndRange", "isEmpty"]),
            ("interface OpenEndRange<T>\nfun OpenEndRange<Int>.isEmpty(): String = \"own\"", ["kotlin", "ranges", "isEmpty"]),
        ] {
            let ctx = try kirContext(from: """
                package kotlin.ranges
                \(declaration)
                fun valid(r: OpenEndRange<Int>): String = r.isEmpty()
                fun safe(r: OpenEndRange<Int>?): String? = r?.isEmpty()
                """, includeStdlib: false, allowDefaultStdlibLibrary: false)
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let chosen = try #require(sema.symbols.lookup(fqName: owner.map(ctx.interner.intern)))
            var calls = 0
            for (index, expr) in ast.arena.exprs.enumerated() {
                let safe: Bool
                switch expr {
                case let .memberCall(_, name, _, _, _) where name == ctx.interner.intern("isEmpty"):
                    safe = false
                case let .safeMemberCall(_, name, _, _, _) where name == ctx.interner.intern("isEmpty"):
                    safe = true
                default: continue
                }
                let id = ExprID(rawValue: Int32(index))
                #expect(sema.bindings.callBinding(for: id)?.chosenCallee == chosen)
                #expect(sema.bindings.exprType(for: id) == (safe ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType))
                calls += 1
            }
            #expect(calls == 2)
            try LoweringPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError)
        }
    }

    @Test
    func sourceFreeFloatingMarkersRetainTheirEmptinessBridge() throws {
        let ctx = try kirContext(from: """
            fun closed(): Boolean = (1.0..2.0).isEmpty()
            fun open(): Boolean = (2.0..<1.0).isEmpty()
            fun openFloat(): Boolean = (2f..<1f).isEmpty()
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .memberCall(_, name, _, _, _) = expr,
                  name == ctx.interner.intern("isEmpty")
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 3)
        #expect(calls.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.booleanType })
        #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0) == nil })
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }
}
