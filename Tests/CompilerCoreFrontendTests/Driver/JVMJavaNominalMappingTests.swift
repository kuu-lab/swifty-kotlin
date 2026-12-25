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

}

struct JVMJavaToKotlinClassMapTests {
    private let map = LeanJVMJavaToKotlinClassMap.shared

    @Test
    func mappedTypesUseStarProjectionsForGenericKotlinCounterparts() {
        #expect(map.mappedTypes.count == 31)
        #expect(map.mappedTypes["java/util/Map$Entry"] == "kotlin.collections.Map.Entry<*, *>")
        #expect(map.mappedTypes["java/lang/Integer"] == "kotlin.Int")
        #expect(map.mappedTypes["java/util/SequencedCollection"] == "kotlin.collections.Collection<*>")
        #expect(map.mappedTypes["java/lang/String"] == nil)
        #expect(map.mappedTypes["java/lang/Void"] == nil)
    }

    @Test
    func referenceTypesCoverStringObjectContinuationAndClass() {
        #expect(map.referenceTypes["java/lang/String"] == "kotlin.String")
        #expect(map.referenceTypes["java/lang/Object"] == "kotlin.Any")
        #expect(map.referenceTypes["kotlin/coroutines/Continuation"] == "kotlin.coroutines.Continuation<*>")
        #expect(map.referenceTypes["java/lang/Class"] == "java.lang.Class<*>")
        #expect(map.referenceTypes["java/lang/Comparable"] == "kotlin.Comparable<*>")
        #expect(map.referenceTypes["java/util/ArrayList"] == nil)
    }

    @Test
    func onlyMappedJavaLangExceptionsCollapseToKotlinTypealiases() {
        #expect(map.javaLangExceptions.count == 17)
        #expect(map.javaLangExceptions.contains("java/lang/IllegalStateException"))
        #expect(!map.javaLangExceptions.contains("java/util/NoSuchElementException"))
        #expect(map.mappedExceptions == [
            "java/lang/Throwable": "kotlin.Throwable",
            "java/lang/Exception": "kotlin.Exception",
            "java/lang/RuntimeException": "kotlin.RuntimeException",
            "java/lang/Error": "kotlin.Error",
            "java/lang/AssertionError": "kotlin.AssertionError",
        ])
        #expect(JVMClasspathIndex.exceptionNames.contains("IllegalStateException"))
    }

    @Test
    func supertypesKeepErasedNamesUnlessFixedOrCovered() {
        #expect(map.supertypes["java/lang/Object"] == .fixed("kotlin.Any"))
        #expect(map.supertypes["java/lang/String"] == .fixed("kotlin.String"))
        #expect(map.supertypes["java/lang/Enum"] == .blocked)
        #expect(map.supertypes["java/lang/Record"] == .blocked)
        #expect(map.supertypes["java/lang/RuntimeException"] == .fixed("kotlin.RuntimeException"))
        #expect(map.supertypes["java/lang/Comparable"] == .whenCovered("kotlin.Comparable"))
        #expect(map.supertypes["java/util/Map"] == .whenCovered("kotlin.collections.Map"))
        #expect(map.supertypes["java/lang/IllegalStateException"] == nil)
        #expect(map.supertypes["java/lang/Class"] == nil)
    }

    @Test
    func signatureBasesDropStarProjections() {
        #expect(map.signatureBases["java/lang/Comparable"] == "kotlin.Comparable")
        #expect(map.signatureBases["java/util/Map$Entry"] == "kotlin.collections.Map.Entry")
        #expect(map.signatureBases["java/lang/Object"] == "kotlin.Any")
        #expect(map.signatureBases["java/lang/Class"] == nil)
    }

    @Test
    func annotationElementsRenderJavaClassAsKClass() {
        #expect(map.annotationTypes == ["java/lang/Class": "kotlin.reflect.KClass<*>"])
    }

    @Test
    func descriptorsMapPrimitivesAndTheirArrays() {
        #expect(map.primitiveTypes["I"] == "kotlin.Int")
        #expect(map.primitiveTypes["V"] == "kotlin.Unit")
        #expect(map.primitiveArrayTypes["I"] == "kotlin.IntArray")
        #expect(map.primitiveArrayTypes["V"] == nil)
        #expect(map.descriptors["V"]?.tags.contains(.void) == true)
        #expect(map.descriptors["Z"]?.tags.contains(.void) == false)
        #expect(map.primitiveArraysOfKotlinTypes["kotlin.Boolean"] == "kotlin.BooleanArray")
        #expect(map.primitiveArraysOfKotlinTypes["kotlin.Unit"] == nil)
        #expect(JVMClasspathIndex.primitiveArrays == [
            "IntArray": .int, "LongArray": .long, "FloatArray": .float, "DoubleArray": .double,
            "BooleanArray": .boolean, "ByteArray": .byte, "ShortArray": .short, "CharArray": .char,
        ])
    }
}
