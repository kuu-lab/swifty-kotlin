@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ExpressionAnnotationSemanticTests {
    @Test(arguments: [
        (#"("literal+", call([a,b], { x,y -> x + y }), p + q + r, s)"#, [1, 2]),
        ("(], a + b, [, c + d, e)", [0, 1]),
        ("(}, a + b, {, c + d, e)", [0, 1]),
        ("(, a + b, , c + d", [1, 3]),
        ("(a) + trailing", []),
    ])
    func identifiesConcatenatedArgumentsInOriginalTokenOrder(source: String, expected: [Int]) {
        let (tokens, _, _) = lex(source)
        #expect(LeanParser.expressionAnnotationConcatenatedArguments(tokens.dropFirst()) == Set(expected))
    }

    @Test
    func returnsAllConcatenatedArgumentsInLongLists() {
        let argumentCount = 192
        let arguments = Array(repeating: "a+b", count: argumentCount).joined(separator: ",")
        let (tokens, _, _) = lex("(\(arguments))")
        #expect(LeanParser.expressionAnnotationConcatenatedArguments(tokens.dropFirst()) == Set(0 ..< argumentCount))
    }
}
