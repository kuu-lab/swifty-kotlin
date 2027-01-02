@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport
import RuntimeABI

@Suite
struct CollectionMarkerDeclarationTests {
    @Test(arguments: [0, 1, 2, 3])
    func importedMutableIterableKeepsItsDeclaredBinderAndParent(edgeMode: Int) throws {
        let phase = DataFlowSemaPhase()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlin", "collections"], symbols: symbols, interner: interner)
        let iterable = phase.registerSyntheticIterableStub(
            symbols: symbols, types: types, interner: interner, kotlinCollectionsPkg: pkg
        )
        let path = pkg + [interner.intern("MutableIterable")]
        let owner = symbols.define(
            kind: .interface, name: interner.intern("MutableIterable"), fqName: path,
            declSite: nil, visibility: .public, flags: [.importedLibrary]
        )
        let binderName = interner.intern("Element")
        let binder = symbols.define(
            kind: .typeParameter, name: binderName, fqName: path + [binderName],
            declSite: nil, visibility: .private, flags: [.importedLibrary]
        )
        symbols.setParentSymbol(owner, for: binder)
        types.setNominalTypeParameterSymbols([binder], for: owner)
        types.setNominalTypeParameterVariances([.out], for: owner)
        let element = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
        let other = phase.ensureInterfaceSymbol(named: "OtherParent", in: pkg, symbols: symbols, interner: interner)
        let otherParameter = phase.ensureSyntheticTypeParameterSymbol(
            named: "E", in: pkg + [interner.intern("OtherParent")], symbols: symbols, interner: interner
        )
        types.setNominalTypeParameterSymbols([otherParameter], for: other)
        types.setNominalTypeParameterVariances([.invariant], for: other)
        let otherArgs: [TypeArg] = [.invariant(element)]
        let parentArgs: [TypeArg] = edgeMode == 0 ? [.invariant(element)] : [.out(element)]
        let symbolHasEdge = edgeMode == 1 || edgeMode == 3
        let typeHasEdge = edgeMode == 2 || edgeMode == 3
        symbols.setDirectSupertypes(symbolHasEdge ? [other, iterable] : [other], for: owner)
        types.setNominalDirectSupertypes(typeHasEdge ? [other, iterable] : [other], for: owner)
        symbols.setSupertypeTypeArgs(otherArgs, for: owner, supertype: other)
        types.setNominalSupertypeTypeArgs(otherArgs, for: owner, supertype: other)
        if symbolHasEdge {
            symbols.setSupertypeTypeArgs(parentArgs, for: owner, supertype: iterable)
        }
        if typeHasEdge {
            types.setNominalSupertypeTypeArgs(parentArgs, for: owner, supertype: iterable)
        }
        let memberPath = path + [interner.intern("iterator")]
        for _ in 0 ..< 2 {
            #expect(phase.registerSyntheticMutableIterableStub(
                symbols: symbols, types: types, interner: interner, kotlinCollectionsPkg: pkg,
                iterableInterfaceSymbol: iterable
            ) == owner)
            #expect(types.nominalTypeParameterSymbols(for: owner) == [binder])
            #expect(types.nominalTypeParameterVariances(for: owner) == [.out])
            #expect(symbols.lookupAll(fqName: path + [interner.intern("T")]).isEmpty)
            #expect(symbols.directSupertypes(for: owner) == [other, iterable])
            #expect(Set(types.directNominalSupertypes(for: owner)) == Set([other, iterable]))
            #expect(symbols.directSubtypes(of: other).contains(owner))
            #expect(symbols.supertypeTypeArgs(for: owner, supertype: other) == otherArgs)
            #expect(types.nominalSupertypeTypeArgs(for: owner, supertype: other) == otherArgs)
            #expect(symbols.supertypeTypeArgs(for: owner, supertype: iterable) == parentArgs)
            #expect(types.nominalSupertypeTypeArgs(for: owner, supertype: iterable) == parentArgs)
            let members = symbols.lookupAll(fqName: memberPath)
            try #require(members.count == 1)
            let member = try #require(members.first)
            let signature = try #require(symbols.functionSignature(for: member))
            #expect(symbols.parentSymbol(for: member) == owner)
            #expect(signature.typeParameterSymbols == [binder])
            #expect(signature.classTypeParameterCount == 1)
            let iterator = try #require(symbols.lookupNominal(fqName: pkg + [interner.intern("MutableIterator")]))
            #expect(signature.returnType == types.make(.classType(ClassType(
                classSymbol: iterator, args: [.out(element)], nullability: .nonNull
            ))))
        }
    }

    @Test
    func syntheticIteratorMembersKeepSourceGatesAndCallableShapes() throws {
        let rows: [(owner: String, member: String, canThrow: Bool, isOperator: Bool)] = [
            ("Iterable", "iterator", true, true),
            ("Iterator", "hasNext", false, true),
            ("Iterator", "next", false, true),
            ("MutableIterator", "remove", false, false),
        ]
        for (bundled, hasSourceNominals) in [(false, false), (true, false), (true, true)] {
            let phase = DataFlowSemaPhase()
            let interner = StringInterner()
            let symbols = SymbolTable()
            let types = TypeSystem()
            types.symbolTable = symbols
            let packagePath = phase.ensurePackage(path: ["kotlin", "collections"], symbols: symbols, interner: interner)
            let mutableIterablePath = packagePath + [interner.intern("MutableIterable")]
            let mutableIterableKey = BundledMemberKey(ownerFQName: mutableIterablePath, name: interner.intern("iterator"), arity: 0)
            let keys = Set(rows.map {
                BundledMemberKey(ownerFQName: packagePath + [interner.intern($0.owner)],
                                 name: interner.intern($0.member), arity: 0)
            }).union([mutableIterableKey])
            let index = bundled
                ? BundledDeclarationIndex(keys: keys, nominalFQNames: hasSourceNominals ? Set(keys.map(\.ownerFQName)) : []) : .empty
            var previousIDs: [SymbolID] = []
            for _ in 0 ..< 2 {
                let iterable = phase.registerSyntheticIterableStub(
                    symbols: symbols, types: types, interner: interner, kotlinCollectionsPkg: packagePath, bundledIndex: index
                )
                let mutableIterable = phase.registerSyntheticMutableIterableStub(
                    symbols: symbols, types: types, interner: interner, kotlinCollectionsPkg: packagePath,
                    iterableInterfaceSymbol: iterable, bundledIndex: index
                )
                let mutableCandidates = symbols.lookupAll(fqName: mutableIterablePath + [mutableIterableKey.name])
                #expect(mutableCandidates.count == (hasSourceNominals ? 0 : 1))
                if !hasSourceNominals {
                    let member = try #require(mutableCandidates.first)
                    let signature = try #require(symbols.functionSignature(for: member))
                    #expect(symbols.parentSymbol(for: member) == mutableIterable)
                    #expect(symbols.symbol(member)?.flags.contains(.operatorFunction) == true)
                    #expect(signature.parameterTypes.isEmpty)
                    guard case let .classType(result) = types.kind(of: signature.returnType) else {
                        Issue.record("MutableIterable.iterator must return a MutableIterator")
                        continue
                    }
                    #expect(result.classSymbol == symbols.lookupNominal(fqName: packagePath + [interner.intern("MutableIterator")]))
                }
                var ids: [SymbolID] = []
                for row in rows {
                    let ownerPath = packagePath + [interner.intern(row.owner)]
                    let owner = try #require(symbols.lookupNominal(fqName: ownerPath))
                    let candidates = symbols.lookupAll(fqName: ownerPath + [interner.intern(row.member)])
                    if bundled && (row.member != "remove" || hasSourceNominals) {
                        #expect(candidates.isEmpty)
                        continue
                    }
                    try #require(candidates.count == 1)
                    let member = try #require(candidates.first)
                    let binder = try #require(types.nominalTypeParameterSymbols(for: owner).first)
                    let binderType = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
                    let ownerType = types.make(.classType(ClassType(
                        classSymbol: owner, args: [.out(binderType)], nullability: .nonNull
                    )))
                    let result: TypeID
                    switch row.member {
                    case "iterator":
                        let iterator = try #require(symbols.lookupNominal(fqName: packagePath + [interner.intern("Iterator")]))
                        result = types.make(.classType(ClassType(
                            classSymbol: iterator, args: [.out(binderType)], nullability: .nonNull
                        )))
                    case "hasNext": result = types.booleanType
                    case "next": result = binderType
                    default: result = types.unitType
                    }
                    let info = try #require(symbols.symbol(member))
                    let signature = try #require(symbols.functionSignature(for: member))
                    let expectedFlags: SymbolFlags = row.isOperator ? [.synthetic, .operatorFunction] : [.synthetic]
                    #expect(info.flags == expectedFlags)
                    #expect(info.visibility == .public)
                    #expect(symbols.parentSymbol(for: member) == owner)
                    #expect(signature.receiverType == ownerType)
                    #expect(signature.parameterTypes.isEmpty)
                    #expect(signature.returnType == result)
                    #expect(signature.canThrow == row.canThrow)
                    #expect(signature.typeParameterSymbols == [binder])
                    #expect(signature.classTypeParameterCount == 1)
                    let propertyType = types.make(.functionType(FunctionType(
                        params: [], returnType: result, isSuspend: false, nullability: .nonNull
                    )))
                    #expect(symbols.propertyType(for: member) == propertyType)
                    #expect((symbols.externalLinkName(for: member) != nil) == row.isOperator)
                    ids.append(member)
                }
                #expect(ids.map(\.rawValue) == ids.map(\.rawValue).sorted())
                if !previousIDs.isEmpty {
                    #expect(ids == previousIDs)
                }
                previousIDs = ids
            }
        }
    }

    @Test
    func declaredMutableIteratorMembersOwnOrdinaryCalls() throws {
        try withTemporaryFile(contents: """
        class Counter : MutableIterator<Int> {
            var value = 0
            override fun hasNext(): Boolean = value < 2
            override fun next(): Int { value++; return value }
            override fun remove() { value = 2 }
        }
        class Values : MutableIterable<Int> {
            override fun iterator(): MutableIterator<Int> = Counter()
        }
        fun consume(values: MutableIterable<Int>): Int {
            val iterator = values.iterator()
            val first = iterator.next()
            iterator.remove()
            return first
        }
        fun MutableIterable<Int>.implicit() { iterator().remove() }
        fun iterate(values: MutableIterable<Int>): Int {
            var result = 0
            for (value in values) result += value
            return result
        }
        """) { path in
            let ctx = makeCompilationContext(inputs: [path])
            let sources = try BundledStdlib.collectBundledStdlibSources()
            for name in ["MutableIterator", "MutableIterable"] {
                let source = try #require(sources.first { $0.path == "__bundled_kotlin/collections/\(name).kt" })
                _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
            }
            try runToLowering(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let types = sema.types
            let pkg = ["kotlin", "collections"].map(ctx.interner.intern)
            var sourceMembers: [String: SymbolID] = [:]
            for (name, memberName) in [("MutableIterator", "remove"), ("MutableIterable", "iterator")] {
                let path = pkg + [ctx.interner.intern(name)]
                let owner = try #require(sema.symbols.lookupNominal(fqName: path))
                let candidates = sema.symbols.lookupAll(fqName: path + [ctx.interner.intern(memberName)])
                try #require(candidates.count == 1)
                let member = try #require(candidates.first)
                sourceMembers[memberName] = member
                let info = try #require(sema.symbols.symbol(member))
                let signature = try #require(sema.symbols.functionSignature(for: member))
                #expect(sema.symbols.parentSymbol(for: member) == owner)
                #expect(!sema.symbols.isSyntheticStubSymbol(member))
                #expect(info.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == "__bundled_kotlin/collections/\(name).kt")
                #expect(signature.parameterTypes.isEmpty)
                #expect(sema.symbols.externalLinkName(for: member) == nil)
                if memberName == "remove" {
                    #expect(signature.returnType == types.unitType)
                } else {
                    #expect(info.flags.contains(.operatorFunction))
                    guard case let .classType(returned) = types.kind(of: signature.returnType) else {
                        Issue.record("MutableIterable.iterator must return a MutableIterator")
                        continue
                    }
                    let iterator = try #require(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("MutableIterator")]))
                    #expect(returned.classSymbol == iterator)
                }
            }
            let kir = try #require(ctx.kir)
            let functions = kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration else { return nil }
                return function
            }
            for functionName in ["consume", "implicit"] {
                let function = try #require(functions.first { ctx.interner.resolve($0.name) == functionName })
                let dispatched = Set(function.body.compactMap { instruction -> SymbolID? in
                    guard case let .virtualCall(symbol, _, _, _, _, _, _, _) = instruction else { return nil }
                    return symbol
                })
                for memberName in ["iterator", "remove"] {
                    let declared = try #require(sourceMembers[memberName])
                    #expect(dispatched.contains(declared), "\(functionName) dispatches the ordinary \(memberName) member")
                }
            }
        }
    }

    @Test
    func abstractCollectionFamilyRequiresTheFullNativeSourceClosure() {
        for (sourceCount, isJVMTarget) in [(0, false), (1, false), (3, false), (4, false), (4, true)] {
            let symbols = SymbolTable()
            let types = TypeSystem()
            let interner = StringInterner()
            let pkg = ["kotlin", "collections"].map(interner.intern)
            let names = ["AbstractCollection", "AbstractMutableCollection", "AbstractList", "AbstractMutableList"]
                .map { pkg + [interner.intern($0)] }
            let index = BundledDeclarationIndex(nominalFQNames: Set(names.prefix(sourceCount)))
            DataFlowSemaPhase().registerSyntheticCollectionStubs(
                symbols: symbols, types: types, interner: interner, bundledIndex: index, isJVMTarget: isJVMTarget
            )
            let usesSource = sourceCount == 4 && !isJVMTarget
            for name in names {
                #expect((symbols.lookupNominal(fqName: name) == nil) == usesSource)
            }
            for name in ["Collection", "MutableCollection", "List", "MutableList"] {
                #expect(symbols.lookupNominal(fqName: pkg + [interner.intern(name)]) != nil)
            }
        }
    }

    @Test
    func iterableClassificationKeepsExactNominalAndRangePoliciesDistinct() {
        let fixture = makeTypeCheckFixture()
        let types = fixture.types
        let classifier = ReceiverClassifier(sema: fixture.sema, interner: fixture.interner)
        func nominal(_ name: String, fqName: [String]) -> (SymbolID, TypeID) {
            let symbol = fixture.symbols.define(
                kind: .interface, name: fixture.interner.intern(name),
                fqName: fqName.map(fixture.interner.intern), declSite: nil, visibility: .public
            )
            return (symbol, types.make(.classType(ClassType(classSymbol: symbol))))
        }
        let iterable = nominal("Iterable", fqName: ["kotlin", "collections", "Iterable"])
        let shadow = nominal("Iterable", fqName: ["shadow", "Iterable"])
        let derived = nominal("Derived", fqName: ["shadow", "Derived"])
        let stdlibRange = nominal("IntRange", fqName: ["kotlin", "ranges", "IntRange"])
        let shadowRange = nominal("IntRange", fqName: ["shadow", "IntRange"])
        let unqualifiedRange = nominal("IntRange", fqName: [])
        for subtype in [derived, stdlibRange, shadowRange, unqualifiedRange] {
            types.setNominalDirectSupertypes([iterable.0], for: subtype.0)
        }

        let cases: [(TypeID, Bool, Bool, Bool)] = [
            (iterable.1, true, true, true),
            (shadow.1, false, false, false),
            (derived.1, false, true, true),
            (stdlibRange.1, false, true, false),
            (shadowRange.1, false, true, true),
            (unqualifiedRange.1, false, true, false),
            (types.intType, false, false, false),
        ]
        for (type, exact, nominal, iterableLike) in cases {
            #expect(classifier.isExactIterableType(type) == exact)
            #expect(classifier.isNominalIterableType(type) == nominal)
            #expect(classifier.isIterableLikeType(type) == iterableLike)
        }
    }

    @Test
    func randomAccessIsNotSynthesizedInBareMode() {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        DataFlowSemaPhase().registerSyntheticCollectionStubs(
            symbols: symbols, types: types, interner: interner, bundledIndex: .empty
        )
        #expect(symbols.lookupNominal(fqName: ["kotlin", "collections", "RandomAccess"].map(interner.intern)) == nil)
        // The marker is not a compiler primitive, unlike the collection
        // nominal anchors that remain needed by compiler bootstrap.
        #expect(symbols.lookupNominal(fqName: ["kotlin", "collections", "List"].map(interner.intern)) != nil)
    }
}

@Suite
struct CollectionBulkRangeArgumentConformanceTests {
    @Test
    func rangeAndNonCollectionArgumentsAreRejected() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val ints = mutableListOf(1, 2, 3, 4, 5)
            val doubles = mutableListOf(1.0, 2.0, 3.0)
            val floats = mutableListOf(1.0f, 2.0f, 3.0f)
            val set = mutableSetOf(1, 2, 3)
            val intRangeVar = 2..4
            println(ints.containsAll(2..4))
            println(ints.containsAll(intRangeVar))
            println(doubles.containsAll(1.5..2.5))
            println(floats.containsAll(1.5f..2.5f))
            println(set.containsAll(2..4))
            println(ints.containsAll(42))
            println(ints.containsAll("x"))
            println(ints.containsAll(listOf("x")))
            println(set.containsAll(listOf("x")))
            println(doubles.removeAll(1.5..2.5))
            println(floats.addAll(1.5f..2.5f))
            println(doubles.retainAll(1.5..2.5))
            println(ints.removeAll("x"))
            println(ints.addAll(42))
            println(ints.addAll(unknown = arrayOf(1)))
            println(ints.retainAll(1.5..2.5))
            println(ints.contains(2..4))
            println(ints.add(2..4))
            println(ints.contains("x"))
        }
        """, expecting: [.error(count: 19)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 19, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func bootstrapBulkAddHonorsDeclaredParameterLabels() throws {
        _ = try semaContext(from: """
        fun valid(c: MutableCollection<Int>, array: Array<Int>, list: List<Int>, sequence: Sequence<Int>, iterable: Iterable<Int>) {
            val a: Boolean = c.addAll(elements = array)
            val b: Boolean = c.addAll(elements = list)
            val d: Boolean = c.addAll(elements = sequence)
            val e: Boolean = c.addAll(elements = iterable)
        }
        fun lexical(c: MutableCollection<Int>, array: Array<Int>) {
            fun MutableCollection<Int>.addAll(custom: Array<Int>): String = "own"
            val a: String = c.addAll(custom = array)
        }
        """, includeStdlib: false)
        _ = try semaContext(from: """
        fun invalid(c: MutableCollection<Int>, array: Array<Int>) {
            c.addAll(unknown = array)
        }
        """, expecting: [.error("KSWIFTK-SEMA-0002")], includeStdlib: false)
    }

    @Test
    func boundFactoryBulkArgumentRetainsOrdinaryExtension() throws {
        let ctx = try semaContext(from: """
        fun MutableList<Int>.addAll(elements: Array<Int>): String = "own"
        fun make(): Array<Int> = null!!
        fun direct(xs: MutableList<Int>, input: Array<Int>): String = xs.addAll(input)
        fun factory(xs: MutableList<Int>): String = xs.addAll(make())
        fun named(xs: MutableList<Int>): String = xs.addAll(elements = make())
        fun lexical(xs: MutableList<Int>): String {
            fun MutableList<Int>.addAll(input: Array<Int>): String = "local"
            return xs.addAll(input = make())
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: "addAll", in: ast, interner: ctx.interner)
        #expect(calls.count == 4)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
        }
        _ = try semaContext(from: """
        fun MutableList<Int>.addAll(elements: Array<Int>): String = "own"
        fun make(): Array<Int> = null!!
        fun invalid(xs: MutableList<Int>) { xs.addAll(unknown = make()) }
        """, expecting: [.error("KSWIFTK-SEMA-0002")], includeStdlib: false)
    }

    @Test
    func contextualBulkFactoryUsesOrdinaryParameterType() throws {
        let ctx = try semaContext(from: """
        fun <T> genericFactory(): Array<T> = null!!
        fun MutableList<Int>.addAll(elements: Array<Int>): String = "add"
        fun MutableList<Int>.containsAll(elements: Array<Int>): String = "contains"
        fun MutableList<Int>.removeAll(elements: Array<Int>): String = "remove"
        fun MutableList<Int>.retainAll(elements: Array<Int>): String = "retain"
        fun add(xs: MutableList<Int>): String = xs.addAll(genericFactory())
        fun contains(xs: MutableList<Int>): String = xs.containsAll(genericFactory())
        fun remove(xs: MutableList<Int>): String = xs.removeAll(genericFactory())
        fun retain(xs: MutableList<Int>): String = xs.retainAll(genericFactory())
        fun named(xs: MutableList<Int>): String = xs.addAll(elements = genericFactory())
        fun lexical(xs: MutableList<Int>): String {
            fun MutableList<Int>.addAll(input: Array<Int>): String = "local"
            return xs.addAll(input = genericFactory())
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = ["addAll", "containsAll", "removeAll", "retainAll"].flatMap {
            memberCallExprIDs(named: $0, in: ast, interner: ctx.interner)
        }
        #expect(calls.count == 6)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
            guard case let .memberCall(_, _, _, arguments, _) = ast.arena.expr(call),
                  let factory = arguments.first?.expr
            else {
                Issue.record("Expected nested factory argument")
                continue
            }
            let factoryBinding = try #require(sema.bindings.callBinding(for: factory))
            #expect(factoryBinding.substitutedTypeArguments == [sema.types.intType])
        }

        let generic = try semaContext(from: """
        fun <T> genericFactory(): Array<T> = null!!
        fun <T> MutableCollection<in T>.addAll(elements: Array<out T>): Boolean = true
        fun inferred(c: MutableCollection<Int>): Boolean = c.addAll(genericFactory())
        """, includeStdlib: false)
        let genericSema = try #require(generic.sema)
        let genericAST = try #require(generic.ast)
        let genericCall = try #require(memberCallExprIDs(named: "addAll", in: genericAST, interner: generic.interner).first)
        let genericBinding = try #require(genericSema.bindings.callBinding(for: genericCall))
        #expect(genericSema.symbols.isSourceBackedSymbol(genericBinding.chosenCallee))
        #expect(genericBinding.substitutedTypeArguments == [genericSema.types.intType])
    }

    @Test
    func typedBulkAddSelectsDeclaredOverload() throws {
        let ctx = try semaContext(from: [
            """
            fun typed(c: MutableCollection<Int>, array: Array<Int>, sequence: Sequence<Int>, iterable: Iterable<Int>, list: List<Int>) {
                val a: Boolean = c.addAll(elements = array)
                val b: Boolean = c.addAll(sequence)
                val d: Boolean = c.addAll(iterable)
                val e: Boolean = c.addAll(list)
            }
            fun lexical(c: MutableCollection<Int>, ownArray: Array<Int>) {
                fun MutableCollection<Int>.addAll(custom: Array<Int>): String = "own"
                val result: String = c.addAll(custom = ownArray)
            }
            """,
            """
            import kotlin.collections.addAll as appendAll
            fun projected(c: MutableCollection<in Int>, array: Array<Int>, list: List<Int>) {
                val a: Boolean = c.appendAll(array)
                val b: Boolean = c.addAll(list)
            }
            """,
        ], includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var checked = 0
        let names = ["addAll", "appendAll"]
        let calls = names.flatMap { memberCallExprIDs(named: $0, in: ast, interner: ctx.interner) }
            .filter { isUserSourceExpr($0, in: ctx) }
        for id in calls {
            guard case let .memberCall(_, _, _, arguments, _) = ast.arena.expr(id),
                  let argument = arguments.first,
                  case let .nameRef(name, _) = ast.arena.expr(argument.expr)
            else { continue }
            let expectedOwner: String = switch ctx.interner.resolve(name) {
            case "array", "ownArray": "Array"
            case "sequence": "Sequence"
            case "iterable": "Iterable"
            case "list": "Collection"
            default: ""
            }
            guard !expectedOwner.isEmpty else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let actual = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            let parameter = try #require(actual.parameterTypes.first)
            guard case let .classType(nominal) = sema.types.kind(of: parameter) else {
                Issue.record("Expected a declared nominal bulk parameter")
                continue
            }
            let owner = try #require(sema.symbols.symbol(nominal.classSymbol))
            #expect(ctx.interner.resolve(owner.name) == expectedOwner)
            let expectedResult = ctx.interner.resolve(name) == "ownArray" ? sema.types.stringType : sema.types.booleanType
            #expect(sema.bindings.exprType(for: id) == expectedResult)
            checked += 1
        }
        #expect(checked == 7)
    }

    @Test
    func iterableRangesAndCollectionArgumentsStillResolve() throws {
        let ctx = try semaContext(from: """
        fun takesIterable(values: Iterable<Int>): Int = values.count()
        fun main() {
            val ints = mutableListOf(1, 2, 3, 4, 5)
            val set = mutableSetOf(1, 2, 3)
            val intRangeVar = 2..4
            val rangeElements = mutableListOf(1..3, 4..6)
            val map = mutableMapOf(1 to "a", 2 to "b")
            println(ints.addAll(2..4))
            println(ints.removeAll(2..4))
            println(ints.retainAll(2..4))
            println(ints.addAll(intRangeVar))
            println(set.removeAll(2..4))
            println(set.addAll(5..6))
            println(set.retainAll(1..2))
            println(takesIterable(1..10))
            println(ints.containsAll(listOf(1, 2)))
            println(ints.containsAll(setOf(1, 2)))
            println(ints.containsAll(elements = listOf(1, 2)))
            println(ints.removeAll(listOf(2, 3)))
            println(ints.addAll(mutableListOf(6)))
            println(ints.retainAll(setOf(1)))
            println(ints.remove(2))
            println(ints.contains(3))
            println(ints.add(6))
            println(rangeElements.remove(1..3))
            println(rangeElements.contains(4..6))
            println(map.remove(1))
            println(map.containsKey(2))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct MutableListShuffleDeclarationTests {
    @Test(arguments: [false, true])
    func rejectsInvalidDeclaredRandomArgument(wrongLabel: Bool) throws {
        let argument = wrongLabel ? "wrong = Random(7)" : "random = 7"
        let code = wrongLabel ? "KSWIFTK-SEMA-0002" : "KSWIFTK-SEMA-0473"
        _ = try semaContext(from: """
        import kotlin.random.Random
        fun invalid(values: MutableList<Int>) {
            values.shuffle(\(argument))
        }
        """, expecting: [.error(code)], includeStdlib: true)
    }
}

@Suite
struct CollectionShuffledRandomArgumentConformanceTests {
    @Test
    func nonRandomArgumentsAreRejected() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val ints = listOf(1, 2, 3)
            val strings = listOf("a", "b")
            println(ints.shuffled(42))
            println(ints.shuffled("x"))
            println(ints.shuffled(1.5))
            println(ints.shuffled(null))
            println(strings.shuffled(42))
            println(sequenceOf(1, 2, 3).shuffled(42))
            println(mutableListOf(1, 2, 3).shuffled(42))
            println(setOf(1, 2, 3).shuffled(42))
        }
        """, expecting: [.error(count: 8)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 8, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func randomArgumentsStillResolve() throws {
        let ctx = try semaContext(from: """
        import kotlin.random.Random

        fun List<Int>.shuffled(seed: Int): String = "user-$seed"

        fun main() {
            val ints = listOf(1, 2, 3)
            println(ints.shuffled().size)
            println(ints.shuffled(Random(42)).size)
            println(ints.shuffled(Random.Default).size)
            println(ints.shuffled(random = Random(7)).size)
            println(sequenceOf(1, 2, 3).shuffled(Random(3)).toList().size)
            println(setOf(1, 2, 3).shuffled(Random(5)).size)
            println(mutableListOf(1, 2, 3).shuffled(Random(9)).size)
            println((1..10).shuffled().size)
            println(ints.shuffled(42))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct CollectionShuffledCalleeSelectionTests {
    @Test
    func sequenceShuffledRejectsInvalidNamedAndLambdaArguments() throws {
        let ctx = try semaContext(from: """
        import kotlin.random.Random
        fun invalid(s: Sequence<Int>) {
            s.shuffled(other = Random(1))
            s.shuffled { 3 }
        }
        """, expecting: [
            .anySeverity("KSWIFTK-SEMA-0002", atLeast: true),
            .anySeverity("KSWIFTK-SEMA-0473", atLeast: true),
        ], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 2)
    }

    @Test
    func randomArgumentSelectsStdlibOverUserIntExtension() throws {
        let ctx = try semaContext(from: """
        import kotlin.random.Random

        fun List<Int>.shuffled(seed: Int): String = "user-$seed"

        fun probe(): Int {
            val ints = listOf(1, 2, 3)
            return ints.shuffled(Random(42)).size + ints.shuffled(42).length
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let callSites = sema.bindings.callBindings.values.compactMap { binding -> String? in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { return nil }
            let fq = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            guard fq.hasSuffix("shuffled") else { return nil }
            return fq
        }
        #expect(callSites.contains("kotlin.collections.shuffled"))
    }
}

@Suite
struct CollectionSizeInvocationTests {
    @Test
    func nonCallableSizeValuesCannotBeInvokedAndCallableValuesStillCan() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        fun invalidPropertyCall() { listOf(1, 2).size() }
        fun invalidValueCall() {
            val size: Int = listOf(1, 2).size
            size()
        }
        fun validPropertyRead(): Int = listOf(1, 2).size
        fun validFunctionValueCall(): Int {
            val value: () -> Int = { 42 }
            return value()
        }
        """, expecting: [.error(count: 2)], includeStdlib: true, allowDefaultStdlibLibrary: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 2, "Expected errors only for the two non-callable values: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct PersistentListRemoveAllOverloadResolutionTests {
    private static let source = """
    package persistentlist

    interface PersistentCollection<out E> : Collection<E> {
        fun removeAll(elements: Collection<@UnsafeVariance E>): PersistentCollection<E>
        fun removeAll(predicate: (E) -> Boolean): PersistentCollection<E>
        fun retainAll(elements: Collection<@UnsafeVariance E>): PersistentCollection<E>
        fun retainAll(predicate: (E) -> Boolean): PersistentCollection<E>
    }

    interface PersistentList<out E> : PersistentCollection<E> {
        override fun removeAll(elements: Collection<@UnsafeVariance E>): PersistentList<E>
        override fun removeAll(predicate: (E) -> Boolean): PersistentList<E>
        override fun retainAll(elements: Collection<@UnsafeVariance E>): PersistentList<E>
        override fun retainAll(predicate: (E) -> Boolean): PersistentList<E>
    }

    abstract class AbstractPersistentList<E> : PersistentList<E> {
        fun removeAllWithTypedPredicate(predicate: (E) -> Boolean): PersistentList<E> = removeAll(predicate)
        fun retainAllWithTypedPredicate(predicate: (E) -> Boolean): PersistentList<E> = retainAll(predicate)

        override fun removeAll(elements: Collection<E>): PersistentList<E> {
            if (elements.isEmpty()) return this
            return removeAll { elements.contains(it) }
        }

        override fun retainAll(elements: Collection<E>): PersistentList<E> {
            if (elements.isEmpty()) return this
            return retainAll { !elements.contains(it) }
        }
    }

    fun implicitRemove(list: PersistentList<String>, elements: Collection<String>): PersistentList<String> =
        list.removeAll { elements.contains(it) }

    fun explicitRemove(list: PersistentList<String>, elements: Collection<String>): PersistentList<String> =
        list.removeAll { item: String -> elements.contains(item) }

    fun typedValueRemove(list: PersistentList<String>, predicate: (String) -> Boolean): PersistentList<String> =
        list.removeAll(predicate)

    fun collectionRemove(list: PersistentList<String>, elements: Collection<String>): PersistentList<String> =
        list.removeAll(elements)

    fun implicitRetain(list: PersistentList<String>, elements: Collection<String>): PersistentList<String> =
        list.retainAll { elements.contains(it) }

    fun typedValueRetain(list: PersistentList<String>, predicate: (String) -> Boolean): PersistentList<String> =
        list.retainAll(predicate)

    fun collectionRetain(list: PersistentList<String>, elements: Collection<String>): PersistentList<String> =
        list.retainAll(elements)
    """

    @Test
    func sameNameOverloadsSelectFunctionAndCollectionParameterShapes() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: Self.source, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics.map {
            "\($0.code): \($0.message) at \($0.primaryRange?.start.offset ?? -1)"
        }
        #expect(errors.isEmpty, "\(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFileID = try #require(ctx.sourceManager.fileIDs().first {
            ctx.sourceManager.origin(of: $0) == .user
        })
        var functionOverloads = 0
        var collectionOverloads = 0
        var callCount = 0

        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard ast.arena.exprRange(id)?.start.file == userFileID else { continue }
            let name: InternedString
            let arguments: [CallArgument]
            switch expr {
            case let .memberCall(_, memberName, _, callArguments, _):
                name = memberName
                arguments = callArguments
            case let .call(callee, _, callArguments, _):
                guard case let .nameRef(callName, _) = ast.arena.expr(callee) else { continue }
                name = callName
                arguments = callArguments
            default:
                continue
            }
            guard ["removeAll", "retainAll"].contains(ctx.interner.resolve(name)) else { continue }
            callCount += 1

            guard let binding = sema.bindings.callBinding(for: id) else {
                Issue.record("No resolved call for \(ctx.interner.resolve(name)) at \(ast.arena.exprRange(id)?.start.offset ?? -1)")
                continue
            }
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let parameterType = try #require(signature.parameterTypes.first)
            let argument = try #require(arguments.first)
            let argumentType = try #require(sema.bindings.exprType(for: argument.expr))
            let parameterKind = sema.types.kind(of: sema.types.makeNonNullable(parameterType))
            let argumentKind = sema.types.kind(of: sema.types.makeNonNullable(argumentType))

            if case .functionType = parameterKind {
                functionOverloads += 1
                guard case let .functionType(functionType) = parameterKind else { continue }
                #expect(functionType.params.count == 1)
                #expect(functionType.returnType == sema.types.booleanType)
            } else {
                collectionOverloads += 1
                guard case let .classType(parameterClass) = parameterKind,
                      case .classType = argumentKind else {
                    Issue.record("Expected the collection overload for a Collection argument")
                    continue
                }
                #expect(sema.symbols.symbol(parameterClass.classSymbol)?.fqName.map(ctx.interner.resolve) == [
                    "kotlin", "collections", "Collection"
                ])
            }

            let resultType = try #require(sema.bindings.exprType(for: id))
            guard case let .classType(resultClass) = sema.types.kind(of: sema.types.makeNonNullable(resultType)) else {
                Issue.record("Expected a PersistentList result")
                continue
            }
            #expect(sema.symbols.symbol(resultClass.classSymbol)?.fqName.map(ctx.interner.resolve) == [
                "persistentlist", "PersistentList"
            ])
        }

        #expect(callCount == 11)
        #expect(functionOverloads == 9)
        #expect(collectionOverloads == 2)
    }
}

@Suite
struct HashSetInternalMetadataTests {
    @Test(arguments: [false, true])
    func internalMembersKeepTheirSourceAndArtifactContracts(useArtifact: Bool) throws {
        let ctx = try context("fun probe(set: HashSet<String?>): Boolean = set.isEmpty()", useArtifact: useArtifact)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ownerFQName = ["kotlin", "collections", "HashSet"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookup(fqName: ownerFQName))
        let element = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)

        for name in ["build", "getElement"] {
            let members = sema.symbols.lookupAll(fqName: ownerFQName + [ctx.interner.intern(name)])
            #expect(members.count == 1, "Expected a single HashSet.\(name) declaration")
            let member = try #require(members.first)
            let info = try #require(sema.symbols.symbol(member))
            #expect(info.kind == .function)
            #expect(info.flags.contains(.importedLibrary) == useArtifact)
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            if useArtifact {
                let linkName = try #require(sema.symbols.externalLinkName(for: member))
                #expect(linkName.hasPrefix(RuntimeABISpec.compilerGeneratedLinkNamePrefix + "\(name)_"))
            } else {
                #expect(!info.flags.contains(.synthetic))
                #expect(sema.symbols.externalLinkName(for: member) == nil)
                #expect(sema.symbols.isSourceBackedSymbol(member))
                let file = try #require(sema.symbols.sourceFileID(for: member))
                #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/collections/HashSet.kt")
                #expect(info.declSite != nil)
            }

            let signature = try #require(sema.symbols.functionSignature(for: member))
            let annotations = sema.symbols.annotations(for: member)
            if name == "build" {
                #expect(info.visibility == .internal)
                #expect(signature.parameterTypes.isEmpty)
                #expect(annotations.contains { $0.annotationFQName == "kotlin.PublishedApi" })
                let set = try #require(sema.symbols.lookup(fqName: ["kotlin", "collections", "Set"].map(ctx.interner.intern)))
                guard case let .classType(result) = sema.types.kind(of: signature.returnType) else {
                    Issue.record("HashSet.build must return Set<E>")
                    continue
                }
                #expect(result.classSymbol == set)
                #expect(result.nullability == .nonNull)
                #expect(result.args == [.invariant(sema.types.make(.typeParam(TypeParamType(symbol: element, nullability: .nonNull))))])
            } else {
                #expect(info.visibility == .public)
                #expect(signature.parameterTypes == [sema.types.make(.typeParam(TypeParamType(symbol: element, nullability: .nonNull)))])
                #expect(signature.returnType == sema.types.make(.typeParam(TypeParamType(symbol: element, nullability: .nullable))))
                #expect(annotations.contains { $0.annotationFQName == "kotlin.Deprecated" })
                let since = try #require(annotations.first { $0.annotationFQName == "kotlin.DeprecatedSinceKotlin" })
                #expect(since.arguments.contains { $0.hasPrefix("warningSince=") && $0.contains("1.9") })
                #expect(since.arguments.contains { $0.hasPrefix("errorSince=") && $0.contains("2.1") })
            }
        }
    }

    @Test(arguments: [false, true])
    func getElementIsErrorDeprecatedForUserCode(useArtifact: Bool) throws {
        let ctx = try context("fun probe(set: HashSet<String>, element: String): String? = set.getElement(element)", useArtifact: useArtifact, expecting: [.error("KSWIFTK-SEMA-DEPRECATED")])
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(ctx.diagnostics.diagnostics)")
        let error = try #require(errors.first)
        #expect(error.code == "KSWIFTK-SEMA-DEPRECATED")
        #expect(error.message.contains("getElement"))
        #expect(error.message.contains("This function is not supposed to be used directly."))
    }

    @Test(arguments: [false, true])
    func publishedBuildRemainsInaccessibleToUserCode(useArtifact: Bool) throws {
        let ctx = try context("fun probe(set: HashSet<String>): Set<String> = set.build()", useArtifact: useArtifact, expecting: [.error("KSWIFTK-SEMA-0044")])
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(ctx.diagnostics.diagnostics)")
        let error = try #require(errors.first)
        #expect(error.code == "KSWIFTK-SEMA-0044")
        #expect(error.message.contains("build"))
    }

    @Test
    func metadataRoundTripPreservesInternalVisibilityAndDeprecation() throws {
        let ctx = try context("fun probe() {}", useArtifact: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols,
            types: sema.types,
            moduleName: "KSwiftKStdlib",
            interner: ctx.interner,
            functionLinkNames: [:],
            includeNonPublic: true,
            includeSynthetic: false
        ).filter { ["kotlin.collections.HashSet.build", "kotlin.collections.HashSet.getElement"].contains($0.fqName) }
        #expect(records.count == 2)
        let decoded = MetadataDecoder().decode(encoder.serialize(records))
        #expect(decoded.count == 2)
        for original in records {
            let roundTripped = try #require(decoded.first { $0.fqName == original.fqName })
            #expect(roundTripped.visibility == original.visibility)
            #expect(roundTripped.typeSignature == original.typeSignature)
            #expect(roundTripped.annotations == original.annotations)
        }
    }

    private func context(
        _ source: String, useArtifact: Bool, expecting expected: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(from: source, expecting: expected, emit: useArtifact ? .executable : .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)
        return ctx
    }
}

/// KSP-706: `kotlin.Pair`/`kotlin.Triple` are forward-declared from bundled
/// `Tuples.kt`/`Pair/Stdlib.kt` before early synthetic stub registration runs
/// (the Tuple row of `LeanBundledPredeclareRowInput.early`), replacing the deleted
/// `HeaderHelpers+SyntheticPairTripleAnchors.swift`. These tests pin the two
/// review-flagged edge cases: `--no-stdlib` builds (no bundled source, no
/// library import) must still resolve `Pair`/`Triple` as class types instead
/// of losing them to `Any`/`<error>`, and bundled-source builds must bind
/// `kotlin.Pair`/`kotlin.Triple`/`kotlin.text.Charset` to their real bundled
/// declarations (source-backed, non-synthetic, owned by the bundled file) so
/// no fake declaration position is needed for golden dump stability.
@Suite
struct PairTripleNominalAnchorTests {
    @Test
    func testNoStdlibStillResolvesPairAndTripleAsClassTypes() throws {
        // Bare synthetic anchors carry no constructor/members (matching the
        // deleted anchor file's behavior), so this only exercises type
        // resolution -- an identity function, not a `Pair(...)` call -- which
        // is exactly what the flagged zip/partition/unzip stub signatures need.
        let source = """
        fun passThroughPair(p: Pair<Int, String>): Pair<Int, String> = p
        fun passThroughTriple(t: Triple<Int, String, Boolean>): Triple<Int, String, Boolean> = t
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            #expect(!(ctx.diagnostics.hasError), "no-stdlib Pair/Triple usage should not error: \(ctx.diagnostics.diagnostics)")

            let sema = try #require(ctx.sema)
            let pairSymbol = try #require(ctx.symbol("kotlin.Pair"))
            let tripleSymbol = try #require(ctx.symbol("kotlin.Triple"))
            #expect(sema.symbols.symbol(pairSymbol)?.kind == .class)
            #expect(sema.symbols.symbol(tripleSymbol)?.kind == .class)

            let passThroughSymbol = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("passThroughPair")]).first)
            let passThroughReturnType = try #require(sema.symbols.functionSignature(for: passThroughSymbol)?.returnType)
            let resolved = try #require(resolveClassTypeSymbol(passThroughReturnType, sema: sema))
            #expect(resolved.symbol.id == pairSymbol, "passThroughPair()'s return type should resolve to the same kotlin.Pair symbol, not Any/<error>")
        }
    }

    @Test
    func testBundledSourceTupleNominalsStaySourceBacked() throws {
        // RF-GOLDEN-009: declaration ownership, required flags, and type
        // resolution are compiler contracts -- none of them may depend on how
        // the golden harness classifies or renders symbols.
        let source = """
        fun passThroughPair(p: Pair<Int, String>): Pair<Int, String> = p
        fun passThroughCharset(c: kotlin.text.Charset): kotlin.text.Charset = c
        fun defaultWriter(out: java.io.OutputStream): java.io.BufferedWriter = out.bufferedWriter()
        fun explicitWriter(out: java.io.OutputStream, charset: kotlin.text.Charset): java.io.BufferedWriter =
            out.bufferedWriter(charset = charset)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let expectations: [(names: [String], ownerFile: String, kind: SymbolKind)] = [
            (["kotlin", "Pair"], "__bundled_kotlin/Pair/Stdlib.kt", .class),
            (["kotlin", "Triple"], "__bundled_kotlin/Tuples.kt", .class),
            // kotlin.text.Charset is a source typealias to the bundled
            // java.nio.charset.Charset class (matching JVM).
            (["kotlin", "text", "Charset"], "__bundled_kotlin/text/StringEncoding.kt", .typeAlias),
            (["java", "nio", "charset", "Charset"], "__bundled_java/nio/charset/Charset.kt", .class),
        ]
        var pairSymbol: SymbolID?
        var javaCharsetSymbol: SymbolID?
        for (names, ownerFilePath, expectedKind) in expectations {
            let fqName = names.map { ctx.interner.intern($0) }
            let symbolID = try #require(
                sema.symbols.lookup(fqName: fqName),
                "\(names.joined(separator: ".")) should resolve"
            )
            let symbol = try #require(sema.symbols.symbol(symbolID))
            #expect(symbol.kind == expectedKind, "\(names.joined(separator: ".")) should be a \(expectedKind)")
            #expect(symbol.visibility == .public)
            #expect(!symbol.flags.contains(.synthetic), "\(names.joined(separator: ".")) should be the real bundled declaration, not a shell")
            let ownerFile = try #require(
                sema.symbols.sourceFileID(for: symbolID),
                "\(names.joined(separator: ".")) should track its owning file"
            )
            #expect(ctx.sourceManager.path(of: ownerFile) == ownerFilePath)
            let declSite = try #require(symbol.declSite, "\(names.joined(separator: ".")) keeps its real declaration site")
            #expect(declSite.start.file == ownerFile)
            #expect(sema.symbols.isSourceBackedSymbol(symbolID))
            if names.last == "Pair" {
                pairSymbol = symbolID
            } else if names == ["java", "nio", "charset", "Charset"] {
                javaCharsetSymbol = symbolID
            }
        }

        // Type resolution binds user signatures to the same symbols.
        let passThroughPairSymbol = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("passThroughPair")]).first)
        let pairReturnType = try #require(sema.symbols.functionSignature(for: passThroughPairSymbol)?.returnType)
        #expect(resolveClassTypeSymbol(pairReturnType, sema: sema)?.symbol.id == pairSymbol)

        // The kotlin.text.Charset alias expands to the bundled
        // java.nio.charset.Charset class, and signature types bind to the
        // expanded class symbol rather than the alias symbol.
        let charsetSymbol = try #require(sema.symbols.lookup(fqName: [
            ctx.interner.intern("kotlin"), ctx.interner.intern("text"), ctx.interner.intern("Charset"),
        ]))
        #expect(sema.symbols.lookupAll(fqName: ["kotlin", "text", "Charset"].map(ctx.interner.intern)) == [charsetSymbol])
        // A typealias has an underlying type, not a class/property slot of
        // its own. The discarded legacy bootstrap must not write one.
        #expect(sema.symbols.propertyType(for: charsetSymbol) == nil)
        let charsetUnderlyingType = try #require(sema.symbols.typeAliasUnderlyingType(for: charsetSymbol))
        #expect(resolveClassTypeSymbol(charsetUnderlyingType, sema: sema)?.symbol.id == javaCharsetSymbol)
        let passThroughCharsetSymbol = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("passThroughCharset")]).first)
        let charsetReturnType = try #require(sema.symbols.functionSignature(for: passThroughCharsetSymbol)?.returnType)
        #expect(resolveClassTypeSymbol(charsetReturnType, sema: sema)?.symbol.id == javaCharsetSymbol)
        let output = try #require(ctx.symbol("java.io.OutputStream"))
        let outputType = sema.types.make(.classType(ClassType(classSymbol: output, args: [], nullability: .nonNull)))
        let rows = sema.symbols.lookupAll(fqName: ["kotlin", "io", "bufferedWriter"].map(ctx.interner.intern)).filter {
            sema.symbols.functionSignature(for: $0)?.receiverType == outputType
        }
        try #require(rows.count == 1)
        let writer = rows[0]
        let writerSignature = try #require(sema.symbols.functionSignature(for: writer))
        #expect(writerSignature.parameterTypes == [charsetUnderlyingType])
        #expect(writerSignature.valueParameterHasDefaultValues == [true])
        #expect(sema.symbols.externalLinkName(for: writer) == nil)
        #expect(!sema.symbols.isSyntheticStubSymbol(writer))
        let origin = sema.symbols.symbol(writer)?.declSite.map { ctx.sourceManager.path(of: $0.start.file) }
        #expect(origin == "__bundled_kotlin/io/CharsetStreams.kt")
        let ast = try #require(ctx.ast)
        for name in ["defaultWriter", "explicitWriter"] {
            let expression = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
                guard case let .funDecl(function) = ast.arena.decl(decl),
                      ctx.interner.resolve(function.name) == name, case let .expr(expr, _) = function.body else { return nil }
                return expr
            }.first)
            #expect(sema.bindings.callBinding(for: expression)?.chosenCallee == writer)
        }

    }

    @Test
    func declarationFreeBufferedWriterRetainsItsLegacyCharsetShell() throws {
        let ctx = try semaContext(from: """
        fun legacyWriter(out: java.io.OutputStream, charset: kotlin.text.Charset): java.io.BufferedWriter =
            out.bufferedWriter(charset)
        """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let rows = sema.symbols.lookupAll(fqName: ["kotlin", "text", "Charset"].map(ctx.interner.intern))
        try #require(rows.count == 1)
        let charset = rows[0]
        #expect(sema.symbols.symbol(charset)?.kind == .class)
        #expect(sema.symbols.isSyntheticStubSymbol(charset))
        let output = try #require(ctx.symbol("java.io.OutputStream"))
        let outputType = sema.types.make(.classType(ClassType(classSymbol: output, args: [], nullability: .nonNull)))
        let writer = try #require(sema.symbols.lookupAll(fqName: ["kotlin", "io", "bufferedWriter"].map(ctx.interner.intern)).first {
            sema.symbols.functionSignature(for: $0)?.receiverType == outputType
        })
        #expect(sema.symbols.externalLinkName(for: writer) == "__kk_output_stream_bufferedWriter")
        #expect(sema.symbols.isSyntheticStubSymbol(writer))
        let signature = try #require(sema.symbols.functionSignature(for: writer))
        #expect(signature.parameterTypes == [sema.types.make(.classType(ClassType(classSymbol: charset, args: [], nullability: .nonNull)))])
        #expect(signature.valueParameterHasDefaultValues == [true])
    }
}

@Suite
struct CollectionNaturalSortResolutionTests {
    @Test
    func declaredNaturalSortsAndLexicalExtensionsUseNormalResolution() throws {
        let ctx = try semaContext(from: """
        fun list(values: List<Int>): List<Int> = values.sorted()
        fun set(values: Set<Int>): List<Int> = values.sortedDescending()
        fun iterable(values: Iterable<Int>): List<Int> = values.sorted()
        fun localList(): String {
            fun List<Int>.sorted(): String = "local"
            return listOf(1, 2).sorted()
        }
        fun localSet(): String {
            fun Set<Int>.sortedDescending(): String = "local"
            return setOf(1, 2).sortedDescending()
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty)
        var bundledCalls = 0
        var userCalls = 0
        for name in ["sorted", "sortedDescending"] {
            let ids = memberCallExprIDs(
                named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
            )
            for id in ids {
                let binding = try #require(sema.bindings.callBinding(for: id))
                let callee = binding.chosenCallee
                #expect(sema.symbols.isSourceBackedSymbol(callee))
                #expect(!sema.symbols.isSyntheticStubSymbol(callee))
                let symbol = try #require(sema.symbols.symbol(callee))
                let candidateFile = sema.symbols.sourceFileID(for: callee) ?? symbol.declSite?.start.file
                let file = try #require(candidateFile)
                if ctx.sourceManager.origin(of: file) == .user {
                    userCalls += 1
                } else {
                    bundledCalls += 1
                    #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name])
                }
            }
        }
        #expect(bundledCalls == 3)
        #expect(userCalls == 2)
    }

    @Test
    func declaredSelectorSortHonorsLexicalExtensionsAndNullableKeys() throws {
        let ctx = try semaContext(from: """
        fun List<String>.sortedBy(other: Int): String = "local:$other"
        fun shadow(values: List<String>): String = values.sortedBy(7)
        fun lexical(values: List<String>): String {
            fun List<String>.sortedBy(other: String): String = other
            return values.sortedBy(other = "nested")
        }
        fun list(values: List<String>): List<String> =
            values.sortedBy(selector = { if (it.isEmpty()) null else it })
        fun iterable(values: Iterable<String>): List<String> = values.sortedBy { it.length }
        fun safe(values: List<String>?): List<String>? = values?.sortedBy { it.length }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sortedBy = ctx.interner.intern("sortedBy")
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, callee, _, _, _),
                 let .safeMemberCall(_, callee, _, _, _):
                return callee == sortedBy
            default:
                return false
            }
        }
        #expect(calls.count == 5)
        var userCalls = 0
        var bundledCalls = 0
        for id in calls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee) ?? symbol.declSite?.start.file)
            if ctx.sourceManager.origin(of: file) == .user {
                userCalls += 1
            } else {
                bundledCalls += 1
                #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "sortedBy"])
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            }
        }
        #expect(userCalls == 2)
        #expect(bundledCalls == 3)
    }

    @Test(arguments: [
        "fun invalid(values: List<String>) = values.sortedBy(wrong = { it })",
        "fun invalid(values: List<String>) = values.sortedBy(7)",
        "class Token; fun invalid(values: List<String>) = values.sortedBy { Token() }",
    ])
    func selectorSortRejectsInapplicableArguments(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(!ctx.errorDiagnostics.isEmpty)
    }

    @Test
    func selectorSortRejectsNonlocalReturn() throws {
        let ctx = try semaContext(from: """
        fun invalid(values: List<String>): List<String> = values.sortedBy { return emptyList() }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0042", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0042", in: ctx)
    }

    @Test
    func naturalSortsRejectNonComparableReceiversAndInvalidArguments() throws {
        let ctx = try semaContext(from: """
        class NotComparable
        fun invalidList(values: List<NotComparable>) = values.sorted()
        fun invalidSet(values: Set<NotComparable>) = values.sortedDescending()
        fun invalidIterable(values: Iterable<NotComparable>) = values.sorted()
        fun invalidLabel(values: List<Int>) = values.sorted(other = 1)
        """, expecting: [
            .anySeverity("KSWIFTK-SEMA-BOUND", atLeast: true),
            .anySeverity("KSWIFTK-SEMA-0002", atLeast: true),
        ], includeStdlib: true)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-BOUND" }.count == 3)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0002" }.count == 1)
    }
}

@Suite
struct IterableFactoryNominalCollisionTests {
    @Test(arguments: [false, true])
    func factoryOnlyDoesNotOwnIterableOrItsBinder(imported: Bool) throws {
        let previousIndex = BundledSyntheticStubRegistration.bundledIndex
        defer { BundledSyntheticStubRegistration.bundledIndex = previousIndex }
        BundledSyntheticStubRegistration.bundledIndex = .empty
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlin", "collections"], symbols: symbols, interner: interner)
        let name = interner.intern("Iterable")
        let path = pkg + [name]
        let binderPath = path + [interner.intern("E")]
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let range = SourceRange(start: location, end: location)
        let flags: SymbolFlags = imported ? [.synthetic, .importedLibrary] : []
        let factory = symbols.define(
            kind: .function, name: name, fqName: path,
            declSite: imported ? nil : range, visibility: .public, flags: flags
        )
        let factoryBinder = symbols.define(
            kind: .typeParameter, name: interner.intern("E"), fqName: binderPath,
            declSite: imported ? nil : range, visibility: .private, flags: flags
        )
        symbols.setParentSymbol(factory, for: factoryBinder)
        let parameterType = types.make(.typeParam(TypeParamType(symbol: factoryBinder, nullability: .nonNull)))
        let factorySignature = FunctionSignature(
            parameterTypes: [parameterType], returnType: parameterType, typeParameterSymbols: [factoryBinder]
        )
        symbols.setFunctionSignature(factorySignature, for: factory)
        let nominal = phase.registerSyntheticIterableStub(
            symbols: symbols, types: types, interner: interner, kotlinCollectionsPkg: pkg
        )
        #expect(nominal != factory)
        #expect(symbols.symbol(nominal)?.kind == .interface)
        #expect(symbols.lookupAll(fqName: path).count == 2)
        #expect(symbols.lookupNominal(fqName: path) == nominal)
        let binder = try #require(types.nominalTypeParameterSymbols(for: nominal).first)
        #expect(binder != factoryBinder)
        #expect(types.nominalOwner(ofTypeParameter: binder) == nominal)
        #expect(types.nominalOwner(ofTypeParameter: factoryBinder) != nominal)
        #expect(types.nominalTypeParameterVariances(for: nominal) == [.out])
        #expect(symbols.lookupAll(fqName: binderPath) == [factoryBinder])
        #expect(symbols.functionSignature(for: factory) == factorySignature)
        #expect(symbols.parentSymbol(for: factoryBinder) == factory)

        let iteratorPath = path + [interner.intern("iterator")]
        let iterator = try #require(symbols.lookup(fqName: iteratorPath))
        let signature = try #require(symbols.functionSignature(for: iterator))
        #expect(symbols.parentSymbol(for: iterator) == nominal)
        #expect(signature.typeParameterSymbols == [binder])
        #expect(signature.classTypeParameterCount == 1)
        #expect(signature.canThrow)
        #expect(symbols.externalLinkName(for: iterator) == "kk_iterable_iterator")
        _ = phase.registerSyntheticCollectionStub(
            symbols: symbols, types: types, interner: interner,
            kotlinCollectionsPkg: pkg, iterableInterfaceSymbol: nominal
        )
        _ = phase.registerSyntheticMutableIterableStub(
            symbols: symbols, types: types, interner: interner,
            kotlinCollectionsPkg: pkg, iterableInterfaceSymbol: nominal
        )
        for name in ["Collection", "MutableIterable"] {
            let child = try #require(symbols.lookupNominal(fqName: pkg + [interner.intern(name)]))
            #expect(symbols.directSupertypes(for: child).contains(nominal))
            #expect(types.directNominalSupertypes(for: child).contains(nominal))
            #expect(!symbols.directSupertypes(for: child).contains(factory))
        }
        #expect(phase.registerSyntheticIterableStub(
            symbols: symbols, types: types, interner: interner, kotlinCollectionsPkg: pkg
        ) == nominal)
        #expect(types.nominalTypeParameterSymbols(for: nominal) == [binder])
        #expect(symbols.lookupAll(fqName: iteratorPath) == [iterator])
    }

    @Test(arguments: [false, true])
    func ordinaryFactoryAndNominalKeepCheckedIteration(authored: Bool) throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.collections
            public fun <E> Iterable(value: E): E = value
            """,
            """
            import kotlin.collections.Iterable
            fun echo(): Int = Iterable(17)
            fun direct(values: Iterable<Int>): Iterator<Int> = values.iterator()
            fun Iterable<Int>.implicitIterator(): Iterator<Int> = iterator()
            fun collectionAsIterable(value: Collection<Int>): Iterable<Int> = value
            fun mutableAsIterable(value: MutableIterable<Int>): Iterable<Int> = value
            fun sum(values: Iterable<Int>): Int {
                var acc = 0
                for (v in values) acc += v
                return acc
            }
            """
        ], bundledStdlibFiles: authored ? ["kotlin/collections/Iterable.kt", "kotlin/internal/Annotations.kt"] : [])
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let path = ["kotlin", "collections", "Iterable"].map(ctx.interner.intern)
        let nominal = try #require(sema.symbols.lookupNominal(fqName: path))
        #expect(sema.symbols.symbol(nominal)?.kind == .interface)
        #expect(sema.bundledIndex.containsNominal(fqName: path) == authored)
        if !authored { #expect(!sema.symbols.isSourceBackedSymbol(nominal)) }
        let factory = try #require(sema.symbols.lookupAll(fqName: path).first {
            guard let symbol = sema.symbols.symbol($0), symbol.kind == .function, let site = symbol.declSite else {
                return false
            }
            return ctx.sourceManager.origin(of: site.start.file) != .bundledStdlib
        })
        let iterator = try #require(sema.symbols.lookup(fqName: path + [ctx.interner.intern("iterator")]))
        #expect(sema.symbols.parentSymbol(for: iterator) == nominal)
        #expect(factory != nominal)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == factory })
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == iterator })
        let nominalBinder = try #require(sema.types.nominalTypeParameterSymbols(for: nominal).first)
        let factoryBinder = try #require(sema.symbols.functionSignature(for: factory)?.typeParameterSymbols.first)
        #expect(nominalBinder != factoryBinder)
        let functions = kir.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        for name in ["direct", "implicitIterator"] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let calls = function.body.filter {
                if case let .call(_, callee, arguments, result, canThrow, _, _, _) = $0 {
                    return ctx.interner.resolve(callee) == "kk_iterable_iterator" && arguments.count == 1 && result != nil && canThrow
                }
                return false
            }
            #expect(calls.count == 1)
        }
    }
}

@Suite
struct ListFactoryNominalBinderTests {
    @Test(arguments: [false, true])
    func factoryBinderDoesNotOwnTheListInterface(imported: Bool) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlin", "collections"], symbols: symbols, interner: interner)
        let name = interner.intern("List")
        let path = pkg + [name]
        let binderName = interner.intern("E")
        let binderPath = path + [binderName]
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let range = SourceRange(start: location, end: location)
        let flags: SymbolFlags = imported ? [.synthetic, .importedLibrary] : []
        let factory = symbols.define(
            kind: .function, name: name, fqName: path,
            declSite: imported ? nil : range, visibility: .public, flags: flags
        )
        let factoryBinder = symbols.define(
            kind: .typeParameter, name: binderName, fqName: binderPath,
            declSite: imported ? nil : range, visibility: .private, flags: flags
        )
        symbols.setParentSymbol(factory, for: factoryBinder)
        let factoryType = types.make(.typeParam(TypeParamType(symbol: factoryBinder, nullability: .nonNull)))
        let factorySignature = FunctionSignature(
            parameterTypes: [factoryType], returnType: factoryType, typeParameterSymbols: [factoryBinder]
        )
        symbols.setFunctionSignature(factorySignature, for: factory)
        let iterable = phase.registerSyntheticIterableStub(
            symbols: symbols, types: types, interner: interner, kotlinCollectionsPkg: pkg
        )
        let collection = phase.registerSyntheticCollectionStub(
            symbols: symbols, types: types, interner: interner,
            kotlinCollectionsPkg: pkg, iterableInterfaceSymbol: iterable
        )
        let nominal = phase.registerSyntheticListStub(
            symbols: symbols, types: types, interner: interner,
            kotlinCollectionsPkg: pkg, collectionInterfaceSymbol: collection
        )
        let binder = try #require(types.nominalTypeParameterSymbols(for: nominal).first)
        #expect(symbols.symbol(nominal)?.kind == .interface)
        #expect(nominal != factory && binder != factoryBinder)
        #expect(types.nominalOwner(ofTypeParameter: binder) == nominal)
        #expect(types.nominalOwner(ofTypeParameter: factoryBinder) != nominal)
        #expect(symbols.parentSymbol(for: factoryBinder) == factory)
        #expect(symbols.functionSignature(for: factory) == factorySignature)
        #expect(types.nominalTypeParameterVariances(for: nominal) == [.out])
        #expect(symbols.lookupAll(fqName: binderPath) == [factoryBinder])
        let get = try #require(symbols.lookup(fqName: path + [interner.intern("get")]))
        let signature = try #require(symbols.functionSignature(for: get))
        #expect(symbols.parentSymbol(for: get) == nominal)
        #expect(signature.typeParameterSymbols == [binder])
        #expect(signature.classTypeParameterCount == 1)
        #expect(signature.parameterTypes == [types.intType])
        #expect(symbols.externalLinkName(for: get) == "__kk_list_get")
    }

    @Test
    func ordinaryFactoryAndBareListKeepDistinctBinders() throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.collections
            public fun <E> List(value: E): E = value
            """,
            """
            import kotlin.collections.List
            fun echo(): Int = List(17)
            fun direct(values: List<Int>) { values.get(0) }
            fun List<Int>.implicitGet(): Int = get(0)
            fun collection(values: List<Int>): Collection<Int> = values
            """
        ], bundledStdlibFiles: [])
        let sema = try #require(ctx.sema)
        let path = ["kotlin", "collections", "List"].map(ctx.interner.intern)
        let nominal = try #require(sema.symbols.lookupNominal(fqName: path))
        #expect(sema.symbols.symbol(nominal)?.kind == .interface)
        let factory = try #require(sema.symbols.lookupAll(fqName: path).first {
            sema.symbols.symbol($0)?.kind == .function && sema.symbols.symbol($0)?.declSite != nil
        })
        let binder = try #require(sema.types.nominalTypeParameterSymbols(for: nominal).first)
        let factoryBinder = try #require(sema.symbols.functionSignature(for: factory)?.typeParameterSymbols.first)
        #expect(binder != factoryBinder)
        #expect(sema.types.nominalOwner(ofTypeParameter: binder) == nominal)
        #expect(sema.types.nominalTypeParameterVariances(for: nominal) == [.out])
        let get = try #require(sema.symbols.lookup(fqName: path + [ctx.interner.intern("get")]))
        #expect(sema.symbols.parentSymbol(for: get) == nominal)
        #expect(sema.symbols.functionSignature(for: get)?.typeParameterSymbols == [binder])
        #expect(sema.symbols.externalLinkName(for: get) == "__kk_list_get")
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == factory })
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == get })
    }
}
