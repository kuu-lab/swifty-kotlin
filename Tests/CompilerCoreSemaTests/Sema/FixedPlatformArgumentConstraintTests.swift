@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct FixedPlatformArgumentConstraintTests {
    private let javaAtomic = "import java.util.concurrent.atomic.AtomicReference\n"

    private func constructorBinding(in ctx: CompilationContext) throws -> CallBinding {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let constructors = sema.bindings.callBindings.compactMap { expr, binding -> CallBinding? in
            guard isUserSourceExpr(expr, in: ctx),
                  case .call = ast.arena.expr(expr),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.kind == .constructor,
                  symbol.fqName.map(ctx.interner.resolve) == [
                      "java", "util", "concurrent", "atomic", "AtomicReference", "<init>"
                  ]
            else { return nil }
            return binding
        }
        #expect(constructors.count == 1)
        return try #require(constructors.first)
    }

    @Test
    func explicitConstructorKeepsFixedTypeWhileAdmittingNull() throws {
        let ctx = try semaContext(from: javaAtomic + """
            fun make() {
                val ref = AtomicReference<Any>(null)
            }
            """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ctor = try constructorBinding(in: ctx)
        #expect(ctor.substitutedTypeArguments == [sema.types.anyType])
    }

    @Test
    func invariantReceiverAdmitsNullAfterIndependentValidConstruction() throws {
        // This constructor has a non-null argument and must succeed
        // independently; a nullable setter failure cannot be a cascade.
        let ctx = try semaContext(from: javaAtomic + """
            fun use() {
                val ref: AtomicReference<Any> = AtomicReference<Any>("seed")
                ref.set(null)
                val value: Any? = ref.get()
            }
            """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ctor = try constructorBinding(in: ctx)
        #expect(ctor.substitutedTypeArguments == [sema.types.anyType])
        for name in ["set", "get"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == [
                "java", "util", "concurrent", "atomic", "AtomicReference", name
            ])
            #expect(binding.substitutedTypeArguments == [sema.types.anyType])
            if name == "get" {
                let type = try #require(sema.bindings.exprType(for: call))
                #expect(sema.types.nullability(of: type) == .platformType)
            }
        }
    }

    @Test
    func uninferredFlexibleVariableStillTakesNullableLowerBound() throws {
        let ctx = try semaContext(from: javaAtomic + """
            fun infer() {
                val ref = AtomicReference(null)
            }
            """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ctor = try constructorBinding(in: ctx)
        #expect(ctor.substitutedTypeArguments == [sema.types.nullableNothingType])
    }

    @Test(arguments: [
        "AtomicReference<String>(42)",
        "kotlin.concurrent.AtomicReference<Any>(null)",
        "Strict<Any>(null)",
    ])
    func fixedIncompatibleOrStrictConstructorStillRejected(expression: String) throws {
        let source = javaAtomic + """
            class Strict<T>(value: T)
            fun invalid() {
                val ref = \(expression)
            }
            """
        let ctx = makeCompilationContext(inputs: ["strict.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "strict.kt", contents: Data(source.utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(expression) should remain inapplicable")
    }

    @Test
    func projectedReceiverDoesNotGainWritableConcreteType() throws {
        let source = javaAtomic + """
            fun invalid(ref: AtomicReference<out String>) {
                ref.set("value")
            }
            """
        let ctx = makeCompilationContext(inputs: ["projected.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "projected.kt", contents: Data(source.utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "The projected receiver must not become a writable String slot")
    }

    @Test
    func strictReceiverStillRejectsNull() throws {
        let source = """
            class Strict<T>(value: T) {
                fun write(newValue: T): Unit {}
            }
            fun invalid(ref: Strict<Any>) {
                ref.write(null)
            }
            """
        let ctx = makeCompilationContext(inputs: ["strict-receiver.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "strict-receiver.kt", contents: Data(source.utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "A fixed Kotlin T is not nullable")
    }
}

@Suite
struct FixedRigidPlatformArgumentTests {
    @Test
    func nullableArgumentRetainsDeclaredCallerTypeAcrossReceiverAndConstructor() throws {
        let source = """
            import java.util.concurrent.atomic.AtomicReference
            fun <T> write(ref: AtomicReference<T>, value: T?) { ref.set(value) }
            fun <T : Any> writeBounded(ref: AtomicReference<T>, value: T?) { ref.set(value) }
            fun <T> make(value: T?): AtomicReference<T> = AtomicReference<T>(value)
            fun <T : Any> makeBounded(value: T?): AtomicReference<T> = AtomicReference<T>(value)
            fun <T> alreadyNullable(ref: AtomicReference<T?>, value: T?) { ref.set(value) }
            """
        let ctx = try kirContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let expected = Set(["write", "writeBounded", "make", "makeBounded", "alreadyNullable"])
        var checked = Set<String>()
        for (id, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let chosen = sema.symbols.symbol(binding.chosenCallee),
                  chosen.fqName.dropLast().map(ctx.interner.resolve) == ["java", "util", "concurrent", "atomic", "AtomicReference"],
                  ["set", "<init>"].contains(ctx.interner.resolve(chosen.name))
            else { continue }
            let prefix = String(decoding: source.utf8.prefix(range.start.offset), as: UTF8.self)
            let line = prefix.split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
            let function = try #require(expected.first(where: { line.contains("\($0)(") }))
            let owner = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(function)]))
            let signature = try #require(sema.symbols.functionSignature(for: owner))
            let parameter = try #require(signature.typeParameterSymbols.first)
            let argument = try #require(binding.substitutedTypeArguments.first)
            guard case let .typeParam(actual) = sema.types.kind(of: argument) else {
                Issue.record("Expected rigid caller parameter in \(function)")
                continue
            }
            #expect(binding.substitutedTypeArguments.count == 1)
            #expect(actual.symbol == parameter)
            #expect(actual.capture == nil)
            #expect(actual.nullability == (function == "alreadyNullable" ? .nullable : .nonNull))
            checked.insert(function)
        }
        #expect(checked == expected)
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func strictProjectedAndUnrelatedCallerTypesRemainInapplicable() throws {
        let source = """
            import java.util.concurrent.atomic.AtomicReference
            class Strict<T> { fun write(value: T) {} }
            fun <T> wrongStrict(ref: Strict<T>, value: T?) { ref.write(value) }
            fun <T> wrongProjected(ref: AtomicReference<out T>, value: T?) { ref.set(value) }
            fun <T,U> wrongUnrelated(ref: AtomicReference<T>, value: U?) { ref.set(value) }
            fun <T> wrongStar(ref: AtomicReference<*>, value: T?) { ref.set(value) }
            """
        let ctx = try semaContext(from: source, expecting: [.error(count: 4)], includeStdlib: false)
        let expected = [
            "wrongStrict": "KSWIFTK-TYPE-0001",
            "wrongProjected": "KSWIFTK-SEMA-VAR-OUT",
            "wrongUnrelated": "KSWIFTK-SEMA-0473",
            "wrongStar": "KSWIFTK-SEMA-VAR-OUT",
        ]
        var observed: [String: String] = [:]
        for diagnostic in ctx.errorDiagnostics {
            let range = try #require(diagnostic.primaryRange)
            let prefix = String(decoding: source.utf8.prefix(range.start.offset), as: UTF8.self)
            let line = prefix.split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
            let function = try #require(expected.keys.first(where: { line.contains("\($0)(") }))
            #expect(observed.updateValue(diagnostic.code, forKey: function) == nil)
        }
        #expect(observed == expected)
    }
}

#if canImport(Testing)
import Dispatch

@Suite
struct NullabilitySubtypeTableTests {
    @Test
    func immutableTableMatchesLinkedLeanForAllPairsConcurrently() {
        let tags: [Nullability] = [.nonNull, .nullable, .platformType]
        // Include the first table access in concurrent callers.
        DispatchQueue.concurrentPerform(iterations: 90) { index in
            let i = (index / 3) % 3
            let j = index % 3
            #expect(LeanNullabilitySubtypePlanner.accepted(lhs: tags[i], rhs: tags[j])
                == (i != 1 || j != 0))
        }
        // Query the underlying linked Lean scalar, not the cached planner.
        let leanTags: [LeanBindings.Nullability] = [.nonNull, .nullable, .platformType]
        for i in tags.indices {
            for j in tags.indices {
                let expected = LeanParser.nullabilitySubtypeDecision(lhs: leanTags[i], rhs: leanTags[j])
                #expect(expected != nil)
                #expect(LeanNullabilitySubtypePlanner.accepted(lhs: tags[i], rhs: tags[j]) == expected)
            }
        }

    }

    @Test
    func ordinaryStructuralPrimitiveSubtypingKeepsNullabilityRelation() {
        let types = TypeSystem()
        let tags: [Nullability] = [.nonNull, .nullable, .platformType]
        for lhs in tags {
            for rhs in tags {
                let left = types.withNullability(lhs, for: types.intType)
                let right = types.withNullability(rhs, for: types.intType)
                #expect(types.isSubtype(left, right) == (lhs != .nullable || rhs != .nonNull))
            }
        }
    }
}
#endif
