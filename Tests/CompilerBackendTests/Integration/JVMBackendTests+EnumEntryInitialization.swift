#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func enumEntryInitializationPlanChecksDeclarationAndBodyOwner() {
        let owner = SymbolID(rawValue: 1)
        let otherOwner = SymbolID(rawValue: 2)
        let primary = SymbolID(rawValue: 3)
        let secondary = SymbolID(rawValue: 4)
        let name = InternedString(rawValue: 0)
        let otherName = InternedString(rawValue: 1)

        #expect(LeanParser.planJVMEnumEntry(
            owner: owner, name: name, bodyOwner: owner, bodyName: name,
            bound: secondary, primary: primary, declared: [primary, secondary]
        ) == .init(constructor: secondary, usesEntryClass: true))
        #expect(LeanParser.planJVMEnumEntry(
            owner: owner, name: name, bodyOwner: nil, bodyName: nil,
            bound: secondary, primary: nil, declared: [secondary]
        ) == .init(constructor: secondary, usesEntryClass: false))
        #expect(LeanParser.planJVMEnumEntry(
            owner: owner, name: name, bodyOwner: otherOwner, bodyName: name,
            bound: nil, primary: primary, declared: [primary]
        ) == .init(constructor: primary, usesEntryClass: false))
        #expect(LeanParser.planJVMEnumEntry(
            owner: owner, name: name, bodyOwner: owner, bodyName: otherName,
            bound: nil, primary: primary, declared: [primary]
        ) == .init(constructor: primary, usesEntryClass: false))
        #expect(LeanParser.planJVMEnumEntry(
            owner: owner, name: name, bodyOwner: nil, bodyName: nil,
            bound: secondary, primary: primary, declared: [primary]
        ) == nil)
        #expect(!LeanParser.needsJVMEnumEntryDefaultArguments([]))
        #expect(!LeanParser.needsJVMEnumEntryDefaultArguments([0, 0]))
        #expect(LeanParser.needsJVMEnumEntryDefaultArguments([0, 0x8000_0000]))
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func enumEntryInitializationPreservesArgumentBodyAndOrdinalOrder(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM4("""
            fun traced(label: String, value: Int): Int {
                println(label)
                return value
            }

            enum class Mode(val code: Int, val extra: Int = traced("primary-default", 20)) {
                PLAIN(extra = traced("extra", 2), code = traced("code", 1)),
                PRIMARY_BODY(code = traced("body-code", 3)) {
                    init { println("primary-body") }
                    override fun read(): Int = code + extra + 100
                },
                SECONDARY("plain"),
                SECONDARY_BODY(label = "child") {
                    init { println("secondary-body") }
                    override fun read(): Int = code + extra + 200
                },
                SECONDARY_EXPLICIT(bonus = traced("bonus", 4), label = "explicit") {
                    init { println("explicit-body") }
                };

                init { println("base:" + code) }
                constructor(label: String, bonus: Int = traced("secondary-default", 30))
                    : this(traced(label, bonus), 0) {
                    println("secondary:" + label)
                }
                open fun read(): Int = code + extra
            }

            enum class SecondaryOnly {
                FIRST(1) { init { println("only-body") } },
                SECOND(label = "only-delegated");

                constructor(code: Int) { println("only:" + code) }
                constructor(label: String) : this(traced(label, 2))
            }

            fun main() {
                for (mode in Mode.values()) {
                    println(mode.name + ":" + mode.ordinal + ":" + mode.read())
                }
                println(SecondaryOnly.FIRST.ordinal)
                println(SecondaryOnly.SECOND.ordinal)
            }
            """, expected: """
            extra
            code
            base:1
            body-code
            primary-default
            base:3
            primary-body
            secondary-default
            plain
            base:30
            secondary:plain
            secondary-default
            child
            base:30
            secondary:child
            secondary-body
            bonus
            explicit
            base:4
            secondary:explicit
            explicit-body
            PLAIN:0:3
            PRIMARY_BODY:1:123
            SECONDARY:2:30
            SECONDARY_BODY:3:230
            SECONDARY_EXPLICIT:4:4
            only:1
            only-body
            only-delegated
            only:2
            0
            1

            """, mode: mode, root: root)
        }
    }
}
#endif
