@testable import CompilerCore
import Testing

@Suite(.serialized)
struct JVMAnnotationProxyOrderTests {
    @Test
    func leanOrdersCollisionsAndSurrogatePairsAcrossResize() {
        let names: [String?] = ["BB", nil, "p", "😀", "a", "Aa", "b", "c", nil, "f", "g", "j", "k", "l"]
        #expect(LeanParser.jvmAnnotationProxyMemberOrder(defaultedNames: names)
            == [0, 2, 5, 4, 6, 7, 9, 10, 3, 11, 12, 13, 1, 8])
        #expect(LeanParser.jvmAnnotationProxyMemberOrder(defaultedNames: names + ["m"])
            == [0, 5, 4, 6, 7, 9, 10, 11, 12, 13, 14, 2, 3, 1, 8])
        #expect(LeanParser.jvmAnnotationProxyMemberOrder(defaultedNames: [nil, nil]) == [0, 1])
        #expect(LeanParser.jvmAnnotationProxyMemberOrder(defaultedNames: [nil, ""]) == [1, 0])
        #expect(LeanParser.jvmAnnotationProxyMemberOrder(defaultedNames: []) == [])
    }

    @Test(arguments: [0, 2])
    func annotationToStringKeepsDistinctUTF16MemberNames(optimization: Int) throws {
        let decomposed = "e\u{301}"
        let composed = "\u{e9}"
        try compileAndRunKotlin(
            """
            annotation class Ordered(
                val p: Int = 1,
                val first: Int,
                val a: Int = 2,
                val b: Int = 3,
                val c: Int = 4,
                val `\(decomposed)`: Int = 5,
                val f: Int = 6,
                val last: Int,
                val g: Int = 7,
                val h: Int = 8,
                val j: Int = 9,
                val k: Int = 10,
                val l: Int = 11,
                val m: Int = 12,
                val `\(composed)`: Int = 13,
            )

            @Ordered(first = 14, last = 15)
            class Carrier

            fun main() {
                println(Carrier::class.annotations.single())
                println(Ordered(first = 14, last = 15))
            }
            """,
            expectedOutput: """
            @Ordered(a=2, b=3, c=4, f=6, g=7, h=8, \(composed)=13, j=9, k=10, l=11, m=12, p=1, \(decomposed)=5, first=14, last=15)
            @Ordered(p=1, first=14, a=2, b=3, c=4, \(decomposed)=5, f=6, last=15, g=7, h=8, j=9, k=10, l=11, m=12, \(composed)=13)

            """,
            moduleName: "JVMAnnotationProxyOrder",
            optLevel: try #require(OptimizationLevel(rawValue: optimization))
        )
    }
}
