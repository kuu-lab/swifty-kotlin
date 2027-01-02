@testable import CompilerCore
import Foundation
import Testing

@Suite
struct SnapshotTypeReferenceLeanTests {
    private struct Fixture {
        let types = TypeSystem()
        let codec: SemaSnapshotCodec
        let classSymbol: SymbolID
        let parameter: SymbolID

        init(shiftSymbols: Bool = false) {
            let names = StringInterner()
            let symbols = SymbolTable()
            if shiftSymbols {
                let padding = names.intern("Padding")
                _ = symbols.define(kind: .class, name: padding, fqName: [padding], declSite: nil, visibility: .public)
            }
            let box = names.intern("Box")
            classSymbol = symbols.define(kind: .class, name: box, fqName: [box], declSite: nil, visibility: .public)
            let typeParameter = names.intern("T")
            parameter = symbols.define(
                kind: .typeParameter, name: typeParameter, fqName: [box, typeParameter], declSite: nil, visibility: .private
            )
            codec = SemaSnapshotCodec(
                interner: names, symbols: symbols, types: types, localSymbols: [classSymbol, parameter]
            )
        }

        func representableTypes() -> [(TypeID, SnapshotType)] {
            let integer = types.make(.primitive(.int, .nullable))
            let integerRef = SnapshotType.primitive(.int, .nullable)
            let parameterType = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nullable)))
            let parameterRef = SnapshotType.typeParam(.local(1), .nullable)
            let nominal = types.make(.classType(ClassType(
                classSymbol: classSymbol, args: [.star, .out(integer), .invariant(parameterType)],
                enclosingTypeArgs: [.in(parameterType)], nullability: .platformType
            )))
            let nominalRef = SnapshotType.classType(
                .local(0), args: [.star, .out(integerRef), .invariant(parameterRef)],
                enclosingArgs: [.in(parameterRef)], .platformType
            )
            let intersection = types.make(.intersection([parameterType, nominal]))
            let intersectionRef = SnapshotType.intersection([parameterRef, nominalRef])
            let kClass = types.make(.kClassType(KClassType(argument: intersection, nullability: .nullable)))
            let kClassRef = SnapshotType.kClass(intersectionRef, .nullable)
            let inner = types.make(.functionType(FunctionType(params: [], returnType: nominal, isSuspend: true)))
            let innerRef = SnapshotType.function(
                contextReceivers: [], receiver: nil, params: [], returnType: nominalRef,
                isSuspend: true, isCallableReference: false, nullability: .nonNull, throwsTypes: []
            )
            let outer = types.make(.functionType(FunctionType(
                contextReceivers: [nominal, integer], receiver: parameterType,
                params: [inner, kClass], returnType: intersection,
                isSuspend: true, isCallableReference: true, nullability: .nullable, throws: [nominal, kClass]
            )))
            let outerRef = SnapshotType.function(
                contextReceivers: [nominalRef, integerRef], receiver: parameterRef,
                params: [innerRef, kClassRef], returnType: intersectionRef,
                isSuspend: true, isCallableReference: true, nullability: .nullable, throwsTypes: [nominalRef, kClassRef]
            )
            return [
                (types.make(.error), .error),
                (types.make(.unit), .unit),
                (types.make(.nullableUnit), .nullableUnit),
                (types.make(.platformUnit), .platformUnit),
                (types.make(.nothing(.nullable)), .nothing(.nullable)),
                (types.make(.any(.nonNull)), .any(.nonNull)),
                (types.make(.stringStruct(.platformType)), .stringStruct(.platformType)),
                (integer, integerRef),
                (parameterType, parameterRef),
                (nominal, nominalRef),
                (intersection, intersectionRef),
                (kClass, kClassRef),
                (inner, innerRef),
                (outer, outerRef),
            ]
        }
    }

    @Test
    func roundtripPreservesDiscriminatorsAndNestedPayloadsAcrossCompilations() throws {
        let source = Fixture()
        let target = Fixture(shiftSymbols: true)
        _ = target.types.make(.kClassType(KClassType(argument: target.types.unitType)))
        let expectedInTarget = target.representableTypes()
        #expect(source.parameter != target.parameter)

        for ((live, expected), (targetLive, _)) in zip(source.representableTypes(), expectedInTarget) {
            let snapshot = try #require(source.codec.encode(type: live))
            #expect(snapshot == expected)
            let data = try JSONEncoder().encode(snapshot)
            let decoded = try JSONDecoder().decode(SnapshotType.self, from: data)
            #expect(decoded == expected)
            #expect(target.codec.decode(type: decoded) == targetLive)
            #expect(target.codec.encode(type: targetLive) == expected)
        }
    }

    @Test
    func rejectsUnresolvedClassAndTypeParameterSymbols() {
        let fixture = Fixture()
        let missingID = SymbolID(rawValue: 99)
        let missingRef = SnapshotSymbol.global(key: "missing", fqName: ["Missing"])
        let missingClass = fixture.types.make(.classType(ClassType(
            classSymbol: missingID, args: [], nullability: .nonNull
        )))
        let missingParameter = fixture.types.make(.typeParam(TypeParamType(symbol: missingID, nullability: .nonNull)))

        #expect(fixture.codec.encode(type: missingClass) == nil)
        #expect(fixture.codec.encode(type: missingParameter) == nil)
        #expect(fixture.codec.decode(type: .classType(missingRef, args: [], enclosingArgs: [], .nonNull)) == nil)
        #expect(fixture.codec.decode(type: .typeParam(missingRef, .nonNull)) == nil)
    }

    @Test
    func rejectsUnresolvedChildrenAndUnsupportedCapturesInEveryNestedPosition() {
        let fixture = Fixture()
        let good = fixture.types.unitType
        let missing = fixture.types.make(.typeParam(TypeParamType(
            symbol: SymbolID(rawValue: 99), nullability: .nullable
        )))
        let capture = fixture.types.make(.typeParam(TypeParamType(
            symbol: fixture.parameter, nullability: .nullable,
            capture: CapturedTypeBounds(identity: 1, lower: good, upper: good)
        )))
        #expect(fixture.codec.encode(type: capture) == nil)

        for invalid in [missing, capture] {
            let rejected: [(String, TypeKind)] = [
                ("class argument", .classType(ClassType(
                    classSymbol: fixture.classSymbol, args: [.star, .out(invalid)], nullability: .nonNull
                ))),
                ("enclosing class argument", .classType(ClassType(
                    classSymbol: fixture.classSymbol, args: [], enclosingTypeArgs: [.in(invalid)], nullability: .nonNull
                ))),
                ("function context receiver", .functionType(FunctionType(
                    contextReceivers: [good, invalid], params: [], returnType: good
                ))),
                ("function receiver", .functionType(FunctionType(receiver: invalid, params: [], returnType: good))),
                ("function parameter", .functionType(FunctionType(params: [good, invalid], returnType: good))),
                ("function return type", .functionType(FunctionType(params: [], returnType: invalid))),
                ("function throws type", .functionType(FunctionType(params: [], returnType: good, throws: [good, invalid]))),
                ("intersection part", .intersection([good, invalid])),
                ("kClass argument", .kClassType(KClassType(argument: invalid))),
            ]
            for (field, kind) in rejected {
                let id = fixture.types.make(kind)
                #expect(fixture.codec.encode(type: id) == nil, "\(field)")
                #expect(fixture.codec.encode(type: id) == nil, "cached \(field)")
            }
        }

        let invalid = SnapshotType.typeParam(.local(99), .nullable)
        let rejected: [(String, SnapshotType)] = [
            ("class argument", .classType(.local(0), args: [.star, .out(invalid)], enclosingArgs: [], .nonNull)),
            ("enclosing class argument", .classType(.local(0), args: [], enclosingArgs: [.in(invalid)], .nonNull)),
            ("function context receiver", function(contextReceivers: [.unit, invalid])),
            ("function receiver", function(receiver: invalid)),
            ("function parameter", function(params: [.unit, invalid])),
            ("function return type", function(returnType: invalid)),
            ("function throws type", function(throwsTypes: [.unit, invalid])),
            ("intersection part", .intersection([.unit, invalid])),
            ("kClass argument", .kClass(invalid, .nonNull)),
        ]
        for (field, snapshot) in rejected {
            #expect(fixture.codec.decode(type: snapshot) == nil, "\(field)")
        }
    }

    @Test
    func optionalCallBindingSymbolsDistinguishAbsenceFromUnrepresentablePresence() throws {
        let source = Fixture()
        let target = Fixture(shiftSymbols: true)
        let states: [(live: SymbolID?, ref: SnapshotSymbol?, restored: SymbolID?, valid: Bool)] = [
            (nil, nil, nil, true),
            (source.parameter, .local(1), target.parameter, true),
            (SymbolID(rawValue: 99), .local(99), nil, false),
        ]

        // Synthetic local IDs isolate the codec's presence/representability
        // contract independently of actual call applicability.
        for owner in states {
            for dispatch in states {
                let binding = CallBinding(
                    chosenCallee: source.classSymbol, substitutedTypeArguments: [source.types.unitType],
                    parameterMapping: [1: 2, 0: 3], contextParameterArgumentMapping: [0: 1],
                    defaultArgumentOwner: owner.live, dispatchReceiverSymbol: dispatch.live,
                    isCallableReferenceAdapter: true, hidesKCallable: true,
                    boundContextParameterTypes: [source.types.unitType]
                )
                let expected = SnapshotCallBinding(
                    chosenCallee: .local(0), substitutedTypeArguments: [.unit],
                    parameterMapping: [SnapshotIndexPair(from: 0, to: 3), SnapshotIndexPair(from: 1, to: 2)],
                    contextParameterArgumentMapping: [SnapshotIndexPair(from: 0, to: 1)],
                    defaultArgumentOwner: owner.ref, dispatchReceiverSymbol: dispatch.ref,
                    isCallableReferenceAdapter: true, hidesKCallable: true,
                    boundContextParameterTypes: [.unit]
                )

                if owner.valid && dispatch.valid {
                    let encoded = try #require(source.codec.encode(callBinding: binding))
                    #expect(encoded == expected)
                    let data = try JSONEncoder().encode(encoded)
                    let persisted = try JSONDecoder().decode(SnapshotCallBinding.self, from: data)
                    let decoded = try #require(target.codec.decode(callBinding: persisted))
                    #expect(decoded.chosenCallee == target.classSymbol)
                    #expect(decoded.defaultArgumentOwner == owner.restored)
                    #expect(decoded.dispatchReceiverSymbol == dispatch.restored)
                    #expect(decoded.parameterMapping == [0: 3, 1: 2])
                    #expect(decoded.contextParameterArgumentMapping == [0: 1])
                    #expect(decoded.boundContextParameterTypes == [target.types.unitType])
                    #expect(decoded.isCallableReferenceAdapter && decoded.hidesKCallable)
                } else {
                    #expect(source.codec.encode(callBinding: binding) == nil)
                    #expect(target.codec.decode(callBinding: expected) == nil)
                }
            }
        }
    }

    private func function(
        contextReceivers: [SnapshotType] = [], receiver: SnapshotType? = nil, params: [SnapshotType] = [],
        returnType: SnapshotType = .unit, throwsTypes: [SnapshotType] = []
    ) -> SnapshotType {
        .function(
            contextReceivers: contextReceivers, receiver: receiver, params: params, returnType: returnType,
            isSuspend: false, isCallableReference: false, nullability: .nonNull, throwsTypes: throwsTypes
        )
    }
}

#if canImport(Testing)
@testable import CompilerTestSupport

/// KUU-3019: a function body's type-check result, once stored, must be
/// restorable into a different compilation of the same source with different
/// raw IDs — and must be identical to what that compilation computes itself.
@Suite
struct FunctionBodySemaSnapshotTests {
    private let program = """
    class Box<T>(val value: T) { fun get(): T = value }
    fun <T> identity(x: T): T = x
    fun helper(x: Int): Int = x + 1
    fun compute(n: Int): Int {
        val box = Box(n)
        var acc = helper(box.get())
        val f = { y: Int -> y + acc }
        if (acc > 3) acc = identity(acc) else acc = f(2)
        return acc
    }
    fun other(s: String, flag: Boolean): String = if (flag) s else "none"
    """

    private func analyze(_ source: String) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
        return ctx
    }

    /// Function declarations by name, so snapshots can be matched across compilations.
    private func functionDecls(_ ctx: CompilationContext) throws -> [String: DeclID] {
        let ast = try #require(ctx.ast)
        var result: [String: DeclID] = [:]
        for (index, decl) in ast.arena.declarations().enumerated() {
            guard case let .funDecl(function) = decl else { continue }
            result[ctx.interner.resolve(function.name)] = DeclID(rawValue: Int32(index))
        }
        return result
    }

    private func capture(_ ctx: CompilationContext) throws -> [String: FunctionBodySemaSnapshot] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var result: [String: FunctionBodySemaSnapshot] = [:]
        for (name, declID) in try functionDecls(ctx) {
            if let snapshot = FunctionBodySemaSnapshot.capture(declID: declID, ast: ast, sema: sema, interner: ctx.interner) {
                result[name] = snapshot
            }
        }
        return result
    }

    private func firstExpr(_ ctx: CompilationContext, _ name: String) throws -> Int32? {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let declID = try #require(functionDecls(ctx)[name])
        return FunctionBodySemaScope(declID: declID, ast: ast, sema: sema)?.firstExpr
    }

    /// Restores `snapshots` into `ctx` and returns every mismatch against
    /// what that compilation's own type checker produced.
    private func mismatches(of snapshots: [String: FunctionBodySemaSnapshot], in ctx: CompilationContext) throws -> [String] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let decls = try functionDecls(ctx)
        var problems: [String] = []
        for (name, snapshot) in snapshots {
            guard let declID = decls[name] else { problems.append("\(name): missing"); continue }
            guard let restored = snapshot.restore(declID: declID, ast: ast, sema: sema, interner: ctx.interner) else {
                problems.append("\(name): restore failed")
                continue
            }
            problems += FunctionBodySemaSnapshot.differences(restored: restored, declID: declID, ast: ast, sema: sema)
                .map { "\(name): \($0)" }
        }
        return problems
    }

    @Test
    func capturesTheFunctionsOfARealProgram() throws {
        let snapshots = try capture(analyze(program))
        for name in ["identity", "helper", "compute", "other"] {
            let snapshot = try #require(snapshots[name], "\(name) should be representable")
            #expect(!snapshot.exprTypes.isEmpty)
        }
        let compute = try #require(snapshots["compute"])
        #expect(compute.localSymbolCount > 0, "compute declares locals")
        #expect(!compute.callBindings.isEmpty)
        #expect(!compute.identifierSymbols.isEmpty)
        let refs = compute.identifierSymbols.map(\.value)
        #expect(refs.contains { if case .local = $0 { true } else { false } }, "locals are positional")
        #expect(refs.contains { if case .lambdaParameter = $0 { true } else { false } }, "lambda parameters are lambda-relative")
        #expect(
            compute.callBindings.contains { if case .global = $0.value.chosenCallee { true } else { false } },
            "callees are referenced by name"
        )
    }

    @Test
    func snapshotSurvivesJSONRoundTrip() throws {
        let snapshots = try capture(analyze(program))
        let data = try JSONEncoder().encode(snapshots)
        let decoded = try JSONDecoder().decode([String: FunctionBodySemaSnapshot].self, from: data)
        #expect(decoded == snapshots)
    }

    @Test
    func restoringIntoAnIdenticalCompilationMatchesItsOwnTypeCheck() throws {
        let snapshots = try capture(analyze(program))
        let problems = try mismatches(of: snapshots, in: analyze(program))
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test
    func restoringIntoACompilationWithShiftedIDsMatchesItsOwnTypeCheck() throws {
        let original = try analyze(program)
        let snapshots = try capture(original)
        // Unrelated declarations ahead of the program renumber every symbol,
        // type and expression that follows.
        let shifted = try analyze("""
        class Pair2<A, B>(val a: A, val b: B)
        fun unrelated(p: Pair2<Int, String>, f: (Int) -> Boolean): Boolean = f(1) && p.a > 0
        fun more(): Int { val q = 1; val r = q + 2; return r * 3 }
        \(program)
        """)
        #expect(try firstExpr(original, "compute") != firstExpr(shifted, "compute"), "test must really shift ExprIDs")
        let problems = try mismatches(of: snapshots, in: shifted)
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test
    func restoreIsRejectedWhenTheDeclarationShapeChanged() throws {
        let snapshots = try capture(analyze(program))
        let edited = try analyze(program.replacingOccurrences(of: "fun helper(x: Int): Int = x + 1", with: "fun helper(x: Int): Int = (x + 1) * 2 - x"))
        let ast = try #require(edited.ast)
        let sema = try #require(edited.sema)
        let declID = try #require(functionDecls(edited)["helper"])
        let snapshot = try #require(snapshots["helper"])
        #expect(snapshot.restore(declID: declID, ast: ast, sema: sema, interner: edited.interner) == nil)
    }

    @Test
    func restoreFailsWhenAReferencedSymbolNoLongerExists() throws {
        let snapshots = try capture(analyze(program))
        let renamed = try analyze(program.replacingOccurrences(of: "helper", with: "helper2"))
        let ast = try #require(renamed.ast)
        let sema = try #require(renamed.sema)
        // `compute` calls `helper`; in the renamed program that callee is gone.
        let declID = try #require(functionDecls(renamed)["compute"])
        let snapshot = try #require(snapshots["compute"])
        #expect(snapshot.restore(declID: declID, ast: ast, sema: sema, interner: renamed.interner) == nil)
    }

    // MARK: - Coverage inventory

    /// Every `BindingTable` property, classified. Adding a binding map without
    /// deciding whether snapshots must carry it fails this test, so a future
    /// cache hit can never silently lose a binding that BuildKIR reads.
    private static let pendingBindings: Set<String> = [
        "annotationFactoryExpressions", "anyToStringCallableRefs", "boundClassRefExprs",
        "cachedContractCallsInPlaceInitializedSymbolsUnion", "callableRefKinds",
        "callableReferenceBindings", "callableTargets", "callableValueCalls", "captureSymbolsByExpr",
        "capturedLocalTypesBySymbol", "castTargetTypes", "catchClauseBindings", "charRangeExprIDs",
        "charRangeSymbolIDs", "classRefTargetTypes", "collectionExprIDs", "collectionHOFLambdaExprIDs",
        "collectionSymbolIDs", "compoundAssignReceiverTypes", "constExprValues",
        "constructorDelegationCallBindings",
        "contractCallsInPlaceInitializedSymbolsByExpr",
        "coroutineLauncherLambdaExprIDs", "coroutineScopeImplicitReceiverCallExprs",
        "coroutineScopeLambdaReceiverTypes", "declSymbols", "deferredElementTypesByExpr",
        "deferredElementTypesBySymbol", "destructuringComponentCallees", "destructuringPropertyBindings",
        "directlyInvokedLambdaExprIDs", "enumEntryConstructorBindings", "enumEntryInvokeReceiverSymbols",
        "extensionPropertyGetterCalls", "findAnnotationSearchTypes", "floatingPointRangeElementTypesByExpr",
        "floatingPointRangeElementTypesBySymbol", "floatingPointRangeExprIDs", "floatingPointRangeSymbolIDs",
        "flowElementTypesByExpr", "flowElementTypesBySymbol", "flowExprIDs", "flowSymbolIDs",
        "fqnQualifiedValueExprIDs", "fqnTopLevelCallExprIDs", "functionReturnLambdaPaths",
        "functionValueExpectedTypes", "genericCallConsumerTypes", "implicitExtensionReceiverSymbols",
        "implicitReceiverMemberNames", "implicitReceiverMemberReceiverTypes",
        "implicitReceiverOuterReceiverSymbols", "indexedCompoundAssignElementOperatorBindings",
        "indexedCompoundAssignOperatorBindings", "inferredCallableReferenceSymbols", "invokeOperatorCallExprs",
        "invokeOperatorPropertyCalls", "isCheckTargetTypes", "lambdaDeclaredExpectedReturnTypes", "lambdaReturnLambdaPaths", "lambdaReturnTargets",
        "localFunctionCaptureSymbolsBySymbol", "loopIterationBindings", "loopJumpLambdaPaths", "loopVariableTypes",
        "nominalFunctionExpectedTypes", "nonEscapingComparableCharLocals", "objectLiteralCaptureSymbolsByOwner",
        "objectLiteralCapturedReceiversByOwner", "objectLiteralPropertySymbolIDs", "openFloatingPointRangeExprIDs",
        "openFloatingPointRangeSymbolIDs", "pendingAnnotationTargets", "platformNullAssertionTypes",
        "primaryConstructorPropertyAnnotations", "primaryConstructorPropertyParameters",
        "primitiveOperatorCallableRefs", "primitiveUnaryOperatorCallableRefs", "rangeExprIDs", "rangeSymbolIDs",
        "rawSuspendEntryLambdaExprIDs", "samConversionExprs", "samInterfaceTypes", "samUnderlyingFunctionTypes",
        "safeChainIndexedValueTypes", "scopeFunctionKinds", "sourceDeclaredExpectedTypeExprIDs",
        "stdlibSpecialCallKinds", "superCallExprs", "typeQualifiedConstructorCallExprIDs",
        "typedForDestructuringEntries", "uintRangeExprIDs", "uintRangeSymbolIDs", "ulongRangeExprIDs", "ulongRangeSymbolIDs",
        "unboundCallableRefs", "unitReturnCoercionExprs", "validatedAnnotationOptInMarkers", "whenExhaustiveness",
        "workerExecuteCallees", "workerExecuteJobRanges",
    ]

    @Test
    func callMarkMembershipFollowsKindsThroughWorkerCopyAndRemoval() {
        let table = BindingTable()
        let scope = ExprID(rawValue: 1)
        let special = ExprID(rawValue: 2)
        let shared = ExprID(rawValue: 3)
        let missing = ExprID(rawValue: 4)
        #expect(table.hasOnlyIndependentScalarBindings(allowingSourceDeclaredExpectedTypeExprIDs: []))

        table.markScopeFunctionExpr(scope, kind: .scopeContext)
        #expect(!table.hasOnlyIndependentScalarBindings(allowingSourceDeclaredExpectedTypeExprIDs: []))
        table.markScopeFunctionExpr(scope, kind: .scopeMemScoped)
        table.markScopeFunctionExpr(shared, kind: .scopeUsePinned)
        table.markStdlibSpecialCallExpr(special, kind: .contract)
        table.markStdlibSpecialCallExpr(special, kind: .typeOf)
        table.markStdlibSpecialCallExpr(shared, kind: .maxOfInt)
        #expect(table.scopeFunctionExprIDs == [scope, shared])
        #expect(table.stdlibSpecialCallExprIDs == [special, shared])
        #expect(table.scopeFunctionKind(for: scope) == .scopeMemScoped)
        #expect(table.stdlibSpecialCallKind(for: special) == .typeOf)

        let worker = table.makeSemaWorkerBindings()
        #expect(worker.scopeFunctionExprIDs == table.scopeFunctionExprIDs)
        #expect(worker.stdlibSpecialCallExprIDs == table.stdlibSpecialCallExprIDs)
        worker.removeExprBindings(missing)
        worker.removeExprBindings(shared)
        #expect(worker.scopeFunctionExprIDs == [scope])
        #expect(worker.stdlibSpecialCallExprIDs == [special])
        #expect(worker.scopeFunctionKind(for: shared) == nil)
        #expect(worker.stdlibSpecialCallKind(for: shared) == nil)
        #expect(table.scopeFunctionExprIDs == [scope, shared])
        #expect(table.stdlibSpecialCallExprIDs == [special, shared])

        worker.removeExprBindings(scope)
        #expect(!worker.hasOnlyIndependentScalarBindings(allowingSourceDeclaredExpectedTypeExprIDs: []))
        worker.removeExprBindings(special)
        #expect(worker.scopeFunctionExprIDs.isEmpty)
        #expect(worker.stdlibSpecialCallExprIDs.isEmpty)
        #expect(worker.hasOnlyIndependentScalarBindings(allowingSourceDeclaredExpectedTypeExprIDs: []))
    }

    @Test
    func everyBindingTablePropertyIsClassifiedAsCoveredOrPending() throws {
        let all = try Self.declaredBindingTableProperties()
        let covered = FunctionBodySemaSnapshot.coveredBindings
        #expect(covered.isSubset(of: all), "covered names must exist: \(covered.subtracting(all).sorted())")
        let unclassified = all.subtracting(covered).subtracting(Self.pendingBindings)
        #expect(unclassified.isEmpty, "classify new BindingTable properties: \(unclassified.sorted())")
        let stale = Self.pendingBindings.subtracting(all)
        #expect(stale.isEmpty, "remove deleted properties from the pending list: \(stale.sorted())")
        #expect(covered.isDisjoint(with: Self.pendingBindings))
    }

    private static func declaredBindingTableProperties() throws -> Set<String> {
        let repository = (0 ..< 4).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let source = try String(
            contentsOf: repository.appendingPathComponent(
                "Sources/CompilerCore/Sema/Models/SemanticsModels+BindingTable.swift"
            ),
            encoding: .utf8
        )
        let declaration = /^    (?:(?:public|private|internal|package)(?:\(set\))? )*(?:var|let) (\w+)\b(.*)$/
        return Set(source.split(separator: "\n").compactMap { line in
            guard let match = line.wholeMatch(of: declaration),
                  match.2.contains("=") || !match.2.contains("{")
            else { return nil }
            return String(match.1)
        })
    }
}
#endif
