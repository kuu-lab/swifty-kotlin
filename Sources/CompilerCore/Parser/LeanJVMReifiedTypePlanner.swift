/// Semantic array-traversal decision for reified JVM type arguments.
package enum LeanJVMReifiedTypePlanner {
    package enum Shape: CaseIterable, Hashable, Sendable {
        case concrete, plainParameter, reifiedParameter, arrayWithoutArgument
        case invariantArray, outArray, inArray, starArray

        fileprivate var wire: LeanBindings.JVMReifiedType.Shape {
            switch self {
            case .concrete: .concrete
            case .plainParameter: .plainParameter
            case .reifiedParameter: .reifiedParameter
            case .arrayWithoutArgument: .arrayWithoutArgument
            case .invariantArray: .invariantArray
            case .outArray: .outArray
            case .inArray: .inArray
            case .starArray: .starArray
            }
        }
    }

    package enum Step: CaseIterable, Hashable, Sendable {
        case reject, accept, useParameter, visitElement

        fileprivate init(_ step: LeanBindings.JVMReifiedType.Step) {
            switch step {
            case .reject: self = .reject
            case .accept: self = .accept
            case .useParameter: self = .useParameter
            case .visitElement: self = .visitElement
            }
        }
    }

    private static let binding = JVMReifiedTypeScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func step(for shape: Shape) -> Step {
        Step(requireLeanResult(binding?.call(JVMReifiedTypeInput(shape: shape.wire))?.step))
    }
}
