@testable import CompilerCore
import Testing

@Suite
struct InferredPropertyPublicationLeanTests {
    @Test func declarationShapeMatchesPreviousGuards() {
        let location = SourceLocation(file: .invalid, offset: 0)
        let range = SourceRange(start: location, end: location)
        let name = InternedString(rawValue: 0)
        let type = TypeRefID(rawValue: 0)
        let expr = ExprID(rawValue: 0)
        let bodies: [FunctionBody] = [.unit, .block([], range), .expr(expr, range)]
        let getters: [PropertyAccessorDecl?] = [nil]
            + bodies.map { PropertyAccessorDecl(range: range, kind: .getter, body: $0) }
            + [PropertyAccessorDecl(range: range, kind: .getter, returnType: type, body: .expr(expr, range))]
        let setters: [PropertyAccessorDecl?] = [nil]
            + bodies.map { PropertyAccessorDecl(range: range, kind: .setter, body: $0) }

        for flags in 0..<256 {
            for getter in getters {
                for setter in setters {
                    let property = PropertyDecl(
                        range: range,
                        name: name,
                        modifiers: [],
                        typeParams: flags & 1 == 0 ? [] : [TypeParamDecl(name: name)],
                        type: flags & 2 == 0 ? nil : type,
                        isVar: flags & 4 != 0,
                        initializer: flags & 8 == 0 ? nil : expr,
                        getter: getter,
                        setter: setter,
                        delegateExpression: flags & 16 == 0 ? nil : expr,
                        receiverType: flags & 32 == 0 ? nil : type,
                        contextReceivers: flags & 64 == 0 ? [] : [ContextReceiverDecl(type: type)],
                        explicitBackingField: flags & 128 == 0 ? nil : ExplicitBackingField()
                    )
                    #expect(
                        LeanParser.inferredPropertyPublication(property) == expectedPublication(property),
                        "flags=\(flags) getter=\(String(describing: getter)) setter=\(String(describing: setter))"
                    )
                }
            }
        }
    }

    private func expectedPublication(_ property: PropertyDecl) -> LeanParser.InferredPropertyPublication {
        guard property.type == nil, property.explicitBackingField == nil,
              property.receiverType == nil, property.delegateExpression == nil
        else {
            return .ineligible
        }
        if property.initializer != nil {
            let hasAccessorBody = [property.getter, property.setter].contains { accessor in
                guard let body = accessor?.body else { return false }
                return body != .unit
            }
            return hasAccessorBody ? .initializer : .ineligible
        }
        guard !property.isVar, property.contextReceivers.isEmpty, property.typeParams.isEmpty,
              property.setter == nil, let getter = property.getter, getter.returnType == nil,
              case .expr = getter.body
        else {
            return .ineligible
        }
        return .getter
    }
}
