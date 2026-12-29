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

    @Test(arguments: [false, true])
    func testEnumHelpersAreNeverListedAsJavaMethods(enumFileFirst: Bool) throws {
        let enumSource = """
        package t
        enum class Color(var value: Int) { RED(1) }
        """
        let holderSource = """
        package t
        class Holder(val color: Color)
        """
        let sources = enumFileFirst ? [enumSource, holderSource] : [holderSource, enumSource]
        let ctx = try loweringContext(from: sources, moduleName: "ReflectEnum", emit: .kirDump)
        #expect(!ctx.diagnostics.hasError)

        let names = try javaMethodRegistrations(in: ctx).map { $0.name }
        #expect(names.contains("getValue"))
        #expect(!names.contains { $0.hasPrefix("$enum") })
    }

    @Test(arguments: [false, true])
    func testClassSharedByTwoFilesIsRegisteredOnceWithAllMembers(reversed: Bool) throws {
        let files = [
            """
            package t
            class Payload {
                val size: Int = 1
                fun describe(): String = "payload"
            }
            class First(val payload: Payload)
            """,
            """
            package t
            class Second(val payload: Payload)
            """,
        ]
        let ctx = try loweringContext(
            from: reversed ? Array(files.reversed()) : files, moduleName: "ReflectTwoFiles", emit: .kirDump
        )
        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let symbol = try #require(sema.symbols.lookup(fqName: ["t", "Payload"].map(ctx.interner.intern)))
        let type = sema.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
        let token = RuntimeTypeCheckToken.encode(type: type, sema: sema, interner: ctx.interner)

        let metadata = try reflectionInitializerCalls(in: ctx, callee: "__kk_kclass_register_metadata")
        #expect(metadata.filter { $0.first == token }.count == 1)
        let names = try javaMethodRegistrations(in: ctx).filter { $0.token == token }.map { $0.name }
        #expect(names.sorted() == ["describe", "getSize"])
    }

    private func javaMethodRegistrations(in ctx: CompilationContext) throws -> [(token: Int64, name: String)] {
        let module = try #require(ctx.kir)
        var result: [(token: Int64, name: String)] = []
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name).hasPrefix("__ctor_reflect_init_")
            else { continue }
            for instruction in function.body {
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "__kk_java_class_register_declared_method",
                      arguments.count >= 2,
                      case let .intLiteral(token) = module.arena.expr(arguments[0]),
                      case let .stringLiteral(name) = module.arena.expr(arguments[1])
                else { continue }
                result.append((token, ctx.interner.resolve(name)))
            }
        }
        return result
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
