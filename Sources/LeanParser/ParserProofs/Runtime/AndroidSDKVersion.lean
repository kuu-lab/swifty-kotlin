/-
Record-shaped Android SDK version decisions for the generated scan binding.
Operations 0 and 1 use `[operation, leftByteCount, rightByteCount, left bytes..., right bytes...]`.
Operation 2 uses `[2, hasRequest, candidateCount, candidates...]`, where each candidate is
`[matchesRequest, byteCount, bytes...]`; its variable output is the build-tools plan encoding.
Operation 3 uses `[3, executableIndexOrMaxWord, fallbackIndex]` and returns the selected index.
-/
import ParserProofs.AndroidSDKVersion

namespace ParserProofs.Runtime.AndroidSDKVersion

open ParserProofs.AndroidSDKVersion

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  result : UInt64
  output : Array UInt64

private def invalidResult : Result := ⟨0, 0, #[]⟩

private def readBytes (vals : Array UInt64) (start count : Nat) : Option AVBytes :=
  if start > vals.size || count > vals.size - start then none
  else
    let words := (List.range count).map fun offset => vals.getD (start + offset) 0
    if words.any fun word => word.toNat > 255 then none
    else some (words.map fun word => word.toUInt8)

private def byteWordsAreValid (words : List UInt64) : Bool :=
  words.all fun word => word.toNat <= 255

private def parseBuildToolsCandidates (hasRequest : UInt64) : Nat → List UInt64 → Option (List BuildToolsCandidate)
  | 0, words =>
    if words.isEmpty then some [] else none
  | count + 1, matchesWord :: byteCountWord :: rest =>
    let byteCount := byteCountWord.toNat
    if matchesWord > hasRequest || rest.length < byteCount then
      none
    else
      let byteWords := rest.take byteCount
      if !byteWordsAreValid byteWords then
        none
      else
        let bytes := byteWords.map fun word => word.toUInt8
        match parseBuildToolsCandidates hasRequest count (rest.drop byteCount) with
        | some tail => some (⟨bytes, matchesWord == 1⟩ :: tail)
        | none => none
  | _ + 1, _ => none

private def encodeNatList (values : List Nat) : List UInt64 :=
  values.map fun value => UInt64.ofNat value

private def encodeBuildToolsPlan : BuildToolsPlan → List UInt64
  | .useRequested => [0]
  | .missingRequested installed => 1 :: encodeNatList installed
  | .probe order fallback => 2 :: UInt64.ofNat fallback :: encodeNatList order
  | .empty => [3]

-- @describe word
def run (input : Input) : Result :=
  let vals := input.words
  if vals.size < 3 then invalidResult
  else
    let operation := (vals.getD 0 0).toNat
    if operation == 2 then
      let hasRequest := vals.getD 1 0
      let count := (vals.getD 2 0).toNat
      if hasRequest > 1 then invalidResult
      else
        match parseBuildToolsCandidates hasRequest count (vals.toList.drop 3) with
        | none => invalidResult
        | some candidates =>
          let output := encodeBuildToolsPlan (avBuildToolsPlan (hasRequest == 1) candidates)
          ⟨1, output.head?.getD 0, output.toArray⟩
    else if operation == 3 then
      if vals.size != 3 then invalidResult
      else
        let observed := vals.getD 1 0
        let executable := if observed == (18446744073709551615 : UInt64) then none else some observed.toNat
        let selected := avBuildToolsSelection executable (vals.getD 2 0).toNat
        ⟨1, UInt64.ofNat selected, #[UInt64.ofNat selected]⟩
    else if operation > 1 then invalidResult
    else
      let leftCount := (vals.getD 1 0).toNat
      let rightCount := (vals.getD 2 0).toNat
      if vals.size != 3 + leftCount + rightCount then invalidResult
      else
        match readBytes vals 3 leftCount, readBytes vals (3 + leftCount) rightCount with
        | some left, some right =>
          let decision :=
            if operation == 0 then
              avPlatformVersionMatches left right
            else
              avVersionAscending left right
          ⟨1, if decision then 1 else 0, #[]⟩
        | _, _ => invalidResult

end ParserProofs.Runtime.AndroidSDKVersion
