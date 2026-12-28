@testable import CompilerCore
import Testing

struct JVMPluginCallLoweringTests {
    private enum Stop: Error { case expected }

    @Test func nilAdvancesAndHandledVoidStopsDispatch() {
        var visited: [String] = []
        let missing = JVMFrameworkClasspathExposureRules.firstLoweredCall {
            visited.append($0.id)
            return nil
        }
        #expect(missing == nil)
        #expect(visited == ["androidx.glance", "androidx.work"])

        visited.removeAll()
        let first = JVMFrameworkClasspathExposureRules.firstLoweredCall {
            visited.append($0.id)
            return JVMIntrinsicResult(value: nil)
        }
        #expect(first != nil)
        #expect(first?.value == nil)
        #expect(visited == ["androidx.glance"])

        visited.removeAll()
        let second = JVMFrameworkClasspathExposureRules.firstLoweredCall {
            visited.append($0.id)
            return $0.id == "androidx.work" ? JVMIntrinsicResult(value: nil) : nil
        }
        #expect(second != nil)
        #expect(visited == ["androidx.glance", "androidx.work"])
    }

    @Test func thrownErrorDoesNotAdvanceToLaterPlugin() {
        for failingPlugin in ["androidx.glance", "androidx.work"] {
            var visited: [String] = []
            do {
                _ = try JVMFrameworkClasspathExposureRules.firstLoweredCall {
                    visited.append($0.id)
                    if $0.id == failingPlugin { throw Stop.expected }
                    return nil
                }
                Issue.record("Expected the lowering error to propagate")
            } catch Stop.expected {
                #expect(visited == (failingPlugin == "androidx.glance"
                    ? ["androidx.glance"] : ["androidx.glance", "androidx.work"]))
            } catch {
                Issue.record("Unexpected lowering error: \(error)")
            }
        }
    }
}
