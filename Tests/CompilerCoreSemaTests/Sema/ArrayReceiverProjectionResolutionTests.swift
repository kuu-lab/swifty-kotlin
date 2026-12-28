@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StaticArrayReceiverClassificationTests {
    @Test
    func arrayVarargsKeepCollectionMarkerWithoutBecomingSequences() throws {
        let ctx = makeContextFromSource("""
        fun probe(vararg varargValues: String): String = varargValues.toString()
        fun <T> generic(vararg genericValues: T): String = genericValues.toString()
        fun projection(projectedValues: Array<out String>): String = projectedValues.toString()
        fun sequence(sequenceValues: Sequence<String>): String = sequenceValues.toString()
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let classifier = ReceiverClassifier(sema: sema, interner: ctx.interner)
        for (name, isVararg, isSequence) in [
            ("varargValues", true, false),
            ("genericValues", true, false),
            ("projectedValues", false, false),
            ("sequenceValues", false, true),
        ] {
            let call = try #require(firstExprID(in: ast) { _, expr in
                guard case let .memberCall(receiver, member, _, _, _) = expr,
                      member == ctx.interner.intern("toString"),
                      case let .nameRef(referenced, _) = ast.arena.expr(receiver)
                else { return false }
                return referenced == ctx.interner.intern(name)
            })
            guard case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(call) else {
                Issue.record("Missing receiver for \(name)")
                continue
            }
            let classification = classifier.classify(receiverID: receiver, ast: ast)
            #expect(classification.isArrayReceiver == !isSequence, "\(name)")
            #expect(classification.isSequenceReceiver == isSequence, "\(name)")
            #expect(!classification.isSyntheticSequenceReceiver, "\(name)")
            if !isSequence {
                #expect(!classification.isCollectionReceiver, "\(name)")
            }
            if isVararg {
                #expect(sema.bindings.isCollectionExpr(receiver), "\(name)")
            }
        }
    }

    @Test
    func varargTransformsUseArrayDeclarationsAndKeepSequenceTransformsSeparate() throws {
        let ctx = makeContextFromSource("""
        fun arrayMap(vararg arrayValues: String): List<Int> = arrayValues.mapNotNull { it.toIntOrNull() }
        fun arrayFlat(vararg arrayValues: String): List<String> = arrayValues.flatMap { listOf(it) }
        fun projectedMap(projectedValues: Array<out String>): List<Int> = projectedValues.mapNotNull { it.toIntOrNull() }
        fun projectedFlat(projectedValues: Array<out String>): List<String> = projectedValues.flatMap { listOf(it) }
        fun sequenceMap(sequenceValues: Sequence<String>): Sequence<Int> = sequenceValues.mapNotNull { it.toIntOrNull() }
        fun sequenceFlat(sequenceValues: Sequence<String>): Sequence<String> = sequenceValues.flatMap { listOf(it) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)

        for (name, receiver, namespace) in [
            ("arrayValues", ["kotlin", "Array"], "collections"),
            ("projectedValues", ["kotlin", "Array"], "collections"),
            ("sequenceValues", ["kotlin", "sequences", "Sequence"], "sequences"),
        ] {
            for method in ["mapNotNull", "flatMap"] {
                let call = try #require(firstExprID(in: ast) { _, expr in
                    guard case let .memberCall(input, member, _, _, _) = expr,
                          member == ctx.interner.intern(method),
                          case let .nameRef(referenced, _) = ast.arena.expr(input)
                    else { return false }
                    return referenced == ctx.interner.intern(name)
                })
                let binding = try #require(sema.bindings.callBinding(for: call))
                let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let receiverType = try #require(signature.receiverType)
                let (_, receiverSymbol) = try #require(resolveClassTypeSymbol(receiverType, sema: sema))
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(callee.fqName.map(ctx.interner.resolve) == ["kotlin", namespace, method])
                #expect(receiverSymbol.fqName.map(ctx.interner.resolve) == receiver)
                if namespace == "collections" {
                    guard case let .classType(array) = sema.types.kind(of: receiverType),
                          case .out = array.args.first
                    else {
                        Issue.record("Expected the read-only Array receiver for \(method)")
                        continue
                    }
                }
            }
        }
    }
}

@Suite
struct BootstrapArrayWriteProjectionTests {
    @Test
    func uncheckedArrayViewPreservesAllGatesAndPrimitiveTags() {
        typealias Planner = LeanIndexedLiteralExpectedTypePlanner
        let narrowing: [PrimitiveType] = [.byte, .short, .int, .long]
        let others: [PrimitiveType] = [.boolean, .char, .float, .double, .uint, .ulong, .ubyte, .ushort]
        let cases: [(UInt8, UInt8)] = narrowing.map { (Planner.tag(of: $0), Planner.tag(of: $0)) }
            + others.map { (Planner.tag(of: $0), 0) }
            + [(0, 0), (255, 0)]
        for (tag, narrowedTag) in cases {
            for flags in 0 ..< 64 {
                let expected = Planner.uncheckedViewExpectedTag(
                    valueIsLiteral: flags & 1 != 0, receiverIsUnsafeCast: flags & 2 != 0,
                    castOperandHasType: flags & 4 != 0, sourceIsKotlinArray: flags & 8 != 0,
                    sourcePrimitiveTag: tag, viewIsKotlinArray: flags & 16 != 0,
                    viewElementIsNonNullAny: flags & 32 != 0
                )
                #expect(expected == (flags == 63 ? narrowedTag : 0))
            }
        }
    }

    @Test(arguments: [
        ("Array<out String>", "\"value\""),
        ("Array<out String?>", "null"),
        ("Array<*>", "\"value\""),
        ("Array<in String>", "7"),
    ])
    func rawArraySetterRejectsValuesOutsideItsWriteProjection(
        arrayType: String,
        value: String
    ) throws {
        let ctx = makeContextFromSource("""
        fun write(values: \(arrayType)) { values[0] = \(value) }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0473"])
    }

    @Test
    func validWritesAndLexicalOperatorKeepTheirUsualResolution() throws {
        let ctx = makeContextFromSource("""
        fun invariant(a: Array<String>) { a[0] = "value" }
        fun contravariant(a: Array<in String>) { a[0] = "value" }
        fun primitive(a: IntArray) { a[0] = 7 }
        fun bottom(a: Array<out String>, absent: Nothing) { a[0] = absent }
        operator fun Array<out String>.set(index: Long, value: String) {}
        fun lexical(a: Array<out String>) { a[0L] = "local operator" }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let target = try #require(ctx.symbol("set"))
        let hasLexicalBinding = firstExprID(in: ast) { id, expr in
            guard case .indexedAssign = expr else { return false }
            return sema.bindings.callBinding(for: id)?.chosenCallee == target
        } != nil
        #expect(hasLexicalBinding)
    }

    @Test
    func projectedArrayCannotUseIntrinsicCompoundWriteBack() throws {
        let ctx = makeContextFromSource("""
        fun changesSlot(values: Array<out Int>) { values[0] += 1 }
        fun incrementsSlot(values: Array<out Int>) { values[0]++ }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.count == 2)
        #expect(ctx.errorDiagnostics.allSatisfy {
            $0.message.contains("set")
        })
    }

    @Test
    func projectedArrayPreservesInPlaceAndLexicalCompoundOperators() throws {
        let ctx = makeContextFromSource("""
        class Counter(var value: Int) {
            operator fun plusAssign(amount: Int) { value += amount }
            operator fun plus(amount: Int): Counter = Counter(value + amount)
        }
        fun inPlace(values: Array<out Counter>) { values[0] += 1 }
        operator fun Array<out Int>.set(index: Int, value: Int) {}
        fun lexical(values: Array<out Int>) { values[0] += 1 }
        fun writable(values: IntArray) { values[0] += 1 }
        """, includeStdlib: false)
        try runToKIR(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)
        let kir = try #require(ctx.kir)
        let inPlace = try findKIRFunctionBody(named: "inPlace", in: kir, interner: ctx.interner)
        let lexical = try findKIRFunctionBody(named: "lexical", in: kir, interner: ctx.interner)
        let writable = try findKIRFunctionBody(named: "writable", in: kir, interner: ctx.interner)
        func calls(_ body: [KIRInstruction], _ name: String) -> Bool {
            body.contains { instruction in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                return ctx.interner.resolve(callee) == name
            }
        }
        #expect(calls(inPlace, "plusAssign"))
        #expect(!calls(inPlace, "kk_array_set"))
        #expect(calls(lexical, "set"))
        #expect(!calls(lexical, "kk_array_set"))
        #expect(calls(writable, "kk_array_set"))
    }
}

@Suite
struct ReadonlyArrayVarargDeclarationTests {
    @Test
    func referenceVarargsUseCovariantDeclarationsWithoutWideningUnrelatedContains() throws {
        let ctx = makeContextFromSource("""
        class Item(val name: String)
        fun contains(vararg values: String): Boolean = values.contains("present")
        fun map(vararg values: Item): List<String> = values.map { it.name }
        fun filter(vararg values: Item): List<Item> = values.filter { it.name == "present" }
        fun widening(values: Array<out CharSequence>): Boolean = values.contains("present")
        fun nullable(values: Array<out String?>): Boolean = values.contains(null)
        fun star(values: Array<*>): Boolean = values.contains("present")
        fun unrelated(values: Array<out String>): Boolean = values.contains(42)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0002"])

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, count) in [("contains", 4), ("map", 1), ("filter", 1)] {
            let calls = memberCallExprIDs(
                named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
            )
            let signatures = calls.compactMap { call in
                sema.bindings.callBinding(for: call).flatMap { sema.symbols.functionSignature(for: $0.chosenCallee) }
            }
            #expect(signatures.count == count, "\(name)")
            for signature in signatures {
                let receiver = try #require(signature.receiverType)
                guard case let .classType(classType) = sema.types.kind(of: receiver),
                      case .out = classType.args.first
                else {
                    Issue.record("Expected the source-backed Array<out T> receiver for \(name)")
                    continue
                }
                if name == "contains" {
                    let parameter = try #require(signature.typeParameterSymbols.first)
                    #expect(sema.symbols.annotations(for: parameter).contains {
                        $0.annotationFQName == KnownCompilerAnnotation.onlyInputTypes.qualifiedName
                    })
                }
            }
        }
    }
}
