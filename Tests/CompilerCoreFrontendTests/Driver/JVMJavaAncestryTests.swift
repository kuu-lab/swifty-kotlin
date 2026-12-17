@testable import CompilerCore
import Testing

struct JVMJavaAncestryTests {
    private func info(_ name: String, _ superclass: String? = nil, _ interfaces: [String] = []) -> JVMClassInfo {
        JVMClassInfo(name: name, flags: 1, superclass: superclass, interfaces: interfaces, methods: [])
    }

    @Test
    func acceptsMissingTargetFilesButNotMissingIntermediates() {
        let ancestry = JVMClasspathIndex.JavaAncestry([:])
        #expect(ancestry.parents(of: info("java/lang/Number")).isEmpty)
        #expect(ancestry.parents(of: info("A", "missing", ["java/lang/IterableX"])).isEmpty)
        #expect(ancestry.parents(of: info("B", "java/lang/Number", ["java/lang/Iterable"])) == [.number, .iterable])
    }

    @Test
    func startsAtProjectedParentsAndFollowsOriginalEdgesThroughCycles() {
        let ancestry = JVMClasspathIndex.JavaAncestry([
            "A": info("A", "java/lang/Number"),
            "B": info("B", "C", ["java/lang/CharSequence", "C"]),
            "C": info("C", "B", ["java/lang/Appendable"]),
            "D": info("D", "D"),
            "java/lang/CharSequence": info("java/lang/CharSequence", nil, ["java/lang/Iterable"]),
        ])
        #expect(ancestry.parents(of: info("A", "B", ["C"])) == [.charSequence, .appendable, .iterable])
        #expect(ancestry.parents(of: info("B", "A")) == [.number])
        #expect(ancestry.parents(of: info("D", "D")).isEmpty)
    }

    @Test
    func handlesLongChainsWithoutRecursion() {
        var hierarchy = ["0": info("0", "java/lang/Number")]
        for n in 1...10000 {
            hierarchy[String(n)] = info(String(n), String(n - 1))
        }
        let ancestry = JVMClasspathIndex.JavaAncestry(hierarchy)
        #expect(ancestry.parents(of: info("Leaf", "10000")) == [.number])
    }

    @Test
    func acceptsMoreIsolatedNodesThanInputWords() {
        var hierarchy: [String: JVMClassInfo] = [:]
        for n in 0..<256 {
            hierarchy[String(n)] = info(String(n), "unresolved")
        }
        let ancestry = JVMClasspathIndex.JavaAncestry(hierarchy)
        #expect(ancestry.parents(of: info("Leaf", "255")).isEmpty)
    }

    @Test
    func rejectsMalformedEdgePairs() {
        for edges: [UInt64] in [[0], [0, 4], [4, 0]] {
            let input = JVMJavaAncestryInput(edges: edges, nodeCount: 4)
            #expect(LeanParser.runScan(input)?.masks == [])
        }
    }
}
