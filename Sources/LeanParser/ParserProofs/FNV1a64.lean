set_option warningAsError true

namespace ParserProofs.FNV1a64

def offsetBasis : UInt64 := 0xcbf29ce484222325
def prime : UInt64 := 0x100000001b3

def step (state : UInt64) (byte : UInt8) : UInt64 :=
  (state ^^^ byte.toUInt64) * prime

def fnv1a64 (state : UInt64) (bytes : Array UInt8) : UInt64 :=
  bytes.foldl step state

theorem fnv1a64_empty (state : UInt64) : fnv1a64 state #[] = state := rfl

theorem fnv1a64_cons (state : UInt64) (byte : UInt8) (rest : Array UInt8) :
    fnv1a64 state (#[byte] ++ rest) = fnv1a64 (step state byte) rest := by
  simp [fnv1a64]

theorem fnv1a64_append (state : UInt64) (left right : Array UInt8) :
    fnv1a64 state (left ++ right) = fnv1a64 (fnv1a64 state left) right := by
  simp [fnv1a64, Array.foldl_append]

theorem fnv1a64_push (state : UInt64) (bytes : Array UInt8) (byte : UInt8) :
    fnv1a64 state (bytes.push byte) = step (fnv1a64 state bytes) byte := by
  unfold fnv1a64
  rw [← Array.foldl_toList]
  simp [List.foldl_append]

def packedByte (word : UInt64) (index : Nat) : UInt8 :=
  ((word >>> (8 * index).toUInt64) &&& 0xff).toUInt8

def hashPackedWordSpec (state word : UInt64) : Nat → UInt64
  | 0 => state
  | count + 1 => step (hashPackedWordSpec state word count) (packedByte word count)

def unpackWord (word : UInt64) : Nat → Array UInt8
  | 0 => #[]
  | count + 1 => (unpackWord word count).push (packedByte word count)

theorem hashPackedWordSpec_eq_unpack (state word : UInt64) (count : Nat) :
    hashPackedWordSpec state word count = fnv1a64 state (unpackWord word count) := by
  induction count with
  | zero => rfl
  | succ n ih =>
      simp [hashPackedWordSpec, unpackWord, fnv1a64_push, ih]

def hashPackedWord (state word : UInt64) (count : Nat) : UInt64 :=
  if count = 8 then
    step (step (step (step (step (step (step (step state (packedByte word 0)) (packedByte word 1)) (packedByte word 2)) (packedByte word 3)) (packedByte word 4)) (packedByte word 5)) (packedByte word 6)) (packedByte word 7)
  else
    hashPackedWordSpec state word count

theorem hashPackedWord_eq_unpack (state word : UInt64) (count : Nat) (h : count ≤ 8) :
    hashPackedWord state word count = fnv1a64 state (unpackWord word count) := by
  unfold hashPackedWord
  by_cases h8 : count = 8
  · subst count
    rfl
  · simp [h8, hashPackedWordSpec_eq_unpack]

def hashPacked (state : UInt64) (byteCount : Nat) (words : Array UInt64) : UInt64 :=
  (words.foldl (fun acc word =>
    let count := min (byteCount - acc.2) 8
    (hashPackedWord acc.1 word count, acc.2 + count)) (state, 0)).1

end ParserProofs.FNV1a64
