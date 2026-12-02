import Init.Omega

namespace ParserProofs.KotlinMetadata

inductive Encoding where
  | direct
  | legacy
  deriving DecidableEq

def payload (firstChunkNonempty : Bool) (units : List Nat) : Encoding × List Nat :=
  match firstChunkNonempty, units with
  | true, 0 :: rest => (.direct, rest)
  | true, 65535 :: rest => (.legacy, rest)
  | _, _ => (.legacy, units)

def unpack7 (units : List Nat) (buffer bits : Nat) (reversed : List UInt8) : List UInt8 :=
  match units with
  | [] => reversed.reverse
  | unit :: rest =>
    let next := buffer + (((unit + 127) % 128) <<< bits)
    if bits + 7 < 8 then
      unpack7 rest next (bits + 7) reversed
    else
      unpack7 rest (next / 256) (bits + 7 - 8) (UInt8.ofNat next :: reversed)

def decode (firstChunkNonempty : Bool) (units : List Nat) (limit : Nat) : Option (List UInt8) :=
  let (encoding, data) := payload firstChunkNonempty units
  if data.length > limit then none
  else
    match encoding with
    | .direct =>
      if data.all (· < 256) then some (data.map UInt8.ofNat) else none
    | .legacy =>
      if data.all (· < 128) then some (unpack7 data 0 0 []) else none

def decodeChunks (first : List Nat) (rest : List (List Nat)) (limit : Nat) : Option (List UInt8) :=
  decode (!first.isEmpty) (first ++ rest.flatten) limit

theorem decodeChunks_split (first second : List Nat) (rest : List (List Nat)) (limit : Nat)
    (nonempty : first ≠ []) :
    decodeChunks first (second :: rest) limit = decodeChunks (first ++ second) rest limit := by
  cases first with
  | nil => contradiction
  | cons unit tail => simp [decodeChunks, List.append_assoc]

theorem decodeChunks_merge_tail (first left right : List Nat) (rest : List (List Nat)) (limit : Nat) :
    decodeChunks first (left :: right :: rest) limit =
      decodeChunks first ((left ++ right) :: rest) limit := by
  simp [decodeChunks, List.append_assoc]

theorem unpack7_terminal (buffer bits : Nat) (reversed : List UInt8) :
    unpack7 [] buffer bits reversed = reversed.reverse := rfl

theorem unpack7_length (units : List Nat) (buffer bits : Nat) (reversed : List UInt8)
    (validBits : bits < 8) :
    (unpack7 units buffer bits reversed).length = reversed.length + (bits + 7 * units.length) / 8 := by
  induction units generalizing buffer bits reversed with
  | nil => simp [unpack7, Nat.div_eq_of_lt validBits]
  | cons unit rest ih =>
    simp only [unpack7, List.length_cons]
    split
    · rename_i fits
      rw [ih _ _ _ fits]
      congr 1
      omega
    · rename_i emits
      rw [ih _ _ _ (by omega)]
      simp only [List.length_cons]
      omega

theorem decode_length {firstChunkNonempty : Bool} {units : List Nat} {limit : Nat} {bytes : List UInt8}
    (success : decode firstChunkNonempty units limit = some bytes) :
    let (encoding, data) := payload firstChunkNonempty units
    data.length ≤ limit ∧
      bytes.length = match encoding with
        | .direct => data.length
        | .legacy => 7 * data.length / 8 := by
  unfold decode at success
  rcases h : payload firstChunkNonempty units with ⟨encoding, data⟩
  simp only [h] at success ⊢
  split at success
  · contradiction
  · rename_i withinLimit
    refine ⟨by omega, ?_⟩
    cases encoding <;> split at success <;> simp_all
    all_goals rw [← success.2]; simp [unpack7_length, show (0 : Nat) < 8 by decide]

theorem decode_length_le {firstChunkNonempty : Bool} {units : List Nat} {limit : Nat} {bytes : List UInt8}
    (success : decode firstChunkNonempty units limit = some bytes) : bytes.length ≤ limit := by
  have length := decode_length success
  rcases h : payload firstChunkNonempty units with ⟨encoding, data⟩
  simp only [h] at length
  cases encoding <;> simp_all <;> omega

end ParserProofs.KotlinMetadata
