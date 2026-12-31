#if canImport(Testing)
@testable import CompilerCore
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
        ("Outer.Box<*>::get", false),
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
#endif
