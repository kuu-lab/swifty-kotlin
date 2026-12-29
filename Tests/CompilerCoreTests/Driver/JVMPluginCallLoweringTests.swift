@testable import CompilerCore
import Testing

struct JVMPluginCallLoweringTests {
    private enum Stop: Error { case expected }
    private let pluginIDs = [
        "dev.zacsweers.metro", "androidx.glance", "androidx.work", "androidx.context-service",
        "androidx.activity-viewmodel", "androidx.hilt-viewmodel",
    ]

    @Test func nilAdvancesAndHandledVoidStopsDispatch() {
        var visited: [String] = []
        let missing = JVMFrameworkClasspathExposureRules.firstLoweredCall {
            visited.append($0.id)
            return nil
        }
        #expect(missing == nil)
        #expect(visited == pluginIDs)

        visited.removeAll()
        let first = JVMFrameworkClasspathExposureRules.firstLoweredCall {
            visited.append($0.id)
            return JVMIntrinsicResult(value: nil)
        }
        #expect(first != nil)
        #expect(first?.value == nil)
        #expect(visited == ["dev.zacsweers.metro"])

        for (index, handledPlugin) in pluginIDs.enumerated() {
            visited.removeAll()
            let result = JVMFrameworkClasspathExposureRules.firstLoweredCall {
                visited.append($0.id)
                return $0.id == handledPlugin ? JVMIntrinsicResult(value: nil) : nil
            }
            #expect(result != nil)
            #expect(visited == Array(pluginIDs.prefix(index + 1)))
        }
    }

    @Test func thrownErrorDoesNotAdvanceToLaterPlugin() {
        for (index, failingPlugin) in pluginIDs.enumerated() {
            var visited: [String] = []
            do {
                _ = try JVMFrameworkClasspathExposureRules.firstLoweredCall {
                    visited.append($0.id)
                    if $0.id == failingPlugin { throw Stop.expected }
                    return nil
                }
                Issue.record("Expected the lowering error to propagate")
            } catch Stop.expected {
                #expect(visited == Array(pluginIDs.prefix(index + 1)))
            } catch {
                Issue.record("Unexpected lowering error: \(error)")
            }
        }
    }
}
