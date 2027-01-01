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

@Suite
struct ImplicitDefaultImportExtensionBeforePackageFunctionTests {
    enum Scenario: CaseIterable {
        case positional, named, typed, receiverLambda, inapplicable, localFunction, noReceiver, explicitReceiver
    }

    @Test(arguments: Scenario.allCases)
    func ordinaryDefaultImportReceiverPriority(_ scenario: Scenario) throws {
        let body: String = switch scenario {
        case .positional:
            "fun String.check(): Long = towerPick(16)"
        case .named:
            "fun String.check(): Long = towerPick(marker = 16)"
        case .typed:
            "fun String.check(input: Int): Long = towerPick(input)"
        case .receiverLambda:
            "inline fun <T, R> scoped(receiver: T, block: T.()->R): R = receiver.block(); fun check(): Long = scoped(\"20\") { towerPick(16) }"
        case .inapplicable:
            "fun String.check(): Long = towerPick(1.0)"
        case .localFunction:
            """
            fun String.check(): Long {
                fun towerPick(marker: Int): Long = 104L
                return towerPick(16)
            }
            """
        case .noReceiver:
            "fun check(): Long = towerPick(16)"
        case .explicitReceiver:
            "fun check(): Long = \"20\".towerPick(16)"
        }
        let ctx = try semaContext(from: [
            """
            package kotlin.text
            fun String.towerPick(marker: Int): Long = 32L
            fun String.towerPick(marker: Boolean): Long = 33L
            """,
            """
            package consumer
            fun towerPick(marker: Int, adjust: Long = 100L): Long = adjust
            fun towerPick(marker: Double): Long = 101L
            \(body)
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("towerPick")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .call(callee, _, _, _):
                guard case let .nameRef(calleeName, _) = ast.arena.expr(callee), calleeName == name else { return nil }
            case let .memberCall(_, calleeName, _, _, _):
                guard calleeName == name else { return nil }
            default:
                return nil
            }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(binding.parameterMapping == [0: 0])
        switch scenario {
        case .inapplicable, .noReceiver:
            #expect(selected.fqName == ["consumer", "towerPick"].map(ctx.interner.intern))
            #expect(signature.receiverType == nil)
        case .localFunction:
            #expect(selected.flags.contains(.localFunction))
            #expect(signature.receiverType == nil)
        default:
            #expect(selected.fqName == ["kotlin", "text", "towerPick"].map(ctx.interner.intern))
            #expect(signature.receiverType == sema.types.stringType)
            #expect(signature.parameterTypes == [sema.types.intType])
        }
    }

    @Test
    func ambiguousDefaultImportExtensionsDoNotFallThroughToPackageFunction() throws {
        _ = try semaContext(from: [
            """
            package kotlin.text
            fun String.towerAmbiguous(marker: Int, choice: String = ""): Long = 1L
            fun String.towerAmbiguous(marker: Int, choice: Long = 0L): Long = 2L
            """,
            """
            package consumer
            fun towerAmbiguous(marker: Int, adjust: Long = 100L): Long = adjust
            fun String.invalid(): Long = towerAmbiguous(16)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
}
