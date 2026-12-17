set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.SnapshotLambdaSymbol

def base : Int := -1000000
def stride : Int := 256
def minSymbol : Int := -2147483648

def rawSymbol (owner slot : Int) : Int :=
  base - owner * stride - slot

def encodeLive (owner slot : Int) : Int :=
  max minSymbol (min 2147483647 (rawSymbol owner slot))

def encode (owner slot : Int) : Option Int :=
  let symbol := rawSymbol owner slot
  if 0 ≤ owner ∧ 0 ≤ slot ∧ slot < stride ∧ minSymbol ≤ symbol then
    some symbol
  else
    none

def decode (symbol : Int) : Option (Int × Int) :=
  if minSymbol ≤ symbol ∧ symbol ≤ base then
    let distance := base - symbol
    some (distance / stride, distance % stride)
  else
    none

theorem encode_range {owner slot symbol : Int} (h : encode owner slot = some symbol) :
    minSymbol ≤ symbol ∧ symbol ≤ base := by
  simp only [encode] at h
  split at h
  · simp only [Option.some.injEq] at h
    simp [rawSymbol, base, stride, minSymbol] at *
    omega
  · contradiction

theorem decode_encode {owner slot symbol : Int} (h : encode owner slot = some symbol) :
    decode symbol = some (owner, slot) := by
  have bounds := encode_range h
  simp only [decode, ite_eq_left bounds]
  simp only [encode] at h
  split at h
  · simp only [Option.some.injEq, Prod.mk.injEq] at *
    simp [rawSymbol, base, stride, minSymbol] at *
    omega
  · contradiction

theorem encode_decode {symbol owner slot : Int} (h : decode symbol = some (owner, slot)) :
    encode owner slot = some symbol := by
  unfold decode at h
  split at h
  · rename_i bounds
    simp only [Option.some.injEq, Prod.mk.injEq] at h
    have valid : 0 ≤ owner ∧ 0 ≤ slot ∧ slot < stride ∧
        minSymbol ≤ rawSymbol owner slot := by
      simp [rawSymbol, base, stride, minSymbol] at *
      omega
    simp only [encode, ite_eq_left valid, Option.some.injEq]
    simp [rawSymbol, base, stride, minSymbol] at *
    omega
  · contradiction

theorem encode_injective {owner slot otherOwner otherSlot symbol : Int}
    (left : encode owner slot = some symbol) (right : encode otherOwner otherSlot = some symbol) :
    (owner, slot) = (otherOwner, otherSlot) :=
  Option.some.inj ((decode_encode left).symm.trans (decode_encode right))

theorem decode_rejects_regular_symbols {symbol : Int} (h : 0 ≤ symbol) :
    decode symbol = none := by
  have outside : ¬ (minSymbol ≤ symbol ∧ symbol ≤ base) := by
    simp [base, minSymbol]
    omega
  simp [decode, outside]

end ParserProofs.SnapshotLambdaSymbol
end

section
namespace ParserProofs.SnapshotTypeReference

inductive Kind
  | error | unit | nullableUnit | platformUnit | nothing | any | stringStruct | primitive
  | classType | typeParam | function | intersection | kClass
  deriving DecidableEq

def Kind.code : Kind → UInt8
  | .error => 1
  | .unit => 2
  | .nullableUnit => 3
  | .platformUnit => 4
  | .nothing => 5
  | .any => 6
  | .stringStruct => 7
  | .primitive => 8
  | .classType => 9
  | .typeParam => 10
  | .function => 11
  | .intersection => 12
  | .kClass => 13

def Kind.fromCode : UInt8 → Option Kind
  | 1 => some .error
  | 2 => some .unit
  | 3 => some .nullableUnit
  | 4 => some .platformUnit
  | 5 => some .nothing
  | 6 => some .any
  | 7 => some .stringStruct
  | 8 => some .primitive
  | 9 => some .classType
  | 10 => some .typeParam
  | 11 => some .function
  | 12 => some .intersection
  | 13 => some .kClass
  | _ => none

inductive Field
  | nullability | primitive | symbol | arguments | enclosingArguments
  | contextReceivers | receiver | parameters | returnType | throwsTypes | functionFlags
  | parts | argument

def Field.bit : Field → UInt16
  | .nullability => 1
  | .primitive => 2
  | .symbol => 4
  | .arguments => 8
  | .enclosingArguments => 16
  | .contextReceivers => 32
  | .receiver => 64
  | .parameters => 128
  | .returnType => 256
  | .throwsTypes => 512
  | .functionFlags => 1024
  | .parts => 2048
  | .argument => 4096

def Kind.requiredFields : Kind → List Field
  | .error | .unit | .nullableUnit | .platformUnit => []
  | .nothing | .any | .stringStruct => [.nullability]
  | .primitive => [.nullability, .primitive]
  | .classType => [.nullability, .symbol, .arguments, .enclosingArguments]
  | .typeParam => [.nullability, .symbol]
  | .function =>
    [.nullability, .contextReceivers, .receiver, .parameters, .returnType, .throwsTypes, .functionFlags]
  | .intersection => [.parts]
  | .kClass => [.nullability, .argument]

def decision (code : UInt8) (present : Field → Bool) (captured : Bool) : Option Kind := do
  let kind ← Kind.fromCode code
  if (kind == .typeParam && captured) || !(kind.requiredFields.all present) then
    none
  else
    some kind

theorem discriminatorRoundtrip (kind : Kind) : Kind.fromCode kind.code = some kind := by
  cases kind <;> rfl

theorem acceptsExactly (kind : Kind) (present : Field → Bool) (captured : Bool) :
    decision kind.code present captured = some kind ↔
      (kind = .typeParam → captured = false) ∧
      (∀ field ∈ kind.requiredFields, present field = true) := by
  simp [decision, discriminatorRoundtrip]

theorem rejectsExactly (kind : Kind) (present : Field → Bool) (captured : Bool) :
    decision kind.code present captured = none ↔
      (kind = .typeParam ∧ captured = true) ∨
      (∃ field ∈ kind.requiredFields, present field = false) := by
  by_cases capture : kind = .typeParam ∧ captured = true
  · simp [decision, discriminatorRoundtrip, capture]
  · simp [decision, discriminatorRoundtrip, capture, List.all_eq_false]

/-- Host references and scalar payloads are opaque. Whenever every required field
    has survived its host lookup or recursive conversion, the same discriminator
    and the same ordered payload can be recovered in either direction. -/
def transfer (code : UInt8) (payload : Field → Option α) (captured : Bool) :
    Option (UInt8 × List α) := do
  let kind ← decision code (fun field => (payload field).isSome) captured
  let fields ← kind.requiredFields.mapM payload
  return (kind.code, fields)

private theorem mapFields (fields : List Field) (payload : Field → Option α) (value : Field → α)
    (h : ∀ field ∈ fields, payload field = some (value field)) :
    fields.mapM payload = some (fields.map value) := by
  induction fields with
  | nil => rfl
  | cons field rest ih =>
    have head := h field (List.mem_cons_self ..)
    have tail := ih (fun other member => h other (List.mem_cons_of_mem field member))
    simp [List.mapM_cons, head, tail]

theorem preservesRequiredPayload (kind : Kind) (payload : Field → Option α) (value : Field → α)
    (captured : Bool) (captureFree : kind = .typeParam → captured = false)
    (h : ∀ field ∈ kind.requiredFields, payload field = some (value field)) :
    transfer kind.code payload captured = some (kind.code, kind.requiredFields.map value) := by
  have accept := (acceptsExactly kind (fun field => (payload field).isSome) captured).mpr
    ⟨captureFree, fun field member => by simp [h field member]⟩
  simp [transfer, accept, mapFields _ _ _ h]

theorem fieldRoundtrip (kind : Kind) (original : Field → α) (encoded : Field → β)
    (encode : Field → α → Option β) (decode : Field → β → Option α)
    (captured : Bool) (captureFree : kind = .typeParam → captured = false)
    (encodedFields : ∀ field ∈ kind.requiredFields, encode field (original field) = some (encoded field))
    (decodedFields : ∀ field ∈ kind.requiredFields, decode field (encoded field) = some (original field)) :
    transfer kind.code (fun field => encode field (original field)) captured =
        some (kind.code, kind.requiredFields.map encoded) ∧
      transfer kind.code
        (fun field => (encode field (original field)).bind (decode field)) false =
        some (kind.code, kind.requiredFields.map original) := by
  refine ⟨preservesRequiredPayload kind _ encoded captured captureFree encodedFields, ?_⟩
  apply preservesRequiredPayload kind _ original false (fun _ => rfl)
  intro field member
  simp [encodedFields field member, decodedFields field member]

end ParserProofs.SnapshotTypeReference
end
