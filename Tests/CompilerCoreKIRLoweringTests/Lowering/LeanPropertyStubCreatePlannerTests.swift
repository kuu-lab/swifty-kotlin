@testable import CompilerCore
import Testing

@Suite(.serialized)
struct LeanPropertyStubCreatePlannerTests {
    @Test func localStubOverridesWrapperAndOmitsDescriptionAndDelegateHandle() {
        for isMutable in [false, true] {
            let decision = LeanPropertyStubCreatePlanner.decide(
                isLocal: true,
                ownerKind: .class,
                hasExtensionReceiver: true,
                isMutable: isMutable,
                wrapperAvailable: true,
                hasDelegateValue: true
            )

            #expect(decision.stubKind == .localStub)
            #expect(decision.shape.arity == 0)
            #expect(decision.shape.isMutable == isMutable)
            #expect(decision.hasOwnerReceiver)
            #expect(decision.hasExtensionReceiver)
            #expect(!decision.attachDescription)
            #expect(!decision.attachDelegateHandle)
        }
    }

    @Test func realWrapperTakesPriorityAndCarriesMemberExtensionShape() {
        let decision = LeanPropertyStubCreatePlanner.decide(
            isLocal: false,
            ownerKind: .class,
            hasExtensionReceiver: true,
            isMutable: true,
            wrapperAvailable: true,
            hasDelegateValue: true
        )

        #expect(decision.stubKind == .realWrapper)
        #expect(decision.shape == .mutableProperty2)
        #expect(decision.attachDescription)
        #expect(!decision.attachDelegateHandle)
    }

    @Test func typedCacheUsesOwnerAndExtensionReceiverArity() {
        let cases: [(SymbolKind?, Bool, Bool, LeanPropertyStubCreatePlanner.PropertyShape)] = [
            (nil, false, false, .property0),
            (.class, false, false, .property1),
            (nil, true, false, .property1),
            (.class, true, false, .property2),
            (.class, true, true, .mutableProperty2),
        ]

        for (ownerKind, hasExtensionReceiver, isMutable, expectedShape) in cases {
            let decision = LeanPropertyStubCreatePlanner.decide(
                isLocal: false,
                ownerKind: ownerKind,
                hasExtensionReceiver: hasExtensionReceiver,
                isMutable: isMutable,
                wrapperAvailable: false,
                hasDelegateValue: true
            )

            #expect(decision.stubKind == .cachedTypedStub)
            #expect(decision.shape == expectedShape)
            #expect(decision.attachDescription)
            #expect(decision.attachDelegateHandle)
        }
    }

    @Test func nominalOwnerKindsContributeAReceiver() {
        for ownerKind in [SymbolKind.class, .interface, .object, .enumClass, .annotationClass] {
            let decision = LeanPropertyStubCreatePlanner.decide(
                isLocal: false,
                ownerKind: ownerKind,
                hasExtensionReceiver: false,
                isMutable: false,
                wrapperAvailable: false,
                hasDelegateValue: false
            )

            #expect(decision.hasOwnerReceiver)
            #expect(decision.shape == .property1)
            #expect(!decision.attachDelegateHandle)
        }
    }

    @Test func nonNominalOwnerAndMissingDelegateDoNotAddReceiverOrHandle() {
        let decision = LeanPropertyStubCreatePlanner.decide(
            isLocal: false,
            ownerKind: .function,
            hasExtensionReceiver: false,
            isMutable: false,
            wrapperAvailable: false,
            hasDelegateValue: false
        )

        #expect(decision.stubKind == .cachedTypedStub)
        #expect(decision.shape == .property0)
        #expect(!decision.hasOwnerReceiver)
        #expect(decision.attachDescription)
        #expect(!decision.attachDelegateHandle)
    }
}
