#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension CompilerPluginLombokTests {
    @Test
    func lombokSignatureSelectionPreservesOwnersAritiesAndCandidateOrder() {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let unit = TypeSystem().unitType

        func define(_ name: String, _ kind: SymbolKind, owner: SymbolID? = nil, arity: Int? = nil) -> SymbolID {
            let name = interner.intern(name)
            let id = symbols.define(kind: kind, name: name, fqName: [name], declSite: nil, visibility: .public)
            if let owner { symbols.setParentSymbol(owner, for: id) }
            if let arity {
                symbols.setFunctionSignature(
                    FunctionSignature(parameterTypes: Array(repeating: unit, count: arity), returnType: unit),
                    for: id
                )
            }
            return id
        }

        let superclass = define("Class", .class)
        let enumClass = define("Enum", .enumClass)
        let interface = define("Interface", .interface)
        #expect(LeanParser.lombokSuperclass(in: [.invalid, interface, enumClass, superclass], symbols: symbols) == enumClass)
        #expect(LeanParser.lombokSuperclass(in: [interface, superclass, enumClass], symbols: symbols) == superclass)
        #expect(LeanParser.lombokSuperclass(in: [interface], symbols: symbols) == nil)

        let otherOwner = define("Other", .constructor, owner: enumClass, arity: 0)
        let wrongKind = define("Function", .function, owner: superclass, arity: 0)
        let wrongArity = define("Overload", .constructor, owner: superclass, arity: 1)
        let missingOwner = define("MissingOwner", .constructor, arity: 0)
        let missingSignature = define("MissingSignature", .constructor, owner: superclass)
        let first = define("First", .constructor, owner: superclass, arity: 0)
        let last = define("Last", .constructor, owner: superclass, arity: 0)
        let nonmatches = [otherOwner, wrongKind, wrongArity, missingOwner, missingSignature]

        #expect(LeanParser.lombokMatchingCallable(
            in: nonmatches, kind: .constructor, owner: superclass, arity: 0, symbols: symbols
        ) == nil)
        #expect(LeanParser.lombokMatchingCallable(
            in: nonmatches + [first, last], kind: .constructor, owner: superclass, arity: 0, symbols: symbols
        ) == first)
        #expect(LeanParser.lombokMatchingCallable(
            in: [first, wrongKind], kind: .function, owner: superclass, arity: 0, symbols: symbols
        ) == wrongKind)
    }

    @Test
    func lombokSignatureSelectionSuppressesDuplicatesAndBindsGeneratedConstructor() throws {
        let stubs = """
        package lombok
        annotation class AllArgsConstructor
        annotation class Getter
        """
        let source = """
        import lombok.AllArgsConstructor
        import lombok.Getter

        @AllArgsConstructor
        class Existing {
            val value: Int = 0
            constructor(text: String) {}
        }

        @Getter
        class Accessors {
            val supplied: Int = 0
            val overloaded: Int = 0
            fun getSupplied(): Int = 1
            fun getOverloaded(index: Int): Int = index
        }

        interface Marker
        open class Parent(val value: Int) {
            constructor() : this(0)
        }

        @AllArgsConstructor
        class Child : Marker, Parent(1) {
            val childValue: Int = 0
        }

        fun use(): Int = Accessors().getOverloaded()
        """
        let ctx = try semaContext(from: [stubs, source], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols

        func lookup(_ name: String) throws -> SymbolID {
            try #require(symbols.lookup(fqName: [ctx.interner.intern(name)]))
        }

        let existing = try lookup("Existing")
        let existingInfo = try #require(sema.lombokClasses[existing])
        #expect(existingInfo.constructorSymbols.isEmpty)

        let accessors = try lookup("Accessors")
        let accessorInfo = try #require(sema.lombokClasses[accessors])
        let generatedNames = accessorInfo.methodSymbols.compactMap { symbols.symbol($0) }.map {
            ctx.interner.resolve($0.name)
        }
        #expect(generatedNames == ["getOverloaded"])

        let child = try lookup("Child")
        let parent = try lookup("Parent")
        let childInfo = try #require(sema.lombokClasses[child])
        #expect(childInfo.constructorSymbols.count == 1)
        let generated = try #require(childInfo.constructorSymbols.first)
        #expect(symbols.parentSymbol(for: generated) == child)
        #expect(symbols.functionSignature(for: generated)?.parameterTypes.count == 1)
        let delegation = try #require(sema.bindings.constructorDelegationCallBinding(for: generated))
        #expect(symbols.parentSymbol(for: delegation.chosenCallee) == parent)
        #expect(symbols.functionSignature(for: delegation.chosenCallee)?.parameterTypes.isEmpty == true)
    }
}
#endif
