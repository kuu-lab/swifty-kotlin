@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionBuilderExpectedTypeTests {
    private func bfsSource(builder: String) -> String {
        """
        data class Point(val x:Int,val y:Int)
        fun map():Map<Point,Int> = \(builder) {val queue=ArrayDeque<Pair<Point,Int>>().apply {add(Point(0,0) to 0)};while(queue.isNotEmpty()){queue.removeFirst().let {(location,distance)->if(location !in this){this[location]=distance}}}}
        fun main(){println(map().values)}
        """
    }

    @Test(arguments: ["buildMap", "buildMap<Point,Int>"])
    func bfsRetainsExpectedMapTypeAndNestedScopes(builder: String) throws {
        let ctx = try semaContext(from: bfsSource(builder: builder), includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let point = try #require(ctx.symbol("Point"))
        let pointType = sema.types.make(.classType(ClassType(
            classSymbol: point, args: [], nullability: .nonNull
        )))
        let call = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(name) == "buildMap"
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.substitutedTypeArguments == [pointType, sema.types.intType])

        let operations = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { exprID, expr in
            guard sema.bindings.exprType(for: exprID) != nil else { return false }
            switch expr {
            case let .notInExpr(_, receiver, _), let .indexedAssign(receiver, _, _, _):
                if case .thisRef = ast.arena.expr(receiver) { return true }
                return false
            default:
                return false
            }
        }
        var receivers: [ExprID] = []
        var components: [ExprID] = []
        for operation in operations {
            switch ast.arena.expr(operation) {
            case let .notInExpr(location, receiver, _):
                receivers.append(receiver)
                components.append(location)
            case let .indexedAssign(receiver, indices, distance, _):
                receivers.append(receiver)
                components.append(contentsOf: indices + [distance])
            default:
                break
            }
        }
        #expect(receivers.count == 2)
        for receiver in receivers {
            let type = try #require(sema.bindings.exprType(for: receiver))
            guard case let .classType(map) = sema.types.kind(of: type) else {
                Issue.record("Expected the buildMap receiver inside let")
                continue
            }
            #expect(sema.symbols.symbol(map.classSymbol)?.fqName.last == ctx.interner.intern("MutableMap"))
            #expect(map.args == [.invariant(pointType), .invariant(sema.types.intType)])
        }

        #expect(components.count == 3)
        for component in components {
            guard case let .nameRef(name, _) = ast.arena.expr(component) else { continue }
            let expected = ctx.interner.resolve(name) == "location" ? pointType : sema.types.intType
            #expect(sema.bindings.exprType(for: component) == expected)
        }
    }

    @Test(arguments: [
        "fun values(): Map<String,Int> = buildMap {}",
        "fun values(): Map<String,Int> = buildMap<String,Int> {}",
        "fun values(): Map<String,Int> = buildMap { val key = \"key\"; put(key, 1) }",
        "fun values(): List<String> = buildList { mutableListOf<Int>().apply { add(1) } }",
        "fun values(): List<Int> = buildList { val inserted: Boolean = this.add(1); if (inserted) add(2) }",
        "fun setValues(): Set<Int> = buildSet { val inserted: Boolean = this.add(3); if (inserted) add(4) }",
        "fun mapValues(): Map<Int,Int> = buildMap { val old: Int? = this.put(5, 6); if (old == null) put(5, 7) }",
        "fun values(): Set<String> = buildSet<String> { mutableListOf<Int>().apply { add(1) } }",
    ])
    func fixedTypesSurviveEmptyOrUnrelatedMutationScan(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "this[\"wrong\"] = distance",
        "this[location] = \"wrong\"",
        "val wrong: String = distance",
    ])
    func bfsStillRejectsIncompatibleKeysValuesAndComponents(statement: String) throws {
        let source = bfsSource(builder: "buildMap<Point,Int>")
            .replacingOccurrences(of: "this[location]=distance", with: statement)
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: [[], ["new-inference"]])
    func contextualTypeCannotReplaceExplicitInvariantKey(flags: [String]) throws {
        let ctx = makeContextFromSource("""
        fun invalid(): Map<Any,Int> = buildMap<String,Int> { put("key", 1) }
        """, frontendFlags: flags, includeStdlib: true)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-TYPE-0001"])
        #expect(ctx.errorDiagnostics.first?.message.contains("Any <: String") == true)
    }

    @Test(arguments: [[], ["new-inference"]])
    func ordinaryUnitExpectedTypeInfersBuilderResult(flags: [String]) throws {
        let ctx = try semaContext(from: """
        fun <T> produce(block: MutableList<T>.() -> Unit): T = TODO()
        fun result(): Unit = produce {}
        """, frontendFlags: flags, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: ["Int", "Any", "String"])
    func contextualInferenceChecksGenericUpperBound(element: String) throws {
        let value = element == "String" ? "\"wrong\"" : "1"
        let ctx = try semaContext(from: """
        fun <T : Number> bounded(action: MutableList<T>.() -> Unit): List<T> = TODO()
        fun bounded(n: Int) {}
        fun result(): List<\(element)> = bounded { while (false) { add(\(value)) } }
        """, expecting: element == "String" ? [.error(atLeast: true)] : [], includeStdlib: true)
        if element != "String" {
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        } else {
            #expect(ctx.diagnostics.hasError)
        }
    }

    @Test
    func contextualInferenceFollowsDependentUpperBounds() throws {
        let ctx = try semaContext(from: """
        fun <N : Number, T : N> bounded(action: MutableList<T>.() -> Unit): List<T> = TODO()
        fun bounded(n: Int) {}
        fun result(): List<Any> = bounded { while (false) { add(1) } }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "val xs: MutableList<Number> = mutableListOf(77)",
        "val xs: MutableList<Any> = mutableListOf(1)",
        "val xs: MutableList<Any?> = mutableListOf(1, \"s\")",
        "val xs: ArrayList<Any> = arrayListOf(1)",
        "val xs: MutableList<Number> = mutableListOf(1, 2L)",
    ])
    func mutableListFactoriesAdoptConformingInvariantTargetElementType(declaration: String) throws {
        let ctx = try semaContext(from: "fun probe() { \(declaration) }", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(declaration): \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "val xs: MutableList<String> = mutableListOf(1)",
        "val xs: ArrayList<String> = arrayListOf(1, \"s\")",
    ])
    func mutableListFactoriesStillRejectNonConformingTargetElementType(declaration: String) throws {
        let ctx = try semaContext(from: "fun probe() { \(declaration) }", expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "\(declaration) must stay a type error")
    }

    @Test
    func nestedLambdaReceiverCallsInferBuilderTypes() throws {
        let ctx = try semaContext(from: """
        interface Attr<T>
        fun probe(a: Attr<*>, v: Any?) {
            val m = buildMap {
                put(a, v)
                run { put(a, v) }
                listOf(1).forEach { put(a, v) }
            }
            val l = buildList {
                listOf(1).forEach { add(v) }
            }
            val s = buildSet {
                listOf(1).map { add(v) }
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "xs.apply { add(1) }",
        "with(xs) { add(1) }",
        "xs.run { add(1) }",
    ])
    func receiverLambdaMutationDoesNotLeakIntoOuterBuilder(receiverCall: String) throws {
        let ctx = try semaContext(from: """
        fun probe() {
            val xs = mutableListOf(1, 2)
            val l = buildList {
                \(receiverCall)
                add("s")
            }
            val element: String = l[0]
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(receiverCall): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nestedSameNamespaceBuilderDoesNotLeakIntoOuterBuilder() throws {
        let ctx = try semaContext(from: """
        fun probe() {
            val l = buildList {
                buildList { add(1) }
                add("s")
                this.add("t")
            }
            val element: String = l[0]
            val s = buildSet {
                buildList { add(1) }
                if (true) this.add("s") else add("t")
            }
            val setElement: String = s.first()
            val m = buildMap {
                buildMap { put(1, 2) }
                buildList { put("other", "x"); add(1) }
                put("k", "v")
                this.put("k2", "v2")
            }
            val key: String = m.keys.first()
            val value: String = m.values.first()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct CollectionBuildersKSP950Tests {
    @Test(arguments: ["action", "4, action"])
    func genericBuildMapForwardingPreservesKeyType(arguments: String) throws {
        let ctx = try semaContext(from: """
        fun <T> gather(action: MutableMap<String, T>.() -> Unit): Map<String, T> = buildMap<String, T>(\(arguments))
        fun <K, V> gatherBoth(action: MutableMap<K, V>.() -> Unit): Map<K, V> = buildMap<K, V>(\(arguments))
        fun concrete(action: MutableMap<String, Int>.() -> Unit): Map<String, Int> = buildMap<String, Int>(\(arguments))
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
            .map { "\($0.code): \($0.message)" }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func buildMapDoesNotWidenInvariantKey() throws {
        let ctx = try semaContext(from: """
        fun invalid(action: MutableMap<String, Int>.() -> Unit): Map<Any, Int> = buildMap<String, Int>(action)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" })
    }

    @Test
    func buildFamilyHasSourceBackedPublicAndInternalOverloads() throws {
        let ctx = try semaContext(from: "fun useBuilders() = buildList { add(1) }", includeStdlib: true)

        let sema = try #require(ctx.sema)
        let packageFQName = ["kotlin", "collections"].map(ctx.interner.intern)
        let sourcePath = "__bundled_kotlin/collections/CollectionBuilders.kt"
        let expected: [(name: String, visibility: Visibility)] = [
            ("buildList", .public),
            ("buildSet", .public),
            ("buildMap", .public),
            ("buildListInternal", .internal),
            ("buildSetInternal", .internal),
            ("buildMapInternal", .internal),
        ]

        for item in expected {
            let sourceSymbols = sema.symbols.lookupAll(
                fqName: packageFQName + [ctx.interner.intern(item.name)]
            ).filter { symbolID in
                guard let symbol = sema.symbols.symbol(symbolID),
                      symbol.kind == .function,
                      let fileID = sema.symbols.sourceFileID(for: symbolID)
                else {
                    return false
                }
                return ctx.sourceManager.path(of: fileID) == sourcePath
            }

            #expect(sourceSymbols.count == 2, "Expected two (item.name) overloads")
            #expect(sourceSymbols.allSatisfy { symbolID in
                guard let symbol = sema.symbols.symbol(symbolID) else { return false }
                return symbol.visibility == item.visibility
                    && !symbol.flags.contains(.synthetic)
                    && sema.symbols.isSourceBackedSymbol(symbolID)
                    && sema.symbols.externalLinkName(for: symbolID) == nil
            })
            #expect(sourceSymbols.allSatisfy { sema.symbols.functionSignature(for: $0) != nil })
            if item.name == "buildMap" || item.name == "buildMapInternal" {
                for symbolID in sourceSymbols {
                    let signature = try #require(sema.symbols.functionSignature(for: symbolID))
                    guard case let .classType(result) = sema.types.kind(of: signature.returnType) else {
                        Issue.record("Expected a Map return type")
                        continue
                    }
                    #expect(result.args.count == 2)
                    for (argument, parameter) in zip(result.args, signature.typeParameterSymbols) {
                        guard case let .invariant(type) = argument,
                              case let .typeParam(typeParameter) = sema.types.kind(of: type) else {
                            Issue.record("buildMap must return Map<K, V> without use-site projections")
                            continue
                        }
                        #expect(typeParameter.symbol == parameter)
                    }
                }
            }
        }
    }
}

@Suite
struct CollectionConstructorArityTests {
    @Test(arguments: [
        #"val a = HashMap<String, Int>("x", 1.5, true)"#,
        #"val a = ArrayList<Int>("x", "y")"#,
        #"val a = HashSet<Int>("x")"#,
        #"val a = LinkedHashSet<Int>("x")"#,
        #"val a = ArrayList<String>("x")"#,
        #"val a = HashMap<String, Int>(mapOf("a" to 1), "extra")"#,
    ])
    func invalidConstructorArgumentsAreRejected(declaration: String) throws {
        let ctx = makeContextFromSource("""
        fun main() {
            \(declaration)
        }
        """, includeStdlib: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error
        }, "Expected a compile error for `\(declaration)`: \(ctx.diagnostics.diagnostics)")
    }

    @Test func validConstructorFormsStillCompile() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val a1 = ArrayList<Int>()
            val a2 = ArrayList<Int>(10)
            val a3 = ArrayList(listOf(1, 2, 3))
            val s1 = HashSet<Int>()
            val s2 = HashSet<Int>(16)
            val s3 = HashSet<Int>(16, 0.5f)
            val s4 = HashSet(listOf("a", "b"))
            val s5 = LinkedHashSet<Int>()
            val s6 = LinkedHashSet<Int>(4)
            val s7 = LinkedHashSet(listOf(7, 8))
            val m1 = HashMap<String, Int>()
            val m2 = HashMap<String, Int>(8)
            val m3 = HashMap<String, Int>(8, 0.5f)
            val m4 = HashMap(mapOf("a" to 1, "b" to 2))
            val m5 = LinkedHashMap<String, Int>()
            val m6 = LinkedHashMap<String, Int>(8)
            val m7 = LinkedHashMap<String, Int>(8, 0.5f)
            val m8 = LinkedHashMap(mapOf("b" to 2))
            val expectedA: ArrayList<String> = ArrayList()
            val expectedM: HashMap<Int, String> = HashMap()
            println("${a1.size}${a2.size}${a3.size}${s1.size}${s2.size}${s3.size}${s4.size}${s5.size}${s6.size}${s7.size}${m1.size}${m2.size}${m3.size}${m4.size}${m5.size}${m6.size}${m7.size}${m8.size}${expectedA.size}${expectedM.size}")
        }
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty,
                "Expected no errors: \(ctx.diagnostics.diagnostics)")
    }

    @Test func userClassNamedArrayListKeepsOwnType() throws {
        let ctx = try semaContext(from: """
        class ArrayList {
            val tag = "user"
        }

        fun make(): ArrayList = ArrayList()
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty,
                "Expected no errors: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let make = try #require(ctx.symbol("make"))
        let signature = try #require(sema.symbols.functionSignature(for: make))
        guard case let .classType(returnClass) = sema.types.kind(of: signature.returnType) else {
            Issue.record("Expected make() to return the user ArrayList class type")
            return
        }
        #expect(sema.symbols.symbol(returnClass.classSymbol)?.fqName == [ctx.interner.intern("ArrayList")])
    }
}

@Suite
struct CollectionInputTypeInferenceTests {
    @Test
    func rejectsMismatchedMapKeysAndListSearchElements() throws {
        let sources = [
            "fun probe() { val m = mapOf(1 to \"a\"); m.containsKey(\"1\") }",
            "fun probe() { val m = mapOf(1 to \"a\"); m.containsKey(1L) }",
            "fun probe() { val m = mapOf(1 to \"a\"); \"1\" in m }",
            "fun probe() { val m = mapOf(1 to \"a\"); m.contains(\"1\") }",
            "fun probe() { val m = mapOf(1 to \"a\"); Pair(1, 2) in m }",
            "fun probe() { val list = listOf(1, 2); list.indexOf(\"1\") }",
            "fun probe() { val list = listOf(1, 2); list.indexOf(1L) }",
            "fun probe() { val list = listOf(1, 2); list.lastIndexOf(\"1\") }",
            "fun probe() { 5 in 1.0..10.0 }",
        ]
        let contents = sources.enumerated().map { index, source in
            "package kuu3452.case\(index)\n\(source)\n"
        }

        try withTemporaryFiles(contents: contents) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            for (index, path) in paths.enumerated() {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(!errors.isEmpty, "Expected to reject case \(index): \(sources[index])")
            }
        }
    }

    @Test
    func keepsMatchingAndSubtypeSearchElementsValid() throws {
        let ctx = try semaContext(from: """
        fun probe() {
            val intMap = mapOf(1 to "a")
            intMap.containsKey(1)
            1 in intMap
            intMap.contains(1)
            intMap[1]
            intMap.get(1)

            val intList = listOf(1, 2)
            intList.indexOf(1)
            intList.lastIndexOf(2)
            1 in intList
            intList.contains(1)

            val intSet = setOf(1, 2)
            1 in intSet
            intSet.contains(1)

            val numberList: List<Number> = listOf<Number>(1, 2)
            numberList.indexOf(1)
            numberList.lastIndexOf(2)

            1.0 in 1.0..10.0
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func genericSetFactoryKeepsItsDeclaredResultDuringOverloadResolution() throws {
        let ctx = try semaContext(from: """
        interface GenericProbe {
            fun <T> probe(values: List<T>): Int
        }
        class CustomProbe : GenericProbe {
            override fun <T> probe(values: List<T>): Int = 7
            fun <T> probe(values: Set<T>): Int = 9
        }
        fun main() { println(CustomProbe().probe(setOf(2))) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func setFactoryRejectsAnIncompatibleExpectedCollectionType() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val values: List<String> = setOf(1)
            println(values)
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected setOf to retain its declared Set result type")
    }
}

@Suite
struct CollectionLiteralParsingTests {

    @Test("A collection literal initializer preserves its local declaration")
    func collectionLiteralInitializerPreservesLocalDeclaration() throws {
        let ctx = try semaContext(from: [
            """
            package collectionLiteralParsing
            fun values(): List<Int> {
                val x = [1, 2, 3]
                return x
            }
            """
        ], includeStdlib: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }
}
