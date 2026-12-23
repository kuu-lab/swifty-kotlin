import Batteries.Tactic.OpenPrivate
import ParserProofs.KlibIr

namespace ParserProofs.Tests.KlibIrFlagExamples

section

open ParserProofs.KlibIrFlags

example : (decode ((0 : UInt64) <<< 1)).visibility = .internal := by decide
example : (decode ((1 : UInt64) <<< 1)).visibility = .«private» := by decide
example : (decode ((2 : UInt64) <<< 1)).visibility = .«protected» := by decide
example : (decode ((3 : UInt64) <<< 1)).visibility = .«public» := by decide
example : (decode ((4 : UInt64) <<< 1)).visibility = .privateToThis := by decide
example : (decode ((5 : UInt64) <<< 1)).visibility = .local := by decide
example : (decode ((6 : UInt64) <<< 1)).visibility = .«public» := by decide
example : (decode ((7 : UInt64) <<< 1)).visibility = .«public» := by decide

example : (decode ((0 : UInt64) <<< 4)).modality = .final := by decide
example : (decode ((1 : UInt64) <<< 4)).modality = .open := by decide
example : (decode ((2 : UInt64) <<< 4)).modality = .abstract := by decide
example : (decode ((3 : UInt64) <<< 4)).modality = .sealed := by decide

example : (decode ((0 : UInt64) <<< 6)).classKind = .«class» := by decide
example : (decode ((1 : UInt64) <<< 6)).classKind = .interface := by decide
example : (decode ((2 : UInt64) <<< 6)).classKind = .enumClass := by decide
example : (decode ((3 : UInt64) <<< 6)).classKind = .enumEntry := by decide
example : (decode ((4 : UInt64) <<< 6)).classKind = .annotationClass := by decide
example : (decode ((5 : UInt64) <<< 6)).classKind = .object := by decide
example : (decode ((6 : UInt64) <<< 6)).classKind = .companionObject := by decide
example : (decode ((7 : UInt64) <<< 6)).classKind = .«class» := by decide

example : (decode ((0 : UInt64) <<< 6)).memberKind = .declaration := by decide
example : (decode ((1 : UInt64) <<< 6)).memberKind = .fakeOverride := by decide
example : (decode ((2 : UInt64) <<< 6)).memberKind = .delegation := by decide
example : (decode ((3 : UInt64) <<< 6)).memberKind = .synthesized := by decide

example : (decode ((0 : UInt64) <<< 1)).typeParameterVariance = .«in» := by decide
example : (decode ((1 : UInt64) <<< 1)).typeParameterVariance = .out := by decide
example : (decode ((2 : UInt64) <<< 1)).typeParameterVariance = .invariant := by decide
example : (decode ((3 : UInt64) <<< 1)).typeParameterVariance = .invariant := by decide

example : (decode ((1 : UInt64) <<< 10)).isData = true := by decide
example : (decode ((1 : UInt64) <<< 10)).isInline = true := by decide
example : (decode ((1 : UInt64) <<< 9)).isData = false := by decide
example : (decode ((1 : UInt64) <<< 11)).isData = false := by decide
example : (decode ((1 : UInt64) <<< 15)).hasNonStableParameterNames = true := by decide
example : (decode ((1 : UInt64) <<< 15)).isPrimaryConstructor = true := by decide
example : (decode ((1 : UInt64) <<< 8)).isOperator = true := by decide
example : (decode ((1 : UInt64) <<< 8)).isVar = true := by decide
example : (decode ((1 : UInt64) <<< 8)).isInlineAccessor = true := by decide
example : (decode ((1 : UInt64) <<< 16)).isExpectProperty = true := by decide
example : (decode ((1 : UInt64) <<< 16)).hasNonStableParameterNames = false := by decide

end

end ParserProofs.Tests.KlibIrFlagExamples

namespace ParserProofs.Tests.KlibLambdaCaptures

open ParserProofs.KlibLambdaCaptures
open private captured addEdge from ParserProofs.KlibIr

example :
    captureSignatures 4 0
      [{ source := 0, target := 1 }, { source := 1, target := 0 }]
      [{ body := 1, signature := 7 }, { body := 1, signature := 3 }, { body := 0, signature := 5 }]
      [3, 5, 7, 9] = [3, 5, 7] := by
  simp [captureSignatures, captured, captureGraph, addEdge,
    ParserProofs.CoroutineReachability.blockOrder, ParserProofs.CoroutineReachability.reachableMask,
    ParserProofs.CoroutineReachability.initial, ParserProofs.CoroutineReachability.visit,
    ParserProofs.CoroutineReachability.successors]

example :
    captureSignatures 3 0
      [{ source := 0, target := 0 }]
      [{ body := 0, signature := 4 }] [4] = [4] := by
  simp [captureSignatures, captured, captureGraph, addEdge,
    ParserProofs.CoroutineReachability.blockOrder, ParserProofs.CoroutineReachability.reachableMask,
    ParserProofs.CoroutineReachability.initial, ParserProofs.CoroutineReachability.visit,
    ParserProofs.CoroutineReachability.successors]

end ParserProofs.Tests.KlibLambdaCaptures

namespace ParserProofs.Tests.KlibCallableSignature

open ParserProofs.KlibCallableSignature

example : render true (some "Lfixtures.Owner<T0>;") #["C", "F0<U>"] #["Q<I>"] "U" =
    "SF1<C2<C,F0<U>>,RLfixtures.Owner<T0>;,Q<I>,U>" := by decide

end ParserProofs.Tests.KlibCallableSignature
