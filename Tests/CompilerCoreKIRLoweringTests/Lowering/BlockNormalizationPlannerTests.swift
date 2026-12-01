#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct BlockNormalizationPlannerTests {
    private func makeModule(
        body: [KIRInstruction], locations: [SourceRange?], interner: StringInterner, arena: KIRArena
    ) -> (KIRModule, KIRDeclID) {
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("main"), params: [],
            returnType: TypeSystem().unitType, body: body, isSuspend: false, isInline: false,
            instructionLocations: locations
        )
        let declID = arena.appendDecl(.function(function))
        return (KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena), declID)
    }

    private func functionInDecl(_ declID: KIRDeclID, module: KIRModule) -> KIRFunction? {
        module.arena.decl(declID)?.function
    }

    private func range(_ offset: Int) -> SourceRange {
        SourceRange(
            start: SourceLocation(file: FileID(rawValue: 0), offset: offset),
            end: SourceLocation(file: FileID(rawValue: 0), offset: offset + 1)
        )
    }

    @Test
    func leanPlannerMapsKeptInstructionsAndAppendedReturn() throws {
        #expect(try #require(LeanBlockNormalizationPlanner.plan(kinds: [])) == [0])
        #expect(try #require(LeanBlockNormalizationPlanner.plan(kinds: [0, 4, 1, 2])) == [2, 4])
        #expect(try #require(LeanBlockNormalizationPlanner.plan(kinds: [0, 4, 1])) == [2, 0])
        #expect(try #require(LeanBlockNormalizationPlanner.plan(kinds: [3])) == [1])
    }

    @Test
    func emptyFunctionReceivesReturnUnit() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (module, declID) = makeModule(body: [], locations: [], interner: interner, arena: arena)

        try NormalizeBlocksPass().run(module: module, ctx: makeKIRContext(interner: interner))

        let function = try #require(functionInDecl(declID, module: module))
        #expect(function.body == [.returnUnit])
        #expect(function.instructionLocations == [nil])
    }

    @Test
    func keptInstructionsKeepParallelSourceLocations() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let locations: [SourceRange?] = [range(10), range(20), range(30), range(40)]
        let (module, declID) = makeModule(
            body: [.beginBlock, .nop, .endBlock, .returnUnit],
            locations: locations, interner: interner, arena: arena
        )

        try NormalizeBlocksPass().run(module: module, ctx: makeKIRContext(interner: interner))

        let function = try #require(functionInDecl(declID, module: module))
        #expect(function.body == [.nop, .returnUnit])
        #expect(function.instructionLocations == [locations[1], locations[3]])
    }

    @Test
    func missingLocationsAndAlreadyReturningBodiesRemainAlignedAndIdempotent() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let value = arena.appendExpr(.temporary(0))
        let (module, declID) = makeModule(
            body: [.beginBlock, .nop, .endBlock, .returnValue(value)],
            locations: [], interner: interner, arena: arena
        )
        let ctx = makeKIRContext(interner: interner)

        try NormalizeBlocksPass().run(module: module, ctx: ctx)
        let once = try #require(functionInDecl(declID, module: module))
        #expect(once.body == [.nop, .returnValue(value)])
        #expect(once.instructionLocations == [nil, nil])

        try NormalizeBlocksPass().run(module: module, ctx: ctx)
        let twice = try #require(functionInDecl(declID, module: module))
        #expect(twice.body == once.body)
        #expect(twice.instructionLocations == once.instructionLocations)
    }
}
#endif
