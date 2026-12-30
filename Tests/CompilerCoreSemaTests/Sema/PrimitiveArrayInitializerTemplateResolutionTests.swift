@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct PrimitiveArrayInitializerTemplateResolutionTests {
    @Test
    func primitiveConstructorsRetainSourceMembersAndArityOverloads() throws {
        let types = ["Boolean", "Byte", "Char", "Double", "Float", "Long", "Short"]
        let common = "kotlin/PrimitiveArrayInitConstructors.kt"
        let catalog = try BundledStdlib.collectBundledStdlibSources()
        // Run the ordinary declaration controls identically before and after
        // moving the seven real source files into one virtual source.
        let initializerPaths = catalog.contains { $0.path == "__bundled_\(common)" }
            ? [common] : types.map { "kotlin/\($0)Array/Stdlib.kt" }
        let source = types.map { type in
            """
            fun direct\(type)(value: \(type)): \(type)Array = \(type)Array(2) { value }
            fun sizeRef\(type)(): (Int) -> \(type)Array = ::\(type)Array
            fun initRef\(type)(): (Int, (Int) -> \(type)) -> \(type)Array = ::\(type)Array
            fun nonLocal\(type)(value: \(type)): \(type) {
                \(type)Array(2) { return value }
                return value
            }
            """
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source, includeStdlib: false,
            bundledStdlibFiles: initializerPaths + ["kotlin/PrimitiveArraySizeConstructors.kt", "kotlin/internal/Annotations.kt"])
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for type in types {
            let name = ctx.interner.intern(type + "Array")
            let fqName = [ctx.interner.intern("kotlin"), name]
            let initSymbol = try #require(sema.symbols.lookupAll(fqName: fqName).first {
                sema.symbols.isSourceBackedSymbol($0)
                    && sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 2
            })
            let sizeSymbol = try #require(sema.symbols.lookupAll(fqName: fqName).first {
                sema.symbols.isSourceBackedSymbol($0)
                    && sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 1
            })
            #expect(initSymbol != sizeSymbol)
            #expect(sema.symbols.symbol(initSymbol)?.flags.contains(.inlineFunction) == true)
            #expect(sema.symbols.externalLinkName(for: initSymbol) == nil)
            #expect(sema.symbols.externalLinkName(for: sizeSymbol) == "kk_array_new_checked")
            let direct = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
                guard case let .call(callee, _, args, _) = expression,
                      args.count == 2,
                      case let .nameRef(calleeName, _) = ast.arena.expr(callee)
                else { return false }
                return calleeName == name
            }
            #expect(direct.count == 2)
            for call in direct {
                #expect(sema.bindings.callBinding(for: call)?.chosenCallee == initSymbol)
            }
            let references = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
                if case let .callableRef(_, member, _) = expression { return member == name }
                return false
            }
            #expect(references.count == 2)
            let chosen = references.compactMap {
                sema.bindings.callableReferenceBinding(for: $0)?.chosenCallee ?? sema.bindings.identifierSymbol(for: $0)
            }
            #expect(Set(chosen) == [sizeSymbol, initSymbol])
        }
    }
}
