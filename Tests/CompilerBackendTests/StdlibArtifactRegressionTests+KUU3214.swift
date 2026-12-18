@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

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
