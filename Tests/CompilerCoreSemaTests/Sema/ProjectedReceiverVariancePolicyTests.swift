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
    func repeatedBridgeReadsPreserveDecodedRules() throws {
        let first = try #require(LeanParser.projectedReceiverVariancePolicy())
        #expect(!first.externalLinks.isEmpty)
        #expect(first.memberRules.count == ProjectedReceiverVariancePolicy.Owner.allCases.count)
        for _ in 0 ..< 8 {
            let next = try #require(LeanParser.projectedReceiverVariancePolicy())
            #expect(next.externalLinks == first.externalLinks)
            #expect(next.memberRules.mapValues { $0.mapValues(\.signatureMask) }
                == first.memberRules.mapValues { $0.mapValues(\.signatureMask) })
        }
    }

    @Test
    func usesTheLinkNameBeforeMatchingAnExactOwnerAndMember() throws {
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
        let policy = try #require(LeanParser.projectedReceiverVariancePolicy())
        let allowedLink = try #require(policy.externalLinks.sorted().first)
        fixture.sema.symbols.setExternalLinkName(allowedLink, for: candidate)
        #expect(fixture.allows(candidate))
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
