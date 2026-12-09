/-
Record-shaped native link-name mangling for the generated scan binding. The
input layout matches the original word stream (length-prefixed strings,
counted components, kind tags); the mangled UTF-8 bytes are emitted in the
trailing array. Malformed input reports valid = 0.
-/
import ParserProofs.NativeNameMangling

namespace ParserProofs.Runtime.NativeNameMangling

open ParserProofs.NativeNameMangling

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  bytes : Array UInt64

private def readNatV (vals : Array UInt64) (total index : Nat) : Option Nat :=
  if index >= total then none else some (vals.getD index 0).toNat

private def readBytesV (vals : Array UInt64) (total start length : Nat) : Option (NMBytes × Nat) :=
  if start > total || length > total - start then none
  else
    let bytes := (List.range length).map fun offset =>
      (vals.getD (start + offset) 0)
    if bytes.any (· > 255) then none
    else some ((bytes.map (·.toUInt8)), start + length)

private def readStringV (vals : Array UInt64) (total index : Nat) : Option (NMBytes × Nat) :=
  match readNatV vals total index with
  | none => none
  | some length => readBytesV vals total (index + 1) length

private def readComponentV (vals : Array UInt64) (total index : Nat) : Option (NMComponent × Nat) :=
  match readNatV vals total index, readNatV vals total (index + 1) with
  | some characterCount, some byteCount =>
    match readBytesV vals total (index + 2) byteCount with
    | none => none
    | some (bytes, next) => some (⟨bytes, characterCount⟩, next)
  | _, _ => none

-- @describe word
def run (input : Input) : Result :=
  let vals := input.words
  let total := vals.size
  match readStringV vals total 0 with
  | none => ⟨0, #[]⟩
  | some (moduleName, componentCountIndex) =>
    match readNatV vals total componentCountIndex with
    | none => ⟨0, #[]⟩
    | some componentCount =>
      let rec readComponents (index : Nat) (remaining : Nat) (acc : List NMComponent) : Option (List NMComponent × Nat) :=
        match remaining with
        | 0 => some (acc.reverse, index)
        | n + 1 =>
          match readComponentV vals total index with
          | none => none
          | some (component, next) => readComponents next n (component :: acc)
      termination_by remaining
      match readComponents (componentCountIndex + 1) componentCount [] with
      | none => ⟨0, #[]⟩
      | some (components, index) =>
        match readNatV vals total index, readNatV vals total (index + 1) with
        | some symbolKind, some declKind =>
          match readStringV vals total (index + 2) with
          | none => ⟨0, #[]⟩
          | some (signature, finalIndex) =>
            if finalIndex != total then ⟨0, #[]⟩ else
            let mangled := nmMangle {
              moduleName := moduleName
              fqComponents := components
              symbolKind := symbolKind
              declKind := declKind
              signature := signature
            }
            ⟨1, (mangled.map fun byte => UInt64.ofNat byte.toNat).toArray⟩
        | _, _ => ⟨0, #[]⟩

end ParserProofs.Runtime.NativeNameMangling
