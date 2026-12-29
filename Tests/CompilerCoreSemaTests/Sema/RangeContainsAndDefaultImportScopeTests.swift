@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite
struct OpenEndRangeContainsFallbackTests {
    private static let openRangeDeclaration = """
    package kotlin.ranges

    public interface OpenEndRange<T> {
        public val start: T
        public val endExclusive: T
        public operator fun contains(value: T): Boolean
    }
    """

    @Test
    func doesNotResolveMisspelledMemberAsContains() throws {
        let ctx = try semaContext(from: [Self.openRangeDeclaration, """
        package rangeprobe

        fun OpenEndRange<Int>.contains(value: Long): Boolean = value == 2L
        fun check(range: OpenEndRange<Int>, value: Long): Boolean = range.contians(value)
        """], expecting: [.anySeverity("KSWIFTK-SEMA-0024")])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains("contians")
        })
        let typoName = ctx.interner.intern("contians")
        let call = try #require(ast.arena.exprs.indices.first {
            if case let .memberCall(_, name, _, _, _) = ast.arena.exprs[$0] { return name == typoName }
            return false
        })
        #expect(sema.bindings.callBinding(for: ExprID(rawValue: Int32(call))) == nil)
    }

    @Test
    func doesNotInventContainsForAnInterfaceWithoutThatMember() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            public interface OpenEndRange<T> {}
            """,
            """
            fun invented(range: OpenEndRange<Int>): Boolean = range.contains(1)
            """,
        ], expecting: [.anySeverity("KSWIFTK-SEMA-0024")], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let member = ctx.interner.intern("contains")
        let call = try #require(ast.arena.exprs.indices.first {
            if case let .memberCall(_, name, _, _, _) = ast.arena.exprs[$0] { return name == member }
            return false
        })
        #expect(sema.bindings.callBinding(for: ExprID(rawValue: Int32(call))) == nil)
    }

    @Test
    func retainsScopedCrossWidthExtension() throws {
        let ctx = try semaContext(from: [Self.openRangeDeclaration, """
        package rangeprobe

        fun OpenEndRange<Int>.contains(value: Long): Boolean = value == 2L
        fun check(range: OpenEndRange<Int>, value: Long): Boolean = range.contains(value)
        """])
        let sema = try #require(ctx.sema)
        let fqName = ["rangeprobe", "contains"].map(ctx.interner.intern)
        let chosen = try #require(sema.symbols.lookup(fqName: fqName))
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        #expect(signature.parameterTypes == [sema.types.longType])
        #expect(signature.returnType == sema.types.booleanType)
        #expect(sema.bindings.callBindings.values.contains {
            $0.chosenCallee == chosen && $0.parameterMapping == [0: 0]
        })
    }
}

@Suite
struct OpenEndRangeContainsScopeTests {
    private static let range = """
    package kotlin.ranges
    public interface OpenEndRange<T> {
        public operator fun contains(value: T): Boolean
    }
    """
    private static let extensionSource = """
    package overloads
    public fun OpenEndRange<Int>.contains(wide: Long): Boolean = wide == 2L
    """

    @Test
    func doesNotSelectCrossWidthExtensionWithoutImport() throws {
        try withTemporaryFiles(contents: [Self.range, Self.extensionSource, """
        package client
        fun check(range: OpenEndRange<Int>, value: Long): Boolean = range.contains(value)
        """]) { inputs in
            let ctx = makeCompilationContext(inputs: inputs, includeStdlib: false)
            do {
                try runSema(ctx)
            } catch where ctx.diagnostics.hasError {
                // Rejection is the intended outcome; query the recorded diagnostics below.
            }
            #expect(ctx.errorDiagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0002" || $0.code == "KSWIFTK-SEMA-0024"
                    || ($0.code == "KSWIFTK-TYPE-0001" && $0.message.contains("Long <: Int"))
            }, "\(ctx.diagnostics.diagnostics)")
            if let sema = ctx.sema {
                let hidden = try #require(sema.symbols.lookup(fqName: ["overloads", "contains"].map(ctx.interner.intern)))
                #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == hidden })
            }
        }
    }

    @Test
    func bindsExplicitlyImportedCrossWidthExtensionAndDeclaredSameWidthMember() throws {
        let ctx = try semaContext(from: [Self.range, Self.extensionSource, """
        package client
        import overloads.contains
        import overloads.contains as wideContains

        fun imported(range: OpenEndRange<Int>, value: Long): Boolean = range.contains(wide = value)
        fun declared(range: OpenEndRange<Int>, value: Int): Boolean = range.contains(value)
        fun aliased(range: OpenEndRange<Int>?, value: Long): Boolean? = range?.wideContains(wide = value)
        fun OpenEndRange<Int>.contains(word: String): String = word
        fun local(range: OpenEndRange<Int>, value: String): String = range.contains(word = value)
        """])
        let sema = try #require(ctx.sema)
        let extensionSymbol = try #require(sema.symbols.lookup(fqName: ["overloads", "contains"].map(ctx.interner.intern)))
        #expect(sema.bindings.callBindings.values.contains {
            $0.chosenCallee == extensionSymbol && $0.parameterMapping == [0: 0]
        })
        #expect(!ctx.diagnostics.hasError)
    }
}

@Suite
struct RangeDefaultImportOverloadResolutionTests {
    @Test
    func lexicalDefaultedExtensionsOutrankBundledRangeExtensions() throws {
        let bundled = """
        package kotlin.ranges
        class IntRange
        fun IntRange.toList(): Int = 1
        fun IntRange.randomOrNull(): Int? = null
        fun defaultImportProbe(): Int = 1
        """
        let user = """
        private fun IntRange.toList(marker: String = "list"): String = marker
        private fun IntRange.randomOrNull(marker: String = "random"): String = marker
        fun list(range: IntRange): String = range.toList()
        fun random(range: IntRange?): String? = range?.randomOrNull()
        fun defaultValue(): Int = defaultImportProbe()
        """
        try withTemporaryFile(contents: user) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            _ = ctx.sourceManager.addFile(
                path: "__bundled_range_import_tier.kt", contents: Data(bundled.utf8), origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let names = [ctx.interner.intern("toList"), ctx.interner.intern("randomOrNull")]
            var calls = 0
            for (index, expression) in ast.arena.exprs.enumerated() {
                let callee: InternedString
                switch expression {
                case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                    callee = name
                default:
                    continue
                }
                guard names.contains(callee) else { continue }
                let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(index))))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(signature.parameterTypes == [sema.types.stringType])
                #expect(signature.returnType == sema.types.stringType)
                calls += 1
            }
            #expect(calls == 2)
            let defaultProbe = try #require(ctx.symbol("kotlin.ranges.defaultImportProbe"))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == defaultProbe })
        }
    }
}
