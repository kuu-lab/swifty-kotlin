@testable import CompilerCore
import Testing

#if canImport(Testing)
import Foundation
@testable import CompilerTestSupport

@Suite
struct CompilerPluginConfigTests {
    @Test
    func repeatedKeysPreserveOrderAndSeparators() {
        let config = CompilerPluginConfig.parse(frontendFlags: [
            "plugin:example:annotation=first",
            "not-a-plugin",
            "plugin:other:annotation=ignored",
            "plugin:example:annotation=second=with=equals:and:colon",
            "plugin:example:annotation=",
        ])

        #expect(config.optionValues(for: "example", key: "annotation") == [
            "first",
            "second=with=equals:and:colon",
            "",
        ])
        #expect(config.optionValues(for: "other", key: "annotation") == ["ignored"])
    }

    @Test
    func repeatedAnnotationOptionsReachAllOpenPlugin() throws {
        let source = """
        package com.example

        annotation class EntityA
        annotation class EntityB

        @EntityB
        class Base {
            fun greet() {}
        }

        class Derived : Base() {
            override fun greet() {}
        }
        """
        let ctx = try semaContext(
            from: [source],
            emit: .kirDump,
            frontendFlags: [
                    "plugin:org.jetbrains.kotlin.allopen:annotation=com.example.EntityA",
                    "plugin:org.jetbrains.kotlin.allopen:annotation=com.example.EntityB",
                ],
            includeStdlib: false
        )
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "the repeated annotation option must reach the all-open plugin in order: \(errors.map(\.message))"
        )
    }
}

/// Built-in compiler plugins (`-P plugin:<id>:<key>=<value>`): the all-open
/// plugin flips modality flags on annotated classes and their members before
/// inheritance/override validation, matching kotlinc's `kotlin-allopen`.
@Suite
struct CompilerPluginAllOpenTests {

    private let pluginFlag = "plugin:org.jetbrains.kotlin.allopen:annotation=com.example.Entity"

    private let source = """
    package com.example

    annotation class Entity

    @Entity
    class Base {
        fun greet(): String = "base"
        val name: String = "base"
    }

    class Derived : Base() {
        override fun greet(): String = "derived"
        override val name: String = "derived"
    }
    """

    @Test
    func testAllOpenAnnotationEnablesSubclassingAndOverrides() throws {
        let ctx = try semaContext(
            from: [source],
            emit: .executable,
            frontendFlags: [pluginFlag],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "all-open plugin must make the annotated class inheritable and its members overridable: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))"
        )
    }

    @Test
    func testWithoutPluginFlagClassStaysFinal() throws {
        let ctx = try semaContext(
            from: [source],
            expecting: [.error(atLeast: true)],
            emit: .executable,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(
            !errors.isEmpty,
            "without the plugin flag the annotated class must remain final"
        )
        #expect(errors.contains {
            $0.code == "KSWIFTK-SEMA-FINAL" && $0.message.contains("com.example.Base")
        })
    }

    @Test
    func directAllOpenSelectionPreservesRawUnicodeAndEntityOrder() {
        let decomposed = "e\u{301}"
        let composed = "é"
        let entities: [(kind: UInt64, parentPlusOne: UInt64, isPrivate: Bool, flags: UInt64, annotations: [String])] = [
            (0, 0, false, 0, [decomposed, "日本😀"]),
            (0, 0, false, 0, [composed]),
            (1, 1, false, 0, []),
            (1, 2, false, 0, []),
            (1, 1, true, 0, []),
            (0, 0, false, 0, [""]),
            (2, 6, false, 0, []),
        ]
        #expect(LeanParser.allOpenSelection(triggers: [decomposed, "", decomposed], entities: entities) == [0, 5, 2, 6])
        #expect(LeanParser.allOpenSelection(triggers: [composed], entities: entities) == [1, 3])
        #expect(LeanParser.allOpenSelection(triggers: ["日本😀"], entities: entities) == [0, 2])
        #expect(LeanParser.allOpenSelection(triggers: [], entities: entities) == [])
        #expect(LeanParser.allOpenSelection(triggers: [decomposed], entities: []) == [])
    }

    @Test
    func testUnannotatedClassStaysFinalWithPluginEnabled() throws {
        let source = """
        package com.example

        annotation class Entity

        class Plain {
            fun greet(): String = "plain"
        }

        class Child : Plain() {
            override fun greet(): String = "child"
        }
        """
        let ctx = try semaContext(
            from: [source],
            expecting: [.error(atLeast: true)],
            emit: .kirDump,
            frontendFlags: [pluginFlag],
            includeStdlib: false
        )
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(
            !errors.isEmpty,
            "classes without the trigger annotation must remain final"
        )
    }

    @Test
    func testExplicitFinalMemberStaysNonOverridable() throws {
        let source = """
        package com.example

        annotation class Entity

        @Entity
        class Base {
            final fun greet(): String = "base"
        }

        class Derived : Base() {
            override fun greet(): String = "derived"
        }
        """
        let ctx = try semaContext(
            from: [source],
            expecting: [.error(atLeast: true)],
            emit: .kirDump,
            frontendFlags: [pluginFlag],
            includeStdlib: false
        )
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(
            !errors.isEmpty,
            "an explicit final member must stay non-overridable under all-open"
        )
    }

    @Test
    func testLeanSelectionPreservesPrivateFinalAndNestedMemberFlags() throws {
        let source = """
        package com.example

        annotation class Entity

        @Entity
        class Base {
            fun openMe(): String = "open"
            private fun hidden(): String = "hidden"
            final fun fixed(): String = "fixed"

            class Nested {
                fun nestedMember(): String = "nested"
            }

            @Entity
            class AnnotatedNested {
                fun annotatedNestedMember(): String = "annotated"
            }
        }
        """
        let ctx = try semaContext(
            from: [source],
            emit: .kirDump,
            frontendFlags: [pluginFlag],
            includeStdlib: false
        )
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "all-open fixture must compile: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")
        let sema = try #require(ctx.sema)
        func symbol(named name: String) -> SemanticSymbol? {
            sema.symbols.allSymbols().first { ctx.interner.resolve($0.name) == name }
        }
        #expect(symbol(named: "Base")?.flags.contains(.openType) == true)
        #expect(symbol(named: "openMe")?.flags.contains(.openType) == true)
        #expect(symbol(named: "hidden")?.flags.contains(.openType) != true)
        #expect(symbol(named: "fixed")?.flags.contains(.openType) != true)
        #expect(symbol(named: "Nested")?.flags.contains(.openType) == true)
        #expect(symbol(named: "nestedMember")?.flags.contains(.openType) != true)
        #expect(symbol(named: "AnnotatedNested")?.flags.contains(.openType) == true)
        #expect(symbol(named: "annotatedNestedMember")?.flags.contains(.openType) == true)
    }
}
#endif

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
