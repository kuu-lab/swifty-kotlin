@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ComposeLoweringPlanTests {
    private struct Fixture {
        let sema: SemaModule
        let interner: StringInterner
        let arena = KIRArena()
        let composer: SymbolID
        let nullableComposer: TypeID
        let nonNullComposer: TypeID
        let currentComposerGetter: SymbolID

        init() {
            let (sema, symbols, types, interner) = makeSemaModule()
            self.sema = sema
            self.interner = interner
            let package = ["androidx", "compose", "runtime"].map(interner.intern)
            let composerName = interner.intern("Composer")
            composer = symbols.define(
                kind: .class, name: composerName, fqName: package + [composerName],
                declSite: nil, visibility: .public, flags: []
            )
            nullableComposer = types.make(.classType(ClassType(classSymbol: composer, args: [], nullability: .nullable)))
            nonNullComposer = types.make(.classType(ClassType(classSymbol: composer, args: [], nullability: .nonNull)))
            sema.composePluginEnabled = true
            sema.composeComposerSymbol = composer
            sema.composeComposerType = nullableComposer

            let propertyName = interner.intern("currentComposer")
            currentComposerGetter = symbols.define(
                kind: .property, name: propertyName, fqName: package + [propertyName],
                declSite: nil, visibility: .public, flags: []
            )
        }

        func define(_ name: String, kind: SymbolKind = .function) -> SymbolID {
            let name = interner.intern(name)
            return sema.symbols.define(
                kind: kind, name: name, fqName: [name], declSite: nil, visibility: .public, flags: []
            )
        }

        func range(_ offset: Int) -> SourceRange {
            let file = FileID(rawValue: 0)
            return SourceRange(
                start: CompilerCore.SourceLocation(file: file, offset: offset),
                end: CompilerCore.SourceLocation(file: file, offset: offset + 1)
            )
        }

        func lower(
            caller: SymbolID, params: [KIRParameter], body: [KIRInstruction]
        ) throws -> KIRFunction {
            let decl = arena.appendDecl(.function(KIRFunction(
                symbol: caller, name: interner.intern("caller"), params: params, returnType: sema.types.unitType,
                body: body, isSuspend: false, isInline: false, sourceRange: range(100),
                instructionLocations: body.indices.map { range($0) }
            )))
            let module = KIRModule(files: [], arena: arena)
            try ComposeLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
            return try #require(arena.decl(decl)?.function)
        }
    }

    @Test
    func keepsCallsBeforeTheFirstBlockAndPrefersInjectedComposer() throws {
        let fixture = Fixture()
        let caller = fixture.define("caller")
        let target = fixture.define("target")
        fixture.sema.composableFunctions = [caller, target]
        let explicitComposer = fixture.define("explicitComposer", kind: .valueParameter)
        let argument = fixture.arena.appendTemporary(type: fixture.sema.types.intType)
        let receiver = fixture.arena.appendTemporary(type: fixture.nonNullComposer)
        let result = fixture.arena.appendTemporary(type: fixture.nullableComposer)
        let thrown = fixture.arena.appendTemporary(type: fixture.sema.types.anyType)
        let callee = fixture.interner.intern("target")
        let dispatch = KIRDispatchKind.itable(interfaceSlot: 2, methodSlot: 3)
        let direct: KIRInstruction = .call(
            symbol: target, callee: callee, arguments: [argument], result: nil, canThrow: true,
            thrownResult: thrown, isSuperCall: true, qualifiedSuperType: fixture.composer
        )
        let virtual: KIRInstruction = .virtualCall(
            symbol: target, callee: callee, receiver: receiver, arguments: [argument],
            result: nil, canThrow: true, thrownResult: thrown, dispatch: dispatch
        )
        let getter: KIRInstruction = .call(
            symbol: fixture.currentComposerGetter, callee: fixture.interner.intern("getter"),
            arguments: [], result: result, canThrow: false
        )
        let unusedGetter: KIRInstruction = .call(
            symbol: target, callee: fixture.interner.intern("<get-currentComposer>"),
            arguments: [], result: nil, canThrow: false
        )
        let lowered = try fixture.lower(
            caller: caller,
            params: [KIRParameter(symbol: explicitComposer, type: fixture.nonNullComposer)],
            body: [direct, virtual, unusedGetter, .beginBlock, direct, virtual, getter, unusedGetter,
                   .endBlock, .beginBlock, .returnUnit, .endBlock]
        )

        try #require(lowered.params.count == 3)
        let injected = lowered.params[1]
        #expect(injected.symbol != explicitComposer)
        #expect(fixture.sema.symbols.symbol(injected.symbol)?.name == fixture.interner.intern("$composer"))
        try #require(lowered.body.count == 13)
        guard case let .constValue(composer, .symbolRef(symbol)) = lowered.body[4],
              case let .constValue(changed, .intLiteral(0)) = lowered.body[5]
        else {
            Issue.record("Expected composer and changed-mask preamble")
            return
        }
        #expect(symbol == injected.symbol)
        #expect(lowered.body == [
            direct, virtual, unusedGetter, .beginBlock,
            .constValue(result: composer, value: .symbolRef(injected.symbol)),
            .constValue(result: changed, value: .intLiteral(0)),
            .call(symbol: target, callee: callee, arguments: [argument, composer, changed], result: nil,
                  canThrow: true, thrownResult: thrown, isSuperCall: true, qualifiedSuperType: fixture.composer),
            .virtualCall(symbol: target, callee: callee, receiver: receiver, arguments: [argument, composer, changed],
                         result: nil, canThrow: true, thrownResult: thrown, dispatch: dispatch),
            .copy(from: composer, to: result), .endBlock, .beginBlock, .returnUnit, .endBlock,
        ])
        #expect(lowered.instructionLocations == [0, 1, 2, 3, 100, 100, 4, 5, 6, 8, 9, 10, 11].map(fixture.range))
    }

    enum ExplicitComposer: CaseIterable {
        case nullable
        case nonNull
        case missing
    }

    @Test(arguments: ExplicitComposer.allCases)
    func startsBlocklessPreambleAndDropsAnUnusedGetter(_ explicit: ExplicitComposer) throws {
        let fixture = Fixture()
        let caller = fixture.define("caller")
        fixture.sema.composableFunctions = [fixture.define("target")]
        let parameter = fixture.define("composer", kind: .valueParameter)
        let explicitType: TypeID?
        switch explicit {
        case .nullable: explicitType = fixture.nullableComposer
        case .nonNull: explicitType = fixture.nonNullComposer
        case .missing: explicitType = nil
        }
        let lowered = try fixture.lower(
            caller: caller,
            params: explicitType.map { [KIRParameter(symbol: parameter, type: $0)] } ?? [],
            body: [
                .nop,
                .call(callee: fixture.interner.intern("<get-currentComposer>"), arguments: [], result: nil, canThrow: false),
                .returnUnit,
            ]
        )

        try #require(lowered.body.count == 4)
        guard case let .constValue(composer, value) = lowered.body[0],
              case .constValue(_, .intLiteral(0)) = lowered.body[1]
        else {
            Issue.record("Expected composer and changed-mask preamble")
            return
        }
        #expect(value == (explicitType == nil ? .null : .symbolRef(parameter)))
        #expect(fixture.arena.exprType(composer) == (explicitType ?? fixture.nullableComposer))
        #expect(Array(lowered.body.suffix(2)) == [.nop, .returnUnit])
        #expect(lowered.instructionLocations == [100, 100, 0, 2].map(fixture.range))
    }

    @Test
    func emitsPreambleAfterATrailingBlockMarkerForAnEarlierGetter() throws {
        let fixture = Fixture()
        fixture.sema.composableFunctions = [fixture.define("target")]
        let getter: KIRInstruction = .call(
            callee: fixture.interner.intern("<get-currentComposer>"),
            arguments: [], result: nil, canThrow: false
        )
        let lowered = try fixture.lower(
            caller: fixture.define("caller"), params: [], body: [getter, .beginBlock]
        )

        try #require(lowered.body.count == 4)
        #expect(Array(lowered.body.prefix(2)) == [getter, .beginBlock])
        guard case .constValue(_, .null) = lowered.body[2],
              case .constValue(_, .intLiteral(0)) = lowered.body[3]
        else {
            Issue.record("Expected composer and changed-mask preamble")
            return
        }
        #expect(lowered.instructionLocations == [0, 1, 100, 100].map(fixture.range))
    }

    @Test
    func injectsParametersWithoutEmittingPreambleWhenThereAreNoCandidates() throws {
        let fixture = Fixture()
        let caller = fixture.define("caller")
        fixture.sema.composableFunctions = [caller]
        let body: [KIRInstruction] = [.beginBlock, .returnUnit, .endBlock]
        let lowered = try fixture.lower(caller: caller, params: [], body: body)

        #expect(lowered.params.count == 2)
        #expect(lowered.body == body)
        #expect(lowered.instructionLocations == body.indices.map(fixture.range))
    }
}
