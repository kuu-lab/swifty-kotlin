@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ForwardObjectPropertyInferenceTests {
    @Test(arguments: [false, true])
    func objectSupertypeResolvesAcrossFiles(declarationsFirst: Bool) throws {
        let use = """
        package sample
        fun consumeString(): Sink<String> = completion
        """
        let declarations = """
        package sample
        interface Sink<in T> { fun consume(value: T): Int }
        internal val completion = object : Sink<Any?> {
            override fun consume(value: Any?): Int = 42
        }
        """
        let sources = declarationsFirst ? [declarations, use] : [use, declarations]
        try expectNoErrors(sources: sources)
    }

    @Test
    func objectBodyWaitsForDeclarationOrderDependencies() throws {
        let source = """
        interface Sink<in T> { fun consume(value: T): Int }
        fun use(): Sink<String> = completion
        fun makeAnswer() = 42
        private val answer = makeAnswer()
        private val completion = object : Sink<Any?> {
            override fun consume(value: Any?): Int = answer
        }
        """
        try expectNoErrors(sources: [source])
    }

    @Test(arguments: ["completion.answer()", "completion.answer"])
    func objectSpecificMembersRetainDemandInference(access: String) throws {
        let member = access.hasSuffix("()") ? "fun answer(): Int = 42" : "val answer = 42"
        let source = """
        fun typedUse(): Int = inferredUse()
        fun inferredUse() = \(access)
        private val completion = object {
            \(member)
        }
        """
        try expectNoErrors(sources: [source])
    }

    @Test
    func predeclaredObjectStillChecksItsBodyOnce() throws {
        let source = """
        interface Sink<in T> { fun consume(value: T): Int }
        fun use(): Sink<String> = completion
        private val completion = object : Sink<Any?> {
            override fun consume(value: Any?): Int = "wrong"
        }
        """
        let context = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: false)
        let errors = context.errorDiagnostics
        #expect(errors.count == 1, "\(errors.map { "\($0.code): \($0.message)" })")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0469")
    }

    @Test
    func objectLiteralGetterReadsLaterInferredLazyProperty() throws {
        let source = """
        interface Lazy<out T> {
            operator fun getValue(thisRef: Any?, property: Any?): T
        }
        class LazyImpl<T>(private val value: T) : Lazy<T> {
            override fun getValue(thisRef: Any?, property: Any?): T = value
        }
        fun <T> lazy(initializer: () -> T): Lazy<T> = LazyImpl(initializer())

        fun demo(): Int = object {
            val first get() = later
            val later by lazy { 41 }
        }.first
        """
        try expectNoErrors(sources: [source])
    }

    @Test
    func objectLiteralLazyPrecheckWaitsForExplicitMemberReceiver() throws {
        let source = """
        interface Lazy<out T> {
            operator fun getValue(thisRef: Any?, property: Any?): T
        }
        class LazyImpl<T>(private val value: T) : Lazy<T> {
            override fun getValue(thisRef: Any?, property: Any?): T = value
        }
        fun <T> lazy(initializer: () -> T): Lazy<T> = LazyImpl(initializer())

        fun demo(): Int = object {
            val base get() = if (true) 41 else 42
            val result by lazy { this.base }
        }.result
        """
        try expectNoErrors(sources: [source])
    }

    @Test
    func objectLiteralLazyPrecheckValidatesDelegateArguments() throws {
        let source = """
        interface Lazy<out T> {
            operator fun getValue(thisRef: Any?, property: Any?): T
        }
        class LazyImpl<T>(private val value: T) : Lazy<T> {
            override fun getValue(thisRef: Any?, property: Any?): T = value
        }
        enum class LazyThreadSafetyMode { NONE, SYNCHRONIZED }
        fun <T> lazy(initializer: () -> T): Lazy<T> = LazyImpl(initializer())
        fun <T> lazy(mode: LazyThreadSafetyMode, initializer: () -> T): Lazy<T> = LazyImpl(initializer())

        fun demo(): Int = object {
            val mode get() = if (true) LazyThreadSafetyMode.NONE else LazyThreadSafetyMode.SYNCHRONIZED
            val result by lazy(mode = mode) { 41 }
        }.result
        """
        try expectNoErrors(sources: [source])
    }

    private func expectNoErrors(sources: [String]) throws {
        let context = try semaContext(from: sources, includeStdlib: false)
        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")
    }
}

@Suite
struct ForwardObjectComputedPropertyInferenceTests {
    @Test
    func issueReproducerResolvesComputedPropertyBeforeConsumer() throws {
        let ctx = makeContext(["""
        class Consumer { fun read(): Int = Chain.value }
        object Chain { val value = Later.value + 1 }
        object Later { val value = 41 }
        class ClassOwner { object Nested { val value = 41 } }
        interface InterfaceOwner { object Nested { val value = 42 } }
        object ObjectOwner { object Nested { val value = 43 } }
        fun classNested(): Int = ClassOwner.Nested.value
        fun interfaceNested(): Int = InterfaceOwner.Nested.value
        fun objectNested(): Int = ObjectOwner.Nested.value
        fun main() { println(Consumer().read()) }
        // Keep the Sema fixture independent of bundled stdlib checking.
        fun println(value: Int) {}
        """])
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for owner in ["Chain", "Later"] {
            let property = try #require(sema.symbols.lookup(
                fqName: [owner, "value"].map(ctx.interner.intern)
            ))
            #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
        }
        for owner in ["ClassOwner", "InterfaceOwner", "ObjectOwner"] {
            let property = try #require(sema.symbols.lookup(
                fqName: [owner, "Nested", "value"].map(ctx.interner.intern)
            ))
            #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
        }
    }

    @Test(arguments: [true, false])
    func computedObjectChainResolvesAcrossFileOrders(consumerFirst: Bool) throws {
        let use = """
        import model.Chain
        fun read(): Int = Chain.value
        fun text(): String = Chain.text
        fun difference(): Int = Chain.difference
        fun product(): Int = Chain.product
        fun quotient(): Int = Chain.quotient
        fun remainder(): Int = Chain.remainder
        """
        let chain = """
        package model
        object Chain {
            val value = Middle.value + 1
            val text = Later.text + "!"
            val difference = Later.value - 1
            val product = Later.value * 2
            val quotient = Later.value / 2
            val remainder = Later.value % 3
        }
        object Middle { val value = Later.value + 1 }
        """
        let later = """
        package model
        object Later {
            val value = 40
            val text = "forward"
        }
        """
        let ctx = makeContext(consumerFirst ? [use, chain, later] : [later, chain, use])
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for (name, type) in [("value", sema.types.intType), ("text", sema.types.stringType),
                             ("difference", sema.types.intType), ("product", sema.types.intType),
                             ("quotient", sema.types.intType), ("remainder", sema.types.intType)] {
            let property = try #require(sema.symbols.lookup(
                fqName: ["model", "Chain", name].map(ctx.interner.intern)
            ))
            #expect(sema.symbols.propertyType(for: property) == type)
        }
    }

    @Test
    func constructorParameterShadowsObjectName() throws {
        let ctx = makeContext(["""
        class Payload(val value: String)
        class Holder(Later: Payload) { val value = Later.value + "!" }
        object Later { val value = 41 }
        fun read(holder: Holder): String = holder.value
        """])
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("Holder.value"))
        #expect(sema.symbols.propertyType(for: property) == sema.types.stringType)
    }

    @Test
    func wrongConsumerTypeKeepsTypeDiagnostic() throws {
        let ctx = makeContext(["""
        fun read(): String = Chain.value
        object Chain { val value = Later.value + 1 }
        object Later { val value = 41 }
        """])
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" })
    }

    @Test
    func cyclicObjectPropertiesDoNotFabricateIntegerType() throws {
        let ctx = makeContext(["""
        fun read(): Int = Chain.value
        object Chain { val value = Later.value }
        object Later { val value = Chain.value }
        """])
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" })
        let sema = try #require(ctx.sema)
        for owner in ["Chain", "Later"] {
            let property = try #require(sema.symbols.lookup(
                fqName: [owner, "value"].map(ctx.interner.intern)
            ))
            #expect(sema.symbols.propertyType(for: property) != sema.types.intType)
        }
    }

    private func makeContext(_ sources: [String]) -> CompilationContext {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let paths = sources.indices.map { directory.appendingPathComponent("input\($0).kt").path }
        let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
        for (path, source) in zip(paths, sources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        return ctx
    }
}

@Suite
struct CrossFileCompanionPropertyInferenceTests {
    // Unchanged Point2D.kt from tginsberg/advent-2023-kotlin, revision
    // 0d5732508025a7e340366594c879b99fe6e7cbf0, plus the KUU-1921 consumer.
    private static let pointSource = """
    package com.ginsberg.advent2023

    import kotlin.math.absoluteValue

    data class Point2D(val x: Int, val y: Int) {
        fun neighbors(): Set<Point2D> =
            setOf(
                this + NORTH_WEST,
                this + NORTH,
                this + NORTH_EAST,
                this + WEST,
                this + EAST,
                this + SOUTH_WEST,
                this + SOUTH,
                this + SOUTH_EAST
            )

        fun cardinalNeighbors(): Set<Point2D> =
            setOf(
                this + NORTH,
                this + EAST,
                this + SOUTH,
                this + WEST
            )

        fun distanceTo(other: Point2D): Int =
            (x - other.x).absoluteValue + (y - other.y).absoluteValue

        operator fun minus(other: Point2D): Point2D =
            Point2D(x - other.x, y - other.y)

        operator fun plus(other: Point2D): Point2D =
            Point2D(x + other.x, y + other.y)

        operator fun times(amount: Int): Point2D =
            Point2D(x * amount, y * amount)

        companion object {
            val ORIGIN = Point2D(0, 0)
            val NORTH = Point2D(0, -1)
            val EAST = Point2D(1, 0)
            val SOUTH = Point2D(0, 1)
            val WEST = Point2D(-1, 0)
            val NORTH_WEST = NORTH + WEST
            val NORTH_EAST = NORTH + EAST
            val SOUTH_WEST = SOUTH + WEST
            val SOUTH_EAST = SOUTH + EAST
        }
    }
    """.replacingOccurrences(of: "\n", with: "\r\n")
    private static let consumerSource = """
    import com.ginsberg.advent2023.Point2D
    class Solver {private val moves:Map<Pair<Char,Point2D>,Point2D> = mapOf(('|' to Point2D.NORTH) to Point2D.NORTH,('-' to Point2D.EAST) to Point2D.EAST);fun count()=moves.size}
    fun main(){println(Solver().count())}
    """ + "\n"

    @Test(arguments: [true, false])
    func pointMapKeepsNominalCompanionTypesInEitherFileOrder(consumerFirst: Bool) throws {
        let sources = consumerFirst
            ? [Self.consumerSource, Self.pointSource]
            : [Self.pointSource, Self.consumerSource]
        let ctx = try semaContext(from: sources, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let point = try #require(ctx.symbol("com.ginsberg.advent2023.Point2D"))
        let pointType = sema.types.make(.classType(ClassType(
            classSymbol: point, args: [], nullability: .nonNull
        )))
        let companion = try #require(sema.symbols.companionObjectSymbol(for: point))
        let companionName = try #require(sema.symbols.symbol(companion)).fqName
        for name in ["ORIGIN", "NORTH", "EAST", "SOUTH", "WEST"] {
            let property = try #require(sema.symbols.lookup(
                fqName: companionName + [ctx.interner.intern(name)]
            ))
            #expect(sema.symbols.propertyType(for: property) == pointType)
        }
        let consumerFile = try #require(ast.files.first { $0.packageFQName.isEmpty })
        let directions = Set(["NORTH", "EAST"].map(ctx.interner.intern))
        let references = sema.bindings.exprTypes.keys.filter { exprID in
            guard ast.arena.exprRange(exprID)?.start.file == consumerFile.fileID,
                  case let .memberCall(_, name, _, _, _)? = ast.arena.expr(exprID)
            else { return false }
            return directions.contains(name) && !ast.arena.isExplicitCall(exprID)
        }
        #expect(references.count == 4)
        for reference in references {
            #expect(sema.bindings.exprType(for: reference) == pointType)
        }
    }

    @Test(arguments: [true, false])
    func namedNestedCompanionUsesItsOwnScope(consumerFirst: Bool) throws {
        let use = """
        package consumer
        import model.Outer
        fun direction(): Outer.Point = Outer.Point.UP
        """
        let declarations = """
        package model
        class Outer {
            class Point(val x: Int, val y: Int) {
                companion object Directions {
                    private val offset = -1
                    val UP = Point(y = offset, x = 0)
                }
            }
        }
        """
        let sources = consumerFirst ? [use, declarations] : [declarations, use]
        _ = try SemaFixture(surface: "nested named companion inference across files", includeStdlib: true).make(sources: sources)
    }

    @Test
    func nonInnerNestedPropertyDoesNotCaptureAnInheritedOuterReceiver() throws {
        let source = """
        val offset: Int = 1
        open class Base { val offset: String = "outer" }
        class Outer : Base() {
            class Nested { val value = offset }
        }
        fun value(): Int = Outer.Nested().value
        """
        let (sema, interner) = try SemaFixture(surface: "static nested property receiver scope", includeStdlib: true).make(source: source)
        let property = try #require(sema.symbols.lookup(
            fqName: ["Outer", "Nested", "value"].map(interner.intern)
        ))
        #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
    }

    @Test
    func inheritedUnresolvedMemberDoesNotUseATopLevelNamesType() throws {
        let source = """
        val offset: Int = 1
        open class Base { val offset = if (true) "north" else "south" }
        object Directions : Base() { val value = offset }
        fun value(): String = Directions.value
        """
        let (sema, interner) = try SemaFixture(surface: "unresolved inherited property precheck", includeStdlib: true).make(source: source)
        let property = try #require(sema.symbols.lookup(
            fqName: ["Directions", "value"].map(interner.intern)
        ))
        #expect(sema.symbols.propertyType(for: property) == sema.types.stringType)
    }

    @Test(arguments: [true, false])
    func wrongCompanionTypeStillReportsAnError(consumerFirst: Bool) throws {
        let use = """
        import model.Point
        fun direction(): String = Point.UP
        """
        let declarations = """
        package model
        class Point(val x: Int, val y: Int) {
            companion object { val UP = Point(0, -1) }
        }
        """
        let sources = consumerFirst ? [use, declarations] : [declarations, use]
        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" })
    }

    @Test(arguments: [true, false])
    func invalidCompanionConstructorArgumentsKeepTheirDiagnostic(consumerFirst: Bool) throws {
        let use = """
        import model.Point
        fun direction(): Point = Point.UP
        """
        let declarations = """
        package model
        class Point(val x: Int, val y: Int) {
            companion object { val UP = Point("north", 0) }
        }
        """
        let sources = consumerFirst ? [use, declarations] : [declarations, use]
        let ctx = try semaContext(from: sources, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let declarationFile = try #require(ast.files.first {
            $0.packageFQName == [ctx.interner.intern("model")]
        })
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.primaryRange?.start.file == declarationFile.fileID
        })
    }

    @Test(arguments: [true, false])
    func cyclicCompanionPropertiesDoNotFabricateAnIntegerType(consumerFirst: Bool) throws {
        let use = """
        import model.Point
        fun direction(): Int = Point.FIRST
        """
        let declarations = """
        package model
        class Point {
            companion object {
                val FIRST = SECOND
                val SECOND = FIRST
            }
        }
        """
        let sources = consumerFirst ? [use, declarations] : [declarations, use]
        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" })
        let sema = try #require(ctx.sema)
        for name in ["FIRST", "SECOND"] {
            let property = try #require(sema.symbols.lookup(
                fqName: ["model", "Point", "Companion", name].map(ctx.interner.intern)
            ))
            #expect(sema.symbols.propertyType(for: property) != sema.types.intType)
        }
    }
}
