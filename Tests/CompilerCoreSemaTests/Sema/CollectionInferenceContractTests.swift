@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CollectionInferenceContractTests {}

extension CollectionInferenceContractTests {
    private static let collectionSurface = """
    package kotlin.collections

    class ArrayList<E> : MutableCollection<E> { constructor() }

    interface Map<K, out V>
    interface MutableMap<K, V> : Map<K, V>
    class HashMap<K, V> : MutableMap<K, V> { constructor() }
    """

    private static let associateToDeclaration = """

    fun <T, K, V, M : MutableMap<in K, in V>> List<T>.associateTo(
        destination: M,
        transform: (T) -> kotlin.Pair<K, V>
    ): M = destination
    """

    private static let pairSurface = """
    package kotlin

    class Pair<out A, out B>(val first: A, val second: B)
    """

    private func semaContextOnMinimalSurface(
        _ source: String,
        expecting expected: [ExpectedDiagnostic] = [],
        declaringAssociateTo: Bool = false
    ) throws -> (ctx: CompilationContext, path: String) {
        let collection = declaringAssociateTo ? Self.collectionSurface + "\n" + Self.associateToDeclaration : Self.collectionSurface
        let ctx = try semaContext(
            from: [collection, Self.pairSurface, source],
            expecting: expected,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        return (ctx, ctx.options.inputs[2])
    }

    @Test
    func mapToBindsMutableCollectionDestinationOnMinimalSurface() throws {
        let (ctx, path) = try semaContextOnMinimalSurface("""
        package test

        import kotlin.collections.ArrayList
        import kotlin.collections.List

        fun probe(values: List<String>) {
            values.mapTo(ArrayList<String>()) { it }
        }
        """)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let callID = try #require(memberCallExprIDs(
            named: "mapTo",
            in: ast,
            path: path,
            ctx: ctx,
            interner: ctx.interner
        ).first)
        let resultType = try #require(sema.bindings.exprType(for: callID))
        guard case let .classType(classType) = sema.types.kind(of: resultType),
              let classSymbol = sema.symbols.symbol(classType.classSymbol)
        else {
            Issue.record("Expected mapTo to return the ArrayList destination type, got \(sema.types.renderType(resultType))")
            return
        }
        #expect(ctx.interner.resolve(classSymbol.name) == "ArrayList")
        #expect(
            classType.args == [.invariant(sema.types.stringType)],
            "Expected mapTo to preserve ArrayList<String>, got \(sema.types.renderType(resultType))"
        )
    }

    @Test
    func mapToRejectsContravariantViolationOnMinimalSurface() throws {
        let (ctx, _) = try semaContextOnMinimalSurface(
            """
            package test

            import kotlin.collections.ArrayList
            import kotlin.collections.List

            fun probe(values: List<String>, transform: (String) -> String) {
                values.mapTo(ArrayList<Int>(), transform)
            }
            """,
            expecting: [.error("KSWIFTK-TYPE-0001", containing: "MutableCollection<in String>")]
        )

        let boundErrors = ctx.diagnosticsWithCode("KSWIFTK-TYPE-0001", severity: .error)
        #expect(boundErrors.count == 1)
        #expect(boundErrors[0].message.contains("ArrayList<Int>"))
    }

    @Test
    func associateToBindsMutableMapDestinationOnMinimalSurface() throws {
        let (ctx, path) = try semaContextOnMinimalSurface("""
        package test

        import kotlin.collections.HashMap
        import kotlin.collections.List
        import kotlin.Pair

        fun probe(values: List<String>) {
            values.associateTo(HashMap<String, String>()) { Pair<String, String>(it, it) }
        }
        """, declaringAssociateTo: true)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let callID = try #require(memberCallExprIDs(
            named: "associateTo",
            in: ast,
            path: path,
            ctx: ctx,
            interner: ctx.interner
        ).first)
        let resultType = try #require(sema.bindings.exprType(for: callID))
        guard case let .classType(classType) = sema.types.kind(of: resultType),
              let classSymbol = sema.symbols.symbol(classType.classSymbol)
        else {
            Issue.record("Expected associateTo to return the HashMap destination type, got \(sema.types.renderType(resultType))")
            return
        }
        #expect(ctx.interner.resolve(classSymbol.name) == "HashMap")
        #expect(
            classType.args == [.invariant(sema.types.stringType), .invariant(sema.types.stringType)],
            "Expected associateTo to preserve HashMap<String, String>, got \(sema.types.renderType(resultType))"
        )
    }

    @Test
    func associateToRejectsMutableMapValueViolationOnMinimalSurface() throws {
        let (ctx, _) = try semaContextOnMinimalSurface(
            """
            package test

            import kotlin.collections.HashMap
            import kotlin.collections.List
            import kotlin.Pair

            fun probe(values: List<String>, transform: (String) -> Pair<String, String>) {
                values.associateTo(HashMap<String, Int>(), transform)
            }
            """,
            expecting: [.error("KSWIFTK-TYPE-0001", containing: "String is not a subtype of Int")],
            declaringAssociateTo: true
        )

        let boundErrors = ctx.diagnosticsWithCode("KSWIFTK-TYPE-0001", severity: .error)
        #expect(boundErrors.count == 1)
    }

    @Test
    func starProjectedArrayListPassesNothingSeededInitialMapToBoundOnMinimalSurface() throws {
        let (ctx, path) = try semaContextOnMinimalSurface("""
        package test

        import kotlin.collections.ArrayList
        import kotlin.collections.List

        fun probe(values: List<String>, destination: ArrayList<*>, transform: (String) -> String) {
            values.mapTo(destination, transform)
        }
        """)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let callID = try #require(memberCallExprIDs(
            named: "mapTo",
            in: ast,
            path: path,
            ctx: ctx,
            interner: ctx.interner
        ).first)
        let resultType = try #require(sema.bindings.exprType(for: callID))
        #expect(resultType != sema.types.errorType)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0473", severity: .error).isEmpty)
    }

    @Test
    func nonClassDestinationUsesNothingSeededCollectionBoundOnMinimalSurface() throws {
        let (ctx, _) = try semaContextOnMinimalSurface(
            """
            package test

            import kotlin.collections.List

            fun probe(values: List<String>) {
                values.mapTo(1) { it }
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0473", containing: "MutableCollection<in Nothing>")]
        )

        let boundErrors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0473", severity: .error)
        #expect(boundErrors.count == 1)
    }
}

#if canImport(Testing)
extension CollectionInferenceContractTests {
    private static let collectionDeclarations = """
    package kotlin.collections

    interface Iterable<out T>
    interface Collection<out E> : Iterable<E>
    interface List<out E> : Collection<E>
    interface Map<K, V>

    fun <T> List<T>.elementAt(index: Int): T = null!!
    fun <T> Iterable<T>.elementAt(index: Int): T = null!!
    fun <T> List<T>.elementAtOrElse(index: Int, defaultValue: (Int) -> T): T = defaultValue(index)
    fun <T> Iterable<T>.elementAtOrElse(index: Int, defaultValue: (Int) -> T): T = defaultValue(index)
    fun <T> List<T>.elementAtOrNull(index: Int): T? = null
    fun <T> Iterable<T>.elementAtOrNull(index: Int): T? = null
    """

    private static func makeMinimalFixtureContext(
        userSources: [String],
        additionalBundledDeclarations: String = ""
    ) throws -> CompilationContext {
        let fixtureID = UUID().uuidString
        let collectionPath = "__bundled_iterable_element/Collections-\(fixtureID).kt"
        let userPaths = userSources.enumerated().map { index, _ in
            "/virtual/iterable-element-\(fixtureID)/User\(index).kt"
        }
        // Keep the fixture small, but mark the kotlin.collections declarations
        // as bundled source so they replace the compiler's synthetic collection
        // shells instead of colliding with them. The elementAt overloads remain
        // real source-backed declarations, which is what the Sema binding path
        // selects in the full bundled stdlib.
        let ctx = makeCompilationContext(
            inputs: [collectionPath] + userPaths,
            includeStdlib: false
        )
        _ = ctx.sourceManager.addFile(
            path: collectionPath,
            contents: Data((collectionDeclarations + "\n" + additionalBundledDeclarations).utf8),
            origin: .bundledStdlib
        )
        for (path, source) in zip(userPaths, userSources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        return ctx
    }

    @Test
    func semaBindsPositiveFixtureWithSourceOverloadsLambdaShapeAndNullability() throws {
        let source = """
        fun probe(values: List<Int>, iterable: Iterable<Int>, nullable: List<Int>?) {
            val listElement: Int = values.elementAt(0)
            val iterableElement: Int = iterable.elementAt(0)
            val listOrElse: Int = values.elementAtOrElse(8) { it + 100 }
            val iterableOrElse: Int = iterable.elementAtOrElse(8) { it + 100 }
            val listOrNull: Int? = values.elementAtOrNull(99)
            val iterableOrNull: Int? = iterable.elementAtOrNull(-1)
            val safeElement: Int? = nullable?.elementAt(0)
        }
        """
        let ctx = try Self.makeMinimalFixtureContext(userSources: [source])
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let inputPaths = Set(ctx.options.inputs.filter { $0.contains("/User") })
        var bindings = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  inputPaths.contains(ctx.sourceManager.path(of: range.start.file))
            else { continue }

            let calleeName: InternedString
            let receiver: ExprID
            let arguments: [CallArgument]
            let isSafeCall: Bool
            switch ast.arena.expr(id) {
            case let .memberCall(memberReceiver, callee, _, memberArguments, _):
                receiver = memberReceiver
                calleeName = callee
                arguments = memberArguments
                isSafeCall = false
            case let .safeMemberCall(memberReceiver, callee, _, memberArguments, _):
                receiver = memberReceiver
                calleeName = callee
                arguments = memberArguments
                isSafeCall = true
            default:
                continue
            }
            let name = ctx.interner.resolve(calleeName)
            guard ["elementAt", "elementAtOrElse", "elementAtOrNull"].contains(name) else { continue }
            bindings += 1

            let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            let sourceReceiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: sema.types.makeNonNullable(sourceReceiver)),
                  let owner = sema.symbols.symbol(receiverClass.classSymbol)
            else {
                Issue.record("Expected a nominal source extension receiver")
                continue
            }
            guard case let .nameRef(receiverName, _) = ast.arena.expr(receiver) else {
                Issue.record("Expected a named receiver in the fixture")
                continue
            }
            let expectedOwner = ctx.interner.resolve(receiverName) == "iterable"
                ? "kotlin.collections.Iterable"
                : "kotlin.collections.List"
            #expect(owner.fqName.map(ctx.interner.resolve).joined(separator: ".") == expectedOwner)

            let resultType = try #require(sema.bindings.exprType(for: id))
            let expectedNullability: Nullability = name == "elementAtOrNull" || isSafeCall ? .nullable : .nonNull
            #expect(sema.types.nullability(of: resultType) == expectedNullability)

            if name == "elementAtOrElse" {
                let lambdaArgument = try #require(arguments.last)
                let lambdaType = try #require(sema.bindings.exprType(for: lambdaArgument.expr))
                guard case let .functionType(lambdaFunction) = sema.types.kind(of: lambdaType) else {
                    Issue.record("Expected the elementAtOrElse default argument to be typed as a function")
                    continue
                }
                #expect(lambdaFunction.params == [sema.types.intType])
                #expect(lambdaFunction.returnType == sema.types.intType)
                #expect(!sema.bindings.isCollectionHOFLambdaExpr(lambdaArgument.expr))
            }
        }
        #expect(bindings == 7)
    }

    @Test
    func ordinaryElementAccessRejectsNonIntIndex() throws {
        let ctx = try Self.makeMinimalFixtureContext(userSources: [
            """
            fun invalidList(values: List<Int>) = values.elementAt("index")
            fun invalidIterable(values: Iterable<Int>) = values.elementAtOrNull("index")
            """,
        ])
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.count == 2, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func semaRejectsNegativeArityAndReceiverFixtures() throws {
        let bodies = [
            "values.elementAt()",
            "values.elementAtOrElse(1)",
            "values.elementAtOrNull(0, 1)",
        ]
        let sources = bodies.enumerated().map { index, body in
            """
            package arity\(index)
            fun probe(values: List<Int>) { \(body) }
            """
        } + [
            """
            package receiver3
            fun probe(values: Map<String, Int>) { values.elementAt(0) }
            """,
            """
            package receiver4
            fun probe(values: Sequence<Int>) { values.elementAtOrElse(1) }
            """,
        ]
        let ctx = try Self.makeMinimalFixtureContext(userSources: sources)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.count == 5, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        for (index, input) in ctx.options.inputs.filter({ $0.contains("/User") }).enumerated() {
            let fileID = try #require(ctx.sourceManager.fileID(forPath: input))
            let errors = ctx.errorDiagnostics.filter { $0.primaryRange?.start.file == fileID }
            #expect(errors.count == 1, "Expected one diagnostic for fixture \(index), got \(errors)")
            let error = try #require(errors.first)
            #expect(["KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0003", "KSWIFTK-TYPE-0001",
                     "KSWIFTK-SEMA-0480", "KSWIFTK-SEMA-0002"].contains(error.code),
                    "Unexpected diagnostic for fixture \(index): \(errors)")
        }
    }

    @Test
    func requireNoNullsUsesDeclaredReceiverAndArity() throws {
        let declarations = """
        interface Set<out E> : Collection<E>

        fun <T : Any> Iterable<T?>.requireNoNulls(): Iterable<T> = null!!
        fun <T : Any> List<T?>.requireNoNulls(): List<T> = null!!
        """
        let positive = try Self.makeMinimalFixtureContext(userSources: [
            """
            import kotlin.collections.requireNoNulls as checked

            fun List<Int?>.requireNoNulls(label: String): String = label

            fun probe(list: List<Int?>, collection: Collection<Int?>, set: Set<Int?>, iterable: Iterable<Int?>) {
                val narrowedList: List<Int> = list.checked()
                val narrowedCollection: Iterable<Int> = collection.checked()
                val narrowedSet: Iterable<Int> = set.checked()
                val narrowedIterable: Iterable<Int> = iterable.checked()
                val lexical: String = list.requireNoNulls("local")
            }
            """,
        ], additionalBundledDeclarations: declarations)
        try runSema(positive)
        #expect(positive.errorDiagnostics.isEmpty, "Unexpected diagnostics: \(positive.diagnostics.diagnostics)")

        let invalid = try Self.makeMinimalFixtureContext(userSources:
            ["List", "Collection", "Set", "Iterable"].enumerated().map { index, receiver in
                """
                package wrongarity\(index)
                fun probe(values: \(receiver)<Int?>) { values.requireNoNulls(7) }
                """
            },
            additionalBundledDeclarations: declarations
        )
        try runSema(invalid)
        #expect(invalid.errorDiagnostics.count == 4, "Unexpected diagnostics: \(invalid.diagnostics.diagnostics)")
        for input in invalid.options.inputs where input.contains("/User") {
            let file = try #require(invalid.sourceManager.fileID(forPath: input))
            let errors = invalid.errorDiagnostics.filter { $0.primaryRange?.start.file == file }
            #expect(errors.count == 1)
            let error = try #require(errors.first)
            #expect(["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024"].contains(error.code))
        }
    }

    @Test
    func requireNoNullsBootstrapRetainsNullableElementNarrowing() throws {
        let ctx = makeContextFromSource("""
        fun list(values: List<Int?>): List<Int> = values.requireNoNulls()
        fun iterable(values: Iterable<Int?>): Iterable<Int> = values.requireNoNulls()
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
#endif

extension CollectionInferenceContractTests {
    @Test
    func sequenceIfEmptyAliasKeepsTheUserExtensionAndItsDefaultArgument() throws {
        let ctx = try semaContext(from: [
            """
            package user
            fun <T> Sequence<T>.ifEmpty(fallback: () -> Sequence<T> = { this }): Sequence<T> = fallback()
            """,
            """
            package use
            import user.ifEmpty as choose
            fun probe(value: Sequence<Int>): Sequence<Int> = value.choose()
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(
            named: "choose", in: ast, path: ctx.options.inputs[1], ctx: ctx, interner: ctx.interner
        ).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ctx.interner.internQualifiedName("user.ifEmpty"))
        #expect(binding.parameterMapping.isEmpty)
    }
}

extension CollectionInferenceContractTests {
    @Test
    func boundedAggregateReceiversSelectClosedOverloads() throws {
        let userPath = "/virtual/bounded-aggregate/User.kt"
        let bundledPath = "/virtual/bounded-aggregate/Numeric.kt"
        let ctx = makeCompilationContext(inputs: [userPath, bundledPath], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: bundledPath, contents: Data("""
        package kotlin.collections
        fun Sequence<Int>.sum(): Int = 0
        fun Sequence<Double>.sum(): Double = 0.0
        fun Sequence<Long>.sum(): Long = 0L
        fun Sequence<Int>.average(): Double = 0.0
        fun Iterable<Int>.sum(): Int = 0
        fun Iterable<Int>.average(): Double = 0.0
        """.utf8), origin: .bundledStdlib)
        _ = ctx.sourceManager.addFile(path: userPath, contents: Data("""
        package example
        fun <S : Sequence<Int>> ints(values: S): Int = values.sum()
        fun <S : Sequence<Double>> doubles(values: S): Double = values.sum()
        fun <S : Sequence<Long>> longs(values: S): Long = values.sum()
        fun <S : Sequence<Int>> optionalAverage(values: S?): Double? = values?.average()
        fun <C : Collection<Int>> collections(values: C): Int = values.sum()
        fun <C : Collection<Int>> collectionAverage(values: C): Double = values.average()
        fun <S : Sequence<Int>> lexical(values: S): String {
            fun Sequence<Int>.sum(): String = "local"
            return values.sum()
        }
        """.utf8))
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let calls = sema.bindings.callBindings.values.compactMap { binding -> (String, TypeID)? in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee),
                  let site = symbol.declSite,
                  let signature = sema.symbols.functionSignature(for: binding.chosenCallee)
            else { return nil }
            let name = ctx.interner.resolve(symbol.name)
            guard name == "sum" || name == "average",
                  ctx.sourceManager.path(of: site.start.file) == bundledPath
            else { return nil }
            return (name, signature.returnType)
        }
        let sums = calls.filter { $0.0 == "sum" }.map(\.1)
        let averages = calls.filter { $0.0 == "average" }.map(\.1)
        #expect(sums.count == 4)
        #expect(sums.filter { $0 == sema.types.intType }.count == 2)
        #expect(sums.contains(sema.types.doubleType))
        #expect(sums.contains(sema.types.longType))
        #expect(averages == [sema.types.doubleType, sema.types.doubleType])
    }
}

extension CollectionInferenceContractTests {
    @Test
    func sequenceBootstrapKeepsNominalSourceGateAndLateIteratorRegistration() throws {
        let previousIndex = BundledSyntheticStubRegistration.bundledIndex
        defer { BundledSyntheticStubRegistration.bundledIndex = previousIndex }
        BundledSyntheticStubRegistration.bundledIndex = .empty
        for sourceBacked in [false, true] {
            let phase = DataFlowSemaPhase()
            let symbols = SymbolTable()
            let types = TypeSystem()
            let interner = StringInterner()
            types.symbolTable = symbols
            let packageFQName = ["kotlin", "sequences"].map(interner.intern)
            let sequenceName = interner.intern("Sequence")
            let sequencePath = packageFQName + [sequenceName]
            let binderPath = sequencePath + [interner.intern("T")]
            let iteratorPath = sequencePath + [interner.intern("iterator")]
            var declaredNominal: SymbolID?
            let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
            let range = SourceRange(start: location, end: location)
            if sourceBacked {
                _ = symbols.define(
                    kind: .function, name: sequenceName, fqName: sequencePath,
                    declSite: range, visibility: .public
                )
                declaredNominal = symbols.define(
                    kind: .interface, name: sequenceName, fqName: sequencePath,
                    declSite: range, visibility: .public
                )
            }
            let sequence = phase.registerSyntheticSequenceStub(
                packageFQName: packageFQName, symbols: symbols, types: types, interner: interner
            )
            #expect(symbols.lookupNominal(fqName: sequencePath) == sequence)
            #expect(symbols.symbol(sequence)?.kind == .interface)
            #expect(symbols.isSourceBackedSymbol(sequence) == sourceBacked)
            #expect(symbols.lookupAll(fqName: iteratorPath).isEmpty)
            if let declaredNominal {
                #expect(sequence == declaredNominal)
                #expect(symbols.lookupAll(fqName: binderPath).isEmpty)
                #expect(types.nominalTypeParameterSymbols(for: sequence).isEmpty)
                continue
            }

            let binder = try #require(symbols.lookup(fqName: binderPath))
            #expect(types.nominalTypeParameterSymbols(for: sequence) == [binder])
            #expect(types.nominalTypeParameterVariances(for: sequence) == [.out])
            let binderType = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
            let collectionsPath = phase.ensurePackage(
                path: ["kotlin", "collections"], symbols: symbols, interner: interner
            )
            let iterator = phase.ensureInterfaceSymbol(
                named: "Iterator", in: collectionsPath, symbols: symbols, interner: interner
            )
            for _ in 0 ..< 2 {
                #expect(phase.registerSyntheticSequenceStub(
                    packageFQName: packageFQName, symbols: symbols, types: types, interner: interner
                ) == sequence)
                let entry = symbols.lookupAll(fqName: iteratorPath)
                try #require(entry.count == 1)
                let member = try #require(entry.first)
                let signature = try #require(symbols.functionSignature(for: member))
                #expect(symbols.parentSymbol(for: member) == sequence)
                #expect(symbols.symbol(member)?.flags.contains(.operatorFunction) == true)
                #expect(signature.typeParameterSymbols == [binder])
                #expect(signature.parameterTypes.isEmpty)
                #expect(signature.classTypeParameterCount == 1)
                #expect(signature.returnType == types.make(.classType(ClassType(
                    classSymbol: iterator, args: [.out(binderType)], nullability: .nonNull
                ))))
                #expect(signature.receiverType == types.make(.classType(ClassType(
                    classSymbol: sequence, args: [.out(binderType)], nullability: .nonNull
                ))))
            }
        }
    }
}


@Suite
struct SequenceFactoryNominalCollisionTests {
    @Test(arguments: [false, true])
    func factoryOnlyDoesNotOwnNominalOrNominalBinder(imported: Bool) throws {
        let previousIndex = BundledSyntheticStubRegistration.bundledIndex
        defer { BundledSyntheticStubRegistration.bundledIndex = previousIndex }
        BundledSyntheticStubRegistration.bundledIndex = .empty
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = ["kotlin", "sequences"].map(interner.intern)
        let name = interner.intern("Sequence")
        let path = pkg + [name]
        let binderPath = path + [interner.intern("T")]
        let iteratorPath = path + [interner.intern("iterator")]
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let range = SourceRange(start: location, end: location)
        let flags: SymbolFlags = imported ? [.synthetic, .importedLibrary] : []
        let factory = symbols.define(
            kind: .function, name: name, fqName: path,
            declSite: imported ? nil : range, visibility: .public, flags: flags
        )
        let factoryBinder = symbols.define(
            kind: .typeParameter, name: interner.intern("T"), fqName: binderPath,
            declSite: imported ? nil : range, visibility: .private, flags: flags
        )
        symbols.setParentSymbol(factory, for: factoryBinder)
        let factoryType = types.make(.typeParam(TypeParamType(symbol: factoryBinder, nullability: .nonNull)))
        let factorySignature = FunctionSignature(
            parameterTypes: [factoryType], returnType: factoryType, typeParameterSymbols: [factoryBinder]
        )
        symbols.setFunctionSignature(factorySignature, for: factory)
        let collections = phase.ensurePackage(path: ["kotlin", "collections"], symbols: symbols, interner: interner)
        let iterator = phase.ensureInterfaceSymbol(named: "Iterator", in: collections, symbols: symbols, interner: interner)
        let nominal = phase.registerSyntheticSequenceStub(
            packageFQName: pkg, symbols: symbols, types: types, interner: interner
        )
        #expect(nominal != factory)
        #expect(symbols.symbol(nominal)?.kind == .interface)
        #expect(symbols.lookupAll(fqName: path).count == 2)
        #expect(symbols.lookupNominal(fqName: path) == nominal)
        let binder = try #require(types.nominalTypeParameterSymbols(for: nominal).first)
        #expect(binder != factoryBinder)
        #expect(types.nominalOwner(ofTypeParameter: binder) == nominal)
        #expect(types.nominalOwner(ofTypeParameter: factoryBinder) != nominal)
        #expect(types.nominalTypeParameterSymbols(for: nominal) == [binder])
        #expect(types.nominalTypeParameterVariances(for: nominal) == [.out])
        #expect(symbols.lookupAll(fqName: binderPath) == [factoryBinder])
        #expect(symbols.symbol(binder)?.fqName == path + [interner.intern("$iface\(nominal.rawValue)"), interner.intern("T")])
        #expect(symbols.symbol(factory)?.kind == .function)
        #expect(symbols.functionSignature(for: factory) == factorySignature)
        #expect(symbols.parentSymbol(for: factoryBinder) == factory)
        let binderType = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
        for _ in 0 ..< 2 {
            #expect(phase.registerSyntheticSequenceStub(packageFQName: pkg, symbols: symbols, types: types, interner: interner) == nominal)
            #expect(types.nominalTypeParameterSymbols(for: nominal) == [binder])
            let entries = symbols.lookupAll(fqName: iteratorPath)
            try #require(entries.count == 1)
            let member = try #require(entries.first)
            let signature = try #require(symbols.functionSignature(for: member))
            #expect(symbols.parentSymbol(for: member) == nominal)
            #expect(signature.typeParameterSymbols == [binder])
            #expect(signature.classTypeParameterCount == 1)
            #expect(signature.returnType == types.make(.classType(ClassType(
                classSymbol: iterator, args: [.out(binderType)], nullability: .nonNull
            ))))
        }
    }

    @Test(arguments: [false, true])
    func ordinaryFactoryAndNominalStayDistinct(authored: Bool) throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.sequences
            public fun <T> Sequence(value: T): T = value
            """,
            """
            import kotlin.sequences.Sequence
            fun echo(): Int = Sequence(17)
            fun iterator(value: Sequence<Int>): Iterator<Int> = value.iterator()
            """
        ], bundledStdlibFiles: authored ? ["kotlin/sequences/Sequence.kt"] : [])
        let sema = try #require(ctx.sema)
        let path = ["kotlin", "sequences", "Sequence"].map(ctx.interner.intern)
        let nominal = try #require(sema.symbols.lookupNominal(fqName: path))
        #expect(sema.symbols.symbol(nominal)?.kind == .interface)
        #expect(sema.bundledIndex.containsNominal(fqName: path) == authored)
        if !authored {
            #expect(!sema.symbols.isSourceBackedSymbol(nominal))
        }
        let factory = try #require(sema.symbols.lookupAll(fqName: path).first {
            sema.symbols.symbol($0)?.kind == .function
        })
        let member = try #require(sema.symbols.lookup(fqName: path + [ctx.interner.intern("iterator")]))
        #expect(sema.symbols.parentSymbol(for: member) == nominal)
        #expect(factory != nominal)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == factory })
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == member })
        let nominalBinder = try #require(sema.types.nominalTypeParameterSymbols(for: nominal).first)
        let factoryBinder = try #require(sema.symbols.functionSignature(for: factory)?.typeParameterSymbols.first)
        #expect(nominalBinder != factoryBinder)
    }
}
