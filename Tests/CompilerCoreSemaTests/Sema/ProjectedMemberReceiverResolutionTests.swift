@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ProjectedReceiverVariancePolicyTests {
    private struct Fixture {
        let interner: StringInterner
        let sema: SemaModule
        let driver: TypeCheckDriver

        init() {
            let (sema, _, _, interner) = makeSemaModule()
            self.interner = interner
            self.sema = sema
            driver = TypeCheckDriver(
                ast: ASTModule(files: [], arena: ASTArena(), declarationCount: 0, tokenCount: 0),
                sema: sema,
                solver: ConstraintSolver(),
                resolver: OverloadResolver(),
                dataFlow: DataFlowAnalyzer(),
                interner: interner,
                diagnostics: sema.diagnostics
            )
        }

        func function(_ qualifiedName: String) -> SymbolID {
            let name = interner.internQualifiedName(qualifiedName)
            return sema.symbols.define(
                kind: .function, name: name.last!, fqName: name, declSite: nil, visibility: .public
            )
        }

        func allows(_ symbol: SymbolID) -> Bool {
            driver.callChecker.allowsProjectedReceiverUnsafeVariance(symbol, sema: sema, interner: interner)
        }
    }

    @Test
    func usesTheLinkNameBeforeMatchingAnExactOwnerAndMember() {
        let fixture = Fixture()
        let sequenceContains = fixture.function("kotlin.sequences.Sequence.contains")
        fixture.sema.symbols.setExternalLinkName("kk_unknown", for: sequenceContains)
        #expect(fixture.allows(sequenceContains))
        #expect(fixture.allows(fixture.function("kotlin.collections.Map.containsKey")))
        #expect(!fixture.allows(fixture.function("kotlin.collections.Map.containsKey")))
        #expect(!fixture.allows(fixture.function("kotlin.collections.MutableList.contains")))
        #expect(!fixture.allows(fixture.function("user.collections.List.contains")))

        let candidate = fixture.function("user.collections.Set.contains")
        #expect(!fixture.allows(candidate))
        fixture.sema.symbols.setExternalLinkName("__kk_set_contains", for: candidate)
        #expect(fixture.allows(candidate))
    }

    @Test(arguments: ["maxBy", "maxByOrNull", "minBy", "minByOrNull"])
    func retiredListSelectorLinksDoNotGrantUnsafeVariance(member: String) {
        let fixture = Fixture()
        let lookalike = fixture.function("user.collections.List.\(member)")
        fixture.sema.symbols.setExternalLinkName("kk_list_\(member)", for: lookalike)
        #expect(!fixture.allows(lookalike))
        // Keep existing declaration-owner rules, not spellings inferred from ABI.
        #expect(fixture.allows(fixture.function("kotlin.collections.List.\(member)")) == (member != "maxBy"))
    }

    @Test
    func retiredListMaxByOrNullLinkDoesNotGrantUnsafeVariance() {
        let fixture = Fixture()
        let lookalike = fixture.function("user.collections.List.maxByOrNull")
        fixture.sema.symbols.setExternalLinkName("kk_list_maxByOrNull", for: lookalike)
        #expect(!fixture.allows(lookalike))
        #expect(fixture.allows(fixture.function("kotlin.collections.List.maxByOrNull")))
    }

    @Test(arguments: [
        "maxOf", "maxOfOrNull", "minOf", "minOfOrNull", "maxWithOrNull", "minWithOrNull", "maxWith", "minWith",
        "maxOfWith", "maxOfWithOrNull", "minOfWith", "minOfWithOrNull",
    ])
    func retiredListValueAndComparatorLinksDoNotGrantUnsafeVariance(member: String) {
        let fixture = Fixture()
        let lookalike = fixture.function("user.collections.List.\(member)")
        fixture.sema.symbols.setExternalLinkName("kk_list_\(member)", for: lookalike)
        #expect(!fixture.allows(lookalike))
        #expect(fixture.allows(fixture.function("kotlin.collections.List.\(member)")))
    }

    @Test
    func mutableMapRemoveRequiresTheMatchingSignatureAndAnnotation() {
        let fixture = Fixture()
        let remove = fixture.function("kotlin.collections.MutableMap.remove")
        let symbols = fixture.sema.symbols
        let type = fixture.sema.types.anyType
        #expect(!fixture.allows(remove))

        for arity in 0...3 {
            symbols.setFunctionSignature(
                FunctionSignature(parameterTypes: Array(repeating: type, count: arity), returnType: type),
                for: remove
            )
            symbols.setAnnotations([MetadataAnnotationRecord(annotationFQName: "user.InlineOnly")], for: remove)
            #expect(fixture.allows(remove) == (arity == 2))

            symbols.setAnnotations([MetadataAnnotationRecord(annotationFQName: "kotlin.internal.InlineOnly")], for: remove)
            #expect(fixture.allows(remove) == (arity == 1))
        }
    }
}

#if canImport(Testing)
@Suite struct ProjectedIndexedSetterResolutionTests {
    @Test func projectedSetterUsesLexicalOperatorButWritableMembersStillWin() throws {
        let ctx = try semaContext(from: """
        class Holder<T> {
            operator fun set(index: Int, value: T) {}
        }
        operator fun Holder<out String>.set(index: Int, value: String) {}
        operator fun Holder<*>.set(index: Int, value: Int) {}
        fun projected(h: Holder<out String>) { h[0] = "extension" }
        fun starred(h: Holder<*>) { h[0] = 42 }
        fun invariant(h: Holder<String>) { h[0] = "member" }
        fun contravariant(h: Holder<in String>) { h[0] = "member" }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let setters = sema.bindings.callBindings.values.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee)
        }.filter { ctx.interner.resolve($0.name) == "set" }
        #expect(setters.count == 4)
        #expect(setters.filter { $0.fqName.count == 1 }.count == 2)
        #expect(setters.filter { $0.fqName.count == 2 }.count == 2)
    }

    @Test func projectedSetterStillRejectsAnUnrelatedExtension() throws {
        let ctx = try semaContext(from: """
        class Holder<T> {
            operator fun set(index: Int, value: T) {}
        }
        operator fun Holder<out String>.set(index: Int, value: String) {}
        fun rejected(h: Holder<out Int>) { h[0] = 42 }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-VAR-OUT", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }
}
#endif

#if canImport(Testing)
@Suite struct ProjectedMemberExtensionResolutionTests {
    @Test func projectionBlockedMemberDoesNotHideLexicalExtension() throws {
        let ctx = try semaContext(from: """
        class Holder<T> {
            fun put(value: T): Int = 1
        }
        fun Holder<out String>.put(value: String): Boolean = true
        fun Holder<*>.put(value: Int): Char = 'x'
        fun projected(holder: Holder<out String>): Boolean = holder.put("extension")
        fun starred(holder: Holder<*>): Char = holder.put(42)
        fun invariant(holder: Holder<String>): Int = holder.put("member")
        fun contravariant(holder: Holder<in String>): Int = holder.put("member")
        fun safe(holder: Holder<out String>?): Boolean? = holder?.put("extension")
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func projectedInputStillRequiresAnApplicableExtension() throws {
        let ctx = try semaContext(from: """
        class Holder<T> {
            fun put(value: T): Int = 1
        }
        fun Holder<out String>.put(value: String): Boolean = true
        fun rejected(holder: Holder<out Int>): Int = holder.put(42)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-VAR-OUT", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }
}
#endif
