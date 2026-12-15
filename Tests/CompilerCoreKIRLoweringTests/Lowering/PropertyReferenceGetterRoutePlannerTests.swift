import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite("Property reference getter route planner")
struct PropertyReferenceGetterRoutePlannerTests {
    private typealias Route = LeanPropertyReferenceGetterRoutePlanner.Route

    private func legacyRoute(
        cachedVirtualThunk: Bool,
        virtualGetterAvailable: Bool,
        sourceGetterAvailable: Bool,
        externalGetterAvailable: Bool
    ) -> Route {
        if cachedVirtualThunk || virtualGetterAvailable { return .virtualThunk }
        if sourceGetterAvailable { return .sourceGetter }
        if externalGetterAvailable { return .externalGetter }
        return .missing
    }

    @Test("Lean route matches the previous priority for every availability combination")
    func matchesLegacyPriority() {
        for flags in UInt8(0)..<16 {
            let cachedVirtualThunk = flags & 1 != 0
            let virtualGetterAvailable = flags & 2 != 0
            let sourceGetterAvailable = flags & 4 != 0
            let externalGetterAvailable = flags & 8 != 0
            let actual = LeanPropertyReferenceGetterRoutePlanner.authoritativeRoute(
                cachedVirtualThunk: cachedVirtualThunk,
                virtualGetterAvailable: virtualGetterAvailable,
                sourceGetterAvailable: sourceGetterAvailable,
                externalGetterAvailable: externalGetterAvailable
            )
            let expected = legacyRoute(
                cachedVirtualThunk: cachedVirtualThunk,
                virtualGetterAvailable: virtualGetterAvailable,
                sourceGetterAvailable: sourceGetterAvailable,
                externalGetterAvailable: externalGetterAvailable
            )
            #expect(actual == expected, "flags \(flags)")
        }
    }

    @Test("The virtual route precedes source and external getters")
    func virtualRouteHasPriority() {
        #expect(LeanPropertyReferenceGetterRoutePlanner.authoritativeRoute(
            cachedVirtualThunk: true,
            virtualGetterAvailable: false,
            sourceGetterAvailable: true,
            externalGetterAvailable: true
        ) == .virtualThunk)
        #expect(LeanPropertyReferenceGetterRoutePlanner.authoritativeRoute(
            cachedVirtualThunk: false,
            virtualGetterAvailable: true,
            sourceGetterAvailable: true,
            externalGetterAvailable: true
        ) == .virtualThunk)
    }
    @Test("Source property overrides use virtual getter dispatch")
    func sourceOverrideUsesVirtualThunk() throws {
        let ctx = makeContextFromSource("""
        package kotlin.reflect

        open class Base { open val tag: Int get() = 1 }
        class Derived : Base() { override val tag: Int get() = 2 }
        fun read(value: Base): Int {
            val property: (Base) -> Int = Base::tag
            return property(value)
        }
        """, includeStdlib: false)
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let dispatches = findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> KIRDispatchKind? in
                guard case let .virtualCall(_, callee, _, _, _, _, _, dispatch) = instruction,
                      ctx.interner.resolve(callee) == "get"
                else { return nil }
                return dispatch
            }
        }
        #expect(dispatches.contains { if case .vtable = $0 { true } else { false } }, "\(dispatches)")
    }

    @Test("Imported extension property references use the KLIB getter link")
    func importedKlibExtensionPropertyUsesExternalGetter() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try """
        {"formatVersion":1,"moduleName":"PropertyFixture","metadata":"metadata.bin"}
        """.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try """
        symbols=1
        property _ fq=callbacks.doubled schema=v1 sig=I recv=I getterLink=fixture_doubled
        """.write(to: directory.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: """
        import callbacks.doubled
        fun main() {
            val getter: (Int) -> Int = Int::doubled
            getter(21)
        }
        """) { path in
            let context = makeCompilationContext(
                inputs: [path],
                moduleName: "PropertyConsumer",
                emit: .kirDump,
                searchPaths: [directory.path],
                includeStdlib: false
            )
            try runToLowering(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let module = try #require(context.kir)
            let sema = try #require(context.sema)
            let property = try #require(sema.symbols.lookup(
                fqName: ["callbacks", "doubled"].map(context.interner.intern)
            ))
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            #expect(sema.symbols.symbol(property)?.flags.contains(.importedLibrary) == true)
            #expect(sema.symbols.externalLinkName(for: getter) == "fixture_doubled")
            let calls = findAllKIRFunctions(in: module).flatMap { function in
                function.body.filter { instruction in
                    guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                    return context.interner.resolve(callee) == "fixture_doubled"
                }
            }
            #expect(calls.count == 1, "Expected one imported getter call in the property-reference thunk")
            if let call = calls.first, case let .call(symbol, _, _, _, _, _, _, _) = call {
                #expect(symbol == getter)
            }
        }
    }

}
