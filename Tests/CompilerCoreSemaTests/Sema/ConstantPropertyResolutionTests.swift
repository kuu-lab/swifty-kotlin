@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation
import TestStdlibCache

@Suite
struct ConstMemberFoldLeanTests {
    @Test
    func rejectsSourceOperatorsEvenWhenOperandTypesPermitArithmetic() throws {
        let context = try semaContext(from: """
            package customConstOperators
            operator fun Char.times(other: Int): Int = 999
            const val explicitCall = 'A'.times(2)
            const val builtinCall = 3.times(2)
            """, expecting: [
                .error("KSWIFTK-SEMA-0083", containing: "must be a compile-time constant expression"),
            ], includeStdlib: false)

        let sema = try #require(context.sema)
        let interner = context.interner
        let builtin = try #require(sema.symbols.lookup(
            fqName: ["customConstOperators", "builtinCall"].map(interner.intern)
        ))
        #expect(sema.symbols.constValueExprKind(for: builtin) == .intLiteral(6))
    }
}

extension ConstPropertyEvaluationTests {
    @Test
    func floatingPointConstantsAndAnnotationArgumentsUseTotalOrder() throws {
        let ctx = try semaContext(from: """
        package floatingcomparison

        const val zeroEquality = -0.0f == 0.0f
        const val nanOrder = (0.0 / 0.0) > (1.0 / 0.0)

        annotation class FloatingComparison(val zero: Boolean, val nan: Boolean)
        @FloatingComparison(0.0f > -0.0f, (0.0 / 0.0) == (0.0 / 0.0))
        class Tagged {}
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let packageName = ctx.interner.intern("floatingcomparison")
        for (name, expected) in [
            ("zeroEquality", KIRExprKind.boolLiteral(false)),
            ("nanOrder", .boolLiteral(true)),
        ] {
            let symbol = try #require(sema.symbols.lookup(fqName: [packageName, ctx.interner.intern(name)]))
            #expect(sema.symbols.constValueExprKind(for: symbol) == expected, "Incorrect constant for \(name)")
        }

        let tagged = try #require(sema.symbols.lookup(fqName: [packageName, ctx.interner.intern("Tagged")]))
        let annotation = try #require(sema.symbols.annotations(for: tagged).first { $0.annotationFQName == "floatingcomparison.FloatingComparison" })
        let factory = try #require(annotation.factorySymbol)
        let construction = try #require(sema.bindings.annotationFactoryExpressions[factory])
        guard case let .call(_, _, arguments, _) = ast.arena.expr(construction) else {
            Issue.record("Expected an annotation constructor call")
            return
        }

        let evaluator = ConstPropertyEvaluator(ast: ast, sema: sema, interner: ctx.interner)
        #expect(arguments.map { evaluator.constantExpression($0.expr) } == [.boolLiteral(true), .boolLiteral(true)])
    }
}

#if canImport(Testing)
@Suite
struct ConstPropertyValidationTests {
    @Test
    func diagnosesMutableNullableClassConstant() throws {
        _ = try semaContext(from: "class Box { const var invalid: Int? = 1 }", expecting: [
            .error("KSWIFTK-SEMA-0403", containing: "only allowed on top level"),
            .error("KSWIFTK-SEMA-0400", containing: "modifier 'const' is not applicable to 'vars'"),
            .error("KSWIFTK-SEMA-0080", containing: "'const' modifier is not applicable to 'var'"),
            .error("KSWIFTK-SEMA-0082", containing: "type must be a primitive type or String"),
            .error("KSWIFTK-SEMA-0083", containing: "initializer must be a compile-time constant expression"),
        ], includeStdlib: false)
    }

    @Test
    func diagnosesGetterAtAccessorAndNullableTypeAtProperty() throws {
        let source = #"const val invalid: String? get() = "value""#
        let ctx = try semaContext(from: source, expecting: [
            .error("KSWIFTK-SEMA-0081", containing: "cannot have a getter"),
            .error("KSWIFTK-SEMA-0082", containing: "type must be a primitive type or String"),
        ], includeStdlib: false)
        let getter = try #require(source.range(of: "get()"))
        let getterOffset = source[..<getter.lowerBound].utf8.count
        let getterDiagnostic = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0081", severity: .error).first)
        let typeDiagnostic = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0082", severity: .error).first)
        #expect(getterDiagnostic.primaryRange?.start.offset == getterOffset)
        #expect(typeDiagnostic.primaryRange?.start.offset == 0)
    }

    @Test
    func diagnosesMissingInitializerWithoutGetter() throws {
        _ = try semaContext(from: "const val missing: Int", expecting: [
            .error("KSWIFTK-SEMA-0081", containing: "'const val' must have an initializer"),
            .error("KSWIFTK-SEMA-0424", containing: "property must be initialized"),
        ], includeStdlib: false)
    }

    @Test
    func acceptsInferredAndAnnotatedConstantsInAllowedPositions() throws {
        _ = try semaContext(from: """
            const val TOP = 1
            object Named { const val VALUE: String = "value" }
            class Box { companion object { const val VALUE: Int = 2 } }
            var ordinary: Int? = 3
            """, includeStdlib: false)
    }
}
#endif

@Suite
struct ImportedBooleanConstValidationTests {
    @Test(arguments: ["b:0", "b:1", "b:", "b:2", "b:false", "b:garbage", "b:01"], [false, true])
    func onlyCanonicalBooleanMetadataCanInitializeConsumerConst(literal: String, indexed: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var completed = false
        defer { if completed { try? FileManager.default.removeItem(at: directory) } }
        let artifact = directory.appendingPathComponent("boolean.kklib")
        try FileManager.default.createDirectory(at: artifact, withIntermediateDirectories: true)
        try """
        {"formatVersion":1,"moduleName":"BooleanMetadata","metadata":"metadata.bin"}
        """.write(to: artifact.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(
            kind: .property, fqName: "booleanproducer.ENABLED", typeSignature: "Z",
            constValueLiteral: literal
        )
        let encoder = MetadataEncoder()
        let metadata = indexed ? encoder.serializeIndexed([record]) : encoder.serialize([record])
        try metadata.write(to: artifact.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)
        let source = directory.appendingPathComponent("Consumer.kt")
        try """
        package booleanconsumer
        import booleanproducer.ENABLED
        const val COPIED: Boolean = ENABLED
        """.write(to: source, atomically: true, encoding: .utf8)
        let ctx = makeCompilationContext(
            inputs: [source.path], searchPaths: [artifact.path], includeStdlib: false
        )
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let imported = try #require(ctx.symbol("booleanproducer.ENABLED"))
        let copied = try #require(ctx.symbol("booleanconsumer.COPIED"))
        let canonical = literal == "b:0" || literal == "b:1"
        try #require(sema.symbols.symbol(imported)?.flags.contains(.constValue) == canonical)
        if canonical {
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try #require(sema.symbols.constValueExprKind(for: copied) == .boolLiteral(literal == "b:1"))
        } else {
            let errors = ctx.errorDiagnostics
            try #require(errors.count == 1, "\(errors)")
            try #require(errors.first?.code == "KSWIFTK-SEMA-0083")
            try #require(sema.symbols.constValueExprKind(for: imported) == nil)
            try #require(sema.symbols.constValueExprKind(for: copied) == nil)
        }
        completed = true
    }
}

// Records come from real Kotlin producer Sema and the production encoder.
// This Core test is not a claim of native-object producer/link validation.
@Suite
struct ImportedConstProducerContractTests {
    @Test(arguments: [false, true])
    func producerConstContractSurvivesConsumerImport(indexed: Bool) throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        var completed = false
        defer { if completed { try? fm.removeItem(at: base) } }
        let producerPath = base.appendingPathComponent("Producer.kt")
        try """
        package constantproducer
        class Capacity {
            companion object {
                const val SIZE: Int = 8192
                const val MESSAGE: String = "日本語 🐈"
                val ordinary: Int = 8192
            }
        }
        """.write(to: producerPath, atomically: true, encoding: .utf8)
        let producer = makeCompilationContext(
            inputs: [producerPath.path], moduleName: "ConstProducer", includeStdlib: false
        )
        try runSema(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let producerSema = try #require(producer.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: producerSema.symbols, types: producerSema.types,
            moduleName: "ConstProducer", interner: producer.interner, functionLinkNames: [:]
        ).filter { $0.fqName == "constantproducer" || $0.fqName.hasPrefix("constantproducer.") }
        let constant = try #require(records.first { $0.fqName == "constantproducer.Capacity.Companion.SIZE" })
        let ordinary = try #require(records.first { $0.fqName == "constantproducer.Capacity.Companion.ordinary" })
        try #require(constant.constValueLiteral == "i:8192")
        try #require(ordinary.constValueLiteral == nil)

        let artifact = base.appendingPathComponent("producer.kklib")
        try fm.createDirectory(at: artifact, withIntermediateDirectories: true)
        try """
        {"formatVersion":1,"moduleName":"ConstProducer","metadata":"metadata.bin"}
        """.write(to: artifact.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let metadata = indexed ? encoder.serializeIndexed(records) : encoder.serialize(records)
        try metadata.write(to: artifact.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        let positivePath = base.appendingPathComponent("Positive.kt")
        try """
        package constantconsumer
        import constantproducer.Capacity
        const val COPIED = Capacity.SIZE
        const val COPIED_MESSAGE = Capacity.MESSAGE
        fun ordinaryValue(): Int = Capacity.ordinary
        """.write(to: positivePath, atomically: true, encoding: .utf8)
        let positive = makeCompilationContext(
            inputs: [positivePath.path], moduleName: "ConstConsumer",
            searchPaths: [artifact.path], includeStdlib: false
        )
        try runSema(positive)
        try #require(!positive.diagnostics.hasError, "\(positive.diagnostics.diagnostics)")
        let sema = try #require(positive.sema)
        let imported = try #require(positive.symbol("constantproducer.Capacity.Companion.SIZE"))
        try #require(sema.symbols.symbol(imported)?.flags.contains(.constValue) == true)
        try #require(sema.symbols.constValueExprKind(for: imported) == .intLiteral(8192))
        let copied = try #require(positive.symbol("constantconsumer.COPIED"))
        try #require(sema.symbols.constValueExprKind(for: copied) == .intLiteral(8192))
        let copiedMessage = try #require(positive.symbol("constantconsumer.COPIED_MESSAGE"))
        try #require(sema.symbols.constValueExprKind(for: copiedMessage) ==
            .stringLiteral(positive.interner.intern("日本語 🐈")))
        let ordinaryImported = try #require(positive.symbol("constantproducer.Capacity.Companion.ordinary"))
        try #require(sema.symbols.symbol(ordinaryImported)?.flags.contains(.constValue) == false)
        try #require(sema.symbols.constValueExprKind(for: ordinaryImported) == nil)

        let negativePath = base.appendingPathComponent("Negative.kt")
        try """
        package invalidconsumer
        import constantproducer.Capacity
        const val NOT_CONSTANT = Capacity.ordinary
        """.write(to: negativePath, atomically: true, encoding: .utf8)
        let negative = makeCompilationContext(
            inputs: [negativePath.path], moduleName: "NegativeConsumer",
            searchPaths: [artifact.path], includeStdlib: false
        )
        try runSema(negative)
        let errors = negative.errorDiagnostics
        try #require(errors.count == 1, "\(errors)")
        try #require(errors.first?.code == "KSWIFTK-SEMA-0083")
        let negativeSema = try #require(negative.sema)
        let invalid = try #require(negativeSema.symbols.lookup(
            fqName: ["invalidconsumer", "NOT_CONSTANT"].map(negative.interner.intern)
        ))
        try #require(negativeSema.symbols.constValueExprKind(for: invalid) == nil)
        completed = true
    }
}
