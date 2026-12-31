@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PrimitiveRangeReceiverIdentityTests {
    private let scalar = """
    package scalar

    fun Int.toList(): Int = this
    fun Int.take(n: Int): Int = this + n
    fun Int.drop(n: Int): Int = this + n
    fun Int.sorted(): Int = this
    fun Int.first(): String = "bad"
    val Int.start: String get() = "bad"
    """

    @Test
    func unavailableMembersStayUnavailableWithOrWithoutScalarExtensions() throws {
        let uses = """
        fun take(): List<Int> = (1..3).take(1)
        fun drop(): List<Int> = (1..3).drop(1)
        fun sorted(): List<Int> = (1..3).sorted()
        """
        for sources in [[uses], [scalar, "import scalar.*\n" + uses]] {
            _ = try semaContext(from: sources, expecting: [.error("KSWIFTK-SEMA-0024", count: 3)])
        }
        _ = try semaContext(from: [scalar, """
        import scalar.*
        fun all(): Int = 1.toList() + 1.take(2) + 1.drop(2) + 1.sorted()
        fun call(): String = 1.first()
        fun prop(): String = 1.start
        """])
    }

    @Test
    func aRangeCannotBindItsElementExtensionsThroughLocalsOrSafeCalls() throws {
        _ = try semaContext(from: """
        fun Int.trace(): Int = this
        fun Long.trace(): Long = this
        fun Char.trace(): Char = this
        fun UInt.trace(): UInt = this
        fun ULong.trace(): ULong = this
        val Int.bad: Int get() = this
        fun signed() = (1..2 step 1).trace()
        fun open() = (1L..<2L).trace()
        fun unsigned() = (1u..2u).trace()
        fun wide() = (1uL..2uL).trace()
        fun chars() = ('a'..'c').trace()
        fun descending() = ('c' downTo 'a' step 2).trace()
        fun saved(): Int { val range = 1..3; return range.bad }
        fun nullable() = (if (true) 1..3 else null)?.trace()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 8)])
    }

    @Test
    func realInheritedMembersAndApplicableExtensionsWin() throws {
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            open class IntProgression {
                val mark: String get() = "member"
                fun trace(): String = mark
            }
            class IntRange : IntProgression()
            fun IntProgression.show(): String = mark
            """,
            """
            import kotlin.ranges.*
            fun Int.trace(): Int = this
            val Int.mark: Int get() = this
            fun Int.show(): Int = this
            fun member(): String = (1..3).trace()
            fun property(): String = (1..3).mark
            fun extension(): String = (1..3).show()
            fun safe(r: IntRange?): String? = r?.trace()
            fun ordinary(): Int = 1.trace()
            """,
        ])
    }

    @Test(arguments: [false, true])
    func rawAndLoweredCallsConsumeTheFactoryResult(lowered: Bool) throws {
        let sources = [scalar, """
        import scalar.*
        fun list(): List<Int> = (1..3).toList()
        fun head(): Int = (1..3).first()
        fun start(): Int = (1..3).start
        fun unsignedStepped() = (1u..3u step 2).forEach { }
        fun ulongStepped() = (1uL..3uL step 2L).forEach { }
        """]
        let ctx = try lowered ? loweringContext(from: sources) : kirContext(from: sources)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        #expect(ctx.symbol("kotlin.ranges.IntRange") == nil)
        for (function, factory, consumer, kind) in [
            ("list", "__kk_op_rangeTo", "__kk_range_toList", MemberDispatchReceiverKind.intRange),
            ("head", "__kk_op_rangeTo", "__kk_range_first_orThrow", .intRange),
            ("start", "__kk_op_rangeTo", "__kk_range_first", .intRange),
            ("unsignedStepped", "__kk_uint_step", "__kk_uint_range_forEach", .uintProgression),
            ("ulongStepped", "__kk_ulong_step", "__kk_ulong_range_forEach", .ulongProgression),
        ] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let receiver = try #require(body.compactMap { instruction -> KIRExprID? in
                guard case let .call(_, name, _, result, _, _, _, _) = instruction,
                      ctx.interner.resolve(name) == factory else { return nil }
                return result
            }.first)
            let type = try #require(module.arena.exprType(receiver))
            #expect(MemberRuntimeDispatch.rangeReceiverKind(for: type, sema: sema, interner: ctx.interner) == kind)
            #expect(body.contains { instruction in
                guard case let .call(symbol, name, args, _, _, _, _, _) = instruction else { return false }
                return symbol == nil && ctx.interner.resolve(name) == consumer && args.first == receiver
            })
        }
    }


    @Test
    func privateRangeCarrierDoesNotInventAnEdgeToARealProgressionDeclaration() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            open class IntProgression
            """,
            """
            fun range() = 1..3
            """,
        ])
        let sema = try #require(ctx.sema)
        let function = try #require(ctx.symbol("range"))
        let progression = try #require(ctx.symbol("kotlin.ranges.IntProgression"))
        let type = try #require(sema.symbols.functionSignature(for: function)).returnType
        guard case let .classType(carrier) = sema.types.kind(of: type) else {
            Issue.record("Expected a private range carrier")
            return
        }
        #expect(sema.symbols.isRangeCarrier(carrier.classSymbol))
        #expect(ctx.symbol("kotlin.ranges.IntRange") == nil)
        #expect(!sema.symbols.isRangeCarrier(progression))
        #expect(sema.symbols.directSupertypes(for: carrier.classSymbol).isEmpty)
        #expect(sema.types.directNominalSupertypes(for: carrier.classSymbol).isEmpty)
        #expect(!sema.types.isSubtype(type, sema.types.make(.classType(ClassType(classSymbol: progression)))))
    }

}
