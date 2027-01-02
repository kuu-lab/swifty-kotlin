import RuntimeABI
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceFilterNotNullDeclarationTests {
    private let declaration = """
    fun <T : Any> Sequence<T?>.filterNotNull(): Sequence<T> = this as Sequence<T>
    """

    @Test
    func filterNotNullRequiresADeclaration() throws {
        #expect(StdlibSurfaceSpec.collectionHOFMember(ownerKind: .sequence, memberName: "filterNotNull", arity: 0) == nil)
        _ = try semaContext(from: """
        fun direct(values: Sequence<Int?>) = values.filterNotNull()
        fun safe(values: Sequence<Int?>?) = values?.filterNotNull<Int>()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "filterNotNull", count: 2)],
            includeStdlib: false)
    }

    @Test
    func declaredTypeArgumentsProduceNonNullableElements() throws {
        let ctx = try kirContext(from: """
        \(declaration)
        fun inferred(values: Sequence<Int?>): Sequence<Int> = values.filterNotNull()
        fun safe(values: Sequence<Int?>?): Sequence<Int>? = values?.filterNotNull<Int>()
        fun widened(values: Sequence<Int?>): Sequence<Any> = values.filterNotNull<Any>()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let selected = try findKIRFunction(named: "filterNotNull", in: module, interner: ctx.interner)
        let bindings = sema.bindings.callBindings.values.filter { $0.chosenCallee == selected.symbol }
        #expect(bindings.filter { $0.substitutedTypeArguments == [sema.types.intType] }.count == 2)
        #expect(bindings.filter { $0.substitutedTypeArguments == [sema.types.anyType] }.count == 1)
        for name in ["inferred", "safe", "widened"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = kirCalls(to: selected.symbol, in: body)
            try #require(calls.count == 1)
            #expect(calls[0].arguments.count == 1)
            #expect(!extractCallees(from: body, interner: ctx.interner).contains("kk_sequence_filterNotNull"))
        }
    }

    @Test
    func declaredBoundAndReceiverRejectInvalidArguments() throws {
        _ = try semaContext(from: """
        \(declaration)
        fun nullable(values: Sequence<Int?>) = values.filterNotNull<Int?>()
        fun unrelated(values: Sequence<Int?>) = values.filterNotNull<String>()
        fun extra(values: Sequence<Int?>) = values.filterNotNull(1)
        """, expecting: [
            .error("KSWIFTK-SEMA-BOUND", containing: "upper bound"),
            .error("KSWIFTK-TYPE-0001", containing: "Int <: String"),
            .error("KSWIFTK-SEMA-0002", containing: "No viable overload"),
        ], includeStdlib: false)
    }
}
