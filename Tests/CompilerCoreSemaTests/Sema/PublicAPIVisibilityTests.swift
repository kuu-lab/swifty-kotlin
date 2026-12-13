@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct PublicAPIVisibilityTests {
    @Test
    func appliesProtectedPolicyAlongOwnerChain() throws {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let checker = VisibilityChecker(symbols: symbols, interner: interner)
        let host = define("Host", kind: .class, visibility: .public, in: symbols, interner: interner)
        let owner = define("Owner", kind: .class, visibility: .protected, in: symbols, interner: interner)
        let member = define("member", kind: .function, visibility: .public, in: symbols, interner: interner)
        let constructor = define(
            "constructor", kind: .constructor, visibility: .public, flags: [.constructorVisibilityInherited],
            in: symbols, interner: interner
        )
        symbols.setParentSymbol(host, for: owner)
        symbols.setParentSymbol(owner, for: member)
        symbols.setParentSymbol(owner, for: constructor)

        let memberSymbol = try #require(symbols.symbol(member))
        let constructorSymbol = try #require(symbols.symbol(constructor))
        #expect(checker.isPublicAPI(memberSymbol, allowProtected: false))
        #expect(!checker.isPublicAPI(constructorSymbol, allowProtected: false))
        #expect(checker.isPublicAPI(constructorSymbol))

        symbols.setJVMPackageAccess([], for: host)
        #expect(!checker.isPublicAPI(memberSymbol))
        #expect(!checker.isPublicAPI(constructorSymbol))

        symbols.setParentSymbol(.invalid, for: constructor)
        #expect(checker.isPublicAPI(constructorSymbol, allowProtected: false))
    }

    @Test
    func readsDeferredCallablesAndOnlyRequiredAnnotations() throws {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let checker = VisibilityChecker(symbols: symbols, interner: interner)
        let function = define("function", kind: .function, visibility: .public, in: symbols, interner: interner)
        let constructor = define(
            "constructor", kind: .constructor, visibility: .public, flags: [.constructorVisibilityInherited],
            in: symbols, interner: interner
        )
        let published = define("published", kind: .class, visibility: .internal, in: symbols, interner: interner)
        let hidden = define("hidden", kind: .property, visibility: .internal, in: symbols, interner: interner)
        symbols.setParentSymbol(published, for: function)
        symbols.setParentSymbol(published, for: constructor)
        symbols.setParentSymbol(published, for: hidden)

        var signatureReads: [SymbolID] = []
        symbols.deferFunctionSignatures([function, constructor, hidden]) { id in
            signatureReads.append(id)
            if id == constructor {
                symbols.setJVMPackageAccess([], for: id)
            }
        }
        var metadataReads: [SymbolID] = []
        symbols.setLazyImportedMetadataLoader { id in
            metadataReads.append(id)
            if id == published {
                symbols.setAnnotations([MetadataAnnotationRecord(annotationFQName: "kotlin.PublishedApi")], for: id)
            } else if id == hidden {
                symbols.setAnnotations([MetadataAnnotationRecord(annotationFQName: "other.PublishedApi")], for: id)
            }
        }

        let constructorSymbol = try #require(symbols.symbol(constructor))
        #expect(!checker.isPublicAPI(constructorSymbol))
        #expect(metadataReads.isEmpty)

        let hiddenSymbol = try #require(symbols.symbol(hidden))
        #expect(!checker.isPublicAPI(hiddenSymbol))
        #expect(metadataReads == [hidden])

        let functionSymbol = try #require(symbols.symbol(function))
        #expect(checker.isPublicAPI(functionSymbol, allowProtected: false))
        #expect(metadataReads == [hidden, function, published])
        #expect(signatureReads == [constructor, function])
    }

    @Test
    func diagnosesNonPublicCallsFromPublicInlineFunctions() throws {
        _ = try semaContext(
            from: """
            private fun hidden(): Int = 1
            inline fun exposed(): Int = hidden()
            internal inline fun moduleOnly(): Int = hidden()
            """,
            expecting: [.error("KSWIFTK-SEMA-0045", containing: "'hidden'")],
            includeStdlib: false
        )
    }

    private func define(
        _ name: String, kind: SymbolKind, visibility: Visibility, flags: SymbolFlags = [],
        in symbols: SymbolTable, interner: StringInterner
    ) -> SymbolID {
        let name = interner.intern(name)
        return symbols.define(
            kind: kind, name: name, fqName: [name], declSite: nil, visibility: visibility, flags: flags
        )
    }
}
