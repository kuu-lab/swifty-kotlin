@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NestedCallTypeContainmentLeanTests {
    @Test(arguments: [LeanParser.NestedCallTypeTag.nothing, .error])
    func followsProjectionsIntersectionsAndFunctionSlots(target: LeanParser.NestedCallTypeTag) {
        let types = TypeSystem()
        let hit = target == .nothing ? types.nothingType : types.errorType
        let miss = target == .nothing ? types.errorType : types.nothingType
        let wrapped = [
            types.make(.classType(ClassType(classSymbol: .invalid, args: [.star, .invariant(hit)]))),
            types.make(.classType(ClassType(classSymbol: .invalid, args: [.out(hit)]))),
            types.make(.classType(ClassType(classSymbol: .invalid, args: [.in(hit)]))),
            types.make(.intersection([miss, hit])),
            types.make(.functionType(FunctionType(params: [miss, hit], returnType: miss))),
            types.make(.functionType(FunctionType(params: [miss], returnType: hit))),
        ]
        for type in wrapped {
            #expect(LeanParser.nestedCallTypeContains(target, in: type, types: types, depth: 0))
        }

        let ignored = [
            miss,
            TypeID.invalid,
            types.make(.classType(ClassType(classSymbol: .invalid, args: [.star], enclosingTypeArgs: [.out(hit)]))),
            types.make(.functionType(FunctionType(
                contextReceivers: [hit], receiver: hit, params: [miss], returnType: miss, throws: [hit]
            ))),
            types.make(.kClassType(KClassType(argument: hit))),
        ]
        for type in ignored {
            #expect(!LeanParser.nestedCallTypeContains(target, in: type, types: types, depth: 0))
        }
    }

    @Test(arguments: [LeanParser.NestedCallTypeTag.nothing, .error])
    func visitsDepthSevenAndStopsAtEight(target: LeanParser.NestedCallTypeTag) {
        let types = TypeSystem()
        let hit = target == .nothing ? types.nullableNothingType : types.errorType
        let wrap: (TypeID) -> TypeID = { child in
            types.make(.classType(ClassType(classSymbol: .invalid, args: [.out(child)])))
        }
        let depthSeven = (0..<7).reduce(hit) { type, _ in wrap(type) }
        let depthEight = wrap(depthSeven)
        #expect(LeanParser.nestedCallTypeContains(target, in: hit, types: types, depth: 7))
        #expect(!LeanParser.nestedCallTypeContains(target, in: hit, types: types, depth: 8))
        #expect(LeanParser.nestedCallTypeContains(target, in: depthSeven, types: types, depth: 0))
        #expect(!LeanParser.nestedCallTypeContains(target, in: depthEight, types: types, depth: 0))
        #expect(LeanParser.nestedCallTypeContains(target, in: depthEight, types: types, depth: -1))
        #expect(LeanParser.nestedCallTypeContains(target, in: hit, types: types, depth: Int.min))
    }

    @Test
    func nestedFactoryBindsTheTypeInferredFromTheEarlierArgument() throws {
        let context = try semaContext(from: """
        class Box<T>(val value: T)
        fun <T> makeBox(): Box<T> = Box("factory" as T)
        fun <T> consume(first: Box<T>, second: Box<T>): T = second.value
        fun inferred() {
            val result = consume(Box("first"), makeBox())
        }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let factory = try #require(nameRefCallExprID(named: "makeBox", in: ast, interner: context.interner))
        let outer = try #require(nameRefCallExprID(named: "consume", in: ast, interner: context.interner))
        #expect(sema.bindings.callBinding(for: factory)?.substitutedTypeArguments == [sema.types.stringType])
        #expect(sema.bindings.exprType(for: outer) == sema.types.stringType)
    }
}
