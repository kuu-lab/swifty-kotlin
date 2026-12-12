#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct KClassAncestorRegistrationLeanMigrationTests {
    private enum MetadataEvent: Equatable {
        case metadata(String)
        case sealedEdge(parent: String, child: String)
    }

    private func defineClass(
        _ name: String,
        sema: SemaModule,
        interner: StringInterner,
        kind: SymbolKind = .class,
        flags: SymbolFlags = []
    ) -> SymbolID {
        let interned = interner.intern(name)
        return sema.symbols.define(
            kind: kind,
            name: interned,
            fqName: [interned],
            declSite: nil,
            visibility: .private,
            flags: flags
        )
    }

    private func metadataEvents(
        in body: [KIRInstruction],
        interner: StringInterner
    ) -> [MetadataEvent] {
        var stringConstants: [KIRExprID: String] = [:]
        var tokenClassNames: [KIRExprID: String] = [:]
        var events: [MetadataEvent] = []

        for instruction in body {
            switch instruction {
            case let .constValue(result, value):
                if case let .stringLiteral(string) = value {
                    stringConstants[result] = interner.resolve(string)
                }
            case let .call(_, callee, arguments, _, _, _, _, _):
                switch interner.resolve(callee) {
                case "__kk_kclass_register_metadata":
                    guard arguments.count >= 3,
                          let className = stringConstants[arguments[2]]
                    else { continue }
                    tokenClassNames[arguments[0]] = className
                    events.append(.metadata(className))
                case "__kk_kclass_register_sealed_subclass":
                    guard arguments.count >= 3,
                          let parentName = tokenClassNames[arguments[0]],
                          let childName = stringConstants[arguments[2]]
                    else { continue }
                    events.append(.sealedEdge(parent: parentName, child: childName))
                default:
                    continue
                }
            default:
                continue
            }
        }
        return events
    }

    private func classType(_ symbol: SymbolID, fixture: KIRDirectLoweringFixture) -> TypeID {
        fixture.types.make(.classType(ClassType(
            classSymbol: symbol,
            args: [],
            nullability: .nonNull
        )))
    }

    private func emitFullVisit(
        root: SymbolID,
        fixture: KIRDirectLoweringFixture
    ) -> [MetadataEvent] {
        let rootType = classType(root, fixture: fixture)
        let rootToken = RuntimeTypeCheckToken.encode(
            type: rootType,
            sema: fixture.sema,
            interner: fixture.interner
        )
        let rootTokenExpr = fixture.kirArena.appendExpr(
            .intLiteral(rootToken),
            type: fixture.types.intType
        )
        var instructions: [KIRInstruction] = [
            .constValue(result: rootTokenExpr, value: .intLiteral(rootToken)),
        ]
        var visited: Set<SymbolID> = []
        fixture.driver.callLowerer.emitClassLiteralMetadataRegistrationImpl(
            classRefTargetType: rootType,
            typeTokenExpr: rootTokenExpr,
            visitedClassSymbols: &visited,
            sema: fixture.sema,
            arena: fixture.kirArena,
            interner: fixture.interner,
            instructions: &instructions
        )
        return metadataEvents(in: instructions, interner: fixture.interner)
    }

    private func defineFixtureClass(
        _ name: String,
        fixture: KIRDirectLoweringFixture,
        kind: SymbolKind = .class,
        flags: SymbolFlags = []
    ) -> SymbolID {
        defineSemanticSymbol(
            in: fixture,
            kind: kind,
            fqName: ["pkg", name],
            flags: flags
        )
    }

    @Test
    func leanPlannerOrdersDiamondAndSuppressesDuplicateMetadata() throws {
        let (sema, symbols, _, interner) = makeSemaModule()
        let root = defineClass("Root", sema: sema, interner: interner)
        let left = defineClass("Left", sema: sema, interner: interner, kind: .interface)
        let right = defineClass("Right", sema: sema, interner: interner, kind: .interface)
        let base = defineClass("Base", sema: sema, interner: interner, kind: .interface)
        symbols.setDirectSupertypes([left, right], for: root)
        symbols.setDirectSupertypes([base], for: left)
        symbols.setDirectSupertypes([base], for: right)

        let actions = try #require(LeanKClassAncestorRegistrationPlanner.plan(
            root: root,
            mode: .fullVisit,
            initialVisited: [],
            sema: sema,
            interner: interner
        ))

        #expect(actions == [
            .enter(root), .preMetadata(root),
            .token(left), .enter(left), .preMetadata(left),
            .token(base), .enter(base), .preMetadata(base), .postMetadata(base), .exit,
            .postMetadata(left), .exit,
            .token(right), .enter(right), .preMetadata(right), .postMetadata(right), .exit,
            .postMetadata(root), .exit,
        ])
    }

    @Test
    func leanPlannerKeepsSeededCycleSealedEdgeRegistration() throws {
        let (sema, symbols, _, interner) = makeSemaModule()
        let leaf = defineClass("Leaf", sema: sema, interner: interner, kind: .object)
        let root = defineClass("Root", sema: sema, interner: interner, kind: .interface, flags: [.sealedType])
        symbols.setDirectSupertypes([root], for: leaf)
        symbols.setSealedSubclasses([leaf], for: root)

        let actions = try #require(LeanKClassAncestorRegistrationPlanner.plan(
            root: leaf,
            mode: .transitiveOnly,
            initialVisited: [leaf],
            sema: sema,
            interner: interner
        ))

        #expect(actions == [
            .token(root), .enter(root), .preMetadata(root),
            .token(leaf), .enter(leaf), .exit,
            .sealedEdge(parent: root, child: leaf),
            .postMetadata(root), .exit,
        ])
    }

    @Test
    func normalClassLiteralKIRRegistersChildThenNearestAncestorOnlyOnce() {
        let fixture = makeKIRDirectLoweringFixture()
        let base = defineFixtureClass("NormalBase", fixture: fixture)
        let child = defineFixtureClass("NormalChild", fixture: fixture)
        fixture.symbols.setDirectSupertypes([base], for: child)

        #expect(emitFullVisit(root: child, fixture: fixture) == [
            .metadata("NormalChild"),
            .metadata("NormalBase"),
        ])
    }

    @Test
    func diamondClassLiteralKIRUsesDepthFirstOrderAndSuppressesSharedBaseDuplicate() {
        let fixture = makeKIRDirectLoweringFixture()
        let base = defineFixtureClass("DiamondBase", fixture: fixture, kind: .interface)
        let left = defineFixtureClass("DiamondLeft", fixture: fixture, kind: .interface)
        let right = defineFixtureClass("DiamondRight", fixture: fixture, kind: .interface)
        let root = defineFixtureClass("DiamondRoot", fixture: fixture)
        fixture.symbols.setDirectSupertypes([base], for: left)
        fixture.symbols.setDirectSupertypes([base], for: right)
        fixture.symbols.setDirectSupertypes([left, right], for: root)

        #expect(emitFullVisit(root: root, fixture: fixture) == [
            .metadata("DiamondRoot"),
            .metadata("DiamondLeft"),
            .metadata("DiamondBase"),
            .metadata("DiamondRight"),
        ])
    }

    @Test
    func constructionSeededObjectCycleKIRKeepsSealedEdgeWithoutDuplicateObjectMetadata() {
        let fixture = makeKIRDirectLoweringFixture()
        let root = defineFixtureClass(
            "CycleRoot",
            fixture: fixture,
            kind: .interface,
            flags: [.sealedType]
        )
        let leaf = defineFixtureClass("CycleLeaf", fixture: fixture, kind: .object)
        fixture.symbols.setDirectSupertypes([root], for: leaf)
        fixture.symbols.setSealedSubclasses([leaf], for: root)

        var instructions: [KIRInstruction] = []
        fixture.driver.callLowerer.emitKClassMetadataRegistration(
            objectSymbol: leaf,
            typeID: 10_001,
            sema: fixture.sema,
            arena: fixture.kirArena,
            interner: fixture.interner,
            instructions: &instructions
        )

        #expect(metadataEvents(in: instructions, interner: fixture.interner) == [
            .metadata("CycleLeaf"),
            .metadata("CycleRoot"),
            .sealedEdge(parent: "CycleRoot", child: "CycleLeaf"),
        ])
    }
}
#endif
