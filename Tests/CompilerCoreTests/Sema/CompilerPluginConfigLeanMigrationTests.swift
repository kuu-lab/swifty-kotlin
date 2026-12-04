#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct CompilerPluginConfigLeanMigrationTests {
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
    func emptyIDsKeysAndIncompleteFlagsMatchLegacyBehavior() {
        let config = CompilerPluginConfig.parse(frontendFlags: [
            "plugin::=empty=key",
            "plugin:example-no-option-separator",
            "plugin:example:key-without-equals",
            "plugin:example:=empty-key",
        ])

        #expect(config.optionValues(for: "", key: "") == ["empty=key"])
        #expect(config.optionValues(for: "example", key: "") == ["empty-key"])
        #expect(config.optionValues(for: "example", key: "key-without-equals") == [])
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
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: [
                    "plugin:org.jetbrains.kotlin.allopen:annotation=com.example.EntityA",
                    "plugin:org.jetbrains.kotlin.allopen:annotation=com.example.EntityB",
                ],
                includeStdlib: false
            )
            try runSema(ctx)
            let errors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            #expect(
                errors.isEmpty,
                "the repeated annotation option must reach the all-open plugin in order: \(errors.map(\.message))"
            )
        }
    }
}
#endif
