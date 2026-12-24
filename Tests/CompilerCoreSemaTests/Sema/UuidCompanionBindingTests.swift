@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite(.serialized)
struct UuidCompanionBindingTests {
    @Test
    func artifactNilWorksWithValueEqualityAndHashCode() throws {
        let source = """
        @file:OptIn(kotlin.uuid.ExperimentalUuidApi::class)
        package golden.sema
        import kotlin.uuid.Uuid

        fun uuidCompanionNilEquality(): Boolean = Uuid.NIL == Uuid.fromLongs(0L, 0L)
        fun uuidCompanionNilHashCode(): Int = Uuid.NIL.hashCode()
        """
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: artifact)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        func nominal(_ name: String, args: [TypeArg] = []) throws -> TypeID {
            let declaration = try #require(ctx.symbol(name))
            return sema.types.make(.classType(ClassType(classSymbol: declaration, args: args, nullability: .nonNull)))
        }
        let uuid = try nominal("kotlin.uuid.Uuid")
        let companion = try nominal("kotlin.uuid.Uuid.Companion")
        func oneCall(_ name: String) throws -> ExprID {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            try #require(calls.count == 1)
            return try #require(calls.first)
        }
        let nilReads = memberCallExprIDs(named: "NIL", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        try #require(nilReads.count == 2)
        for read in nilReads {
            let target = try #require(sema.bindings.identifierSymbol(for: read))
            let declaration = try #require(sema.symbols.symbol(target))
            #expect(declaration.kind == .property)
            #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "uuid", "Uuid", "Companion", "NIL"])
            #expect(sema.bindings.exprType(for: read) == uuid)
        }

        func expectCall(
            _ call: ExprID, _ path: [String], _ receiver: TypeID, _ arguments: [TypeID], _ result: TypeID, _ names: [String]
        ) throws {
            let target = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let declaration = try #require(sema.symbols.symbol(target))
            let signature = try #require(sema.symbols.functionSignature(for: target))
            #expect(declaration.fqName.map(ctx.interner.resolve) == path)
            #expect(signature.receiverType == receiver)
            #expect(signature.parameterTypes == arguments)
            #expect(signature.valueParameterSymbols.compactMap { id in
                sema.symbols.symbol(id).map { ctx.interner.resolve($0.name) }
            } == names)
            #expect(signature.returnType == result)
            #expect(sema.bindings.exprType(for: call) == result)
        }

        try expectCall(
            oneCall("fromLongs"), ["kotlin", "uuid", "Uuid", "Companion", "fromLongs"], companion,
            [sema.types.longType, sema.types.longType], uuid, ["mostSignificantBits", "leastSignificantBits"]
        )
        let hash = try oneCall("hashCode")
        try expectCall(hash, ["kotlin", "uuid", "Uuid", "hashCode"], uuid, [], sema.types.intType, [])
        let equal = try #require(firstExprID(in: ast) { id, expr in
            guard case .binary(.equal, _, _, _) = expr else { return false }
            return isUserSourceExpr(id, in: ctx)
        })
        try expectCall(equal, ["kotlin", "uuid", "Uuid", "equals"], uuid, [sema.types.nullableAnyType], sema.types.booleanType, ["other"])
    }
}
