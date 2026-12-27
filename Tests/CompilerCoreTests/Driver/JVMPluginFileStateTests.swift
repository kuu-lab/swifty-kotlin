@testable import CompilerCore
import Testing

struct JVMPluginFileStateTests {
    @Test func stateIsTypedAndLocalToEachClasspathIndex() {
        let first = JVMClasspathIndex()
        let second = JVMClasspathIndex()
        let work = WorkManagerPlugin.syntheticFileKey
        let glance = GlancePlugin.syntheticFileKey
        let otherSlot = JVMPluginFileStateKey(pluginID: work.pluginID, declaration: "other")
        let otherPlugin = JVMPluginFileStateKey(pluginID: "other", declaration: work.declaration)

        #expect(WorkManagerPlugin().id == work.pluginID)
        #expect(GlancePlugin().id == glance.pluginID)
        #expect(first.pluginFile(for: work) == nil)
        #expect(first.pluginFile(for: glance) == nil)
        first.setPluginFile(FileID(rawValue: 0), for: work)
        first.setPluginFile(FileID(rawValue: 1), for: glance)
        #expect(first.pluginFile(for: work) == FileID(rawValue: 0))
        #expect(first.pluginFile(for: glance) == FileID(rawValue: 1))
        #expect(first.pluginFile(for: otherSlot) == nil)
        #expect(first.pluginFile(for: otherPlugin) == nil)
        first.setPluginFile(FileID(rawValue: 2), for: work)
        #expect(first.pluginFile(for: work) == FileID(rawValue: 2))
        #expect(first.pluginFile(for: glance) == FileID(rawValue: 1))
        #expect(second.pluginFile(for: work) == nil)
        #expect(second.pluginFile(for: glance) == nil)
    }
}
