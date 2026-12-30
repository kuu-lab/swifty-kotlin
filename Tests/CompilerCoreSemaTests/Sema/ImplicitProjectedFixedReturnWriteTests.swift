@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ImplicitProjectedFixedReturnWriteTests {
    private static let declarations = """
        interface Read<out E>
        class IntRead: Read<Int>
        class EmptyRead: Read<Nothing>
        class NullRead: Read<Nothing?>
        class Sink<T> { fun put(source: Read<T>): Boolean = false }
        var calls = 0
        fun produce(): Read<Int> { calls = calls + 1; return IntRead() }
        fun bottom(): Read<Nothing> { calls = calls + 1; return EmptyRead() }
        fun nullableBottom(): Read<Nothing?> = NullRead()
        """

    @Test
    func fixedReturnInputsUseOrdinaryReceiverScopeAndEvaluateOnce() throws {
        let source = Self.declarations + "\n" + """
            fun Sink<*>.put(source: Read<Int>): Boolean = true
            fun Sink<out Int>.extensionOut(): Boolean = put(produce())
            fun Sink<*>.extensionStar(): Boolean = put(source = produce())
            fun Sink<out Int>.memberBottom(): Boolean = put(bottom())
            fun Sink<Int>.memberNormal(): Boolean = put(produce())
            fun extensionDirect(s: Sink<out Int>): Boolean = s.put(produce())
            """
        let ctx = try kirContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let expected: [String: String] = [
            "extensionOut": "put", "extensionStar": "put", "extensionDirect": "put",
            "memberBottom": "Sink.put", "memberNormal": "Sink.put",
        ]
        var checked = Set<String>()
        for (id, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let callee = sema.symbols.symbol(binding.chosenCallee),
                  callee.fqName.last == ctx.interner.intern("put")
            else { continue }
            let prefix = String(decoding: source.utf8.prefix(range.start.offset), as: UTF8.self)
            let line = prefix.split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
            guard let function = expected.keys.first(where: {
                line.contains(".\($0)(") || line.contains("fun \($0)(")
            }), let owner = expected[function]
            else {
                Issue.record("Unexpected source put call at \(range.start.offset)")
                continue
            }
            #expect(callee.fqName.map(ctx.interner.resolve).joined(separator: ".") == owner, "\(function)")
            checked.insert(function)
        }
        #expect(checked == Set(expected.keys))
        try LoweringPhase().run(ctx)
        let module = try #require(ctx.kir)
        for name in expected.keys {
            let function = try #require(findAllKIRFunctions(in: module).first {
                ctx.interner.resolve($0.name) == name
            })
            let factory = name == "memberBottom" ? "bottom" : "produce"
            let symbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(factory)]))
            let calls = function.body.filter {
                guard case let .call(target, _, _, _, _, _, _, _) = $0 else { return false }
                return target == symbol
            }
            #expect(calls.count == 1, "\(name)")
        }
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func nonBottomFixedReturnInputsRemainInapplicableThroughProjection() throws {
        let ctx = try semaContext(from: Self.declarations + "\n" + """
            fun Sink<out Int>.badOut(): Boolean = put(produce())
            fun Sink<*>.badStar(): Boolean = put(source = produce())
            fun Sink<out Int?>.badNullable(): Boolean = put(nullableBottom())
            """, expecting: [.error(count: 3)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-VAR-OUT" })
    }

    @Test
    func genericAndOverloadedFactoriesRetainOrdinaryContextualInference() throws {
        let ctx = try kirContext(from: Self.declarations + "\n" + """
            fun <T> genericRead(): Read<T> = null as Read<T>
            fun overloaded(): Read<Int> = IntRead()
            fun overloaded(tag: Int = 0): Read<String> = null as Read<String>
            fun Sink<Int>.genericControl(): Boolean = put(genericRead())
            fun Sink<Int>.overloadedControl(): Boolean = put(overloaded())
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        for (name, inferredArguments) in [("genericRead", [sema.types.intType]), ("overloaded", [])] {
            let calls = sema.bindings.callBindings.filter { id, binding in
                guard let range = ast.arena.exprRange(id),
                      ctx.sourceManager.origin(of: range.start.file) == .user,
                      sema.symbols.symbol(binding.chosenCallee)?.fqName == [ctx.interner.intern(name)]
                else { return false }
                return true
            }
            let binding = try #require(calls.values.first)
            #expect(calls.count == 1)
            #expect(binding.substitutedTypeArguments == inferredArguments)
            #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.parameterTypes.isEmpty == true)
        }
    }

    @Test
    func projectedReceiverKeepsLocalShadowAndOverloadedReadableFactoryBindings() throws {
        let ctx = try kirContext(from: """
            interface Read<out E>
            class IntRead: Read<Int>
            class EmptyRead: Read<Nothing>
            class Sink<T> { fun put(source: Read<T>): Boolean = false }
            fun produce(): Read<Int> = IntRead()
            fun overloaded(): Read<Nothing> = EmptyRead()
            fun overloaded(tag: Int = 0): Read<Int> = IntRead()
            fun Sink<out Int>.overloadedProjected(): Boolean = put(overloaded())
            fun Sink<out Int>.localFixed(): Boolean {
                fun produce(): Read<Nothing> = EmptyRead()
                return put(produce())
            }
            class FactoryHost {
                fun produce(): Read<Nothing> = EmptyRead()
                fun Sink<out Int>.memberFactory(): Boolean = put(produce())
            }
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var factoryCount = 0
        var putCount = 0
        for (id, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let chosen = sema.symbols.symbol(binding.chosenCallee),
                  let name = chosen.fqName.last.map(ctx.interner.resolve)
            else { continue }
            if name == "put" {
                #expect(chosen.fqName.map(ctx.interner.resolve) == ["Sink", "put"])
                putCount += 1
            } else if name == "produce" || name == "overloaded" {
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(signature.parameterTypes.isEmpty)
                guard case let .classType(result) = sema.types.kind(of: signature.returnType),
                      let arg = result.args.first
                else {
                    Issue.record("Expected a projected-bottom carrier")
                    continue
                }
                switch arg {
                case let .invariant(type), let .out(type):
                    #expect(type == sema.types.nothingType)
                default:
                    Issue.record("Expected a concrete bottom type argument")
                }
                factoryCount += 1
            }
        }
        #expect(factoryCount == 3)
        #expect(putCount == 3)
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }
}
