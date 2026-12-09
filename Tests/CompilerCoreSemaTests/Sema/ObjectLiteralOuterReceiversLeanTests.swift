@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ObjectLiteralOuterReceiversLeanTests {
    @Test func followsInnerClassesAndInheritedOwnersWithinStaticBoundary() throws {
        let symbols = SymbolTable()
        let interner = StringInterner()
        func define(
            _ name: String, _ kind: SymbolKind, parent: SymbolID? = nil, flags: SymbolFlags = []
        ) -> SymbolID {
            let key = interner.intern(name)
            let id = symbols.define(
                kind: kind, name: key, fqName: [key], declSite: nil, visibility: .public, flags: flags
            )
            if let parent {
                symbols.setParentSymbol(parent, for: id)
            }
            return id
        }

        let outer = define("Outer", .class)
        let nested = define("Nested", .class, parent: outer)
        let middle = define("Middle", .class, parent: nested, flags: .innerClass)
        let deep = define("Deep", .class, parent: middle, flags: .innerClass)
        let base = define("Base", .class)
        let interface = define("Interface", .interface)
        symbols.setDirectSupertypes([interface, base], for: middle)
        symbols.setDirectSupertypes([base], for: interface)
        symbols.setDirectSupertypes([interface], for: base)
        let nestedValue = define("nestedValue", .property, parent: nested)
        let deepValue = define("deepValue", .property, parent: deep)
        let inheritedVar = define("inheritedVar", .property, parent: base, flags: .mutable)
        _ = define("outerValue", .property, parent: outer)
        _ = define("interfaceValue", .property, parent: interface)
        _ = define("method", .function, parent: middle)

        let planned = try #require(LeanParser.objectLiteralOuterReceivers(
            enclosing: deep, implicit: outer, symbols: symbols
        ))
        #expect(planned.outerClasses == [middle, nested])
        #expect(planned.properties == [nestedValue, deepValue, inheritedVar])
        #expect(planned.mutableProperties == [inheritedVar])

        let implicitOnly = try #require(LeanParser.objectLiteralOuterReceivers(
            enclosing: nil, implicit: middle, symbols: symbols
        ))
        #expect(implicitOnly.outerClasses.isEmpty)
        #expect(implicitOnly.properties == [inheritedVar])
        #expect(implicitOnly.mutableProperties == [inheritedVar])
    }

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
