@testable import CompilerCore
import Testing

struct JVMCompilerPluginCapabilityTests {
    private struct LegacyPlugin: CompilerPlugin {
        let id = "legacy"
    }

    private struct DeclaringPlugin: CompilerPlugin {
        let id = "declaring"
        let jvmClasspathCapabilities: [JVMClasspathCapability]
    }

    @Test func defaultCapabilityListAndExistentialDispatch() {
        let legacy: any CompilerPlugin = LegacyPlugin()
        #expect(legacy.jvmClasspathCapabilities.isEmpty)
        #expect(CompilerPluginRegistry.builtins.allSatisfy { $0.jvmClasspathCapabilities.isEmpty })
        let capability = JVMClasspathCapability(
            id: "example",
            requiredProbes: [
                .classFile(name: "example/Facade", requiresKotlinMetadata: true),
                .method(owner: "example/Facade", name: "entry", descriptor: "()V", isStatic: true),
            ]
        )
        let declaring: any CompilerPlugin = DeclaringPlugin(jvmClasspathCapabilities: [capability])
        #expect(declaring.jvmClasspathCapabilities == [capability])
    }

    @Test func probesShortCircuitInDeclaredOrderAndNeverActivateEmptyCapability() {
        let probes: [JVMClasspathCapabilityProbe] = [
            .classFile(name: "example/Facade", requiresKotlinMetadata: true),
            .method(owner: "example/Facade", name: "entry", descriptor: "()V", isStatic: true),
            .method(owner: "example/Facade", name: "fallback", descriptor: "()I", isStatic: nil),
        ]
        let capability = JVMClasspathCapability(id: "example", requiredProbes: probes)
        var seen: [JVMClasspathCapabilityProbe] = []
        #expect(!capability.isAvailable(using: { probe in
            seen.append(probe)
            return probe != probes[1]
        }))
        #expect(seen == Array(probes.prefix(2)))
        seen = []
        #expect(capability.isAvailable(using: { probe in
            seen.append(probe)
            return true
        }))
        #expect(seen == probes)
        let empty = JVMClasspathCapability(id: "empty", requiredProbes: [])
        seen = []
        #expect(!empty.isAvailable(using: { probe in
            seen.append(probe)
            return true
        }))
        #expect(seen.isEmpty)
    }
}
