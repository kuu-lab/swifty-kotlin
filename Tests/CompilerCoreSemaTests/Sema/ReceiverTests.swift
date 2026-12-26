@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ReceiverPredicateEquivalenceTests {
    private enum Predicate: Hashable {
        case regex
        case sequence
        case listLike
        case strictList
        case listCollection
        case concreteCollection
        case collectionAggregate
        case setLike
        case strictSet
        case mutableSetLike
        case strictMutableSet
        case arrayLike
        case concreteArrayLike
        case coroutineHandle
        case channel
    }

    private struct TypeCase {
        let name: String
        let type: TypeID
        let expected: Set<Predicate>
    }

    private struct Fixture {
        let interner: StringInterner
        let sema: SemaModule
        let callLowerer: CallLowerer
        let callChecker: CallTypeChecker
        private let sourceManager: SourceManager

        init() {
            let interner = StringInterner()
            let diagnostics = DiagnosticEngine()
            let symbols = SymbolTable()
            let types = TypeSystem()
            types.symbolTable = symbols
            let bindings = BindingTable()
            let sema = makeSemaModule(
                symbols: symbols,
                types: types,
                bindings: bindings,
                diagnostics: diagnostics
            ).ctx
            let ast = ASTModule(files: [], arena: ASTArena(), declarationCount: 0, tokenCount: 0)
            let typeCheckDriver = TypeCheckDriver(
                ast: ast,
                sema: sema,
                solver: ConstraintSolver(),
                resolver: OverloadResolver(),
                dataFlow: DataFlowAnalyzer(),
                interner: interner,
                diagnostics: diagnostics
            )
            let kirDriver = KIRLoweringDriver(ctx: KIRLoweringContext())

            self.interner = interner
            self.sema = sema
            self.callLowerer = CallLowerer(driver: kirDriver)
            self.callChecker = CallTypeChecker(driver: typeCheckDriver)
            self.sourceManager = SourceManager()
        }

        func classType(
            _ components: [String],
            kind: SymbolKind = .interface,
            args: [TypeArg] = [],
            nullability: Nullability = .nonNull,
            flags: SymbolFlags = [],
            sourceBacked: Bool = false,
            fqName: [String]? = nil
        ) -> TypeID {
            var declSite: SourceRange?
            if sourceBacked {
                let name = components.last!
                let contents = Data("interface \(name)\n".utf8)
                let file = sourceManager.addFile(
                    path: "receiver-predicate-tests/\(name).kt",
                    contents: contents,
                    origin: .user
                )
                declSite = SourceRange(
                    start: SourceLocation(file: file, offset: 0),
                    end: SourceLocation(file: file, offset: contents.count)
                )
            }
            let symbol = sema.symbols.define(
                kind: kind,
                name: interner.intern(components.last!),
                fqName: (fqName ?? components).map(interner.intern),
                declSite: declSite,
                visibility: .public,
                flags: flags
            )
            return sema.types.make(.classType(ClassType(
                classSymbol: symbol,
                args: args,
                nullability: nullability
            )))
        }

        func retype(
            _ type: TypeID,
            args: [TypeArg],
            nullability: Nullability = .nonNull
        ) -> TypeID {
            guard let (classType, _) = resolveClassTypeSymbol(type, sema: sema) else {
                preconditionFailure("Expected class type")
            }
            return sema.types.make(.classType(ClassType(
                classSymbol: classType.classSymbol,
                args: args,
                nullability: nullability
            )))
        }
    }

    @Test
    func semaAndKIRAdaptersPreserveTheirDocumentedReceiverPredicates() {
        let fixture = Fixture()
        let string = fixture.sema.types.stringType
        let genericString: [TypeArg] = [.invariant(string)]

        // FQN source-backed types, nullable and generic types, unparameterized
        // receiver types, simple-name user classes, and synthetic no-FQN stubs
        // are compared through every legacy Sema/KIR adapter.
        let list = fixture.classType(
            ["kotlin", "collections", "List"],
            args: genericString,
            sourceBacked: true
        )
        let set = fixture.classType(["kotlin", "collections", "Set"], args: genericString)
        let mutableSet = fixture.classType(["kotlin", "collections", "MutableSet"], args: genericString)
        let sourceCases: [TypeCase] = [
            TypeCase(name: "source List<String>", type: list, expected: [
                .listLike, .strictList, .listCollection, .concreteCollection, .collectionAggregate,
            ]),
            TypeCase(
                name: "nullable List<String>",
                type: fixture.retype(list, args: genericString, nullability: .nullable),
                expected: [
                    .listLike, .strictList, .listCollection, .concreteCollection, .collectionAggregate,
                ]
            ),
            TypeCase(
                name: "raw List",
                type: fixture.retype(list, args: []),
                expected: [.listLike, .listCollection, .concreteCollection, .collectionAggregate]
            ),
            TypeCase(
                name: "List<*>",
                type: fixture.retype(list, args: [.star]),
                expected: [
                    .listLike, .strictList, .listCollection, .concreteCollection, .collectionAggregate,
                ]
            ),
            TypeCase(
                name: "Set<String>",
                type: set,
                expected: [.strictSet, .setLike, .concreteCollection, .collectionAggregate]
            ),
            TypeCase(
                name: "raw Set",
                type: fixture.retype(set, args: []),
                expected: [.setLike, .concreteCollection, .collectionAggregate]
            ),
            TypeCase(
                name: "MutableSet<String>",
                type: mutableSet,
                expected: [
                    .setLike, .strictSet, .mutableSetLike, .strictMutableSet,
                    .concreteCollection, .collectionAggregate,
                ]
            ),
            TypeCase(
                name: "raw MutableSet",
                type: fixture.retype(mutableSet, args: []),
                expected: [.setLike, .mutableSetLike, .concreteCollection, .collectionAggregate]
            ),
            TypeCase(
                name: "Array<String>",
                type: fixture.classType(["kotlin", "Array"], args: genericString),
                expected: [.arrayLike, .concreteArrayLike]
            ),
            TypeCase(
                name: "IntArray",
                type: fixture.classType(["kotlin", "IntArray"]),
                expected: [.arrayLike, .concreteArrayLike]
            ),
            TypeCase(
                name: "Sequence<String>",
                type: fixture.classType(["kotlin", "sequences", "Sequence"], args: genericString),
                expected: [.sequence, .concreteCollection, .collectionAggregate]
            ),
            TypeCase(
                name: "user List<String> (non-stdlib FQN)",
                type: fixture.classType(["com", "example", "List"], kind: .class, args: genericString),
                expected: []
            ),
            TypeCase(
                name: "user Set<String> (non-synthetic FQN)",
                type: fixture.classType(["com", "example", "Set"], kind: .class, args: genericString),
                expected: []
            ),
            TypeCase(
                name: "user MutableSet<String> (non-stdlib FQN)",
                type: fixture.classType(["com", "example", "MutableSet"], kind: .class, args: genericString),
                expected: []
            ),
            TypeCase(
                name: "synthetic Set<String> without FQN",
                type: fixture.classType(
                    ["Set"],
                    args: genericString,
                    flags: [.synthetic],
                    fqName: []
                ),
                expected: [.strictSet, .setLike, .concreteCollection, .collectionAggregate]
            ),
            TypeCase(
                name: "user Array<String> (simple-name fallback)",
                type: fixture.classType(["com", "example", "Array"], kind: .class, args: genericString),
                expected: [.arrayLike, .concreteArrayLike]
            ),
            TypeCase(
                name: "kotlin.text.Regex",
                type: fixture.classType(["kotlin", "text", "Regex"], kind: .class),
                expected: [.regex]
            ),
            TypeCase(
                name: "user Regex (unrelated nominal FQN)",
                type: fixture.classType(["com", "example", "Regex"], kind: .class),
                expected: []
            ),
            TypeCase(
                name: "kotlinx.coroutines Channel<String>",
                type: fixture.classType(["kotlinx", "coroutines", "channels", "Channel"], args: genericString),
                expected: [.channel]
            ),
            TypeCase(
                name: "user Channel (non-stdlib FQN)",
                type: fixture.classType(["com", "example", "Channel"], kind: .class),
                expected: []
            ),
            TypeCase(
                name: "kotlinx.coroutines Job",
                type: fixture.classType(["kotlinx", "coroutines", "Job"]),
                expected: [.coroutineHandle]
            ),
            TypeCase(
                name: "kotlinx.coroutines Deferred<String>",
                type: fixture.classType(["kotlinx", "coroutines", "Deferred"], args: genericString),
                expected: [.coroutineHandle]
            ),
            TypeCase(
                name: "user Job (non-stdlib FQN)",
                type: fixture.classType(["com", "example", "Job"], kind: .class),
                expected: []
            ),
            TypeCase(
                name: "user Deferred (non-stdlib FQN)",
                type: fixture.classType(["com", "example", "Deferred"], kind: .class),
                expected: []
            ),
        ]

        let classifier = ReceiverClassifier(sema: fixture.sema, interner: fixture.interner)
        for sample in sourceCases {
            let expected = sample.expected
            #expect(fixture.callLowerer.isRegexLikeType(sample.type, sema: fixture.sema, interner: fixture.interner) == expected.contains(.regex), Comment(rawValue: sample.name))
            #expect(fixture.callLowerer.isSequenceLikeType(sample.type, sema: fixture.sema, interner: fixture.interner) == expected.contains(.sequence), Comment(rawValue: sample.name))
            #expect(fixture.callChecker.isSequenceLikeType(sample.type, sema: fixture.sema, interner: fixture.interner) == expected.contains(.sequence), Comment(rawValue: sample.name))
            #expect(fixture.callLowerer.isConcreteListLikeType(sample.type, sema: fixture.sema, interner: fixture.interner) == expected.contains(.listLike), Comment(rawValue: sample.name))
            #expect(fixture.callChecker.isListLikeType(sample.type, sema: fixture.sema, interner: fixture.interner) == expected.contains(.listLike), Comment(rawValue: sample.name))
            #expect(classifier.isConcreteListLikeType(sample.type) == expected.contains(.strictList), Comment(rawValue: sample.name))
            #expect(classifier.isConcreteListLikeCollectionType(sample.type) == expected.contains(.listCollection), Comment(rawValue: sample.name))
            #expect(
                fixture.callLowerer.isConcreteCollectionLikeType(
                    sample.type,
                    sema: fixture.sema,
                    interner: fixture.interner
                ) == expected.contains(.concreteCollection),
                Comment(rawValue: sample.name)
            )
            #expect(fixture.callChecker.isCollectionLikeType(sample.type, sema: fixture.sema, interner: fixture.interner) == expected.contains(.collectionAggregate), Comment(rawValue: sample.name))
            #expect(classifier.isSetLikeType(sample.type) == expected.contains(.setLike), Comment(rawValue: sample.name))
            #expect(fixture.callLowerer.isSetLikeType(sample.type, sema: fixture.sema, interner: fixture.interner) == expected.contains(.setLike), Comment(rawValue: sample.name))
            #expect(classifier.isSetLikeCollectionType(sample.type) == expected.contains(.strictSet), Comment(rawValue: sample.name))
            #expect(classifier.isMutableSetLikeType(sample.type) == expected.contains(.mutableSetLike), Comment(rawValue: sample.name))
            #expect(fixture.callLowerer.isMutableSetLikeType(sample.type, sema: fixture.sema, interner: fixture.interner) == expected.contains(.mutableSetLike), Comment(rawValue: sample.name))
            #expect(classifier.isMutableSetType(sample.type) == expected.contains(.strictMutableSet), Comment(rawValue: sample.name))
            #expect(classifier.isArrayLikeType(sample.type) == expected.contains(.arrayLike), Comment(rawValue: sample.name))
            #expect(fixture.callLowerer.isConcreteArrayLikeType(sample.type, sema: fixture.sema, interner: fixture.interner) == expected.contains(.concreteArrayLike), Comment(rawValue: sample.name))
            #expect(classifier.isCoroutineHandleReceiverType(sample.type) == expected.contains(.coroutineHandle), Comment(rawValue: sample.name))
            #expect(classifier.isChannelReceiverType(sample.type) == expected.contains(.channel), Comment(rawValue: sample.name))
        }

        // `isCollectionLikeType` deliberately also checks intersections and type
        // parameter bounds. KIR's exact receiver predicate rejects those shapes.
        let unrelated = fixture.classType(["com", "example", "Record"], kind: .class)
        let intersection = fixture.sema.types.make(.intersection([list, unrelated]))
        #expect(classifier.isCollectionLikeType(intersection))
        #expect(!classifier.isConcreteCollectionLikeType(intersection))
        #expect(!fixture.callLowerer.isConcreteCollectionLikeType(intersection, sema: fixture.sema, interner: fixture.interner))
    }

    /// KUU-3202: `T : Sequence` must reach the `kk_sequence_*` fallback through
    /// the bound-aware predicate, while the exact `isSequenceLikeType` keeps
    /// rejecting type parameters so unrelated fast paths see no new receivers.
    @Test
    func sequenceBoundTypeParameterIsOnlySeenByTheBoundAwarePredicate() {
        let fixture = Fixture()
        let string = fixture.sema.types.stringType
        let sequence = fixture.classType(
            ["kotlin", "sequences", "Sequence"],
            args: [.invariant(string)]
        )
        let record = fixture.classType(["com", "example", "Record"], kind: .class)

        func typeParam(_ name: String, bounds: [TypeID], nullable: Bool = false) -> TypeID {
            let symbol = fixture.sema.symbols.define(
                kind: .typeParameter,
                name: fixture.interner.intern(name),
                fqName: [fixture.interner.intern(name)],
                declSite: nil,
                visibility: .public,
                flags: []
            )
            fixture.sema.symbols.setTypeParameterUpperBounds(bounds, for: symbol)
            return fixture.sema.types.make(.typeParam(TypeParamType(
                symbol: symbol,
                nullability: nullable ? .nullable : .nonNull
            )))
        }

        let sequenceBoundT = typeParam("TSeq", bounds: [sequence])
        let nullableSequenceBoundT = typeParam("TNSeq", bounds: [sequence], nullable: true)
        let recordBoundT = typeParam("TRec", bounds: [record])
        let classifier = ReceiverClassifier(sema: fixture.sema, interner: fixture.interner)

        #expect(classifier.isSequenceBoundTypeParameterType(sequenceBoundT))
        #expect(classifier.isSequenceBoundTypeParameterType(nullableSequenceBoundT))
        #expect(!classifier.isSequenceBoundTypeParameterType(recordBoundT))
        // The bound-aware predicate intentionally ignores direct Sequence
        // receivers; those already match `isSequenceLikeType`.
        #expect(!classifier.isSequenceBoundTypeParameterType(sequence))
        #expect(classifier.isSequenceLikeType(sequence))
        #expect(!classifier.isSequenceLikeType(sequenceBoundT))
    }

    @Test
    func sourceTypeAliasUsesItsResolvedReceiverType() throws {
        let context = try semaContext(from: """
        package receiver.aliases

        typealias StringList = kotlin.collections.List<String>

        fun fromAlias(value: StringList) {}
        fun direct(value: kotlin.collections.List<String>) {}
        """, includeStdlib: true)

        let sema = try #require(context.sema)
        let aliasSymbol = try #require(context.symbol("receiver.aliases.fromAlias"))
        let directSymbol = try #require(context.symbol("receiver.aliases.direct"))
        let aliasType = try #require(sema.symbols.functionSignature(for: aliasSymbol)?.parameterTypes.first)
        let directType = try #require(sema.symbols.functionSignature(for: directSymbol)?.parameterTypes.first)
        #expect(aliasType == directType, "A typealias should be erased to its resolved List receiver type")

        let classifier = ReceiverClassifier(sema: sema, interner: context.interner)
        #expect(classifier.isListLikeType(aliasType))
        #expect(classifier.isConcreteListLikeType(aliasType))
        #expect(classifier.isConcreteCollectionLikeType(aliasType))
    }
}

@Suite
struct ReceiverExpressionArgsFunctionValueTests {
    private func compileAndCollectDiagnostics(_ source: String) throws -> DiagnosticEngine {
        var result: DiagnosticEngine?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            result = ctx.diagnostics
        }
        return try requireTestValue(result, "Expected diagnostics after Sema")
    }

    @Test
    func parenthesizedFunctionValuesAcceptExplicitReceiverCalls() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun make(f: Int.(Int) -> Unit): Int.(Int) -> Unit = f

        fun main() {
            val fn: Int.(Int) -> Unit = { _ -> }
            1.(fn)(2)
            1.(make { _ -> })(2)
        }
        """)

        #expect(!diagnostics.hasError, "Got: \(diagnostics.diagnostics)")
    }

    @Test(arguments: [
        """
        class Text

        fun main() {
            val fn: Text.(Int) -> Unit = {}
            1.(fn)(2)
        }
        """,
        """
        class Text

        fun main() {
            val fn: Int.(Text) -> Unit = {}
            1.(fn)(2)
        }
        """,
        """
        fun main() {
            val fn: Int.(Int, Int) -> Unit = { _, _ -> }
            1.(fn)(2)
        }
        """,
        """
        fun main() {
            val fn: (Int, Int) -> Unit = { _, _ -> }
            1.(fn)(2)
        }
        """,
    ])
    func inapplicableFunctionTypesAreRejected(source: String) throws {
        let diagnostics = try compileAndCollectDiagnostics(source)

        #expect(diagnostics.hasError, "Expected the receiver, argument type, or arity mismatch to be rejected")
    }
}
