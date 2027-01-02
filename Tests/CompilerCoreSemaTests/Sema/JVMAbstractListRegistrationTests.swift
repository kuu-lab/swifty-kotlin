@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct JVMAbstractListRegistrationTests {
    private func runHeaders(_ ctx: CompilationContext) throws {
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        try SemaPhase().run(ctx)
    }

    @Test(arguments: [false, true], ["ordinary", "extension", "both"])
    func importedAbstractListPreservesBinderMembersAndParents(hasCompleteEdges: Bool, memberShape: String) throws {
        let phase = DataFlowSemaPhase()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlin", "collections"], symbols: symbols, interner: interner)
        let collectionName = interner.intern("AbstractCollection")
        let collection = phase.ensureSyntheticAbstractCollectionClass(
            name: collectionName, fqName: pkg + [collectionName], symbols: symbols
        )
        let list = phase.ensureInterfaceSymbol(named: "List", in: pkg, symbols: symbols, interner: interner)
        let other = phase.ensureInterfaceSymbol(named: "OtherParent", in: pkg, symbols: symbols, interner: interner)
        let name = interner.intern("AbstractList")
        let path = pkg + [name]
        let owner = symbols.define(
            kind: .class, name: name, fqName: path, declSite: nil,
            visibility: .public, flags: [.importedLibrary, .abstractType]
        )
        let binderName = interner.intern("Element")
        let binder = symbols.define(
            kind: .typeParameter, name: binderName, fqName: path + [binderName],
            declSite: nil, visibility: .private, flags: [.importedLibrary]
        )
        types.setNominalTypeParameterSymbols([binder], for: owner)
        types.setNominalTypeParameterVariances([.out], for: owner)
        let element = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
        let declaredType = types.make(.classType(ClassType(
            classSymbol: owner, args: [.invariant(element)], nullability: .nonNull
        )))
        symbols.setPropertyType(declaredType, for: owner)
        let parents = [collection, list, other]
        symbols.setDirectSupertypes(parents, for: owner)
        types.setNominalDirectSupertypes(hasCompleteEdges ? parents : [collection, other], for: owner)
        for parent in [collection, list] {
            symbols.setSupertypeTypeArgs([.invariant(element)], for: owner, supertype: parent)
            if hasCompleteEdges || parent == collection {
                types.setNominalSupertypeTypeArgs([.invariant(element)], for: owner, supertype: parent)
            }
        }
        let memberName = interner.intern("indexOf")
        let memberPath = path + [memberName]
        func importedMember(isExtension: Bool) -> (SymbolID, FunctionSignature) {
            let member = symbols.define(
                kind: .function, name: memberName, fqName: memberPath,
                declSite: nil, visibility: .public,
                flags: isExtension ? [.importedLibrary, .memberExtension] : [.importedLibrary]
            )
            symbols.setParentSymbol(owner, for: member)
            let signature = FunctionSignature(
                receiverType: isExtension ? types.stringType : declaredType,
                parameterTypes: [element], returnType: types.intType,
                typeParameterSymbols: [binder], classTypeParameterCount: 1
            )
            symbols.setFunctionSignature(signature, for: member)
            return (member, signature)
        }
        let ordinary = memberShape != "extension" ? importedMember(isExtension: false) : nil
        let extensionMember = memberShape != "ordinary" ? importedMember(isExtension: true) : nil
        var previousOrdinary: SymbolID?
        for _ in 0 ..< 2 {
            #expect(phase.registerSyntheticAbstractListStub(
                symbols: symbols, types: types, interner: interner, kotlinCollectionsPkg: pkg,
                abstractCollectionSymbol: collection, listInterfaceSymbol: list
            ) == owner)
            #expect(types.nominalTypeParameterSymbols(for: owner) == [binder])
            #expect(symbols.lookupAll(fqName: path + [interner.intern("E")]).isEmpty)
            #expect(symbols.propertyType(for: owner) == declaredType)
            #expect(symbols.directSupertypes(for: owner) == parents)
            #expect(Set(types.directNominalSupertypes(for: owner)) == Set(parents))
            #expect(symbols.directSubtypes(of: other).contains(owner))
            for parent in [collection, list] {
                #expect(symbols.supertypeTypeArgs(for: owner, supertype: parent) == [.invariant(element)])
                #expect(types.nominalSupertypeTypeArgs(for: owner, supertype: parent) == [.invariant(element)])
            }
            let members = symbols.lookupAll(fqName: memberPath)
            #expect(members.count == (extensionMember == nil ? 1 : 2))
            for (member, signature) in [ordinary, extensionMember].compactMap({ $0 }) {
                #expect(members.contains(member))
                #expect(symbols.functionSignature(for: member) == signature)
            }
            let ordinaryMembers = members.filter {
                symbols.symbol($0)?.flags.contains(.memberExtension) == false
            }
            try #require(ordinaryMembers.count == 1)
            let ordinaryID = try #require(ordinaryMembers.first)
            if let (declared, _) = ordinary {
                #expect(ordinaryID == declared)
            } else {
                #expect(symbols.isSyntheticStubSymbol(ordinaryID))
                #expect(symbols.functionSignature(for: ordinaryID)?.receiverType == declaredType)
                #expect(symbols.functionSignature(for: ordinaryID)?.parameterTypes == [element])
                #expect(symbols.functionSignature(for: ordinaryID)?.typeParameterSymbols == [binder])
            }
            if let previousOrdinary { #expect(previousOrdinary == ordinaryID) }
            previousOrdinary = ordinaryID
            let fallback = try #require(symbols.lookup(fqName: path + [interner.intern("lastIndexOf")]))
            #expect(symbols.functionSignature(for: fallback)?.typeParameterSymbols == [binder])
            #expect(symbols.functionSignature(for: fallback)?.parameterTypes == [element])
        }
    }

    @Test(arguments: ["complete", "missing", "extensions", "overloads", "member-extensions", "hidden", "wrong-return"])
    func producerDefersOnlyExactAuthoredMembers(shape: String) throws {
        var index = "override fun indexOf(element: @UnsafeVariance E): Int = -1"
        var last = "override fun lastIndexOf(element: @UnsafeVariance E): Int = -1"
        var subList = "override fun subList(fromIndex: Int, toIndex: Int): List<E> = null!!"
        var iterator = "override fun listIterator(index: Int): ListIterator<E> = null!!"
        var extensions = ""
        let required: Set<String>
        switch shape {
        case "missing":
            required = ["indexOf/1", "lastIndexOf/1", "subList/2", "listIterator/0", "listIterator/1"]
        case "extensions":
            last = ""
            iterator = ""
            extensions = """
            fun <E> AbstractList<E>.lastIndexOf(element: E): Int = 1
            fun <E> AbstractList<E>.listIterator(index: Int): ListIterator<E> = null!!
            """
            required = ["lastIndexOf/1", "listIterator/1"]
        case "overloads":
            index = "fun indexOf(element: Long): Int = -1"
            iterator = "fun listIterator(index: Long): ListIterator<E> = null!!"
            required = ["indexOf/1", "listIterator/1"]
        case "member-extensions":
            index = "fun Long.indexOf(element: @UnsafeVariance E): Int = -1"
            subList = "fun Double.subList(fromIndex: Int, toIndex: Int): List<E> = null!!"
            required = ["indexOf/1", "subList/2"]
        case "hidden":
            index = "private fun indexOf(element: @UnsafeVariance E): Int = -1"
            subList = "internal fun subList(fromIndex: Int, toIndex: Int): List<E> = null!!"
            required = ["indexOf/1", "subList/2"]
        case "wrong-return":
            index = "override fun indexOf(element: @UnsafeVariance E): Long = -1"
            subList = "override fun subList(fromIndex: Int, toIndex: Int): List<Int> = null!!"
            required = ["indexOf/1", "subList/2"]
        default:
            required = []
        }
        let members = shape == "missing" ? "" : """
            \(index)
            \(last)
            \(subList)
            override fun listIterator(): ListIterator<E> = null!!
            \(iterator)
        """
        let ctx = makeCompilationContext(inputs: [], emit: .jvmJar, includeStdlib: false, stdlibOnly: true)
        let file = ctx.sourceManager.addFile(path: "AbstractList.kt", contents: Data("""
        package kotlin.collections
        public abstract class AbstractList<out E> protected constructor() : AbstractCollection<E>(), List<E> {
        \(members)
        }
        """.utf8), origin: .user)
        _ = ctx.sourceManager.addFile(path: "List.kt", contents: Data("""
        package kotlin.collections
        interface ListIterator<out E>
        interface List<out E> : Collection<E> {
            fun indexOf(element: @UnsafeVariance E): Int
            fun lastIndexOf(element: @UnsafeVariance E): Int
            fun subList(fromIndex: Int, toIndex: Int): List<E>
            fun listIterator(): ListIterator<E>
            fun listIterator(index: Int): ListIterator<E>
        }
        \(extensions)
        """.utf8), origin: .user)
        try runHeaders(ctx)
        let expectedErrors: [String] = switch shape {
        case "wrong-return": Array(repeating: "KSWIFTK-SEMA-OVERRIDE-RETURN", count: 2)
        case "hidden": Array(repeating: "KSWIFTK-SEMA-OVERRIDE", count: 2)
        default: []
        }
        #expect(ctx.errorDiagnostics.map(\.code) == expectedErrors)
        let warnings = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0102")
        #expect(warnings.count == (shape == "missing" ? 0 : required.count))
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let package = ["kotlin", "collections"].map(ctx.interner.intern)
        let path = package + [ctx.interner.intern("AbstractList")]
        let owner = try #require(symbols.lookupNominal(fqName: path))
        #expect(symbols.sourceFileID(for: owner) == file)
        let bases = symbols.directSupertypes(for: owner).compactMap { symbols.symbol($0)?.name }
        #expect(Set(bases) == Set(["AbstractCollection", "List"].map(ctx.interner.intern)))
        let constructors = symbols.lookupAll(fqName: path + [ctx.interner.intern("<init>")])
        #expect(constructors.contains { symbols.isSyntheticStubSymbol($0) })
        #expect(constructors.contains { symbols.symbol($0)?.declSite?.start.file == file })
        let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
        let element = sema.types.make(.typeParam(TypeParamType(symbol: parameter)))
        let int = sema.types.intType
        for (name, arguments) in [("indexOf", [element]), ("lastIndexOf", [element]), ("subList", [int, int]),
                                  ("listIterator", []), ("listIterator", [int])] {
            let matching = symbols.lookupAll(fqName: path + [ctx.interner.intern(name)]).filter {
                symbols.parentSymbol(for: $0) == owner && symbols.functionSignature(for: $0)?.parameterTypes == arguments
            }
            let stubs = matching.filter(symbols.isSyntheticStubSymbol)
            #expect(stubs.count == (required.contains("\(name)/\(arguments.count)") ? 1 : 0))
            if stubs.isEmpty {
                #expect(matching.count == 1)
                #expect(matching.allSatisfy { symbols.sourceFileID(for: $0) == file })
            }
        }
    }

    @Test(arguments: ["native", "wasm", "jvm"])
    func bareConsumersKeepAbstractListHierarchyAndMembers(backend: String) throws {
        let ctx = makeCompilationContext(
            inputs: [], emit: backend == "jvm" ? .jvmJar : .kirDump,
            target: backend == "wasm" ? .wasmWASI : .hostDefault()
        )
        _ = ctx.sourceManager.addFile(path: "Client.kt", contents: Data("""
        fun selected(value: kotlin.collections.AbstractList<Int>): Int = value.indexOf(0)
        """.utf8))
        try runHeaders(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)
        let symbols = try #require(ctx.sema?.symbols)
        let path = ["kotlin", "collections", "AbstractList"].map(ctx.interner.intern)
        let owner = try #require(symbols.lookupNominal(fqName: path))
        #expect(symbols.isSyntheticStubSymbol(owner))
        for name in ["indexOf", "lastIndexOf", "subList", "<init>"] {
            let rows = symbols.lookupAll(fqName: path + [ctx.interner.intern(name)])
            #expect(rows.contains { symbols.isSyntheticStubSymbol($0) && symbols.parentSymbol(for: $0) == owner })
        }
    }
}
