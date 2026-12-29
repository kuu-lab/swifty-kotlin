@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct ReflectionInitializerRegistrationTests {
    @Test
    func testSharedClassesAreRegisteredOnceAcrossReflectionInitializers() throws {
        let source = """
        package t
        class Payload
        open class Base
        class First : Base() { val payload: Payload = Payload() }
        class Second : Base() { val payload: Payload = Payload() }
        """
        let ctx = try loweringContext(from: [source], moduleName: "ReflectOnce", emit: .kirDump)
        #expect(!ctx.diagnostics.hasError)

        let registrations = try reflectionInitializerCalls(in: ctx, callee: "__kk_kclass_register_metadata")
        let tokens = registrations.compactMap(\.first)
        #expect(tokens.count == Set(tokens).count)

        let sema = try #require(ctx.sema)
        for name in ["Payload", "Base", "First", "Second"] {
            let symbol = try #require(sema.symbols.lookup(fqName: ["t", name].map(ctx.interner.intern)))
            let type = sema.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
            let token = RuntimeTypeCheckToken.encode(type: type, sema: sema, interner: ctx.interner)
            #expect(tokens.filter { $0 == token }.count == 1, "\(name)")
        }
    }

    @Test
    func testSealedSubclassReachedThroughItsParentKeepsItsSupertypeEdges() throws {
        let source = """
        package t
        interface Named
        sealed class Shape
        class Circle : Shape(), Named
        """
        let ctx = try loweringContext(from: [source], moduleName: "ReflectSealed", emit: .kirDump)
        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let ids = try ["Circle", "Named"].map { name in
            let symbol = try #require(sema.symbols.lookup(fqName: ["t", name].map(ctx.interner.intern)))
            return RuntimeTypeCheckToken.stableNominalTypeID(symbol: symbol, sema: sema, interner: ctx.interner)
        }
        let edges = try reflectionInitializerCalls(in: ctx, callee: "kk_type_register_iface")
        #expect(edges.contains(ids))
    }

    private func reflectionInitializerCalls(in ctx: CompilationContext, callee name: String) throws -> [[Int64]] {
        let module = try #require(ctx.kir)
        var result: [[Int64]] = []
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name).hasPrefix("__ctor_reflect_init_")
            else { continue }
            for instruction in function.body {
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == name
                else { continue }
                result.append(arguments.compactMap { argument in
                    guard case let .intLiteral(value) = module.arena.expr(argument) else { return nil }
                    return value
                })
            }
        }
        return result
    }
}
