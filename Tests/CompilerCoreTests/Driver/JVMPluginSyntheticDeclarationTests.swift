import Foundation
@testable import CompilerCore
import Testing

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
