@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct UseSiteProjectionConflictTests {
    private let declarations = """
    class Source<out T>
    class Sink<in T>
    class Box<T>
    typealias O<T> = Source<T>
    typealias I<T> = Box<T>
    typealias F<T> = (T) -> Unit
    typealias R<T> = () -> T
    typealias Both<T> = (T) -> T
    typealias Nested<T> = Source<Sink<T>>
    typealias Double<T> = Sink<Sink<T>>
    typealias NestInv<T> = Box<Source<T>>
    typealias Projected<T> = Box<out T>
    typealias Contra<T> = Box<in T>
    typealias FList<T> = (Box<T>) -> Unit
    typealias NestedFunction<T> = ((T) -> Unit) -> Unit
    typealias RFunction<T> = () -> ((T) -> Unit)
    """

    @Test(arguments: [
        "Source<in Int>", "Source<in Nothing>", "Sink<out Int>",
        "O<in Int>", "F<out Int>", "R<in Int>",
        "Both<out Int>", "Both<in Int>", "Nested<out Int>",
        "Double<out Int>", "NestInv<in Int>", "Projected<in Int>",
        "Contra<out Int>", "NestedFunction<out Int>",
    ], [false, true])
    func rejectsConflictingProjection(type: String, local: Bool) throws {
        let use = local ? "fun use() { val value: \(type)? = null }" : "fun use(value: \(type)) {}"
        // Put the use first to exercise variance metadata for forward classes.
        let diagnostics = try check(use + "\n" + declarations)
        #expect(diagnostics.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-PROJECTION-CONFLICT" }, "\(diagnostics)")
    }

    @Test(arguments: [
        "Source<out Int>", "Sink<in Int>", "Box<out Int>", "Box<in Int>",
        "Source<*>", "Sink<*>", "I<out Int>", "I<in Int>", "I<*>",
        "F<in Int>", "R<out Int>", "Double<in Int>", "Nested<in Int>",
        "NestInv<out Int>", "FList<out Int>", "FList<in Int>",
        "NestedFunction<in Int>", "RFunction<in Int>",
    ], [false, true])
    func preservesLegalProjection(type: String, local: Bool) throws {
        let use = local ? "fun use() { val value: \(type)? = null }" : "fun use(value: \(type)) {}"
        let diagnostics = try check(use + "\n" + declarations)
        #expect(!diagnostics.contains { $0.severity == .error }, "\(diagnostics)")
    }

    @Test(arguments: [
        "typealias Broken<T> = Source<in T>\nclass Source<out T>",
        "typealias Forward<T> = Consumer<out T>\ntypealias Consumer<T> = (T) -> Unit",
    ])
    func rejectsUnusedInvalidAliasBeforeNormalization(source: String) throws {
        let diagnostics = try check(source)
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-PROJECTION-CONFLICT" }, "\(diagnostics)")
    }

    @Test(arguments: [("A", "out Int", true), ("out A", "in Int", false)])
    func distinguishesInnerOwnArguments(outer: String, argument: String, rejects: Bool) throws {
        let diagnostics = try check("""
        class Outer<\(outer)> {
            inner class Inner<in B>
            private fun use(value: Inner<\(argument)>) {}
        }
        """)
        #expect(diagnostics.contains { $0.severity == .error } == rejects, "\(diagnostics)")
    }

    // `.timeLimit` requires macOS 13+; the package floor is macOS 12, so the
    // trait expression must be type-checked under a macOS 13 context. On older
    // hosts the test is skipped; Linux and macOS 13+ run it normally.
    @available(macOS 13.0, *)
    @Test(.timeLimit(.minutes(1)))
    func sharedExpandedAliasDagIsBounded() throws {
        let (_, symbols, types, interner) = makeSemaModule()
        let name = interner.intern("Pair")
        let pair = symbols.define(kind: .class, name: name, fqName: [name],
                                  declSite: nil, visibility: .public, flags: [])
        types.setNominalTypeParameterVariances([.invariant, .invariant], for: pair)
        var type = types.intType
        for _ in 0..<28 {
            type = types.make(.classType(ClassType(classSymbol: pair,
                                                 args: [.invariant(type), .invariant(type)],
                                                 nullability: .nonNull)))
        }
        let diagnostics = DiagnosticEngine()
        TypeProjectionValidator(symbols: symbols, types: types, interner: interner,
                                diagnostics: diagnostics, range: nil).validate(type: type)
        #expect(!diagnostics.hasError)
    }

    @Test(arguments: [
        ("Carrier<Source<in Int>>", true),
        ("Carrier<Source<out Int>>", false),
        ("Projected<in Int>", true),
    ])
    func validatesSupertypesBeforeAliasProjectionMerging(supertype: String, rejects: Bool) throws {
        let diagnostics = try check("""
        interface Carrier<T>
        interface Source<out T>
        typealias Projected<T> = Carrier<out T>
        interface Subject : \(supertype)
        """)
        #expect(diagnostics.contains { $0.severity == .error } == rejects, "\(diagnostics)")
        if rejects {
            #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-PROJECTION-CONFLICT" }, "\(diagnostics)")
        }
    }

    @Test
    func importAliasCanShadowBuiltinName() throws {
        let context = try semaContext(
            from: [
            "package custom\nclass Source<out T>",
            "package client\nimport custom.Source as Double\nfun use(value: Double<in Int>) {}",
        ],
            expecting: [.anySeverity("KSWIFTK-SEMA-PROJECTION-CONFLICT", atLeast: true)],
            includeStdlib: false
        )
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-PROJECTION-CONFLICT" },
                "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: ["unrelated", "client"])
    func invisibleClassifierDoesNotReplaceBuiltin(package: String) throws {
        let visibility = package == "client" ? "private " : ""
        try withTemporaryFiles(contents: [
            "package \(package)\n\(visibility)class Double<T>",
            "package client\nfun use(value: Double) {}",
        ]) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let function = try #require(context.symbol("client.use"))
            #expect(sema.symbols.functionSignature(for: function)?.parameterTypes == [sema.types.doubleType])
        }
    }

    @Test(arguments: ["explicit", "wildcard", "root"])
    func builtinRetainsItsImportPriority(kind: String) throws {
        var sources: [String] = []
        let imports: String
        switch kind {
        case "explicit":
            sources.append("package client\nclass Double<T>")
            imports = "import kotlin.Double"
        case "wildcard":
            sources.append("package custom\nclass Double<T>")
            imports = "import custom.*"
        default:
            sources.append("class Double<T>")
            imports = ""
        }
        sources.append("package client\n\(imports)\nfun use(value: Double) {}")
        try withTemporaryFiles(contents: sources) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let function = try #require(context.symbol("client.use"))
            #expect(sema.symbols.functionSignature(for: function)?.parameterTypes == [sema.types.doubleType])
        }
    }

    private func check(_ source: String) throws -> [Diagnostic] {
        var diagnostics: [Diagnostic] = []
        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(context)
            diagnostics = context.diagnostics.diagnostics
        }
        return diagnostics
    }
}

extension UseSiteProjectionConflictTests {
    @Test
    func aliasSubstitutionsPreserveDiagnosticCountAndOrder() throws {
        let source = """
        class Source<out T>
        class Box<T>
        typealias Leaf<T> = Box<out T>
        typealias Middle<T> = Leaf<in T>
        typealias Outer<T> = Middle<out T>

        fun conflict(value: Outer<in Source<in Int>>) {}
        fun star(value: Outer<*>) {}
        """
        let code = "KSWIFTK-SEMA-PROJECTION-CONFLICT"
        let aliasConflict = "Conflicting projections in typealias expansion."
        let declarationConflict = "Projection conflicts with the declaration-site variance of 'Source'."
        let context = try semaContext(
            from: source,
            expecting: [
                .error(code, containing: aliasConflict, count: 2),
                .error(code, containing: declarationConflict),
            ],
            includeStdlib: false
        )
        let errors = context.errorDiagnostics
        #expect(errors.map(\.message) == [aliasConflict, declarationConflict, aliasConflict])
        #expect(errors.compactMap(\.primaryRange).map { [$0.start.offset, $0.end.offset] }
            == [[64, 96], [133, 181], [133, 181]])
    }

}

extension UseSiteProjectionConflictTests {
    @Test
    func validationKeysPreserveSubstitutionOrderAndProjectionIdentity() {
        let first = SymbolID(rawValue: 2)
        let second = SymbolID(rawValue: 7)
        let type = TypeID(rawValue: 3)
        var forward: [SymbolID: TypeArg] = [:]
        forward[first] = .out(type)
        forward[second] = .star
        var reverse: [SymbolID: TypeArg] = [:]
        reverse[second] = .star
        reverse[first] = .out(type)
        let key = TypeArgumentValidationKey.substitutionKey(forward)
        #expect(key == TypeArgumentValidationKey.substitutionKey(reverse))
        #expect(key.map(\.symbol) == [first, second])
        #expect(key.map(\.argument) == [.out(type), .star])

        reverse[first] = .in(type)
        let changed = TypeArgumentValidationKey.substitutionKey(reverse)
        let uses: Set<TypeArgumentValidationKey.TypeUse> = [
            .init(type: type, substitutions: key),
            .init(type: type, substitutions: changed),
        ]
        #expect(uses.count == 2)
        let alias = TypeArgumentValidationKey.AliasUse(symbol: first, arguments: [.star], substitutions: key)
        let sameAlias = TypeArgumentValidationKey.AliasUse(
            symbol: first, arguments: [.star], substitutions: TypeArgumentValidationKey.substitutionKey(forward)
        )
        let otherAlias = TypeArgumentValidationKey.AliasUse(symbol: first, arguments: [.invariant(type)], substitutions: key)
        #expect(Set([alias, sameAlias, otherAlias]).count == 2)
    }
}
