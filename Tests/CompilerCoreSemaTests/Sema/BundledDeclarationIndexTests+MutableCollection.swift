@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension BundledDeclarationIndexTests {
    @Test(arguments: [false, true])
    func mutableCollectionMutationSlotsSurviveProjectedExtensions(bundled: Bool) throws {
        let extensionCalls = """
        fun extend(xs: MutableCollection<String>, input: Iterable<String>, values: Array<String>, stream: Sequence<String>) {
            xs.addAll(elements = input)
            xs.addAll(elements = values)
            xs.addAll(elements = stream)
            xs.removeAll(predicate = { true })
            xs.retainAll(predicate = { true })
        }
        """
        let context = makeContextFromSource("""
        fun mutate(xs: MutableCollection<String>, more: Collection<String>, value: String) {
            xs.addAll(elements = more)
            xs.remove(element = value)
            xs.removeAll(elements = more)
            xs.retainAll(elements = more)
        }
        \(bundled ? extensionCalls : "")
        """)
        if bundled {
            var declarations = [
                "package kotlin.collections",
                "import kotlin.sequences.Sequence",
                "fun <Item> MutableCollection<out Item>.remove(element: Item): Boolean = true",
            ]
            for name in ["addAll", "removeAll", "retainAll"] {
                for carrier in ["Iterable<Item>", "Array<out Item>", "Sequence<Item>"] {
                    declarations.append("fun <Item> MutableCollection<in Item>.\(name)(elements: \(carrier)): Boolean = true")
                }
                if name != "addAll" {
                    declarations.append("fun <Item> MutableCollection<out Item>.\(name)(elements: Collection<Item>): Boolean = true")
                    declarations.append("fun <Item> MutableCollection<Item>.\(name)(predicate: (Item) -> Boolean): Boolean = true")
                }
            }
            _ = context.sourceManager.addFile(
                path: "Mutations.kt", contents: Data(declarations.joined(separator: "\n").utf8), origin: .bundledStdlib
            )
        }
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(context.diagnosticsWithCode("KSWIFTK-SEMA-0102").isEmpty)
        let sema = try #require(context.sema)
        let owner = try #require(context.symbol("kotlin.collections.MutableCollection"))
        let layout = try #require(sema.symbols.nominalLayout(for: owner))
        for (name, slot) in [("addAll", 1), ("remove", 3), ("removeAll", 4), ("retainAll", 5)] {
            let member = try #require(context.symbol("kotlin.collections.MutableCollection." + name))
            #expect(sema.symbols.isSyntheticStubSymbol(member))
            #expect(layout.vtableSlots[member] == slot)
            let calls = sema.bindings.callBindings.values.filter { $0.chosenCallee == member }
            #expect(calls.map(\.parameterMapping) == [[0: 0]], "\(name)")
        }
        if bundled {
            for (name, count) in [("addAll", 3), ("removeAll", 1), ("retainAll", 1)] {
                let path = ["kotlin", "collections", name].map(context.interner.intern)
                let extensions = Set(sema.symbols.lookupAll(fqName: path))
                let calls = sema.bindings.callBindings.values.filter { extensions.contains($0.chosenCallee) }
                #expect(Set(calls.map(\.chosenCallee)).count == count, "\(name)")
                #expect(calls.allSatisfy { $0.parameterMapping == [0: 0] })
            }
        }
    }

    @Test(arguments: [
        "fun <T> MutableCollection<in T>.addAll(items: Iterable<T>): Boolean = true",
        "fun <T> MutableCollection<in T>.addAll(elements: Iterable<T>): Int = 1",
        "fun <T> MutableCollection<in T>.addAll(elements: Iterable<String>): Boolean = true",
        "fun <T, U> MutableCollection<in T>.addAll(elements: Iterable<U>): Boolean = true",
        "fun <T : Any> MutableCollection<in T>.addAll(elements: Iterable<T>): Boolean = true",
        "fun <T> MutableCollection<out T>.addAll(elements: Iterable<T>): Boolean = true",
        "fun <T> MutableCollection<in T>?.addAll(elements: Iterable<T>): Boolean = true",
        "fun <T> MutableCollection<in T>.addAll(elements: Array<T>): Boolean = true",
        "fun <T> MutableCollection<in T>.addAll(elements: String): Boolean = true",
        "fun <T> MutableCollection<in T>.addAll(vararg elements: Iterable<T>): Boolean = true",
        "suspend fun <T> MutableCollection<in T>.addAll(elements: Iterable<T>): Boolean = true",
        "fun <T> MutableCollection<in T>.addAll(elements: List<T>): Boolean = true",
        "fun <T> MutableCollection<out T>.remove(element: T?): Boolean = true",
        "fun <T> MutableCollection<T>.removeAll(predicate: (T) -> Int): Boolean = true",
        "fun <T> MutableCollection<out T>.retainAll(elements: Collection<T>?): Boolean = true",
        "fun <T> MutableCollection<in T>.retainAll(elements: Iterable<T>? = null): Boolean = true",
    ])
    func mutableCollectionIncompatibleExtensionStillWarns(declaration: String) throws {
        let context = makeContextFromSource("fun anchor() {}")
        let bundle = "package kotlin.collections\n" + declaration
        _ = context.sourceManager.addFile(path: "Mismatch.kt", contents: Data(bundle.utf8), origin: .bundledStdlib)
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let warnings = context.diagnosticsWithCode("KSWIFTK-SEMA-0102")
        try #require(warnings.count == 1, "\(warnings)")
        #expect(warnings.first?.message.contains("'kotlin.collections.MutableCollection' (arity 1)") == true)
    }

    @Test(arguments: [
        "source", "imported", "project", "unlinked", "user", "projection",
        "wrong-arity", "wrong-link", "nominal", "incompatible-sibling",
    ])
    func mutableCollectionOverlapNeedsTrustedCompleteEvidence(shape: String) throws {
        let context = makeContextFromSource("fun anchor() {}")
        let extra = shape == "wrong-arity" ? ", index: Int" : ""
        var source = """
        package kotlin.collections
        fun <U> MutableCollection<in U>.addAll(elements: Iterable<U>\(extra)): Boolean = true
        """
        if shape == "incompatible-sibling" {
            source += "\nfun <U> MutableCollection<in U>.addAll(elements: Int): Boolean = true"
        }
        let imported = ["project", "imported", "unlinked"].contains(shape)
        let origin: SourceOrigin = switch shape {
        case "projection": .residualStdlib
        case "user": .user
        default: imported ? .user : .bundledStdlib
        }
        let file = context.sourceManager.addFile(
            path: "Extensions.kt", contents: Data(source.utf8), origin: origin,
            jvmProvenance: shape == "projection" ? .importedProjection : nil
        )
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let symbols = sema.symbols
        let owner = try #require(context.symbol("kotlin.collections.MutableCollection"))
        let member = try #require(context.symbol("kotlin.collections.MutableCollection.addAll"))
        let memberInfo = try #require(symbols.symbol(member))
        let memberSignature = try #require(symbols.functionSignature(for: member))
        if shape == "nominal" {
            let site = SourceLocation(file: file, offset: 0)
            let duplicate = symbols.define(
                kind: .function, name: memberInfo.name, fqName: memberInfo.fqName,
                declSite: SourceRange(start: site, end: site), visibility: .public
            )
            symbols.setParentSymbol(owner, for: duplicate)
            symbols.setFunctionSignature(memberSignature, for: duplicate)
        }
        if shape == "wrong-link" {
            symbols.setExternalLinkName("unrelated_member", for: member)
        }
        if imported {
            let original = try #require(context.symbol("kotlin.collections.addAll"))
            let info = try #require(symbols.symbol(original))
            let signature = try #require(symbols.functionSignature(for: original))
            let copy = symbols.define(
                kind: .function, name: info.name, fqName: info.fqName, declSite: nil,
                visibility: .public, flags: [.synthetic, .importedLibrary]
            )
            symbols.setFunctionSignature(signature, for: copy)
            if shape != "unlinked" { symbols.setExternalLinkName("compiled_extension", for: copy) }
            if shape != "project" { symbols.markImportedStdlibSymbol(copy) }
        }
        let key = BundledMemberKey(ownerFQName: Array(memberInfo.fqName.dropLast()), name: memberInfo.name, arity: 1)
        let diagnostics = DiagnosticEngine()
        BundledDeclarationIndex(keys: [key]).warnSyntheticOverlaps(
            symbols: symbols, types: sema.types, diagnostics: diagnostics,
            interner: context.interner, sourceManager: context.sourceManager
        )
        let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0102" }
        #expect(warnings.count == (shape == "source" || shape == "imported" ? 0 : 1), "\(warnings)")
    }
}
