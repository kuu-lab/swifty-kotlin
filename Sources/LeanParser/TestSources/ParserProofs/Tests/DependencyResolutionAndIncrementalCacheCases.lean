import ParserProofs.ArtifactCacheLifecyclePlans
import ParserProofs.Contracts.IncrementalBuildKeyProofs
import ParserProofs.IncrementalCache
import ParserProofs.LinkageAndOverridePlans
import ParserProofs.Maven
import ParserProofs.Runtime.ArtifactCacheLifecycleRuntime
import ParserProofs.Runtime.IncrementalCachePlanningRuntime
import ParserProofs.Runtime.IncrementalCacheRuntime
import ParserProofs.Runtime.MavenRuntime

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section

/- Original module: MavenRequestsToVersion. -/



section
namespace ParserProofs.Tests.MavenRequests

open ParserProofs.MavenVersion
open ParserProofs.MavenRequests

private def request (parts : List Nat) (strict : Bool := false) : MRRequest :=
  { parts := parts.map Part.number, strict }

-- Without strict requests, the first request that attains the maximum wins.
example : mrSelect #[request [1], request [2], request [2]] = some 1 := by decide

-- A strict request wins even when an ordinary request is newer.
example : mrSelect #[request [2], request [1] true] = some 1 := by decide

-- Multiple strict requests use the first maximum inside the strict subsequence.
example : mrSelect #[request [3], request [1] true, request [2] true, request [2] true] = some 2 := by
  decide

-- Comparison-equal requests keep distinct positions; the first one is selected.
example : mrSelect #[request [1], request [1]] = some 0 := by decide
example : mrSelect #[request [0], request [1], request [1]] = some 1 := by decide

private def wireSelect (words : Array UInt64) : UInt64 × UInt64 :=
  let result := Runtime.MavenRequests.run ⟨words⟩
  (result.valid, result.position)

#guard wireSelect #[2, 0, 2, 0, 1, 0, 2, 0, 2] == (1, 1)
#guard wireSelect #[2, 1, 2, 1, 255, 0, 2, 0, 2] == (1, 0)
#guard wireSelect #[1, 0, 2, 1, 256] == (0, 0)
#guard wireSelect #[1, 0, 1, 0] == (0, 0)
#guard wireSelect #[1, 0, 0, 0] == (0, 0)

end ParserProofs.Tests.MavenRequests
end

section
namespace ParserProofs.MavenVersion

theorem qualifierRank_unknown (key : List UInt8) (unknown : qualifierRanks.lookup key = none) :
    qualifierRank key = 1 := by
  simp [qualifierRank, unknown]

theorem compareUnknownWords (left right : List UInt8)
    (unknownLeft : qualifierRanks.lookup left = none)
    (unknownRight : qualifierRanks.lookup right = none) :
    comparePart (.word left) (.word right) = compare left right := by
  simp [comparePart, qualifierRank_unknown left unknownLeft, qualifierRank_unknown right unknownRight]

theorem knownQualifierRanks :
    (["dev", "rc", "snapshot", "final", "ga", "release", "sp"].map
      fun word => qualifierRank word.toUTF8.data.toList) = [0, 2, 3, 4, 5, 6, 7] := by
  decide

private def wireCompare (words : Array UInt64) : UInt64 × UInt64 :=
  let result := Runtime.MavenVersion.run ⟨words⟩
  (result.valid, result.comparison)

#guard wireCompare #[0, 0] == (1, 1)
#guard wireCompare #[0, 2, 0, 0xFFFFFFFFFFFFFFFF] == (1, 0)
#guard wireCompare #[2, 0, 0xFFFFFFFFFFFFFFFF, 2, 0, 0] == (1, 2)
#guard wireCompare #[2, 1, 255, 2, 1, 255] == (1, 1)
#guard wireCompare #[2, 1, 255, 2, 1, 254] == (1, 2)
#guard wireCompare #[4, 0, 2, 1, 97, 4, 0, 2, 1, 98] == (1, 0)
#guard wireCompare #[2, 1, 256, 0] == (0, 0)
#guard wireCompare #[1, 0, 0] == (0, 0)
#guard wireCompare #[1, 2, 0] == (0, 0)
#guard wireCompare #[0, 1, 0] == (0, 0)
#guard wireCompare #[0, 0, 0] == (0, 0)
#guard wireCompare #[0xFFFFFFFFFFFFFFFF] == (0, 0)

end ParserProofs.MavenVersion
end

namespace ParserProofs.Tests.MavenCoordinate

open ParserProofs.Runtime.MavenCoordinate

example : run ⟨⟨#[0, 0, 58, 0, 58, 0]⟩⟩ = ⟨true, 2, 4⟩ := by decide +kernel
example : run ⟨⟨#[0, 58, 58, 0]⟩⟩ = ⟨false, 0, 0⟩ := by decide +kernel
example : run ⟨⟨#[0, 58, 0, 58, 0, 58, 0]⟩⟩ = ⟨false, 0, 0⟩ := by decide +kernel

end ParserProofs.Tests.MavenCoordinate

end

section

/- Original module: KlibDependencyOrder. -/

open ParserProofs.KlibDependencyOrder

example :
    plan #[⟨2, #[4, 3, 0, 4, 1]⟩, ⟨3, #[2, 5]⟩, ⟨3, #[6]⟩] 0 (some 1) =
      [3, 9, 1, 6, 0] := by
  native_decide

example :
    plan #[⟨2, #[1, 1]⟩, ⟨1, #[3]⟩] 0 (some 1) = [4, 1, 0] := by
  native_decide

example :
    plan #[⟨2, #[1, 0, 1]⟩] 0 none = [1, 3, 0] := by
  native_decide

end

section

/- Original module: ManagedCachePrune. -/

namespace ParserProofs.Tests.ManagedCachePrune

open ParserProofs.ManagedCachePrune

private def wireWord (word : UInt64) : ByteArray := Id.run do
  let mut result := ByteArray.empty
  for byte in [:8] do
    result := result.push (word >>> (8 * byte).toUInt64).toUInt8
  return result

private def wireRow (nameByte : UInt8) (lastUse allocated : UInt64) : ByteArray :=
  ByteArray.mk (Array.replicate 64 nameByte) ++ wireWord lastUse ++ wireWord allocated

private def wireResult (rows : ByteArray) (byteLimit : UInt64) :
    UInt64 × UInt64 × UInt64 × Array UInt64 :=
  let result := ParserProofs.Runtime.ManagedCachePrune.run
    ⟨rows, (2592000.0 : Float).toBits, byteLimit⟩
  (result.reclaimLow, result.reclaimHigh, result.mandatoryCount, result.indices)

-- The cutoff is zero; negative time is mandatory, both zero encodings are equal.
#guard wireResult (wireRow 97 0x8000000000000000 1) 1 == (0, 0, 0, #[])
#guard wireResult (wireRow 97 0xbff0000000000000 1) 1 == (0, 0, 1, #[0])
-- All eight allocation bytes and the carry into the high result word are preserved.
#guard wireResult (wireRow 97 0 0xffffffffffffffff ++ wireRow 98 0 0xffffffffffffffff) 1 ==
  (0xfffffffffffffffd, 1, 2, #[0, 1, 0, 1])
-- Input length and UTF-8 validation remain strict.
#guard wireResult ((wireRow 97 0 1).extract 0 79) 0 == (0, 0, 0, #[])
#guard wireResult (wireRow 97 0 1 ++ ByteArray.mk #[0]) 0 == (0, 0, 0, #[])
#guard wireResult (wireRow 255 0 1) 0 == (0, 0, 0, #[])


example : (plan 10 8 [⟨"a", 9, 1⟩, ⟨"b", 10, 8⟩, ⟨"c", 11, 9⟩]).mandatory = [0, 2] := by
  decide

example : (plan 0 3 [⟨"b", 1, 2⟩, ⟨"a", 1, 2⟩, ⟨"c", 0, 2⟩]).lru = [2, 1, 0] := by
  simp +decide [plan, oldestFirst, List.mergeSort]

example : (plan 0 2 [⟨"a", 0, 2⟩]).lru = [] := by
  decide

example :
    (plan 0 1 [⟨"a", 0, 0xffffffffffffffff⟩, ⟨"b", 0, 0xffffffffffffffff⟩]).reclaimBytes =
      0x1fffffffffffffffd := by
  decide

end ParserProofs.Tests.ManagedCachePrune

end

section
/- Original module: IncrementalCacheCases. -/

section

/-! ## DeclarationInvalidation -/

namespace ParserProofs.Tests.DeclarationInvalidation

open ParserProofs.DeclarationInvalidation

private def unit (signatureHash bodyHash : Nat) (references : List Nat := []) : DIUnit :=
  { present := true, signatureHash := signatureHash, bodyHash := bodyHash, references := references }

-- 0 is a declaration with no references; 1 directly references 0; 2 references 1.
private def oldUnits : Array DIUnit :=
  #[unit 10 20, unit 11 21 [0], unit 12 22 [1]]

#guard diInvalidated #[unit 10 30, unit 11 21 [0], unit 12 22 [1]] oldUnits == [0]
#guard diInvalidated #[unit 10 20, unit 11 21 [], unit 12 22 [1]] oldUnits == [1]
#guard diInvalidated #[unit 90 20, unit 11 21 [0], unit 12 22 [1]] oldUnits == [0, 1]
#guard diInvalidated oldUnits oldUnits == []

-- Added declarations are invalid by themselves.
#guard diInvalidated (oldUnits.push (unit 13 23)) (oldUnits.push diAbsent) == [3]

-- Removal of 0 rebuilds its old direct dependent 1, but not transitively 2.
private def removedZeroCurrent : Array DIUnit :=
  #[diAbsent, unit 11 21 [], unit 12 22 [1]]

#guard diInvalidated removedZeroCurrent oldUnits == [1]

-- If caller and callee were both removed, no current declaration is invalid.
private def bothRemovedOld : Array DIUnit :=
  #[unit 10 20, unit 11 21 [0], unit 12 22 []]
private def removedBothCurrent : Array DIUnit :=
  #[diAbsent, diAbsent, unit 12 22 []]

#guard diInvalidated removedBothCurrent bothRemovedOld == []

end ParserProofs.Tests.DeclarationInvalidation

end

section

/-! ## DependencyRecompilation -/

namespace ParserProofs.Tests.DependencyRecompilation

open ParserProofs.DependencyRecompilation

private def file (provided depended : List Nat) (package : Option Nat := none)
    (wildcards : List Nat := []) : DGFile :=
  { provided := provided, depended := depended, package := package, wildcards := wildcards }

-- a provides S0, b depends on S0 and provides S1, c depends on S1.
private def chainFiles : Array DGFile :=
  #[file [0] [], file [1] [0], file [] [1], file [] []]

#guard dgAffectedPositions chainFiles 2 1 [0] #[0, 1, 2, 3] == [0, 1, 2]
#guard dgAffectedPositions chainFiles 2 1 [] #[0, 1, 2, 3] == []

-- Package wildcard imports follow provider package dependencies.
private def wildcardFiles : Array DGFile :=
  #[file [] [] (some 1), file [] [] none [1], file [] []]

#guard dgAffectedPositions wildcardFiles 0 2 [0] #[0, 1, 2] == [0, 1]

-- Empty-package wildcard users are seeds for every non-empty change.
private def emptyWildcardFiles : Array DGFile :=
  #[file [] [] (some 1), file [] [] none [0], file [] []]

#guard dgAffectedPositions emptyWildcardFiles 0 2 [0] #[0, 1, 2] == [0, 1]

-- A changed file missing from allFiles still contributes its provided symbols.
private def missingChangedFiles : Array DGFile :=
  #[file [] [0], file [] [], file [0] []]

#guard dgAffectedPositions missingChangedFiles 1 1 [2] #[0, 1] == [0]

-- Files missing from allFiles do not act as reverse dependents. Here missing
-- file 2 would propagate S1 if it were incorrectly considered affected.
private def missingDependentFiles : Array DGFile :=
  #[file [0] [], file [] [1], file [1] [0]]

#guard dgAffectedPositions missingDependentFiles 2 1 [0] #[0, 1] == [0]

-- Cycles are bounded by the reachability marker set.
private def cyclicFiles : Array DGFile :=
  #[file [0] [1], file [1] [0]]

#guard dgAffectedPositions cyclicFiles 2 1 [0] #[0, 1] == [0, 1]

private def wire (words : Array UInt64) : UInt64 × Array UInt64 :=
  let result := ParserProofs.Runtime.DependencyRecompilation.run ⟨words⟩
  (result.valid, result.positions)

private def chainWire : Array UInt64 := #[4, 2, 1, 1, 4, 0, 0, 1, 2, 3,
  1, 0, 0, 0, 0, 1, 1, 1, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0]

#guard wire chainWire == (1, #[0, 1, 2])
#guard wire #[0, 0, 1, 0, 0] == (1, #[])
#guard wire #[3, 0, 2, 1, 3, 0, 2, 1, 0, 0, 0, 1, 1, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0] == (1, #[1, 2])
#guard
  ([#[], #[0, 0, 0, 0, 0], chainWire.push 0, chainWire.extract 0 29,
    chainWire.setIfInBounds 0 0xffffffffffffffff, chainWire.setIfInBounds 3 0xffffffffffffffff,
    chainWire.setIfInBounds 4 0xffffffffffffffff, chainWire.setIfInBounds 5 4,
    chainWire.setIfInBounds 6 4, chainWire.setIfInBounds 10 0xffffffffffffffff,
    chainWire.setIfInBounds 11 2, chainWire.setIfInBounds 18 2, chainWire.setIfInBounds 13 2,
    #[1, 0, 1, 0, 0, 0, 0, 1, 1, 0], #[1, 0, 1, 0, 0, 0, 0, 0, 1, 1]] : List (Array UInt64)).all
    fun words => wire words == (0, #[])

end ParserProofs.Tests.DependencyRecompilation

end

section
namespace ParserProofs.Tests.DeclarationReferenceEdgesWire

private def wire (words : Array UInt64) : UInt64 × Array UInt64 :=
  let result := ParserProofs.Runtime.DeclarationReferenceEdges.run ⟨words⟩
  (result.valid, result.output)

#guard wire #[0, 0] == (1, #[])
#guard wire #[3, 1, 10, 2, 20, 20, 2, 20, 0, 2, 20, 0, 1, 10] == (1, #[2, 2, 2, 1, 1, 1, 1])
#guard wire #[2, 0, 0, 1, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0, 0] ==
  (1, #[1, 0xffffffffffffffff, 0])
#guard
  ([#[], #[0], #[0, 1], #[0, 0, 0], #[1, 0, 0], #[0xffffffffffffffff],
    #[1, 0, 0, 0xffffffffffffffff], #[1, 0, 0, 0, 0xffffffffffffffff]] : List (Array UInt64)).all
    fun words => wire words == (0, #[])

end ParserProofs.Tests.DeclarationReferenceEdgesWire
end

section

/-! ## IncrementalBuildKey -/

namespace ParserProofs.Tests.IncrementalBuildKey

open ParserProofs.Runtime.IncrementalBuildKey

-- Four NUL-terminated field records from the original ordering guard.
-- Only records with marker 1 participate, ordered by their byte payload.
#guard (run ⟨⟨#[1, 122, 0, 2, 97, 0, 1, 98, 0, 1, 97, 0]⟩, 4, 0, false, false, false⟩).words ==
  #[0, 3, 0, 3, 2, 0]

example :
    (selectedFlags [CLIArguments.asciiBytes "time-phases", CLIArguments.asciiBytes "opt-in=A", CLIArguments.asciiBytes "jobs=4",
      CLIArguments.asciiBytes "jobs", [], CLIArguments.asciiBytes "opt-in=A"]).map Prod.snd = [1, 3, 4, 5] := by decide

end ParserProofs.Tests.IncrementalBuildKey

end

/- Original module: DeclarationCacheKey. -/

namespace ParserProofs.Tests.DeclarationCacheKey

open ParserProofs.DeclarationCacheKey

private def key (refs : Array Dependency) : ByteArray :=
  material "dev".toUTF8 "main".toUTF8 "s".toUTF8 "b".toUTF8 refs

#guard key #[] == "7:decl-v13:dev4:main1:s1:b".toUTF8
#guard key #[⟨"z", some ByteArray.empty⟩, ⟨"abc", none⟩, ⟨"A", some "x".toUTF8⟩] ==
  "7:decl-v13:dev4:main1:s1:b3:A=x12:abc=external2:z=".toUTF8

-- Preserve host order even though the decomposed spelling begins with ASCII e.
#guard key #[⟨"z", none⟩, ⟨"e\u0301", some "x".toUTF8⟩] ==
  "7:decl-v13:dev4:main1:s1:b10:z=external5:e\u0301=x".toUTF8

private def decode (tail : List (List UInt8)) : Option ByteArray :=
  Runtime.DeclarationCacheKey.decode ⟨(CLIArguments.encodeInput
    (["dev", "main", "s", "b"].map CLIArguments.asciiBytes ++ tail)).toArray⟩

#guard decode [[97], [0]] == some (key #[⟨"a", none⟩])
#guard (decode [[97]]).isNone
#guard (decode [[97], [0, 1]]).isNone
#guard (decode [[97], [2]]).isNone

end ParserProofs.Tests.DeclarationCacheKey

section

/-! ## IncrementalFileChanges -/

namespace ParserProofs.Tests.IncrementalFileChanges

open ParserProofs.Runtime.IncrementalFileChanges

example (current previous : UInt64) :
    hasChanged true current previous = false ↔
      current ≠ 0 ∧ previous ≠ 0 ∧ current = previous := by
  simp [hasChanged, bne, Bool.or_eq_false_iff, beq_eq_false_iff_ne, and_assoc]

example (current previous : UInt64) :
    hasChanged false current previous = true ↔ previous ≠ 0 := by
  simp [hasChanged, bne, beq_eq_false_iff_ne]

example : (run ⟨#[]⟩).positions = #[] := by decide +kernel

example : (run ⟨#[1, 1, 1, 1, 0, 2, 0, 2, 2, 1, 2, 0, 1, 2, 3, 0, 1, 0]⟩).positions =
    #[1, 2, 3, 4] := by decide +kernel

end ParserProofs.Tests.IncrementalFileChanges

end

section

/-! ## DeclarationHashRangesWordPlan -/


namespace ParserProofs.Tests.DeclarationHashRangesWordPlan

open ParserProofs.Runtime.DeclarationHashRangesFFI

#guard (run ⟨#[32]⟩).valid && (run ⟨#[32]⟩).ranges.isEmpty
#guard !(run ⟨#[]⟩).valid
#guard !(run ⟨#[32, 0, 16]⟩).valid
#guard (run ⟨#[32, 18446744073709551615, 20, 5, 10, 1, 1, 0, 0, 0]⟩).ranges ==
  #[0, 20, 5, 10, 0, 5, 10, 20, 1]
#guard (run ⟨#[8, 9223372036854775808, 9223372036854775807, 3, 11, 7, 0, 0, 2, 1]⟩).ranges ==
  #[0, 8, 3, 8, 0, 3, 8, 8, 1]
#guard (run ⟨#[20, 0, 10, 3, 8, 1, 1, 1, 1, 0]⟩).ranges ==
  #[0, 10, 0, 10, 0, 10, 10, 10, 0]
#guard (run ⟨#[20, 2, 10, 0, 0, 0, 0, 0, 0, 0, 13, 18, 14, 17, 1, 0, 0, 0, 1]⟩).ranges ==
  #[0, 10, 0, 10, 0, 10, 10, 10, 0, 10, 18, 14, 17, 10, 14, 17, 18, 0]

end ParserProofs.Tests.DeclarationHashRangesWordPlan

end

section

/-! ## WatchIncremental -/

namespace ParserProofs.Tests.WatchIncremental

open ParserProofs.CLIArguments
open ParserProofs.WatchIncremental

private def args (strings : List String) : List (List UInt8) :=
  strings.map asciiBytes

example : shouldAppend false (args ["-Xfrontend", "", "incremental"]) = true := by
  decide

example : shouldAppend false (args ["-Xfrontend", "-Xfrontend", "incremental"]) = false := by
  decide

example : shouldAppend false (args ["--incremental-cache"]) = false := by
  decide

example : parseInput (ParserProofs.CLIArguments.encodeInput
    (args ["", "日本語", "-Xfrontend", "no-incremental"])) =
    some (args ["", "日本語", "-Xfrontend", "no-incremental"]) := by
  decide

example : parseInput (ParserProofs.CLIArguments.encodeInput (args ["input.kt"]) ++ [0]) = none := by
  decide

example : parseInput ((ParserProofs.CLIArguments.encodeInput (args ["input.kt"])).take 20) = none := by
  decide

end ParserProofs.Tests.WatchIncremental

end
end

section
namespace ParserProofs.Tests.MavenManagedAndPOMWire
#guard (ParserProofs.Runtime.MavenManagedVersions.run ⟨#[0, 0, 0]⟩).output == #[0]
#guard
  let result := ParserProofs.Runtime.MavenManagedVersions.run ⟨#[1, 1, 103, 1, 109, 1, 1, 1, 1, 103, 1, 109, 1, 2,
    1, 2, 1, 103, 1, 109, 1, 3, 1, 255, 0, 1, 0]⟩
  result.valid == 1 && result.output == #[2, 1, 103, 1, 109, 1, 2, 1, 255, 0, 1, 0]
#guard
  ([#[], #[18446744073709551615], #[1, 18446744073709551615], #[1, 1, 256],
    #[0, 0, 18446744073709551615], #[0, 0, 1, 18446744073709551615], #[0, 0, 0, 0]] : List (Array UInt64)).all fun words =>
    let result := ParserProofs.Runtime.MavenManagedVersions.run ⟨words⟩
    result.valid == 0 && result.output.isEmpty
#guard (ParserProofs.Runtime.MavenPOMExpansion.run ⟨#[0, 0]⟩).output == #[0]
#guard (ParserProofs.Runtime.MavenPOMExpansion.run ⟨#[4, 0, 36, 123, 120, 125]⟩).output == #[4, 36, 123, 120, 125]
#guard (ParserProofs.Runtime.MavenPOMExpansion.run ⟨#[4, 2, 36, 123, 120, 125, 1, 2, 120, 255, 0, 1, 1, 120, 1]⟩).output == #[2, 255, 0]
#guard
  ([#[], #[18446744073709551615, 0], #[0, 18446744073709551615], #[1, 0, 256],
    #[0, 1, 18446744073709551615, 0], #[0, 1, 1, 1, 120], #[0, 0, 0]] : List (Array UInt64)).all fun words =>
    let result := ParserProofs.Runtime.MavenPOMExpansion.run ⟨words⟩
    result.valid == 0 && result.output.isEmpty
-- An empty value is still present; the first duplicate key wins in raw lookups.
#guard ParserProofs.MavenManagedVersions.mvLookup ([255,0], [])
    [(([], []), [99]), (([255,0], []), []), (([255,0], []), [8])] == some []
#guard ParserProofs.MavenManagedVersions.mvLookup ([0,255], []) [(([255,0], []), [8])] == none
#guard ParserProofs.MavenPOMExpansion.mpLookup [255,0] [([255,0], []), ([255,0], [9])] == some []
#guard ParserProofs.MavenPOMExpansion.mpLookup [] [([0], [9])] == none
#guard
  let result := ParserProofs.Runtime.MavenManagedVersions.run ⟨#[2,1,255,0,0,1,255,0,1,9,
    0,1,2,1,255,0,1,8,0,0,1,0]⟩
  result.valid == 1 && result.output == #[3,1,255,0,0,1,255,0,1,9,0,0,1,0]
#guard
  let result := ParserProofs.Runtime.MavenPOMExpansion.run ⟨#[3,2,36,123,125,0,0,0,1,7]⟩
  result.valid == 1 && result.output == #[0]
#guard
  let result := ParserProofs.Runtime.MavenPOMExpansion.run ⟨#[8,1,36,123,122,125,36,123,120,125,1,1,120,9]⟩
  result.valid == 1 && result.output == #[8,36,123,122,125,36,123,120,125]
end ParserProofs.Tests.MavenManagedAndPOMWire
end
