/-
Byte-array text reference target selection for the generated word binding.

Input byte layout (all integers little-endian u64, every string a u64 byte
count followed by its UTF-8 bytes):

  hasLibraryEntry
  when hasLibraryEntry = 1:
    adaptationKind (0 none, 1 charIteratorNext, 2 other)
    hasExtensionReceiver, methodIsStatic, methodIsConstructor, methodIsSuspend
    owner, name
    anyVarargDeclarations
  hasSourcePath, sourcePath
  hasReceiverReferenceName, receiverReferenceName
  receiverIsNullable
  functionName
  parameterCount, then that many parameter descriptors
  operationCount, then per row: name, receiver, parameterCount, and per
  parameter: descriptor, variadic, hasFallback

Output words: [valid, decision, operationIndexPlusOne] with decision
0 = none, 1 = charIteratorNext, 2 = facade, 3 = operation.
-/
import ParserProofs.TextReferenceSelection

namespace ParserProofs.Runtime.TextReferenceSelection

open ParserProofs.TextReferenceSelection

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  valid : UInt64
  decision : UInt64
  operationIndexPlusOne : UInt64

def byteArrayOf (bytes : List UInt8) : ByteArray := ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    some ((((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0), pos + 8)
  else none

def readFlag (bytes : List UInt8) (pos : Nat) : Option (Bool × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (value, next) => some (value != 0, next)

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (count, afterLength) =>
    if afterLength + count <= bytes.length then
      match stringOfBytes ((bytes.drop afterLength).take count) with
      | some text => some (text, afterLength + count)
      | none => none
    else none

def readStrings (bytes : List UInt8) (pos : Nat) : Nat → Option (List String × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readString bytes pos with
    | none => none
    | some (text, next) =>
      match readStrings bytes next count with
      | none => none
      | some (texts, finish) => some (text :: texts, finish)

def readOptionalString (bytes : List UInt8) (pos : Nat) : Option (Option String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (present, afterFlag) =>
    match readString bytes afterFlag with
    | none => none
    | some (text, next) =>
      some (if present != 0 then some text else none, next)

/-- Reads the eight library-entry fields; only consumed when the entry flag
    was set, so a missing tail fails the whole parse. -/
def readLibraryFacts (bytes : List UInt8) (pos : Nat) : Option (LibraryFacts × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (adaptation, afterAdaptation) =>
    match readFlag bytes afterAdaptation with
    | none => none
    | some (hasExtensionReceiver, afterReceiver) =>
      match readFlag bytes afterReceiver with
      | none => none
      | some (methodIsStatic, afterStatic) =>
        match readFlag bytes afterStatic with
        | none => none
        | some (methodIsConstructor, afterConstructor) =>
          match readFlag bytes afterConstructor with
          | none => none
          | some (methodIsSuspend, afterSuspend) =>
            match readString bytes afterSuspend with
            | none => none
            | some (owner, afterOwner) =>
              match readString bytes afterOwner with
              | none => none
              | some (name, afterName) =>
                match readFlag bytes afterName with
                | none => none
                | some (anyVarargDeclarations, finish) =>
                  some (⟨adaptation, hasExtensionReceiver, methodIsStatic, methodIsConstructor,
                    methodIsSuspend, owner, name, anyVarargDeclarations⟩, finish)

def readParameter (bytes : List UInt8) (pos : Nat) : Option (CandidateParameter × Nat) :=
  match readString bytes pos with
  | none => none
  | some (descriptor, afterDescriptor) =>
    match readFlag bytes afterDescriptor with
    | none => none
    | some (variadic, afterVariadic) =>
      match readFlag bytes afterVariadic with
      | none => none
      | some (hasFallback, finish) =>
        some (⟨descriptor, variadic, hasFallback⟩, finish)

def readParameters (bytes : List UInt8) (pos : Nat) : Nat → Option (List CandidateParameter × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readParameter bytes pos with
    | none => none
    | some (parameter, next) =>
      match readParameters bytes next count with
      | none => none
      | some (parameters, finish) => some (parameter :: parameters, finish)

def readCandidate (bytes : List UInt8) (pos : Nat) : Option (Candidate × Nat) :=
  match readString bytes pos with
  | none => none
  | some (name, afterName) =>
    match readString bytes afterName with
    | none => none
    | some (receiver, afterReceiver) =>
      match readU64 bytes afterReceiver with
      | none => none
      | some (parameterCount, afterCount) =>
        match readParameters bytes afterCount parameterCount with
        | none => none
        | some (parameters, finish) =>
          some (⟨name, receiver, parameters⟩, finish)

def readCandidates (bytes : List UInt8) (pos : Nat) : Nat → Option (List Candidate × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readCandidate bytes pos with
    | none => none
    | some (candidate, next) =>
      match readCandidates bytes next count with
      | none => none
      | some (candidates, finish) => some (candidate :: candidates, finish)

def parseInput (bytes : List UInt8) : Option (Option LibraryFacts × Query × List Candidate) :=
  match readU64 bytes 0 with
  | none => none
  | some (hasLibraryEntry, afterEntry) =>
    match (if hasLibraryEntry != 0 then
        match readLibraryFacts bytes afterEntry with
        | none => none
        | some (facts, next) => some (some facts, next)
      else some (none, afterEntry)) with
    | none => none
    | some (libraryEntry, afterLibrary) =>
      match readOptionalString bytes afterLibrary with
      | none => none
      | some (sourcePath, afterPath) =>
        match readOptionalString bytes afterPath with
        | none => none
        | some (receiverReferenceName, afterReceiverName) =>
          match readFlag bytes afterReceiverName with
          | none => none
          | some (receiverIsNullable, afterNullable) =>
            match readString bytes afterNullable with
            | none => none
            | some (functionName, afterFunction) =>
              match readU64 bytes afterFunction with
              | none => none
              | some (parameterCount, afterParameterCount) =>
                match readStrings bytes afterParameterCount parameterCount with
                | none => none
                | some (parameterDescriptors, afterDescriptors) =>
                  match readU64 bytes afterDescriptors with
                  | none => none
                  | some (operationCount, afterOperationCount) =>
                    match readCandidates bytes afterOperationCount operationCount with
                    | none => none
                    | some (candidates, finish) =>
                      if finish == bytes.length then
                        some (libraryEntry, ⟨sourcePath, receiverReferenceName, receiverIsNullable,
                          functionName, parameterDescriptors⟩, candidates)
                      else none

def encodeDecision : Target → Nat × Nat
  | .none => (0, 0)
  | .charIteratorNext => (1, 0)
  | .facade => (2, 0)
  | .operation index => (3, index + 1)

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨0, 0, 0⟩
  | some (libraryEntry, query, candidates) =>
    let (decision, indexPlusOne) := encodeDecision (selectTarget libraryEntry query candidates)
    ⟨1, UInt64.ofNat decision, UInt64.ofNat indexPlusOne⟩

end ParserProofs.Runtime.TextReferenceSelection
