import ParserProofs.LEB128

namespace ParserProofs.WasmCodeDataSections

open ParserProofs.LEB128

private def bytes (buffer : ByteArray) : List UInt8 := buffer.data.toList

private def lebBytes (encoded : List Nat) : List UInt8 := encoded.map UInt8.ofNat

private def appendLEB (out : ByteArray) (encoded : List Nat) : ByteArray :=
  encoded.foldl (fun buffer byte => buffer.push (UInt8.ofNat byte)) out

private def defaultBody : ByteArray := ⟨#[0, 0x0B]⟩

private def appendFrame (out payload : ByteArray) : ByteArray :=
  appendLEB out (encodeUnsigned payload.size) ++ payload

private def appendBody (out : ByteArray) (body : Option ByteArray) : ByteArray :=
  appendFrame out (body.getD defaultBody)

private def appendSegment (out : ByteArray) (segment : Int × ByteArray) : ByteArray :=
  let offset := appendLEB ((out.push 0).push 0x41) (encodeSigned segment.1)
  appendFrame (offset.push 0x0B) segment.2

def encodeCode (bodies : List (Option ByteArray)) : ByteArray :=
  bodies.foldl appendBody (appendLEB ByteArray.empty (encodeUnsigned bodies.length))

def encodeData (segments : List (Int × ByteArray)) : Option ByteArray :=
  if segments.isEmpty then none
  else some (segments.foldl appendSegment (appendLEB ByteArray.empty (encodeUnsigned segments.length)))

private theorem bytes_push (out : ByteArray) (b : UInt8) :
    bytes (out.push b) = bytes out ++ [b] := by
  cases out
  simp [bytes, ByteArray.push]

private theorem bytes_append (out payload : ByteArray) :
    bytes (out ++ payload) = bytes out ++ bytes payload := by
  obtain ⟨out⟩ := out
  obtain ⟨payload⟩ := payload
  change (out.extract 0 out.size ++ payload.extract 0 (0 + payload.size) ++
      out.extract (out.size + min payload.size (payload.size - 0)) out.size).toList =
    out.toList ++ payload.toList
  have tail : out.extract (out.size + min payload.size (payload.size - 0)) out.size = #[] :=
    Array.extract_eq_empty_of_le (by omega)
  simp [tail]

private theorem bytes_appendLEB (out : ByteArray) (encoded : List Nat) :
    bytes (appendLEB out encoded) = bytes out ++ lebBytes encoded := by
  induction encoded generalizing out with
  | nil => simp [appendLEB, lebBytes]
  | cons byte rest ih =>
    change bytes (appendLEB (out.push (UInt8.ofNat byte)) rest) = bytes out ++ lebBytes (byte :: rest)
    simp [lebBytes, ih, bytes_push, List.append_assoc]

private theorem byteLength (payload : ByteArray) : payload.size = (bytes payload).length := by
  cases payload
  simp [bytes, ByteArray.size]

private def frame (payload : List UInt8) : List UInt8 :=
  lebBytes (encodeUnsigned payload.length) ++ payload

private def bodyBytes (body : Option ByteArray) : List UInt8 :=
  match body with
  | none => [0, 0x0B]
  | some body => bytes body

private def segmentBytes (segment : Int × ByteArray) : List UInt8 :=
  [0, 0x41] ++ lebBytes (encodeSigned segment.1) ++ [0x0B] ++ frame (bytes segment.2)

private theorem bytes_appendFrame (out payload : ByteArray) :
    bytes (appendFrame out payload) = bytes out ++ frame (bytes payload) := by
  simp [appendFrame, frame, bytes_append, bytes_appendLEB, byteLength, List.append_assoc]

private theorem bytes_appendBody (out : ByteArray) (body : Option ByteArray) :
    bytes (appendBody out body) = bytes out ++ frame (bodyBytes body) := by
  cases body with
  | none =>
    change bytes (appendFrame out defaultBody) = bytes out ++ frame [0, 0x0B]
    rw [bytes_appendFrame]
    rfl
  | some body => exact bytes_appendFrame out body

private theorem bytes_appendSegment (out : ByteArray) (segment : Int × ByteArray) :
    bytes (appendSegment out segment) = bytes out ++ segmentBytes segment := by
  simp [appendSegment, segmentBytes, bytes_appendFrame, bytes_appendLEB, bytes_push, List.append_assoc]

private theorem bytes_foldl (append : ByteArray → α → ByteArray) (render : α → List UInt8)
    (step : ∀ out item, bytes (append out item) = bytes out ++ render item)
    (out : ByteArray) (items : List α) :
    bytes (items.foldl append out) = bytes out ++ items.flatMap render := by
  induction items generalizing out with
  | nil => simp
  | cons item items ih => simp [ih, step, List.append_assoc]

theorem code_payload (bodies : List (Option ByteArray)) :
    bytes (encodeCode bodies) =
      lebBytes (encodeUnsigned bodies.length) ++ bodies.flatMap (frame ∘ bodyBytes) := by
  rw [encodeCode, bytes_foldl appendBody (frame ∘ bodyBytes) bytes_appendBody, bytes_appendLEB]
  rfl

theorem missing_body_frame : frame (bodyBytes none) = [2, 0, 0x0B] := by native_decide

theorem present_empty_body_frame : frame (bodyBytes (some ByteArray.empty)) = [0] := by native_decide

theorem data_section_absent : encodeData [] = none := rfl

theorem data_payload (segment : Int × ByteArray) (rest : List (Int × ByteArray)) :
    (encodeData (segment :: rest)).map bytes =
      some (lebBytes (encodeUnsigned (segment :: rest).length) ++
        (segment :: rest).flatMap segmentBytes) := by
  change some (bytes ((segment :: rest).foldl appendSegment
      (appendLEB ByteArray.empty (encodeUnsigned (segment :: rest).length)))) = _
  rw [bytes_foldl appendSegment segmentBytes bytes_appendSegment, bytes_appendLEB]
  rfl

private theorem unsigned_bytes_recover (n : Nat) :
    (lebBytes (encodeUnsigned n)).map UInt8.toNat = encodeUnsigned n := by
  induction n using encodeUnsigned.induct with
  | case1 n copy small =>
    rw [encodeUnsigned.eq_1, if_pos small]
    simp [lebBytes, UInt8.toNat_ofNat, Nat.mod_eq_of_lt (show n < 256 by omega)]
  | case2 n copy large ih =>
    rw [encodeUnsigned.eq_1, if_neg large]
    have byteBound : n % 128 + 128 < 256 := by omega
    simp [lebBytes, UInt8.toNat_ofNat, Nat.mod_eq_of_lt byteBound] at ih ⊢
    exact ih

private theorem signed_bytes_recover (n : Int) :
    (lebBytes (encodeSigned n)).map UInt8.toNat = encodeSigned n := by
  induction n using encodeSigned.induct with
  | case1 n copy chunk next terminal =>
    rw [encodeSigned.eq_1, if_pos terminal]
    simp [lebBytes, UInt8.toNat_ofNat, Nat.mod_eq_of_lt (show (n % 128).toNat < 256 by omega)]
  | case2 n copy chunk next nonterminal ih =>
    rw [encodeSigned.eq_1, if_neg nonterminal]
    have byteBound : (n % 128).toNat + 128 < 256 := by omega
    simp [lebBytes, UInt8.toNat_ofNat, Nat.mod_eq_of_lt byteBound] at ih ⊢
    exact ih

theorem unsigned_prefix_preserves_count (count : Nat) :
    decodeUnsigned ((lebBytes (encodeUnsigned count)).map UInt8.toNat) = count := by
  rw [unsigned_bytes_recover, decodeUnsigned_encodeUnsigned]

theorem signed_immediate_preserves_offset (offset : Int) :
    decodeSigned ((lebBytes (encodeSigned offset)).map UInt8.toNat) = offset := by
  rw [signed_bytes_recover, decodeSigned_encodeSigned]

end ParserProofs.WasmCodeDataSections
