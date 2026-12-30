@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OutputStreamDescriptionOverrideProbeTests {
    private static let source = """
        import java.io.OutputStream
        import java.io.InputStream
        import java.io.ByteArrayOutputStream
        open class CustomOutput : OutputStream() {
            override fun write(value: Int) {}
            override fun write(buffer: ByteArray) {}
            override fun write(buffer: ByteArray, offset: Int, length: Int) {}
            override fun flush() {}
            override fun close() {}
            override fun toString(): String = "custom"
            open fun marker(): Int = 123
            fun parentDescription(): String = super.toString()
        }
        fun baseText(value: OutputStream): String = value.toString()
        fun safeText(value: OutputStream?): String? = value?.toString()
        fun inputText(value: InputStream): String = value.toString()
        fun concreteText(value: ByteArrayOutputStream): String = value.toString()
        fun erasedText(value: Any): String = value.toString()
        """

    @Test func authoredRootUsesReservedSlotAndSuperStaysDirect() throws {
        let context = try kirContext(from: Self.source, bundledStdlibFiles: [
            "native/OutputStream.kt", "native/ByteArrayOutputStream.kt",
        ])
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let interner = context.interner
        let symbols = sema.symbols
        func member(_ names: [String]) throws -> SymbolID {
            try #require(symbols.lookupAll(fqName: names.map(interner.intern)).first {
                symbols.symbol($0)?.kind == .function
            })
        }
        let root = try #require(symbols.lookupNominal(fqName: ["java", "io", "OutputStream"].map(interner.intern)))
        let custom = try #require(symbols.lookupNominal(fqName: [interner.intern("CustomOutput")]))
        let rootMethod = try member(["java", "io", "OutputStream", "toString"])
        let overrideMethod = try member(["CustomOutput", "toString"])
        let marker = try member(["CustomOutput", "marker"])
        let rootLayout = try #require(symbols.nominalLayout(for: root))
        let customLayout = try #require(symbols.nominalLayout(for: custom))
        #expect(rootLayout.vtableSize == 9)
        #expect(rootLayout.vtableSlots[rootMethod] == 0)
        #expect(customLayout.vtableSlots[overrideMethod] == 0)
        #expect(customLayout.vtableSlots[marker] == 9)
        let rootInfo = try #require(symbols.symbol(rootMethod))
        #expect(rootInfo.flags.contains(.openType))
        #expect(!rootInfo.flags.contains(.finalMember))
        let rootFile = try #require(rootInfo.declSite?.start.file)
        #expect(context.sourceManager.path(of: rootFile) == "__bundled_native/OutputStream.kt")

        func function(_ name: String) throws -> KIRFunction {
            try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
                guard case let .function(function) = entry, interner.resolve(function.name) == name else { return nil }
                return function
            }.first)
        }
        func hasDirect(_ function: KIRFunction, _ name: String) -> Bool {
            function.body.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return interner.resolve(callee) == name
            }
        }
        for name in ["baseText", "safeText"] {
            let function = try function(name)
            #expect(function.body.contains {
                guard case let .virtualCall(symbol, _, _, _, _, canThrow, _, .vtable(slot)) = $0 else { return false }
                return symbol == rootMethod && slot == 0 && canThrow
            })
            #expect(!hasDirect(function, "__kk_io_stream_to_string"))
        }
        let parent = try function("parentDescription")
        #expect(parent.body.contains {
            guard case let .call(_, callee, _, _, canThrow, _, isSuper, _) = $0 else { return false }
            return interner.resolve(callee) == "__kk_io_stream_to_string" && canThrow && isSuper
        })
        #expect(hasDirect(try function("inputText"), "__kk_io_stream_to_string"))
        #expect(hasDirect(try function("concreteText"), "__kk_bytearray_output_stream_to_string"))
        #expect(hasDirect(try function("erasedText"), "__kk_any_member_to_string_throwing"))
    }

    @Test func oldBootstrapStillRejectsOverrideUntilTargetContractIsProven() throws {
        _ = try semaContext(from: Self.source, expecting: [
            .error("KSWIFTK-SEMA-FINAL", containing: "toString"),
        ])
        let legacy = try kirContext(from: """
            import java.io.OutputStream
            fun legacyText(value: OutputStream): String = value.toString()
            """)
        let module = try #require(legacy.kir)
        let function = try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
            guard case let .function(function) = entry, legacy.interner.resolve(function.name) == "legacyText" else { return nil }
            return function
        }.first)
        #expect(function.body.contains {
            guard case let .call(_, callee, _, _, canThrow, _, _, _) = $0 else { return false }
            return legacy.interner.resolve(callee) == "__kk_io_stream_to_string" && canThrow
        })
        #expect(!function.body.contains { if case .virtualCall = $0 { return true }; return false })
    }
}
