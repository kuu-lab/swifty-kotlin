@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct OverloadRankingTests {
    @Test func receiverAndArgumentsMustAgreeOnSpecificity() throws {
        _ = try semaContext(from: """
        open class Parent
        class Child : Parent()
        fun Parent.rank(value: String): String = "parent"
        fun Child.rank(value: Any): String = "child"
        val result = Child().rank("value")
        """, expecting: [.error("KSWIFTK-SEMA-0003", containing: "Ambiguous overload resolution")])
    }

    @Test func varargCannotBreakATieBetweenUnrelatedExtensionReceivers() throws {
        _ = try semaContext(from: """
        interface First
        interface Second
        class Both : First, Second
        fun First.rank(vararg values: Int): Int = 1
        fun Second.rank(): Int = 2
        val result = Both().rank()
        """, expecting: [.error("KSWIFTK-SEMA-0003", containing: "Ambiguous overload resolution")])
    }

    @Test func ranksAnApplicableMemberBeforeEvenAMoreSpecificExtension() throws {
        _ = try semaContext(from: """
        class Target {
            fun choose(value: Any): Int = 1
            fun choose(value: Int, other: Int): Int = 1
        }
        fun Target.choose(value: String): String = "extension"
        fun Target.choose(value: String, other: String): String = "extension"

        fun checkMember(): Int {
            val result = Target().choose("value")
            return result
        }
        fun checkExtension(): String {
            val result = Target().choose("value", "other")
            return result
        }
        """)
    }

    @Test func ranksNearestReceiverAndSupportsReceiverLambda() throws {
        _ = try semaContext(from: """
        open class Base
        open class Middle : Base()
        class Leaf : Middle() { fun id(): Int = 1 }
        fun Base.choose(block: Leaf.() -> Int): Boolean = false
        fun Middle.choose(block: Leaf.() -> Int): String = "middle"
        fun Leaf.choose(block: Leaf.() -> Int): Int = block(this)
        fun check(): Int {
            val result = Leaf().choose { id() }
            return result
        }
        """)
    }

    @Test func ranksDirectFunctionOverSamForReorderedNamedArguments() throws {
        _ = try semaContext(from: """
        fun interface Action { fun call(): Int }
        fun choose(number: Int, operation: () -> Int): Int = operation()
        fun choose(operation: Action, number: Int): String = "sam"
        fun check(): Int {
            val result = choose(operation = { 2 }, number = 1)
            return result
        }
        """)
    }

    @Test func narrowerReceiverCanSelectEquivalentSamOverload() throws {
        _ = try semaContext(from: """
        fun interface Action { fun call(): Int }
        open class Base
        class Leaf : Base()
        fun Base.choose(block: () -> Int): String = "base"
        fun Leaf.choose(block: Action): Int = 2
        fun check(): Int {
            val result = Leaf().choose { 42 }
            return result
        }
        """)
    }

    @Test func comparesOmittedDefaultsRatherThanDeclarationLengthForVarargs() throws {
        _ = try semaContext(from: """
        fun choose(vararg values: Int, flag: Boolean = false): String = "default"
        fun choose(first: Int, second: Int, vararg tail: Int): Int = 2
        fun check(): Int {
            val result = choose(1, 2)
            return result
        }
        """)
    }

    @Test func ranksNonVarargAndFewerOmittedDefaults() throws {
        _ = try semaContext(from: """
        fun rank(value: Int): Int = value
        fun rank(vararg value: Int): String = "vararg"
        fun select(value: Int = 1): Int = value
        fun select(value: Int = 1, other: String = ""): String = other
        fun check(): Int {
            val fixed = rank(3)
            val defaulted = select()
            return fixed + defaulted
        }
        """)
    }
}
