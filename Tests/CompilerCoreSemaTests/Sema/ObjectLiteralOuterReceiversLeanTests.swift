@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ObjectLiteralOuterReceiversLeanTests {
    @Test func objectCapturesOuterValAndLiveReceiverForInheritedVar() throws {
        let ctx = try semaContext(from: """
        open class Base {
            var counter: Int = 1
        }
        class Outer {
            val tag: String = "tag"
            inner class Middle {
                inner class Deep : Base() {
                    fun compute(): String {
                        val obj = object {
                            fun bump() { counter += 1 }
                            fun read(): String = tag
                        }
                        obj.bump()
                        return obj.read()
                    }
                }
            }
        }
        """, includeStdlib: false)

        let sema = try #require(ctx.sema)
        let tag = try #require(sema.symbols.lookupByShortName(ctx.interner.intern("tag")).first)
        let counter = try #require(sema.symbols.lookupByShortName(ctx.interner.intern("counter")).first)
        let deep = try #require(sema.symbols.lookupByShortName(ctx.interner.intern("Deep")).first)
        let owner = try #require(sema.bindings.objectLiteralCapturedReceiversByOwner.keys.first)
        let receiver = try #require(sema.bindings.objectLiteralCapturedReceiver(for: owner))
        let captures = sema.bindings.objectLiteralCaptureSymbols(for: owner)
        #expect(receiver.ownerSymbol == deep)
        #expect(captures.contains(receiver.receiverSymbol))
        #expect(captures.contains(tag))
        #expect(!captures.contains(counter))
    }
}
