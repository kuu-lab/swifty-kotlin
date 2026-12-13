import Foundation
@testable import CompilerCore
import Testing

@Suite("Verification type planner")
struct VerificationTypePlannerTests {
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
