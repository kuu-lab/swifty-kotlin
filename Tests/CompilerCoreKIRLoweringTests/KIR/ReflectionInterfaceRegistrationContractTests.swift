import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite("Property reference interface registration")
struct PropertyReferenceInterfaceRegistrationLeanTests {
    @Test("Generic String property references emit erased and standard itable bridges")
    func emittedBridgeRoutes() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KMutableProperty0
        import kotlin.reflect.KProperty0

        class Holder(var value: String)

        fun readOnly(holder: Holder): KProperty0<String> = holder::value
        fun mutable(holder: Holder): KMutableProperty0<String> = holder::value
        """, includeStdlib: false)
        try runToLowering(ctx)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        func registeredImplementations(in name: String) throws -> [KIRFunction] {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            return kirCalls(to: .registerITableMethod, in: function.body, interner: ctx.interner).compactMap { call in
                guard call.arguments.count == 4,
                      let functionExpression = call.arguments.last,
                      case let .symbolRef(symbol) = module.arena.expr(functionExpression)
                else { return nil }
                return module.arena.function(for: symbol)
            }
        }

        func forwardsStringAsErasedValue(_ bridge: KIRFunction) -> Bool {
            guard bridge.returnType == sema.types.anyType else { return false }
            let calls = kirCalls(in: bridge.body)
            return calls.contains { call in
                guard let symbol = call.symbol, let implementation = module.arena.function(for: symbol),
                      case .stringStruct = sema.types.kind(of: implementation.returnType),
                      let result = call.result
                else { return false }
                // ABI lowering may add a unary packing conversion before the return.
                return bridge.body.contains(.returnValue(result)) || calls.contains { conversion in
                    guard conversion.index > call.index, conversion.arguments == [result],
                          let packed = conversion.result
                    else { return false }
                    return bridge.body.contains(.returnValue(packed))
                }
            }
        }

        func forwardsToSetter(_ bridge: KIRFunction) -> Bool {
            bridge.params.count == 2 && kirCalls(in: bridge.body).contains { call in
                call.arguments.count == 2
                    && call.symbol.flatMap { sema.symbols.name(of: $0) } == ctx.interner.intern("set")
            }
        }

        let readOnly = try registeredImplementations(in: "readOnly")
        let mutable = try registeredImplementations(in: "mutable")
        #expect(readOnly.contains(where: forwardsStringAsErasedValue))
        #expect(mutable.contains(where: forwardsStringAsErasedValue))
        #expect(!readOnly.contains(where: forwardsToSetter))
        #expect(mutable.contains(where: forwardsToSetter), "Expected a registered mutable setter bridge")
    }
}

#if canImport(Testing)
@Suite
struct KClassAncestorRegistrationTests {
    private enum MetadataEvent: Equatable {
        case metadata(String)
        case sealedEdge(parent: String, child: String)
    }

    @Test
    func ancestorWordTransportPreservesStrictFramesAndEventOrder() throws {
        let missing = try #require(LeanParser.kclassAncestorRegistrationPlan(
            values: [1, 1, UInt64.max, 0, 0], capacityBoost: 16
        ))
        #expect(missing.valid == 1 && missing.status == 1 && missing.needed == UInt64.max)
        #expect(missing.words.isEmpty)
        let complete = try #require(LeanParser.kclassAncestorRegistrationPlan(
            values: [1, 0, 1, 0, 1, 1, 1, 0, 0, 0], capacityBoost: 16
        ))
        #expect(complete.valid == 1 && complete.status == 0 && complete.needed == 0)
        #expect(complete.words == [1, 1, 4, 1, 5, 1, 2])
        let malformed: [[UInt64]] = [
            [1, 0, 1, 0], [2, 0, 1, 0, 0], [1, 2, 1, 0, 0],
            [1, 0, 1, 2, 1, 1, 0], [1, 0, 1, 0, 0, 0],
            [1, 0, 1, 0, 2, 1, 1, 0, 0, 0, 1, 1, 0, 0, 0],
            [1, 0, 1, 0, 1, 1, 2, 0, 0, 0], [1, 0, 1, 0, 1, 1, 1, 2, 0, 0],
            [1, 0, 1, 0, 1, 1, 1, 0, 1, 2],
            [1, 0, 1, UInt64.max, 0], [1, 0, 1, 0, UInt64.max],
            [1, 0, 1, 0, 1, 1, 1, 0, UInt64.max, 0],
        ]
        for values in malformed {
            let result = try #require(LeanParser.kclassAncestorRegistrationPlan(
                values: values, capacityBoost: 16
            ))
            #expect(result.valid == 0 && result.status == 0 && result.needed == 0)
            #expect(result.words.isEmpty)
        }
    }

    private func metadataEvents(
        in body: [KIRInstruction],
        interner: StringInterner
    ) -> [MetadataEvent] {
        // These ABI operations are lookup keys. The assertions compare the
        // semantic events and their order, not the presence of a link name.
        let registerMetadata = KIRRuntimeFunction.kClassMetadata.name(in: interner)
        let registerSealedSubclass = KIRRuntimeFunction.kClassRegisterSealedSubclass.name(in: interner)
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
                switch callee {
                case registerMetadata:
                    guard arguments.count >= 3,
                          let className = stringConstants[arguments[2]]
                    else { continue }
                    tokenClassNames[arguments[0]] = className
                    events.append(.metadata(className))
                case registerSealedSubclass:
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
