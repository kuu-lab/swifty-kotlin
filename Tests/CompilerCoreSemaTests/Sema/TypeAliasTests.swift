@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct TypeAliasConstructorInferenceTests {
    private func context(_ source: String, includeStdlib: Bool = false) throws -> CompilationContext {
        let ctx = makeCompilationContext(inputs: ["/typealias-constructor.kt"], includeStdlib: includeStdlib)
        _ = ctx.sourceManager.addFile(path: "/typealias-constructor.kt", contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }

    @Test(arguments: [
        "ST<String>(\"O\", \"K\")", "ST(\"O\", \"K\")",
        "TextPayload<Int>(\"x\", 1)", "TextPayload(\"x\", 1)", "TextPayload<Long>(\"x\", 1)",
        "Both<String, Int>(\"x\", 1)", "Fixed(\"O\", \"K\")",
        "Pair<String, Int>(\"x\", 1)", "Reversed<Int, String>(\"x\", 1)",
        "Chained<Int>(\"x\", 1)", "Repeated<String>(\"O\", \"K\")",
    ])
    func validCallsPreserveOwnerArguments(call: String) throws {
        let ctx = try context("""
        class Pair<A, B>(val first: A, val second: B)
        typealias ST<T> = Pair<String, T>
        typealias TextPayload<T> = Pair<String, T>
        typealias Both<X, Y> = Pair<X, Y>
        typealias Fixed = Pair<String, String>
        typealias Reversed<X, Y> = Pair<Y, X>
        typealias Chained<T> = ST<T>
        typealias Repeated<T> = Pair<T, T>
        fun make() = \(call)
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let make = try #require(ctx.symbol("make"))
        let result = try #require(sema.symbols.functionSignature(for: make)).returnType
        guard case let .classType(owner) = sema.types.kind(of: result) else {
            Issue.record("Expected Pair result, got \(sema.types.kind(of: result))")
            return
        }
        let second = call.contains("<Long>") ? sema.types.longType
            : call.contains("1)") ? sema.types.intType : sema.types.stringType
        #expect(owner.args == [.invariant(sema.types.stringType), .invariant(second)])
        let binding = try #require(sema.bindings.callBindings.values.first {
            sema.symbols.symbol($0.chosenCallee)?.kind == .constructor
        })
        #expect(binding.substitutedTypeArguments == [sema.types.stringType, second])
    }

    @Test(arguments: [
        "TextPayload(1, \"K\")", "TextPayload<Int>(\"x\", \"bad\")",
        "TextPayload<String, Int>(\"x\", 1)", "Fixed(1, \"K\")",
        "Fixed<Int>(\"O\", \"K\")", "TextPayload(null, 1)",
    ])
    func invalidCallsRemainRejected(call: String) throws {
        let ctx = try context("""
        class Payload<A, B>(val first: A, val second: B)
        typealias TextPayload<T> = Payload<String, T>
        typealias Fixed = Payload<String, String>
        fun reject() = \(call)
        """)
        #expect(ctx.diagnostics.hasError)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        if call.contains("String, Int>") || call.contains("Fixed<Int>") {
            #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0062" })
        } else {
            #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0062" })
        }
    }

    @Test func originalGenericTypeAliasConstructor2FixtureIsAccepted() throws {
        let ctx = try context("""
        class Pair<T1, T2>(val x1: T1, val x2: T2)

        typealias ST<T> = Pair<String, T>

        fun box(): String {
            val st = ST<String>("O", "K")
            return st.x1 + st.x2
        }
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func partiallyAppliedGenericTypeAliasConstructorsInferTheirRemainingArguments() throws {
        let ctx = try context("""
        fun interface Foo<A, B> { fun invoke(a: A): B }
        typealias TA<K> = Foo<Int, K>
        class Bar<X, Y>(val y: Y) { fun foo(x: X): Y = y }
        typealias TB<M> = Bar<Int, M>

        fun main() {
            TA { "string" }.invoke(20)
            TB("3").foo(3)
        }
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func covariantOwnerCannotWidenFixedConstructorSlot() throws {
        let ctx = try context("""
        class Payload<out A, out B>(val first: A, val second: B)
        typealias TextPayload<T> = Payload<String, T>
        fun reject() = TextPayload(1, "K")
        """)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func explicitAliasTypesContextualizeNestedCallsInOwnerOrder() throws {
        let ctx = try context("""
        class Payload<A, B>(val first: A, val second: B)
        typealias TextPayload<T> = Payload<String, T>
        typealias Reversed<X, Y> = Payload<Y, X>
        fun text(): String = "x"
        fun number(): Int = 1
        fun make() = TextPayload<Int>(text(), number())
        fun reversed() = Reversed<Int, String>(text(), number())
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func explicitAliasArgumentInsideNestedOwnerSlotIsPreserved() throws {
        let ctx = try context("""
        class Box<T>(val value: T)
        class Payload<A, B>(val first: A, val second: B)
        typealias Nested<T> = Payload<String, Box<T>>
        fun make(): Payload<String, Box<Int>> = Nested<Int>("x", Box(1))
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func inferredNullableAndNestedArgumentsRemainConcrete() throws {
        let ctx = try context("""
        class Box<T>(val value: T)
        class Payload<A, B>(val first: A, val second: B)
        typealias NullablePayload<T> = Payload<String, T?>
        typealias NestedPayload<T> = Payload<String, Box<T>>
        fun nullable() = NullablePayload("x", 1)
        fun nested() = NestedPayload("x", Box(1))
        fun checkNullable(): Payload<String, Int?> = nullable()
        fun checkNested(): Payload<String, Box<Int>> = nested()
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let function = try #require(ctx.symbol("nullable"))
        let result = try #require(sema.symbols.functionSignature(for: function)).returnType
        guard case let .classType(owner) = sema.types.kind(of: result) else {
            Issue.record("Expected Payload result")
            return
        }
        #expect(owner.args == [.invariant(sema.types.stringType), .invariant(sema.types.makeNullable(sema.types.intType))])
    }

    @Test func expectedTypeAndNullableSlotKeepAliasMapping() throws {
        let ctx = try context("""
        class Payload<A, B>(val first: A, val second: B)
        typealias TextPayload<T> = Payload<String, T>
        typealias NullableText<T> = Payload<String?, T>
        fun expected(): Payload<String, Int> = TextPayload("x", 1)
        fun nullable(): Payload<String?, Int> = NullableText(null, 1)
        fun <T> generic(value: T): Payload<String, T> = TextPayload("x", value)
        fun direct(): Payload<String, String> = Payload<String, String>("O", "K")
        fun directWide(): Payload<Any, String> = Payload("O", "K")
        fun full(): Payload<String, String> = Both<String, String>("O", "K")
        fun fixed(): Payload<String, String> = Fixed("O", "K")
        typealias Both<X, Y> = Payload<X, Y>
        typealias Fixed = Payload<String, String>
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: ["Bounded<Int>(\"x\", 1)", "Bounded(\"x\", 1)"])
    func underlyingUpperBoundRemainsEnforced(call: String) throws {
        let ctx = try context("""
        class Payload<A, B : String>(val first: A, val second: B)
        typealias Bounded<T> = Payload<String, T>
        fun reject() = \(call)
        """)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-BOUND" })
    }

    @Test(arguments: ["Int", "Any"])
    func expectedTypeCannotReplaceFixedSlot(expectedFirst: String) throws {
        let ctx = try context("""
        class Payload<A, B>(val first: A, val second: B)
        typealias TextPayload<T> = Payload<String, T>
        fun reject(): Payload<\(expectedFirst), String> = TextPayload("x", "K")
        """)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func validUnderlyingUpperBoundIsAccepted() throws {
        let ctx = try context("""
        class Payload<A, B : String>(val first: A, val second: B)
        typealias Bounded<T> = Payload<String, T>
        fun make() = Bounded<String>("O", "K")
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func privateUnderlyingConstructorRemainsInvisible() throws {
        let ctx = try context("""
        class Payload<A, B> private constructor(val first: A, val second: B)
        typealias TextPayload<T> = Payload<String, T>
        fun reject() = TextPayload<Int>("x", 1)
        """)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func arrayTypeAliasConstructorsResolveWithoutPrivateAccessError() throws {
        let ctx = try context("""
        typealias BoolArray = Array<Boolean>
        typealias IArray = IntArray
        typealias MyArray<T> = Array<T>

        fun box(): String {
            val ba = BoolArray(1) { true }
            if (!ba[0]) return "Fail #1"

            val ia = IArray(1) { 42 }
            if (ia[0] != 42) return "Fail #2"

            val ma = MyArray<Int>(1) { 42 }
            if (ma[0] != 42) return "Fail #2"

            return "OK"
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func privateArrayTypeAliasConstructorRejectsCrossFileAccess() throws {
        let ctx = makeCompilationContext(
            inputs: ["/file1.kt", "/file2.kt"],
            includeStdlib: true
        )
        _ = ctx.sourceManager.addFile(
            path: "/file1.kt",
            contents: Data("package test\nprivate typealias PrivateArray<T> = Array<T>\n".utf8)
        )
        _ = ctx.sourceManager.addFile(
            path: "/file2.kt",
            contents: Data("package test\nfun test() { val a = PrivateArray<Int>(1) { 42 } }\n".utf8)
        )
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0040" })
    }

    @Test func inferredGenericArrayTypeAliasConstructorResolves() throws {
        let ctx = try context("""
        typealias MyArray<T> = Array<T>
        fun test() {
            val ma = MyArray(1) { 42 }
            val str = MyArray(1) { "hello" }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct TypeAliasCycleValidationTests {
    @Test
    func diagnosticsPointToRecursiveAliasDeclarations() throws {
        let code = "KSWIFTK-SEMA-ALIAS-CYCLE"
        let ctx = try semaContext(from: """
        class Box<T>
        typealias SelfAlias = SelfAlias
        typealias First = Second
        typealias Second = First
        typealias OutAlias = Box<out OutAlias>
        typealias InAlias = Box<in InAlias>
        typealias InvariantAlias = Box<InvariantAlias>
        typealias StarAlias = Box<*>
        """, expecting: [.error(code, containing: "Cyclic typealias definition detected.", count: 6)],
            includeStdlib: false)
        let diagnostics = ctx.diagnosticsWithCode(code, severity: .error)
        #expect(diagnostics.compactMap {
            $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        } == [2, 3, 4, 5, 6, 7])
    }

    @Test
    func detectsCyclesInReflectionAndEnclosingTypeArguments() throws {
        let code = "KSWIFTK-SEMA-ALIAS-CYCLE"
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        class Outer<T> { inner class Inner }
        typealias Reflected = KClass<Reflected>
        typealias Enclosing = Outer<Enclosing>.Inner
        """, expecting: [.error(code, count: 2)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode(code).compactMap {
            $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        } == [3, 4])
    }

    @Test
    func detectsCyclesInFunctionReceivers() throws {
        let code = "KSWIFTK-SEMA-ALIAS-CYCLE"
        let ctx = try semaContext(from: """
        typealias RecursiveReceiver = RecursiveReceiver.() -> Unit
        typealias RegularReceiver = String.() -> Unit
        """, expecting: [.error(code, count: 1)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode(code).compactMap {
            $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        } == [1])
    }

    @Test
    func sharedAcyclicAliasesKeepTheirSymbolsAndExpandedTypes() throws {
        let ctx = try semaContext(from: """
        class Leaf
        class PairBox<A, B>
        typealias Shared = PairBox<Left, Right>
        typealias Left = Root
        typealias Right = Root
        typealias Root = Leaf
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let leaf = try #require(ctx.symbol("Leaf"))
        let pairBox = try #require(ctx.symbol("PairBox"))
        func aliasType(_ name: String) throws -> TypeID {
            let id = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
            #expect(sema.symbols.symbol(id)?.kind == .typeAlias)
            return try #require(sema.symbols.typeAliasUnderlyingType(for: id))
        }
        let leafType = sema.types.make(.classType(ClassType(classSymbol: leaf, args: [], nullability: .nonNull)))
        for name in ["Left", "Right", "Root"] {
            #expect(try aliasType(name) == leafType)
        }
        let pairType = sema.types.make(.classType(ClassType(
            classSymbol: pairBox,
            args: [.invariant(leafType), .invariant(leafType)],
            nullability: .nonNull
        )))
        #expect(try aliasType("Shared") == pairType)
    }

    @Test
    func detectsCyclesThroughSharedIntersectionsAndKeepsStarEnclosingArgumentsAcyclic() {
        let types = TypeSystem()
        let first = SymbolID(rawValue: 3)
        let second = SymbolID(rawValue: 17)
        let dependent = SymbolID(rawValue: 42)
        let acyclic = SymbolID(rawValue: 70)
        let nominal = SymbolID(rawValue: 99)
        func reference(_ symbol: SymbolID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: symbol, nullability: .nonNull)))
        }
        let toFirst = reference(first)
        let toSecond = reference(second)
        let sharedIntersection = types.make(.intersection([types.anyType, toSecond]))
        let enclosing = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.star], enclosingTypeArgs: [.invariant(sharedIntersection)],
            nullability: .nonNull
        )))
        let onlyStars = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.star], enclosingTypeArgs: [.star], nullability: .nonNull
        )))
        let aliases = [(first, enclosing), (second, toFirst), (dependent, sharedIntersection), (acyclic, onlyStars)]
        #expect(LeanParser.typeAliasCycles(aliases: aliases, types: types) == [0, 1, 2])
    }

    @Test
    func bridgeHandlesLongChainsAndManyRootsThatShareOneType() {
        let types = TypeSystem()
        let ids = (0 ..< 8_192).map { SymbolID(rawValue: Int32($0)) }
        let references = ids.map { types.make(.classType(ClassType(classSymbol: $0, nullability: .nonNull))) }
        var aliases = Array(zip(ids.dropLast(), references.dropFirst()))
        aliases.append((ids[ids.count - 1], types.anyType))
        let shared = types.make(.intersection([types.anyType, references[0]]))
        let dependents = (8_192 ..< 8_256).map { (SymbolID(rawValue: Int32($0)), shared) }
        aliases.append(contentsOf: dependents)
        #expect(LeanParser.typeAliasCycles(aliases: aliases, types: types) == [])

        aliases[ids.count - 1].1 = references[0]
        #expect(LeanParser.typeAliasCycles(aliases: aliases, types: types) == Array(aliases.indices))
    }

    @Test
    func generatedScanRejectsInvalidTypeTables() {
        let invalidTables: [[UInt64]] = [
            [],
            [1, 1, 17, 0, 17, 0],
            [1, 1, 17, 1, 17, 1],
            [1, 1, 17, 1, 17, 1, 2],
            [2, 1, 17, 1, 17, 1, 0, 0],
            [1, 1, 17, 1, 0, 0, 0],
        ]
        for words in invalidTables {
            let result = LeanParser.runScan(TypeAliasCyclesInput(words: words))
            #expect(result?.valid == 0)
            #expect(result?.cyclic == [])
        }
    }
}

@Suite
struct TypeAliasOptInTests {
    @Test(arguments: [false, true], ["WARNING", "ERROR"])
    func typeUsesAndDirectConstructorsRequireOptIn(usingKklib: Bool, level: String) throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.\(level))
        @Target(AnnotationTarget.CLASS, AnnotationTarget.TYPEALIAS)
        annotation class Marker
        @Marker class Box
        typealias UnoptedAlias = Box
        @OptIn(Marker::class) typealias Alias = Box
        fun inferred() { Alias() }
        fun typed(): Alias = Alias()
        fun direct() { Box() }
        val typedValue: Box = Box()
        @OptIn(Marker::class) fun safe(): Alias = Box()
        """
        let context = try check(source, usingKklib: usingKklib)
        let diagnostics = context.diagnostics.diagnostics
        #expect(diagnostics.count == 5, "\(diagnostics)")
        #expect(diagnostics.allSatisfy {
            $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.message.contains("Marker")
                && $0.severity == (level == "ERROR" ? .error : .warning)
        })
        let expectedSites = [
            "typealias UnoptedAlias", "fun typed", "Box() }",
            "val typedValue", "Box()\n@OptIn",
        ]
        let expectedOffsets = try expectedSites.map { site in
            let start = try #require(source.range(of: site)).lowerBound
            return source[..<start].utf8.count
        }
        #expect(Set(diagnostics.compactMap { $0.primaryRange?.start.offset }) == Set(expectedOffsets))
    }

    @Test(arguments: [false, true])
    func aliasAndConstructorMarkersRemainRequired(usingKklib: Bool) throws {
        let source = """
        @RequiresOptIn
        @Target(AnnotationTarget.CLASS, AnnotationTarget.TYPEALIAS)
        annotation class ClassMarker
        @RequiresOptIn
        @Target(AnnotationTarget.CONSTRUCTOR)
        annotation class ConstructorMarker
        @ClassMarker class Box @ConstructorMarker constructor()
        @OptIn(ClassMarker::class) typealias Alias = Box
        @OptIn(ClassMarker::class) typealias Chain = Alias
        @ClassMarker typealias MarkedAlias = Box
        fun aliasCall() { Alias() }
        fun chainCall() { Chain() }
        fun markedCall() { MarkedAlias() }
        fun directCall() { Box() }
        @OptIn(ClassMarker::class, ConstructorMarker::class)
        fun safe() { Alias(); Chain(); MarkedAlias(); Box() }
        """
        let context = try check(source, usingKklib: usingKklib)
        let diagnostics = context.diagnostics.diagnostics
        #expect(diagnostics.count == 6, "\(diagnostics)")
        #expect(diagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .error })
        #expect(diagnostics.filter { $0.message.contains("'ClassMarker'") }.count == 2)
        #expect(diagnostics.filter { $0.message.contains("'ConstructorMarker'") }.count == 4)
    }

    private func check(_ source: String, usingKklib: Bool) throws -> CompilationContext {
        if usingKklib {
            TestStdlibCache.shared.prepare()
            let path = try #require(CompilerOptions.defaultStdlibLibraryPath)
            try #require(FileManager.default.fileExists(atPath: path + "/manifest.json"))
        }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(
            inputs: [path],
            includeStdlib: usingKklib,
            allowDefaultStdlibLibrary: usingKklib
        )
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(context)
        return context
    }
}
