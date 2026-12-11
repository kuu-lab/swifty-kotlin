set_option warningAsError true

namespace ParserProofs.WasmBoxUnbox

abbrev WBUBytes := List UInt8

inductive WBUNameFamily where
  | none
  | box
  | unbox
deriving DecidableEq, Repr

private def wbuASCII (text : String) : WBUBytes := text.toUTF8.data.toList

def wbuBoxPrefix : WBUBytes := [107, 107, 95, 98, 111, 120, 95]
def wbuUnboxPrefix : WBUBytes := [107, 107, 95, 117, 110, 98, 111, 120, 95]

def wbuHasPrefix : WBUBytes → WBUBytes → Bool
  | [], _ => true
  | _ :: _, [] => false
  | prefixHead :: prefixTail, inputHead :: inputTail =>
      prefixHead == inputHead && wbuHasPrefix prefixTail inputTail

def wbuFamily (name : WBUBytes) : WBUNameFamily :=
  if wbuHasPrefix wbuBoxPrefix name then
    .box
  else if wbuHasPrefix wbuUnboxPrefix name then
    .unbox
  else
    .none

def wbuIsBoxName (name : WBUBytes) : Bool := wbuFamily name == .box
def wbuIsUnboxName (name : WBUBytes) : Bool := wbuFamily name == .unbox

private def kkBoxDouble : WBUBytes := wbuASCII "kk_box_double"
private def kkBoxDoubleStatic : WBUBytes := wbuASCII "kk_box_double_static"
private def kkBoxDoubleNonnull : WBUBytes := wbuASCII "kk_box_double_nonnull"
private def kkBoxDoubleNonnullStatic : WBUBytes := wbuASCII "kk_box_double_nonnull_static"
private def kkBoxLongNonnull : WBUBytes := wbuASCII "kk_box_long_nonnull"
private def kkBoxLongNonnullStatic : WBUBytes := wbuASCII "kk_box_long_nonnull_static"
private def kkBoxULongNonnull : WBUBytes := wbuASCII "kk_box_ulong_nonnull"
private def kkBoxULongNonnullStatic : WBUBytes := wbuASCII "kk_box_ulong_nonnull_static"
private def kkBoxFloat : WBUBytes := wbuASCII "kk_box_float"
private def kkBoxFloatStatic : WBUBytes := wbuASCII "kk_box_float_static"

private def kkUnboxDouble : WBUBytes := wbuASCII "kk_unbox_double"
private def kkUnboxDoubleStatic : WBUBytes := wbuASCII "kk_unbox_double_static"
private def kkUnboxDoubleNonnull : WBUBytes := wbuASCII "kk_unbox_double_nonnull"
private def kkUnboxDoubleNonnullStatic : WBUBytes := wbuASCII "kk_unbox_double_nonnull_static"
private def kkUnboxLong : WBUBytes := wbuASCII "kk_unbox_long"
private def kkUnboxLongStatic : WBUBytes := wbuASCII "kk_unbox_long_static"
private def kkUnboxLongNonnull : WBUBytes := wbuASCII "kk_unbox_long_nonnull"
private def kkUnboxLongNonnullStatic : WBUBytes := wbuASCII "kk_unbox_long_nonnull_static"
private def kkUnboxULong : WBUBytes := wbuASCII "kk_unbox_ulong"
private def kkUnboxULongStatic : WBUBytes := wbuASCII "kk_unbox_ulong_static"
private def kkUnboxULongNonnull : WBUBytes := wbuASCII "kk_unbox_ulong_nonnull"
private def kkUnboxULongNonnullStatic : WBUBytes := wbuASCII "kk_unbox_ulong_nonnull_static"
private def kkUnboxFloat : WBUBytes := wbuASCII "kk_unbox_float"
private def kkUnboxFloatStatic : WBUBytes := wbuASCII "kk_unbox_float_static"

private def wasmBoxDoubleNullable : WBUBytes := wbuASCII "__kk_wasm_box_double_nullable"
private def wasmBoxDouble : WBUBytes := wbuASCII "__kk_wasm_box_double"
private def wasmBoxLongSentinel : WBUBytes := wbuASCII "__kk_wasm_box_long_sentinel"
private def wasmBoxULongSentinel : WBUBytes := wbuASCII "__kk_wasm_box_ulong_sentinel"
private def wasmBoxFloat : WBUBytes := wbuASCII "__kk_wasm_box_float"
private def wasmUnboxDouble : WBUBytes := wbuASCII "__kk_wasm_unbox_double"
private def wasmUnboxLong : WBUBytes := wbuASCII "__kk_wasm_unbox_long"
private def wasmUnboxULong : WBUBytes := wbuASCII "__kk_wasm_unbox_ulong"
private def wasmUnboxFloat : WBUBytes := wbuASCII "__kk_wasm_unbox_float"

def wbuBoxHelper (name : WBUBytes) : Option WBUBytes :=
  if name == kkBoxDouble || name == kkBoxDoubleStatic then
    some wasmBoxDoubleNullable
  else if name == kkBoxDoubleNonnull || name == kkBoxDoubleNonnullStatic then
    some wasmBoxDouble
  else if name == kkBoxLongNonnull || name == kkBoxLongNonnullStatic then
    some wasmBoxLongSentinel
  else if name == kkBoxULongNonnull || name == kkBoxULongNonnullStatic then
    some wasmBoxULongSentinel
  else if name == kkBoxFloat || name == kkBoxFloatStatic then
    some wasmBoxFloat
  else
    none

def wbuUnboxHelper (name : WBUBytes) : Option WBUBytes :=
  if name == kkUnboxDouble || name == kkUnboxDoubleStatic ||
      name == kkUnboxDoubleNonnull || name == kkUnboxDoubleNonnullStatic then
    some wasmUnboxDouble
  else if name == kkUnboxLong || name == kkUnboxLongStatic ||
      name == kkUnboxLongNonnull || name == kkUnboxLongNonnullStatic then
    some wasmUnboxLong
  else if name == kkUnboxULong || name == kkUnboxULongStatic ||
      name == kkUnboxULongNonnull || name == kkUnboxULongNonnullStatic then
    some wasmUnboxULong
  else if name == kkUnboxFloat || name == kkUnboxFloatStatic then
    some wasmUnboxFloat
  else
    none

def wbuHelperFor (family : WBUNameFamily) (name : WBUBytes) : Option WBUBytes :=
  match family with
  | .box => wbuBoxHelper name
  | .unbox => wbuUnboxHelper name
  | .none => none

theorem wbuHasPrefix_self_append (pfx suffix : WBUBytes) :
    wbuHasPrefix pfx (pfx ++ suffix) = true := by
  induction pfx with
  | nil => rfl
  | cons head tail ih =>
      simp [List.cons_append, wbuHasPrefix, ih]

theorem box_prefix_extension_is_box_family (suffix : WBUBytes) :
    wbuFamily (wbuBoxPrefix ++ suffix) = .box := by
  simp [wbuFamily, wbuHasPrefix_self_append]

theorem box_prefix_is_not_unbox_prefix_extension (suffix : WBUBytes) :
    wbuHasPrefix wbuBoxPrefix (wbuUnboxPrefix ++ suffix) = false := by
  simp [wbuHasPrefix, wbuBoxPrefix, wbuUnboxPrefix]

theorem unbox_prefix_extension_is_unbox_family (suffix : WBUBytes) :
    wbuFamily (wbuUnboxPrefix ++ suffix) = .unbox := by
  simp [wbuFamily, wbuHasPrefix_self_append, box_prefix_is_not_unbox_prefix_extension]

theorem families_are_disjoint (name : WBUBytes) :
    (wbuIsBoxName name && wbuIsUnboxName name) = false := by
  unfold wbuIsBoxName wbuIsUnboxName
  cases wbuFamily name <;> rfl

theorem nonfamily_name_has_no_helper (name : WBUBytes)
    (classification : wbuFamily name = .none) :
    wbuHelperFor (wbuFamily name) name = none := by
  simp [classification, wbuHelperFor]

theorem unknown_box_name_has_box_family_but_no_helper :
    wbuFamily (wbuASCII "kk_box_unknown") = .box ∧
      wbuHelperFor (wbuFamily (wbuASCII "kk_box_unknown")) (wbuASCII "kk_box_unknown") = none := by
  native_decide

theorem unknown_unbox_name_has_unbox_family_but_no_helper :
    wbuFamily (wbuASCII "kk_unbox_unknown") = .unbox ∧
      wbuHelperFor (wbuFamily (wbuASCII "kk_unbox_unknown")) (wbuASCII "kk_unbox_unknown") = none := by
  native_decide

theorem boundary_names_keep_prefix_classification :
    wbuFamily (wbuASCII "kk_box") = .none ∧
      wbuFamily (wbuASCII "kk_box_") = .box ∧
      wbuFamily (wbuASCII "kk_unbox") = .none ∧
      wbuFamily (wbuASCII "kk_unbox_") = .unbox ∧
      wbuFamily [] = .none := by
  native_decide

theorem exact_box_helper_selection :
    wbuBoxHelper kkBoxDouble = some wasmBoxDoubleNullable ∧
      wbuBoxHelper kkBoxDoubleStatic = some wasmBoxDoubleNullable ∧
      wbuBoxHelper kkBoxDoubleNonnull = some wasmBoxDouble ∧
      wbuBoxHelper kkBoxDoubleNonnullStatic = some wasmBoxDouble ∧
      wbuBoxHelper kkBoxLongNonnull = some wasmBoxLongSentinel ∧
      wbuBoxHelper kkBoxLongNonnullStatic = some wasmBoxLongSentinel ∧
      wbuBoxHelper kkBoxULongNonnull = some wasmBoxULongSentinel ∧
      wbuBoxHelper kkBoxULongNonnullStatic = some wasmBoxULongSentinel ∧
      wbuBoxHelper kkBoxFloat = some wasmBoxFloat ∧
      wbuBoxHelper kkBoxFloatStatic = some wasmBoxFloat := by
  native_decide

theorem exact_unbox_helper_selection :
    wbuUnboxHelper kkUnboxDouble = some wasmUnboxDouble ∧
      wbuUnboxHelper kkUnboxDoubleStatic = some wasmUnboxDouble ∧
      wbuUnboxHelper kkUnboxDoubleNonnull = some wasmUnboxDouble ∧
      wbuUnboxHelper kkUnboxDoubleNonnullStatic = some wasmUnboxDouble ∧
      wbuUnboxHelper kkUnboxLong = some wasmUnboxLong ∧
      wbuUnboxHelper kkUnboxLongStatic = some wasmUnboxLong ∧
      wbuUnboxHelper kkUnboxLongNonnull = some wasmUnboxLong ∧
      wbuUnboxHelper kkUnboxLongNonnullStatic = some wasmUnboxLong ∧
      wbuUnboxHelper kkUnboxULong = some wasmUnboxULong ∧
      wbuUnboxHelper kkUnboxULongStatic = some wasmUnboxULong ∧
      wbuUnboxHelper kkUnboxULongNonnull = some wasmUnboxULong ∧
      wbuUnboxHelper kkUnboxULongNonnullStatic = some wasmUnboxULong ∧
      wbuUnboxHelper kkUnboxFloat = some wasmUnboxFloat ∧
      wbuUnboxHelper kkUnboxFloatStatic = some wasmUnboxFloat := by
  native_decide

theorem embedded_and_unicode_names_keep_exact_prefix_and_helper_rules :
    wbuFamily (wbuASCII "xkk_box_double") = .none ∧
      wbuFamily (wbuASCII "kk_boxé_double") = .none ∧
      wbuFamily (wbuASCII "kk_box_doubleé") = .box ∧
      wbuHelperFor (wbuFamily (wbuASCII "kk_box_doubleé")) (wbuASCII "kk_box_doubleé") = none := by
  native_decide

end ParserProofs.WasmBoxUnbox
