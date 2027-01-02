#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing

@Suite struct JVMProjectedReferenceGrammarTests {
    @Test(arguments: [
        ("Box<*>::get", true),
        ("Box<out CharSequence>::get", true),
        ("Sink<in String>::put", true),
        ("Pair<*, out List<String?>>::first", true),
        ("Box<out String?>::`when`", true),
        ("Box<List<*>>::get", true),
        ("Box<*,>::get", false),
        ("Box<in >::get", false),
        ("Box<out *>::get", false),
        ("Box<* >::", false),
        ("Box<*>::1", false),
        ("Box<*>::get.", false),
        ("Box<*>::class", false),
        ("Box<out String>::class", false),
        ("Box<*>()", false),
        ("make<out String>()", false),
        ("make<*> { 1 }", false),
        ("Box<*>?::get", false),
        ("Outer.Box<*>::get", true),
        ("Outer.Box<out CharSequence>::get", true),
        ("pkg.Outer.Box<List<*>>::get", true),
        ("Outer.Sink<in String>::put", true),
        ("Outer.Box<in >::get", false),
        ("Outer.Box<*>::", false),
        ("Outer.Box<*>::1", false),
        ("value?.Box<*>::get", false),
        ("make()<*>::get", false),
        ("list[0]<*>::get", false),
        ("1<*>::get", false),
        ("foo<String?>()", true),
        ("Box<String>?::get", true),
        ("Outer.Box<String?>::get", true),
        ("1 < 2 && 3 > 2", true),
    ])
    func admitsProjectionsOnlyForDirectMemberReferences(expression: String, accepted: Bool) throws {
        let context = makeContextFromSource("val f = " + expression, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }
}

@Suite struct JVMOuterNullableGenericReferenceGrammarTests {
    @Test(arguments: [
        ("val f = Box<String>?::read", true),
        ("val f = Box<List<String?>>?::read", true),
        ("val f = Pair<String?, Int>?::first", true),
        ("val f = Box<String>?::`when`", true),
        ("val f = Box?::read", true),
        ("val f = Array<String?>::class", true),
        ("val f = box?.read", true),
        ("val f = box ?: other", true),
        ("val f = Box<String>?::", false),
        ("val f = Box<String>?::1", false),
        ("val f = Box<String>??::read", false),
        ("val f = Box<String>?\n::read", false),
        ("val f = Box<String>\n?::read", false),
        ("val f = Box<String>?::class", false),
        ("val f = Box<>?::read", false),
        ("val f = 1<String>?::read", false),
        ("val f = make()<String>?::read", false),
        ("val f = Outer.Box<String>?::read", true),
        ("val f = Box<String>?::read.", false),
    ])
    func validatesOuterNullableGenericMemberReferences(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }
}
#endif
