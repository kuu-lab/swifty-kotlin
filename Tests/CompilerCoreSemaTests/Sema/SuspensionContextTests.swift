@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SuspensionContextTests {

    @Test
    func noStdlibPositiveFixtureKeepsSuspendAndInlineContextsAccepted() throws {
        let ctx = try semaContext(from: """
        suspend fun sf(): Int = 1
        inline fun direct(block: () -> Int): Int = block()
        fun ordinary(block: () -> Unit) { block() }

        suspend fun caller(): Int {
            direct { sf() }
            return sf()
        }

        fun lambdaOwner() {
            val block: suspend () -> Int = { sf() }
        }

        suspend fun nestedPositive() {
            ordinary {
                val nested: suspend () -> Int = { direct { sf() } }
            }
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "coroutines", "RestrictsSuspension"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupNominal(fqName: fqName) == nil)
        #expect(sema.symbols.lookupAll(
            fqName: fqName + [ctx.interner.intern("<init>")]
        ).isEmpty)
    }

    @Test
    func restrictsSuspensionRequiresADeclarationWithoutStdlib() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.RestrictsSuspension
        fun marker(value: RestrictsSuspension) = value
        """, expecting: [
            .error("KSWIFTK-SEMA-UNRESOLVED-IMPORT"),
            .error("KSWIFTK-SEMA-0025", containing: "RestrictsSuspension"),
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(sema.symbols.lookupNominal(fqName: ["kotlin", "coroutines", "RestrictsSuspension"].map(ctx.interner.intern)) == nil)
    }

    @Test
    func restrictsSuspensionUsesItsBundledDeclaration() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.RestrictsSuspension

        @RestrictsSuspension
        class Restricted
        """, bundledStdlibFiles: [
            "kotlin/Annotation.kt",
            "kotlin/annotation/Annotations.kt",
            "kotlin/SinceKotlin.kt",
            "kotlin/coroutines/RestrictsSuspension.kt",
        ])
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "coroutines", "RestrictsSuspension"].map(ctx.interner.intern)
        let annotation = try #require(sema.symbols.lookupNominal(fqName: fqName))
        #expect(sema.symbols.symbol(annotation)?.kind == .annotationClass)
        #expect(!sema.symbols.isSyntheticStubSymbol(annotation))
        let file = try #require(sema.symbols.sourceFileID(for: annotation))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/coroutines/RestrictsSuspension.kt")
        let records = sema.symbols.annotations(for: annotation)
        #expect(records.contains {
            $0.annotationFQName == "kotlin.annotation.Target" && $0.arguments == ["AnnotationTarget.CLASS"]
        })
        #expect(records.contains {
            $0.annotationFQName == "kotlin.annotation.Retention" && $0.arguments == ["AnnotationRetention.BINARY"]
        })
        let constructor = try #require(sema.symbols.lookupAll(
            fqName: fqName + [ctx.interner.intern("<init>")]
        ).first { id in
            sema.symbols.symbol(id)?.kind == .constructor
                && sema.symbols.functionSignature(for: id)?.parameterTypes.isEmpty == true
        })
        #expect(sema.symbols.parentSymbol(for: constructor) == annotation)
        #expect(sema.symbols.symbol(constructor)?.visibility == .public)
        let signature = try #require(sema.symbols.functionSignature(for: constructor))
        #expect(sema.types.kind(of: signature.returnType) == .classType(ClassType(
            classSymbol: annotation, args: [], nullability: .nonNull
        )))
        #expect(signature.typeParameterSymbols.isEmpty)
    }

    @Test
    func noStdlibNegativeFixtureKeepsNonInlineBoundariesRejected() throws {
        let context = try semaContext(from: """
        suspend fun sf(): Int = 1
        inline fun direct(block: () -> Int): Int = block()
        fun ordinary(block: () -> Unit) { block() }

        suspend fun nestedNegative() {
            ordinary {
                val nested: suspend () -> Int = {
                    ordinary { sf() }
                    1
                }
            }
        }

        fun plainCaller(): Int = sf()
        suspend fun inlineThroughNonInline() {
            ordinary { direct { sf() } }
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0308", containing: "can only be called from a coroutine or another suspend function", count: 3),
        ], includeStdlib: false)
        let offsets = context.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-0308" }
            .compactMap { $0.primaryRange?.start.offset }
        #expect(offsets.count == 3)
        for (earlier, later) in zip(offsets, offsets.dropFirst()) {
            #expect(earlier < later)
        }
    }

    @Test
    func noStdlibCoroutineContextFixtureKeepsPropertyDiagnosticEntryAndCode() throws {
        let context = try semaContext(from: """
        fun firstNegative() {
            kotlin.coroutines.coroutineContext
        }

        suspend fun positive() {
            kotlin.coroutines.coroutineContext
        }

        fun secondNegative() {
            kotlin.coroutines.coroutineContext
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0313", containing: "can only be accessed from a coroutine or suspend function", count: 2),
        ], includeStdlib: false)
        let offsets = context.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-0313" }
            .compactMap { $0.primaryRange?.start.offset }
        #expect(offsets.count == 2)
        for (earlier, later) in zip(offsets, offsets.dropFirst()) {
            #expect(earlier < later)
        }
    }
}

@Suite
struct SuspendCoroutineDeclarationIdentityTests {
    @Test
    func lexicalDeclarationsRetainTheirOwnCallAndLambdaTypes() throws {
        let ctx = try semaContext(from: """
        package sample
        fun suspendCoroutine(block: (Int) -> Int): Int = block(7)
        fun user(): Int = suspendCoroutine { x -> x + 1 }
        fun shadow(suspendCoroutine: (Int) -> Int): Int = suspendCoroutine(7)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("suspendCoroutine")
        var functions = 0
        var values = 0
        for i in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(i))
            guard case let .call(callee, _, args, _) = ast.arena.expr(id),
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  calleeName == name, args.count == 1
            else { continue }
            if case .lambdaLiteral = ast.arena.expr(args[0].expr) {
                let selected = try #require(sema.bindings.callBindings[id]?.chosenCallee)
                #expect(sema.symbols.symbol(selected)?.fqName == [ctx.interner.intern("sample"), name])
                let lambdaType = try #require(sema.bindings.exprTypes[args[0].expr])
                guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
                    Issue.record("Expected ordinary lambda type")
                    continue
                }
                #expect(function.params == [sema.types.intType])
                #expect(function.returnType == sema.types.intType)
                functions += 1
            } else {
                guard case .localValue = sema.bindings.callableTarget(for: id) else {
                    Issue.record("Expected lexical function-valued parameter")
                    continue
                }
                values += 1
            }
        }
        #expect(functions == 1)
        #expect(values == 1)

        let intrinsicFQName = ["kotlin", "coroutines", "intrinsics", "suspendCoroutineUninterceptedOrReturn"]
            .map(ctx.interner.intern)
        let intrinsic = try #require(sema.symbols.lookupAll(fqName: intrinsicFQName).first { id in
            sema.symbols.symbol(id)?.kind == .function
        })
        let info = try #require(sema.symbols.symbol(intrinsic))
        #expect(info.flags.contains([.inlineFunction, .suspendFunction]))
        let signature = try #require(sema.symbols.functionSignature(for: intrinsic))
        #expect(signature.isSuspend)
        let parameter = try #require(signature.typeParameterSymbols.first)
        #expect(sema.types.kind(of: signature.returnType) == .typeParam(TypeParamType(
            symbol: parameter, nullability: .nonNull
        )))
        let block = try #require(signature.parameterTypes.first)
        guard case let .functionType(blockType) = sema.types.kind(of: block) else {
            Issue.record("Expected the intrinsic's continuation callback type")
            return
        }
        let continuation = try #require(sema.symbols.lookupNominal(
            fqName: ["kotlin", "coroutines", "Continuation"].map(ctx.interner.intern)
        ))
        let continuationArgument = try #require(blockType.params.first)
        #expect(sema.types.kind(of: continuationArgument) == .classType(ClassType(
            classSymbol: continuation, args: [.invariant(signature.returnType)], nullability: .nonNull
        )))
        #expect(blockType.returnType == sema.types.nullableAnyType)
    }
}
