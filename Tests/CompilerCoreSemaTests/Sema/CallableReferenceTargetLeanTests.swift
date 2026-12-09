@testable import CompilerCore
import Testing

struct CallableReferenceTargetLeanTests {
    @Test
    func exactMatchesUseAdapterAndGenericPriorityThenSymbolOrder() {
        let adaptedConcrete = SymbolID(rawValue: -2)
        let directGeneric = SymbolID(rawValue: -1)
        let firstDirectConcrete = SymbolID(rawValue: 2)
        let lastDirectConcrete = SymbolID(rawValue: 3)
        var probed: [SymbolID] = []

        let target = LeanParser.chooseCallableReferenceTarget(
            candidates: [lastDirectConcrete, directGeneric, firstDirectConcrete, adaptedConcrete],
            expectedContext: { .functionWithRelaxedReturn },
            probe: { probe, candidate in
                #expect(probe == .exactFunction)
                probed.append(candidate)
                switch candidate {
                case adaptedConcrete: return .adapterConcrete
                case directGeneric: return .directGeneric
                default: return .directConcrete
                }
            },
            allowsUnmatched: { _ in
                Issue.record("An exact match must skip the unmatched fallback")
                return false
            }
        )

        #expect(target == firstDirectConcrete)
        #expect(probed == [adaptedConcrete, directGeneric, firstDirectConcrete, lastDirectConcrete])
    }

    @Test
    func relaxedMatchesKeepTheOriginalExactAdapterPriority() {
        let generic = SymbolID(rawValue: 0)
        let concrete = SymbolID(rawValue: 1)
        var exactProbes: [SymbolID] = []
        var relaxedProbes: [SymbolID] = []

        let target = LeanParser.chooseCallableReferenceTarget(
            candidates: [concrete, generic],
            expectedContext: { .functionWithRelaxedReturn },
            probe: { probe, candidate in
                switch probe {
                case .exactFunction:
                    exactProbes.append(candidate)
                    return .none
                case .relaxedReturn:
                    #expect(exactProbes == [generic, concrete])
                    relaxedProbes.append(candidate)
                    return candidate == concrete ? .adapterConcrete : .directGeneric
                case .returnOnly:
                    Issue.record("A function context must skip return-only probes")
                    return .none
                }
            },
            allowsUnmatched: { _ in
                Issue.record("A relaxed match must skip the unmatched fallback")
                return false
            }
        )

        #expect(target == concrete)
        #expect(exactProbes == [generic, concrete])
        #expect(relaxedProbes == [generic, concrete])
    }

    @Test(arguments: [0, 1, 2])
    func returnContextRequiresAUniqueMatchOrAnUnmatchedSingleton(matchCount: Int) {
        let first = SymbolID(rawValue: 1)
        let second = SymbolID(rawValue: 2)
        let candidates = matchCount == 0 ? [second] : [second, first]
        var probed: [SymbolID] = []
        let target = LeanParser.chooseCallableReferenceTarget(
            candidates: candidates,
            expectedContext: { .returnOnly },
            probe: { probe, candidate in
                #expect(probe == .returnOnly)
                probed.append(candidate)
                return matchCount == 2 || (matchCount == 1 && candidate == second) ? .directConcrete : .none
            },
            allowsUnmatched: { _ in
                Issue.record("A return-only context must skip the function fallback")
                return false
            }
        )

        #expect(target == (matchCount == 2 ? nil : second))
        #expect(probed == (matchCount == 0 ? [second] : [first, second]))
    }

    @Test(arguments: [0, 1, 2])
    func unmatchedFunctionFallbackIsOnlyProbedForASingleton(candidateCount: Int) {
        let candidate = SymbolID(rawValue: Int32.max)
        let candidates = Array(repeating: candidate, count: candidateCount)
        var contextReads = 0
        var probed = 0
        var fallbackChecks = 0

        let target = LeanParser.chooseCallableReferenceTarget(
            candidates: candidates,
            expectedContext: {
                contextReads += 1
                return .function
            },
            probe: { probe, _ in
                #expect(probe == .exactFunction)
                probed += 1
                return .none
            },
            allowsUnmatched: { symbol in
                #expect(symbol == candidate)
                fallbackChecks += 1
                return true
            }
        )

        #expect(target == (candidateCount == 1 ? candidate : nil))
        #expect(contextReads == (candidateCount == 0 ? 0 : 1))
        #expect(probed == candidateCount)
        #expect(fallbackChecks == (candidateCount == 1 ? 1 : 0))
    }
}
