import Std.Data.HashSet
import ParserProofs.SignatureClassRefs

set_option warningAsError true

namespace ParserProofs.Runtime.SignatureClassRefsFFI

@[extern "kswiftk_lean_signature_class_refs_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_signature_class_refs_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def uniqueRefsInOrder (refs : List (List UInt8)) : List (List UInt8) := Id.run do
  let mut seen : Std.HashSet (List UInt8) := {}
  let mut reversed := []
  for name in refs do
    if !seen.contains name then
      seen := seen.insert name
      reversed := name :: reversed
  return reversed.reverse

def flattenRefs (refs : List (List UInt8)) : List UInt64 :=
  let uniqueRefs := uniqueRefsInOrder refs
  UInt64.ofNat uniqueRefs.length :: uniqueRefs.flatMap fun name =>
    UInt64.ofNat name.length :: name.map fun b => UInt64.ofNat b.toNat

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  match values with
  | [] => return (18446744073709551615 : UInt64)
  | countCell :: rest =>
    let byteCount := countCell.toNat
    if rest.length != byteCount then
      return (18446744073709551615 : UInt64)
    let bytes := rest.map fun cell => (cell.toNat % 256).toUInt8
    let refs := ParserProofs.scanAll bytes
    writeAll context (flattenRefs refs)

@[export kswiftk_lean_signature_class_refs_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.SignatureClassRefsFFI
