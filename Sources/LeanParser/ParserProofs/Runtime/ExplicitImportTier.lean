import ParserProofs.ExplicitImportTier

set_option warningAsError true

namespace ParserProofs.Runtime.ExplicitImportTier

open ParserProofs.ExplicitImportTier

structure ScanInput where
  words : Array UInt64
  phase : UInt64

structure ScanResult where
  words : Array UInt64

private def bit0 (word : UInt64) : Bool := word.toNat % 2 == 1
private def bit1 (word : UInt64) : Bool := (word.toNat / 2) % 2 == 1
private def bit2 (word : UInt64) : Bool := (word.toNat / 4) % 2 == 1

private def parsePath (words : List UInt64) : Option (List Nat × List UInt64) :=
  match words with
  | [] => none
  | lengthWord :: rest =>
    let length := lengthWord.toNat
    if rest.length < length then
      none
    else
      some ((rest.take length).map fun word => word.toNat, rest.drop length)

private def parseImports : Nat → List UInt64 → Option (List ImportFact × List UInt64)
  | 0, rest => some ([], rest)
  | count + 1, flags :: aliasWord :: rest =>
    match parsePath rest with
    | none => none
    | some (path, remainingAfterPath) =>
      match parseImports count remainingAfterPath with
      | none => none
      | some (imports, remaining) =>
        some ({
          path := path
          aliasName := if bit1 flags then some aliasWord.toNat else none
          isWildcard := bit0 flags
        } :: imports, remaining)
  | _ + 1, _ => none

private def parseCandidates : Nat → List UInt64 → Option (List CandidateFact × List UInt64)
  | 0, rest => some ([], rest)
  | count + 1, flags :: rest =>
    match parsePath rest with
    | none => none
    | some (fqName, remainingAfterPath) =>
      match parseCandidates count remainingAfterPath with
      | none => none
      | some (candidates, remaining) =>
        some ({
          fqName := fqName
          isTopLevelNonExtensionFunction := bit0 flags
          functionalLiteralFit := bit1 flags
          probeViable := bit2 flags
        } :: candidates, remaining)
  | _ + 1, _ => none

private def decodeFacts (words : Array UInt64) : Option Facts :=
  match words.toList with
  | version :: flags :: calleeWord :: rest =>
    if version != 1 then
      none
    else
      match parsePath rest with
      | none => none
      | some (packagePath, importCountWord :: afterImportCount) =>
        match parseImports importCountWord.toNat afterImportCount with
        | none => none
        | some (imports, candidateCountWord :: afterCandidateCount) =>
          match parseCandidates candidateCountWord.toNat afterCandidateCount with
          | none => none
          | some (candidates, remaining) =>
            if remaining.isEmpty then
              some {
                packagePath := packagePath
                calleeName := if bit0 flags then some calleeWord.toNat else none
                hasApplicableImplicitMembers := bit1 flags
                hasFunctionalLiteralArgs := bit2 flags
                imports := imports
                candidates := candidates
              }
            else
              none
        | some (_, []) => none
      | some (_, []) => none
  | _ => none

private def decodePhase : UInt64 → Option SelectionPhase
  | 0 => some .structural
  | 1 => some .applicability
  | 2 => some .final
  | _ => none

private def encodeSelection : Option (List (CandidateFact × Nat)) → Array UInt64
  | none => #[0]
  | some entries =>
    ([(1 : UInt64)] ++ entries.map fun entry => UInt64.ofNat entry.2).toArray

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match decodeFacts input.words, decodePhase input.phase with
  | some facts, some phase =>
    ⟨encodeSelection (candidatesForPhase facts phase)⟩
  | _, _ => ⟨#[2]⟩

end ParserProofs.Runtime.ExplicitImportTier
