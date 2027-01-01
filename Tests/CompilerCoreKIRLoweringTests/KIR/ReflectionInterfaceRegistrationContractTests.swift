import Foundation
import Testing
import RuntimeABI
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
            let tag = try #require(kirCalls(to: .tagKProperty, in: function.body, interner: ctx.interner).first)
            try #require(tag.arguments.count == 4)
            let allocation = try #require(kirCalls(to: .objectNew, in: function.body, interner: ctx.interner).first {
                $0.result == tag.arguments[0]
            })
            try #require(allocation.arguments.count == 2)
            // The two header words plus the bound receiver form a three-word wrapper.
            #expect(module.arena.expr(allocation.arguments[0]) == .intLiteral(3))
            #expect(module.arena.expr(tag.arguments[1]) == .stringLiteral(ctx.interner.intern("value")))
            #expect(module.arena.expr(tag.arguments[3]) == .intLiteral(0))
            #expect(allocation.index < tag.index)
            let tagged = try #require(tag.result)
            #expect(kirCalls(to: .callableRefSetIdentity, in: function.body, interner: ctx.interner).contains {
                $0.index > tag.index && $0.arguments.first == tagged
            })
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
                // The typed getter implementation must retain its synthetic receiver
                // and return the selected (direct or dispatched) value.
                guard let receiver = implementation.params.first,
                      case .classType = sema.types.kind(of: receiver.type),
                      implementation.body.contains(where: { instruction in
                          if case .returnValue = instruction { return true }
                          return false
                      })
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
    func nominalInitializersDoNotEmitDeadSimpleNameHint() throws {
        let context = try kirContext(from: """
        package reflectdead
        class Nominal(val value: Int)
        interface Contract
        object Singleton
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let sema = try #require(context.sema)
        let interner = context.interner
        let functions = findAllKIRFunctions(in: module)
        for (name, expectedConstructors) in [("Nominal", 1), ("Contract", 0), ("Singleton", 0)] {
            let fqName = ["reflectdead", name].map(interner.intern)
            let owner = try #require(sema.symbols.lookup(fqName: fqName))
            let qualified = KIRExprKind.stringLiteral(interner.intern("reflectdead.\(name)"))
            let simple = KIRExprKind.stringLiteral(interner.intern(name))
            // Locate the initializer by the actual KClass creation event,
            // without depending on its generated function name or symbol ID.
            let matching = functions.compactMap { function -> (KIRFunction, KIRCallSite)? in
                guard let create = kirCalls(to: .kClassCreate, in: function.body, interner: interner).first,
                      create.arguments.count == 2,
                      module.arena.expr(create.arguments[1]) == qualified
                else { return nil }
                return (function, create)
            }
            try #require(matching.count == 1, "Expected one qualified-name initializer for \(name)")
            let (initializer, create) = try #require(matching.first)
            let createdClass = try #require(create.result)
            let prefix = initializer.body.prefix(create.index)
            #expect(prefix.contains(.constValue(result: create.arguments[1], value: qualified)))
            // The former simple-name KClass hint is no longer consumed;
            // assert its actual KIR definition is absent before creation.
            #expect(!prefix.contains { instruction in
                if case let .constValue(_, value) = instruction { return value == simple }
                return false
            })
            // A constructor registration carries its callable pointer and
            // the created class. Check the actual owner and retained live
            // simple-name argument, not a runtime helper-name presence pin.
            let registrations = kirCalls(in: initializer.body).filter { call in
                guard call.arguments.count == 7, call.arguments.last == createdClass,
                      case let .symbolRef(constructor) = module.arena.expr(call.arguments[3]),
                      sema.symbols.symbol(constructor)?.kind == .constructor
                else { return false }
                return sema.symbols.parentSymbol(for: constructor) == owner
            }
            #expect(registrations.count == expectedConstructors)
            for registration in registrations {
                #expect(module.arena.expr(registration.arguments[2]) == simple)
                #expect(registration.index > create.index)
                #expect(initializer.body.contains(.constValue(result: registration.arguments[2], value: simple)))
            }
        }
    }

    @Test
    func reflectionRegistrationConstantsKeepArenaTypesAndArgumentOrder() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let outer = defineFixtureClass("Outer", fixture: fixture)
        let nested = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "Outer", "Nested"])
        fixture.symbols.setParentSymbol(outer, for: nested)
        let factory = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "makeAnnotation"])
        let arena = fixture.kirArena
        let token = arena.appendTemporary(type: fixture.types.intType)
        var body: [KIRInstruction] = []
        emitKClassDisplayNameRegistration(
            symbol: outer, typeTokenExpr: token, sema: fixture.sema, arena: arena,
            interner: fixture.interner, instructions: &body
        )
        emitKClassCompanionAndNestedRegistration(
            classSymbol: outer, typeTokenExpr: token, sema: fixture.sema, arena: arena,
            interner: fixture.interner, instructions: &body
        )
        emitKClassAnnotationRegistration(
            objectSymbol: outer, typeTokenExpr: token, sema: fixture.sema, arena: arena,
            interner: fixture.interner, instructions: &body,
            annotations: [MetadataAnnotationRecord(
                annotationFQName: "pkg.Mark", arguments: ["one", "two"], retention: .runtime, factorySymbol: factory
            )]
        )
        let calls = kirCalls(in: body)
        try #require(calls.count == 3)
        let nestedToken = RuntimeTypeCheckToken.encode(
            type: classType(nested, fixture: fixture), sema: fixture.sema, interner: fixture.interner
        )
        let expectedValues: [[KIRExprKind]] = [
            [.stringLiteral(fixture.interner.intern("pkg.Outer"))],
            [.intLiteral(nestedToken), .stringLiteral(fixture.interner.intern("pkg.Outer.Nested"))],
            [.stringLiteral(fixture.interner.intern("pkg.Mark")), .stringLiteral(fixture.interner.intern("one|two")),
             .intLiteral(2), .symbolRef(factory)],
        ]
        let expectedTypes = [
            [fixture.types.intType],
            [fixture.types.intType, fixture.types.stringType],
            [fixture.types.stringType, fixture.types.stringType, fixture.types.intType, fixture.types.anyType],
        ]
        for (index, call) in calls.enumerated() {
            #expect(call.arguments.first == token && !call.canThrow)
            let payload = Array(call.arguments.dropFirst())
            #expect(payload.compactMap(arena.expr) == expectedValues[index])
            #expect(payload.compactMap(arena.exprType) == expectedTypes[index])
            let emitted = zip(payload, expectedValues[index]).map { id, value in
                KIRInstruction.constValue(result: id, value: value)
            }
            try #require(call.index >= emitted.count)
            #expect(Array(body[(call.index - emitted.count)..<call.index]) == emitted)
        }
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

    @Test
    func kTypeNullabilityKeepsPlatformAndIntersectionReflectionPolicy() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let types = fixture.types
        let nullableInt = types.makeNullable(types.intType)
        let nullableString = types.makeNullable(types.stringType)
        let nullableIntersection = types.make(.intersection([nullableInt, nullableString]))
        #expect(types.nullability(of: nullableIntersection) == .nullable)
        let nominal = defineFixtureClass("NullableNominal", fixture: fixture)
        let function = types.make(.functionType(FunctionType(params: [], returnType: types.unitType, nullability: .nullable)))
        let kclass = types.make(.kClassType(KClassType(argument: types.intType, nullability: .nullable)))
        let cases: [(TypeID, Int64)] = [
            (types.make(.error), 0), (types.unitType, 0),
            (types.make(.nullableUnit), 1), (types.make(.platformUnit), 0),
            (types.make(.nothing(.nonNull)), 0), (types.make(.nothing(.nullable)), 1),
            (types.intType, 0), (nullableInt, 1), (nullableString, 1),
            (types.make(.stringStruct(.platformType)), 0),
            (types.anyType, 0), (types.nullableAnyType, 1),
            (types.makeNullable(classType(nominal, fixture: fixture)), 1),
            (function, 1), (kclass, 1), (nullableIntersection, 0),
        ]
        for (type, expected) in cases {
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.lowerKTypeExpr(
                for: type, sema: fixture.sema, arena: fixture.kirArena,
                interner: fixture.interner, instructions: &instructions, registerClassMetadata: false
            )
            let call = try #require(kirCalls(in: instructions).last)
            #expect(call.result == result && !call.canThrow)
            let nullability = try #require(call.arguments.last)
            #expect(fixture.kirArena.expr(nullability) == .intLiteral(expected))
            #expect(fixture.kirArena.exprType(nullability) == types.intType)
            #expect(instructions.contains(.constValue(result: nullability, value: .intLiteral(expected))))
        }
    }
}
#endif

@Suite
struct SingletonKClassMetadataTests {
    @Test
    func eagerSingletonInitializersRegisterTheirOwnClassifierMetadata() throws {
        let source = """
        package singletonmetadata
        object Token
        private object Hidden
        interface Marker
        class Holder {
            object Nested : Marker
            companion object Named
        }
        """
        let path = "/virtual/singleton-metadata.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for name in ["Token", "Hidden", "Holder.Nested", "Holder.Named"] {
            let fqName = "singletonmetadata." + name
            let symbol = try #require(sema.symbols.lookup(fqName: fqName.split(separator: ".").map {
                ctx.interner.intern(String($0))
            }))
            let initializer = try #require(findAllKIRFunctions(in: module).first {
                let initializerName = ctx.interner.resolve($0.name)
                return initializerName == "__object_init_\(symbol.rawValue)"
                    || (initializerName.hasPrefix("__companion_init_")
                        && initializerName.hasSuffix("_\(symbol.rawValue)"))
            })
            let calls = kirCalls(in: initializer.body)
            let typeID = RuntimeTypeCheckToken.stableNominalTypeID(
                symbol: symbol, sema: sema, interner: ctx.interner
            )
            let token = RuntimeTypeCheckToken.encode(
                base: RuntimeTypeCheckToken.nominalBase, nullable: false, payload: typeID
            )
            let metadata = try #require(calls.first {
                ctx.interner.resolve($0.callee) == "__kk_kclass_register_metadata"
                    && $0.arguments.first.map { module.arena.expr($0) == .intLiteral(token) } == true
            }, "Missing eager metadata for \(fqName)")
            let abi = try #require(RuntimeABISpec.allFunctions.first {
                $0.name == ctx.interner.resolve(metadata.callee)
            })
            #expect(metadata.arguments.count == abi.parameters.count)
            #expect(abi.parameters.allSatisfy { $0.type == .intptr })
            #expect(!metadata.canThrow)
            #expect(metadata.thrownResult == nil)
            #expect(module.arena.expr(metadata.arguments[1]) == .stringLiteral(ctx.interner.intern(fqName)))
            #expect(module.arena.expr(metadata.arguments[2]) == .stringLiteral(ctx.interner.intern(String(name.split(separator: ".").last!))))
        }
    }
}
