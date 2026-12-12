import Std

namespace ParserProofs.JVMRawConstantPool

def utf8DataOffset : UInt8 := 3

def tag (header : UInt64) : UInt8 :=
  (header >>> 32).toUInt8

def u2 (high low : UInt8) : UInt16 :=
  high.toUInt16 * 256 + low.toUInt16

def firstIndex (header : UInt64) : Nat :=
  (u2 (header >>> 24).toUInt8 (header >>> 16).toUInt8).toNat

def secondIndex (header : UInt64) : Nat :=
  (u2 (header >>> 8).toUInt8 header.toUInt8).toNat

def entry (pool : Array UInt64) (index : Nat) : Option UInt64 :=
  if index = 0 then none else pool[index]?

def taggedEntry (pool : Array UInt64) (index : Nat) (expectedTag : UInt8) : Option UInt64 := do
  let header ← entry pool index
  if tag header = expectedTag then some header else none

def utf8 (pool : Array UInt64) (index : Nat) : Option Nat :=
  (taggedEntry pool index 1).map fun _ => index

def indirectUTF8 (pool : Array UInt64) (index : Nat) (expectedTag : UInt8) : Option Nat := do
  let header ← taggedEntry pool index expectedTag
  utf8 pool (firstIndex header)

def memberTag (value : UInt8) : Bool :=
  value == 9 || value == 10 || value == 11

structure Member where
  owner : Nat
  name : Nat
  descriptor : Nat
  deriving DecidableEq

def member (pool : Array UInt64) (index : Nat) : Option Member := do
  let reference ← entry pool index
  if !memberTag (tag reference) then none else
    let owner ← indirectUTF8 pool (firstIndex reference) 7
    let nameAndType ← taggedEntry pool (secondIndex reference) 12
    let name ← utf8 pool (firstIndex nameAndType)
    let descriptor ← utf8 pool (secondIndex nameAndType)
    some ⟨owner, name, descriptor⟩

theorem u2_big_endian (high low : UInt8) :
    (u2 high low).toNat = high.toNat * 256 + low.toNat := by
  simp [u2, UInt16.toNat_add, UInt16.toNat_mul, UInt8.toNat_toUInt16]
  have := high.toNat_lt
  have := low.toNat_lt
  omega

theorem taggedEntry_eq_some (pool : Array UInt64) (index : Nat) (expectedTag : UInt8) (header : UInt64) :
    taggedEntry pool index expectedTag = some header ↔
      index ≠ 0 ∧ pool[index]? = some header ∧ tag header = expectedTag := by
  by_cases zero : index = 0
  · simp [taggedEntry, entry, zero]
  cases h : pool[index]? with
  | none => simp [taggedEntry, entry, zero, h]
  | some actual =>
    by_cases sameTag : tag actual = expectedTag
    · simp [taggedEntry, entry, zero, h, sameTag]
      intro equal
      simpa [← equal] using sameTag
    · simp [taggedEntry, entry, zero, h, sameTag]
      intro equal
      simpa [← equal] using sameTag

theorem utf8_eq_some (pool : Array UInt64) (index result : Nat) :
    utf8 pool index = some result ↔
      ∃ header, index ≠ 0 ∧ pool[index]? = some header ∧ tag header = 1 ∧ index = result := by
  simp [utf8, taggedEntry_eq_some, and_assoc]

theorem indirectUTF8_eq_some (pool : Array UInt64) (index result : Nat) (expectedTag : UInt8) :
    indirectUTF8 pool index expectedTag = some result ↔
      ∃ header, taggedEntry pool index expectedTag = some header ∧
        utf8 pool (firstIndex header) = some result := by
  exact Option.bind_eq_some_iff

theorem member_eq_some (pool : Array UInt64) (index : Nat) (result : Member) :
    member pool index = some result ↔
      ∃ reference nameAndType, entry pool index = some reference ∧ memberTag (tag reference) = true ∧
        indirectUTF8 pool (firstIndex reference) 7 = some result.owner ∧
        taggedEntry pool (secondIndex reference) 12 = some nameAndType ∧
        utf8 pool (firstIndex nameAndType) = some result.name ∧
        utf8 pool (secondIndex nameAndType) = some result.descriptor := by
  unfold member
  rw [show (entry pool index >>= _) = (entry pool index).bind _ from rfl, Option.bind_eq_some_iff]
  refine exists_congr fun reference => ?_
  by_cases accepted : memberTag (tag reference) = true
  · cases result
    simp [accepted, Option.bind_eq_some_iff, and_assoc, and_left_comm]
  · simp [Bool.eq_false_iff.mpr accepted]

end ParserProofs.JVMRawConstantPool
