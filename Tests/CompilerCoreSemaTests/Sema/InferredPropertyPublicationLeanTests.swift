@testable import CompilerCore
import Testing

@Suite
struct InferredPropertyPublicationLeanTests {
    @Test func publicationDecodesEveryOutcome() {
        let location = SourceLocation(file: .invalid, offset: 0)
        let range = SourceRange(start: location, end: location)
        let name = InternedString(rawValue: 0)
        let expr = ExprID(rawValue: 0)
        func property(initializer: ExprID?, getterBody: FunctionBody) -> PropertyDecl {
            PropertyDecl(
                range: range,
                name: name,
                modifiers: [],
                typeParams: [],
                type: nil,
                isVar: false,
                initializer: initializer,
                getter: PropertyAccessorDecl(range: range, kind: .getter, body: getterBody),
                setter: nil,
                delegateExpression: nil,
                receiverType: nil,
                contextReceivers: [],
                explicitBackingField: nil
            )
        }
        #expect(LeanParser.inferredPropertyPublication(property(initializer: nil, getterBody: .expr(expr, range))) == .getter)
        #expect(LeanParser.inferredPropertyPublication(property(initializer: expr, getterBody: .block([], range))) == .initializer)
        #expect(LeanParser.inferredPropertyPublication(property(initializer: expr, getterBody: .unit)) == .ineligible)
    }
}
