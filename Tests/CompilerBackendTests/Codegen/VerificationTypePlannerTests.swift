import Foundation
@testable import CompilerCore
import Testing

@Suite("Verification type planner")
struct VerificationTypePlannerTests {
    @Test("lean and legacy tags agree across the decision space")
    func exhaustiveTagParity() {
        var checked = 0
        for isHandlerSlot in [false, true] {
            for uninitialized in [nil, -1, 0, 42] {
                for stackKind in 0 ... 4 {
                    let isThis = uninitialized == -1
                    let lean = LeanVerificationTypePlanner.tag(
                        isHandlerSlot: isHandlerSlot, uninitialized: uninitialized, isThis: isThis, kindIsReference: false, stackKind: stackKind
                    )
                    let legacy = LeanVerificationTypePlanner.fallbackTag(
                        isHandlerSlot: isHandlerSlot, uninitialized: uninitialized, isThis: isThis, stackKind: stackKind
                    )
                    if let lean, "\(lean)" == "\(legacy)" {
                        checked += 1
                    } else {
                        Issue.record("mismatch at handler=\(isHandlerSlot) uninit=\(String(describing: uninitialized)) this=\(isThis) kind=\(stackKind)")
                    }
                }
            }
        }
        #expect(checked == 40)
    }

    @Test("uninitialized slots never encode as their type tag")
    func uninitializedSafety() {
        for stackKind in 0 ... 4 {
            let tag = LeanVerificationTypePlanner.authoritativeTag(isHandlerSlot: false, uninitialized: 7, isThis: false, stackKind: stackKind)
            #expect("\(tag)" == "uninitializedAt(7)")
            let thisTag = LeanVerificationTypePlanner.authoritativeTag(isHandlerSlot: false, uninitialized: -1, isThis: true, stackKind: stackKind)
            #expect("\(thisTag)" == "uninitializedThis")
        }
    }

    @Test("handler slots always encode as top")
    func handlerIsTop() {
        for uninitialized in [nil, 3] {
            let tag = LeanVerificationTypePlanner.authoritativeTag(isHandlerSlot: true, uninitialized: uninitialized, isThis: false, stackKind: 0)
            #expect("\(tag)" == "top")
        }
    }
}

private extension LeanVerificationTypePlanner {
    static func fallbackTag(isHandlerSlot: Bool, uninitialized: Int?, isThis: Bool, stackKind: Int) -> Tag {
        if isHandlerSlot { return .top }
        if let uninitialized {
            return isThis ? .uninitializedThis : .uninitializedAt(uninitialized)
        }
        return .typed(stackKind == 0 ? 1 : stackKind == 1 ? 2 : stackKind == 2 ? 3 : stackKind == 3 ? 4 : 7)
    }
}
