@testable import CompilerCore
import Testing

@Suite
struct JVMSignatureVariablesTests {
    @Test
    func extractsOnlyStandaloneVariablesInPhysicalPositions() throws {
        let signature = "(TT;[[TA;Lpkg/Outer<TX;>.Inner<Ljava/util/List<+TY;>;>;JTZ;)TResult;^Ljava/lang/Exception;"
        let parsed = try #require(LeanJVMSignatureVariables.decode(signature, parameterCount: 5))
        #expect(parsed.parameters == [0: "T", 4: "Z"])
        #expect(parsed.result == "Result")
        let primitive = try #require(LeanJVMSignatureVariables.decode("(BCDFIJSZ)[TT;", parameterCount: 8))
        #expect(primitive.parameters.isEmpty)
        #expect(primitive.result == nil)
    }

    @Test
    func keepsUnicodeGraphemesAndDoesNotSplitCombiningDelimiters() throws {
        let parsed = try #require(LeanJVMSignatureVariables.decode("(T𐐀;T名;\u{301}字;)T型;", parameterCount: 2))
        #expect(parsed.parameters == [0: "𐐀", 1: "名;\u{301}字"])
        #expect(parsed.result == "型")
        #expect(LeanJVMSignatureVariables.decode("(\u{301}TT;)V", parameterCount: 1) == nil)
        #expect(LeanJVMSignatureVariables.decode("(TT;\u{301})V", parameterCount: 1) == nil)
    }

    @Test
    func rejectsMethodTypeParametersArityMismatchAndTruncation() {
        for signature in ["<T:Ljava/lang/Object;>(TT;)TT;", "(TT;)","(TT)V", "(Lpkg/Foo<TT;)V",
                          "([)I", "(Q)V", "(II)V", "()V", "(I)["] {
            #expect(LeanJVMSignatureVariables.decode(signature, parameterCount: 1) == nil)
        }
        #expect(LeanJVMSignatureVariables.decode(nil, parameterCount: 0) == nil)
    }

    @Test
    func skipsDeepArraysWithoutRecursiveStackGrowth() throws {
        let signature = "(" + String(repeating: "[", count: 4096) + "TT;TU;)V"
        let parsed = try #require(LeanJVMSignatureVariables.decode(signature, parameterCount: 2))
        #expect(parsed.parameters == [1: "U"])
        #expect(parsed.result == nil)
    }
}
