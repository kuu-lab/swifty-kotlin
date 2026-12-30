@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
