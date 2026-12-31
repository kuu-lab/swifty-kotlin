@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ScopeSamPropertyReferenceTests {
    @Test(arguments: [false, true], [
        "bound", "unbound", "named", "closed", "substitution", "near", "competing",
        "wrong", "arity", "receiver", "unavailable", "ambiguous",
    ])
    func receiverSamArgumentsUseTheSelectedSignature(imported: Bool, mode: String) throws {
        for member in [false, true] {
            let result = mode == "near" ? "String" : mode == "wrong" ? "Boolean" : "Int"
            let generic = mode == "closed" || mode == "substitution"
            let parameter = mode == "unbound" ? "v: V" : ""
            let sam = generic ? "fun interface Supplier<T> { fun get(): T }" : "fun interface Supplier { fun get(\(parameter)): \(result) }"
            let supplier = generic ? "Supplier<\(mode == "closed" ? "Int" : "T")>" : "Supplier"
            let prefix = member ? "" : mode == "substitution" ? "<T> C<T>." : "C."
            let name = mode == "unavailable" ? "missing" : "accept"
            let method = "fun \(prefix)\(name)(\(mode == "named" ? "n: Int, " : "")s: \(supplier)): Int = 1"
            let overload = switch mode {
            case "competing": "fun \(prefix)accept(f: () -> String): Int = 2"
            case "ambiguous": "fun \(prefix)accept(s: Other): Int = 2"
            default: ""
            }
            let definitions = method + "\n" + overload
            let owner = mode == "substitution" ? "C<T>" : "C"
            let receiver = mode == "receiver" ? "D" : mode == "substitution" ? "C<Int>" : "C"
            let declarations = member ? "class \(owner) { \(definitions) }" : "class \(owner)\n\(definitions)"
            let argument = switch mode {
            case "unbound", "arity": "V::item"
            case "named": "s = v::item, n = 1"
            default: "v::item"
            }
            let ctx = try propertyReferenceContext(imported: imported, source: """
                \(sam)
                fun interface Other { fun get(): Int }
                class D
                \(declarations)
                fun ref(c: \(receiver), v: V): Int = c.accept(\(argument))
                """)
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let ids = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }
            let reference = try #require(ids.first {
                if case .callableRef = ast.arena.expr($0) { return true }
                return false
            })
            let call = try #require(ids.first {
                guard case let .memberCall(_, _, _, args, _) = ast.arena.expr($0) else { return false }
                return args.contains { $0.expr == reference }
            })
            if ["wrong", "arity", "receiver", "unavailable", "ambiguous"].contains(mode) {
                #expect(ctx.diagnostics.hasError, "member=\(member)")
                #expect(!sema.bindings.isSamConversion(reference), "member=\(member)")
                continue
            }
            try #require(!ctx.diagnostics.hasError, "member=\(member) \(ctx.diagnostics.diagnostics)")
            let matchingNear = mode == "near" || mode == "competing"
            #expect(sema.bindings.identifierSymbol(for: reference) == ctx.symbol(matchingNear ? "app.item" : "lib.item"))
            let binding = try #require(sema.bindings.callBinding(for: call))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(chosen.fqName.map(ctx.interner.resolve).joined(separator: ".") == (member ? "app.C.accept" : "app.accept"))
            if mode == "competing" {
                #expect(!sema.bindings.isSamConversion(reference))
                continue
            }
            #expect(sema.bindings.isSamConversion(reference))
            let interface = try #require(sema.bindings.samInterfaceType(for: reference))
            let underlying = try #require(sema.bindings.samUnderlyingFunctionType(for: reference))
            guard case let .classType(nominal) = sema.types.kind(of: interface),
                  case let .functionType(function) = sema.types.kind(of: underlying) else {
                Issue.record("Expected the selected receiver call to adapt the reference")
                continue
            }
            #expect(nominal.classSymbol == ctx.symbol("app.Supplier"))
            #expect(function.params.count == (mode == "unbound" ? 1 : 0))
            #expect(sema.types.displayName(of: function.returnType, symbols: sema.symbols, interner: ctx.interner) == result)
        }
    }
}
