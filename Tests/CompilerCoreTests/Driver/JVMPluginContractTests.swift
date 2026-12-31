import Foundation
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

struct JVMPluginSyntheticDeclarationTests {
    private struct LegacyPlugin: CompilerPlugin {
        let id = "legacy"
    }

    private func method(_ owner: String, _ name: String, _ descriptor: String, isStatic: Bool = true) -> JVMForeignMethod {
        JVMForeignMethod(owner: owner, name: name, descriptor: descriptor, parameters: [],
                         result: .unit, isStatic: isStatic, isInterface: false, isAbstract: false)
    }

    @Test func defaultNoOpAndOrderedFrameworkRegistration() throws {
        let index = JVMClasspathIndex()
        let sourceManager = SourceManager()
        let context = JVMPluginSyntheticDeclarationContext(classpath: index, sourceManager: sourceManager)
        let legacy: any CompilerPlugin = LegacyPlugin()
        legacy.injectSyntheticJVMDeclarations(context)
        JVMFrameworkClasspathExposureRules.injectSyntheticDeclarations(context)
        #expect(sourceManager.fileCount == 0)

        let glance = GlanceJVMCapabilities.facadeName
        var glanceInfo = JVMClassInfo(name: glance, flags: 1, superclass: nil, interfaces: [], methods: [
            method(glance, "actionStartActivity", "(Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"),
            method(glance, "actionStartActivity", "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"),
        ])
        glanceInfo.defaultArgumentMethods = [
            method(glance, "actionStartActivity$default", "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;ILjava/lang/Object;)Landroidx/glance/action/Action;"),
        ]
        let work = WorkManagerJVMCapabilities.facadeName
        var workInfo = JVMClassInfo(name: work, flags: 1, superclass: nil, interfaces: [], methods: [
            method(work, "OneTimeWorkRequestBuilder", "()Landroidx/work/OneTimeWorkRequest$Builder;"),
        ])
        let builder = WorkManagerJVMCapabilities.builderName
        index.classes[builder] = JVMClassInfo(name: builder, flags: 1, superclass: nil, interfaces: [], methods: [
            method(builder, "<init>", "(Ljava/lang/Class;)V", isStatic: false),
        ])
        index.classes[glance] = glanceInfo
        index.classes[work] = workInfo
        JVMFrameworkClasspathExposureRules.injectSyntheticDeclarations(context)
        #expect(sourceManager.fileCount == 0)

        glanceInfo.hasKotlinMetadata = true
        workInfo.hasKotlinMetadata = true
        index.classes[glance] = glanceInfo
        index.classes[work] = workInfo
        JVMFrameworkClasspathExposureRules.injectSyntheticDeclarations(context)
        let glanceFile = try #require(index.pluginFile(for: GlancePlugin.syntheticFileKey))
        let workFile = try #require(index.pluginFile(for: WorkManagerPlugin.syntheticFileKey))
        #expect(glanceFile == FileID(rawValue: 0))
        #expect(workFile == FileID(rawValue: 1))
        #expect(sourceManager.fileCount == 2)
        #expect(sourceManager.path(of: glanceFile) == "<kswiftk-jvm-import>/glance-start-activity.kt")
        #expect(sourceManager.path(of: workFile) == "<kswiftk-jvm-import>/workmanager-builder.kt")
        #expect(sourceManager.origin(of: glanceFile) == .residualStdlib)
        #expect(sourceManager.origin(of: workFile) == .residualStdlib)
        #expect(sourceManager.jvmProvenance(of: glanceFile) == .pluginGenerated)
        #expect(sourceManager.jvmProvenance(of: workFile) == .pluginGenerated)
        #expect(String(decoding: sourceManager.contents(of: glanceFile), as: UTF8.self) == """
        package androidx.glance.action
        inline fun <reified T : android.app.Activity> actionStartActivity(
            parameters: androidx.glance.action.ActionParameters = null!!
        ): androidx.glance.action.Action = null!!
        """)
        #expect(String(decoding: sourceManager.contents(of: workFile), as: UTF8.self) == """
        package androidx.work
        inline fun <reified W : androidx.work.ListenableWorker> OneTimeWorkRequestBuilder(): androidx.work.OneTimeWorkRequest.Builder = null!!
        """)

        JVMFrameworkClasspathExposureRules.injectSyntheticDeclarations(context)
        #expect(sourceManager.fileCount == 2)
        #expect(index.pluginFile(for: GlancePlugin.syntheticFileKey) == glanceFile)
        #expect(index.pluginFile(for: WorkManagerPlugin.syntheticFileKey) == workFile)
        let duplicateIndex = JVMClasspathIndex()
        duplicateIndex.classes = index.classes
        let duplicateSources = SourceManager()
        let originalGlanceSource = sourceManager.contents(of: glanceFile)
        let glancePath = sourceManager.path(of: glanceFile)
        let fake = duplicateSources.addFile(path: glancePath, contents: originalGlanceSource)
        let duplicateContext = JVMPluginSyntheticDeclarationContext(classpath: duplicateIndex, sourceManager: duplicateSources)
        JVMFrameworkClasspathExposureRules.injectSyntheticDeclarations(duplicateContext)
        #expect(duplicateIndex.pluginFile(for: GlancePlugin.syntheticFileKey) == nil)
        #expect(duplicateSources.origin(of: fake) == .user)
        #expect(duplicateSources.jvmProvenance(of: fake) == nil)
        #expect(duplicateSources.contents(of: fake) == originalGlanceSource)
        #expect(duplicateIndex.pluginFile(for: WorkManagerPlugin.syntheticFileKey) != nil)

        index.classes.removeAll()
        JVMFrameworkClasspathExposureRules.injectSyntheticDeclarations(context)
        #expect(sourceManager.fileCount == 2)
        #expect(index.pluginFile(for: GlancePlugin.syntheticFileKey) == glanceFile)
        #expect(index.pluginFile(for: WorkManagerPlugin.syntheticFileKey) == workFile)

        // Restoring the old source bytes through the user-file API must not
        // restore any previously associated plugin authority.
        index.classes = duplicateIndex.classes
        _ = sourceManager.addFile(path: glancePath, contents: Data("replacement".utf8))
        _ = sourceManager.addFile(path: glancePath, contents: originalGlanceSource)
        JVMFrameworkClasspathExposureRules.injectSyntheticDeclarations(context)
        #expect(index.pluginFile(for: GlancePlugin.syntheticFileKey) == nil)
        #expect(index.pluginFile(for: WorkManagerPlugin.syntheticFileKey) == workFile)
        #expect(sourceManager.origin(of: glanceFile) == .user)
        #expect(sourceManager.jvmProvenance(of: glanceFile) == nil)
    }
}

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
