@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test
    func testAbstractReceiverToStringVirtualCallUsesUniformRawSlotABI() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        sealed class Base
        class ImplA(val v: Int) : Base() {
            override fun toString() = "A$v"
        }
        class ImplNoOverride(val v: Int) : Base()

        abstract class Abs
        class ImplD(val v: Int) : Abs() {
            override fun toString() = "D$v"
        }

        abstract class A3
        data class DC(val v: Int) : A3()

        open class WithToString {
            override fun toString() = "W"
        }
        data class DC2(val v: Int) : WithToString()

        fun main() {
            val a: Base = ImplA(1)
            println(a.toString())
            val b: Base = ImplNoOverride(2)
            println(b.toString().startsWith("ImplNoOverride@"))
            val d: Abs = ImplD(3)
            println(d.toString())
            val x: A3 = DC(9)
            println(x.toString())
            val y: WithToString = DC2(8)
            println(y.toString())
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU4487AbstractReceiverToStringArtifact",
            expected: "A1\ntrue\nD3\nDC(v=9)\nDC2(v=8)\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }
}

extension StdlibArtifactRegressionTests {

    @Test
    func testInheritedToStringVirtualCallUsesRegisteredAnySlotABI() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        open class Base {
            override fun toString(): String = "base"
        }
        open class Child : Base() {
            override fun toString(): String = "child"
        }
        class Leaf : Child()
        fun describe(b: Base): String = b.toString()
        fun main() {
            println(Leaf().toString())
            println(describe(Child()))
            println(describe(Base()))
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU3214InheritedToStringArtifact",
            expected: "child\nchild\nbase\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testDelegatedToStringThroughDeepInterfaceHierarchy() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        interface Node

        internal class NodeImpl : Node

        interface BsonNode : Node {
            override fun toString(): String
        }

        abstract class AbstractBsonNode private constructor(
            private val node: NodeImpl,
        ) : Node by node, BsonNode {

            constructor() : this(NodeImpl())

            final override fun toString(): String = "OK"
        }

        interface CompoundNode<N : Node>

        interface CompoundBsonNode : BsonNode, CompoundNode<BsonNode>

        abstract class AbstractCompoundBsonNode() : AbstractBsonNode(), CompoundBsonNode

        interface ValueOperators

        interface ValueAccumulators<From : Any, Into : Any> : ValueOperators, CompoundBsonNode

        interface ArithmeticValueAccumulators<From : Any, Into : Any> : ValueAccumulators<From, Into>

        interface AggregationOperators : ValueOperators

        interface AccumulationOperators<From : Any, Into : Any> : ValueAccumulators<From, Into>,
            AggregationOperators,
            ArithmeticValueAccumulators<From, Into>

        internal class AccumulationOperatorsImpl<From : Any, Into : Any>(
        ) : AbstractCompoundBsonNode(),
            AccumulationOperators<From, Into>

        internal fun <Document : Any, Out : Any> group() = AccumulationOperatorsImpl<Document, Out>()

        fun box(): String {
            return group<String, String>().toString()
        }

        fun main() {
            println(box())
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU3214DelegatedToStringArtifact",
            expected: "OK\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }
}
