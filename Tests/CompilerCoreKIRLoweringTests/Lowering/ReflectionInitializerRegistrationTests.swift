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
        let edges = try reflectionInitializerCalls(in: ctx, callee: "__kk_type_register_iface")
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
        fun probe(): Any = Color::class
        """
        let sources = enumFileFirst ? [enumSource, holderSource] : [holderSource, enumSource]
        let ctx = try loweringContext(from: sources, moduleName: "ReflectEnum", emit: .kirDump)
        #expect(!ctx.diagnostics.hasError)

        let names = try javaMethodRegistrations(in: ctx).map { $0.name }
        #expect(names.contains("getValue"))
        #expect(!names.contains { $0.hasPrefix("$enum") })
    }

    @Test(arguments: [false, true])
    func testUserMembersWithEnumHelperPrefixRemainVisible(enumFileFirst: Bool) throws {
        let classSource = """
        package t
        class Probe {
            fun `$enumConstructorProperty$ordinary`(): Int = 7
            fun `$enumPropertySetter$ordinary`(): Int = 8
            fun `$enumEnsureInit$ordinary`(): Int = 9
            fun other(): Int = 10
        }
        fun probe(): Any = Probe::class
        """
        let enumSource = """
        package t
        enum class Color(var value: Int) {
            RED(1);
            fun `$enumConstructorProperty$ordinary`(): Int = 7
            fun `$enumPropertySetter$ordinary`(): Int = 8
            fun `$enumEnsureInit$ordinary`(): Int = 9
        }
        fun color(): Any = Color::class
        """
        let sources = enumFileFirst ? [enumSource, classSource] : [classSource, enumSource]
        let ctx = try loweringContext(from: sources, moduleName: "ReflectUserEnumNames", emit: .kirDump)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let names = ["$enumConstructorProperty$ordinary", "$enumPropertySetter$ordinary", "$enumEnsureInit$ordinary"]
        let registrations = try javaMethodRegistrations(in: ctx)
        for owner in ["Probe", "Color"] {
            let symbol = try #require(sema.symbols.lookup(fqName: ["t", owner].map(ctx.interner.intern)))
            let type = sema.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
            let token = RuntimeTypeCheckToken.encode(type: type, sema: sema, interner: ctx.interner)
            let registered = Set(registrations.filter { $0.token == token }.map { $0.name })
            #expect(Set(names).isSubset(of: registered))
            if owner == "Probe" {
                #expect(registered.contains("other"))
            } else {
                #expect(registered.contains("getValue"))
                #expect(!registered.contains("$enumConstructorProperty$value"))
                #expect(!registered.contains("$enumPropertySetter$value"))
                #expect(!registered.contains("$enumEnsureInit$"))
            }
            let sourceMembers = sema.symbols.declaredChildren(of: symbol).compactMap { sema.symbols.symbol($0) }
            for name in names {
                #expect(sourceMembers.contains { member in
                    ctx.interner.resolve(member.name) == name && !member.flags.contains(.synthetic)
                })
            }
        }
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

    @Test(arguments: [false, true], [false, true])
    func testClassFirstSeenAsNullableOrGenericIsRegisteredUnderItsClassLiteralToken(
        generic: Bool, reversed: Bool
    ) throws {
        let parameters = generic ? "<T>" : ""
        let first = generic ? "Payload<Int>?" : "Payload?"
        let second = generic ? "Payload<String>" : "Payload"
        let files = [
            """
            package t
            class First(val payload: \(first))
            class Payload\(parameters)
            """,
            """
            package t
            class Second(val payload: \(second))
            fun probe(): Any = Payload::class
            """,
        ]
        let ctx = try loweringContext(
            from: reversed ? Array(files.reversed()) : files, moduleName: "ReflectNullable", emit: .kirDump
        )
        #expect(!ctx.diagnostics.hasError)

        let literalTokens = try classLiteralTokens(in: ctx, function: "probe")
        #expect(literalTokens.count == 1)
        let token = try #require(literalTokens.first)
        let metadata = try reflectionInitializerCalls(in: ctx, callee: "__kk_kclass_register_metadata")
        #expect(metadata.filter { $0.first == token }.count == 1)
        let nullableToken = token | RuntimeTypeCheckToken.nullableFlag
        #expect(!metadata.contains { $0.first == nullableToken })
    }

    private func classLiteralTokens(in ctx: CompilationContext, function name: String) throws -> [Int64] {
        let module = try #require(ctx.kir)
        var result: [Int64] = []
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name) == name
            else { continue }
            for instruction in function.body {
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "__kk_kclass_create",
                      let first = arguments.first,
                      case let .intLiteral(token) = module.arena.expr(first)
                else { continue }
                result.append(token)
            }
        }
        return result
    }

    private func javaMethodRegistrations(in ctx: CompilationContext) throws -> [(token: Int64, name: String)] {
        let module = try #require(ctx.kir)
        var result: [(token: Int64, name: String)] = []
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration else { continue }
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
