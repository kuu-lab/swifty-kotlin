import Init.Data.String

namespace ParserProofs.InterpreterCallee

inductive Callee where
  | unsupported
  | user
  | builtinIdentity
  | stdlibInit
  | print
  | printString
  | println
  | printlnString
  | builtinSignedNarrow
  | builtinUnsignedNarrow
  | builtinAdd
  | builtinSubtract
  | builtinMultiply
  | builtinDivide
  | builtinRemainder
  | builtinEqual
  | builtinNotEqual
  | builtinBoxedDoubleEqual
  | builtinBoxedFloatEqual
  | builtinNullableBoxedDoubleEqual
  | builtinNullableBoxedFloatEqual
  | builtinNullablePrimitiveEqual
  | builtinNullablePrimitiveNotEqual
  | builtinLess
  | builtinLessEqual
  | builtinGreater
  | builtinGreaterEqual
  | builtinAnd
  | builtinOr
  | builtinNot
  | builtinBitwiseAnd
  | builtinBitwiseOr
  | builtinBitwiseXor
  | builtinShiftLeft
  | builtinShiftRight
  | builtinStringConcat
  | builtinAnyToString
  | builtinPrint
  | builtinPrintln
  | builtinZero
  deriving DecidableEq

structure Signature where
  hasReceiver : Bool
  contextReceiverCount : UInt64
  parameterCount : UInt64
  firstParameterType : UInt64

def consoleCallee (name : String) (namePartCount : UInt64) (signature : Option Signature)
    (stringType : UInt64) : Option Callee := do
  let signature ← signature
  if namePartCount != 3 || signature.hasReceiver || signature.contextReceiverCount != 0 then
    none
  else
    let hasArgument ←
      if signature.parameterCount == 0 then some false
      else if signature.parameterCount == 1 && signature.firstParameterType == stringType then
        some true
      else none
    if name == "kotlin.io.print" then some (if hasArgument then .printString else .print)
    else if name == "kotlin.io.println" then some (if hasArgument then .printlnString else .println)
    else none

-- One authoritative link-name classification for both analysis and execution.
-- The generated word binding carries the selected operation to Swift.
private def builtinCallee : String → Option Callee
  | "__kk_unbox_int_static" | "__kk_unbox_bool_static" | "__kk_unbox_long_static" | "kk_box_int"
  | "kk_box_bool" | "kk_box_long" | "kk_box_long_nonnull" | "__kk_box_int_static"
  | "__kk_box_bool_static" | "__kk_box_long_static" | "__kk_box_long_nonnull_static" | "__kk_box_byte_static"
  | "__kk_box_short_static" | "kk_unbox_int" | "kk_unbox_bool" | "kk_unbox_long" => some .builtinIdentity
  | "kk_int_narrow" => some .builtinSignedNarrow
  | "kk_uint_narrow" => some .builtinUnsignedNarrow
  | "kk_op_add" | "__kk_int_range_induction_add" => some .builtinAdd
  | "kk_op_sub" => some .builtinSubtract
  | "kk_op_mul" => some .builtinMultiply
  | "kk_op_div" => some .builtinDivide
  | "kk_op_mod" | "kk_op_rem" => some .builtinRemainder
  | "kk_op_eq" => some .builtinEqual
  | "kk_op_ne" => some .builtinNotEqual
  | "kk_double_equals" => some .builtinBoxedDoubleEqual
  | "kk_float_equals" => some .builtinBoxedFloatEqual
  | "kk_nullable_double_equals" => some .builtinNullableBoxedDoubleEqual
  | "kk_nullable_float_equals" => some .builtinNullableBoxedFloatEqual
  | "kk_nullable_primitive_eq" => some .builtinNullablePrimitiveEqual
  | "kk_nullable_primitive_ne" => some .builtinNullablePrimitiveNotEqual
  | "kk_op_lt" => some .builtinLess
  | "kk_op_le" | "__kk_int_range_induction_le" => some .builtinLessEqual
  | "kk_op_gt" => some .builtinGreater
  | "kk_op_ge" => some .builtinGreaterEqual
  | "kk_op_and" => some .builtinAnd
  | "kk_op_or" => some .builtinOr
  | "kk_op_not" => some .builtinNot
  | "kk_bitwise_and" => some .builtinBitwiseAnd
  | "kk_bitwise_or" => some .builtinBitwiseOr
  | "kk_bitwise_xor" => some .builtinBitwiseXor
  | "kk_op_ishl" => some .builtinShiftLeft
  | "kk_op_ishr" => some .builtinShiftRight
  | "__kk_string_concat_flat" => some .builtinStringConcat
  | "kk_any_to_string" => some .builtinAnyToString
  | "__kk_print_raw" => some .builtinPrint
  | "__kk_println_raw" => some .builtinPrintln
  | "kk_coroutine_current_context" | "kk_native_heap_get" | "kk_coroutine_current_is_active" => some .builtinZero
  | _ => none

def isStdlibInit (name : String) : Bool :=
  "kk_fn_".isPrefixOf name &&
    ["___companion_init_", "___object_init_", "___enum_static_init_",
      "___kk_library_top_level_init_"].any fun marker => (name.splitOn marker).length > 1

def resolveCallee (hasBody : Bool) (linkName symbolName : String) (namePartCount : UInt64)
    (signature : Option Signature) (stringType : UInt64) : Callee :=
  if hasBody then .user
  else match consoleCallee symbolName namePartCount signature stringType with
  | some callee => callee
  | none =>
    match builtinCallee linkName with
    | some callee => callee
    | none => if isStdlibInit linkName then .stdlibInit else .unsupported

theorem bodyWins (linkName symbolName : String) (namePartCount : UInt64)
    (signature : Option Signature) (stringType : UInt64) :
    resolveCallee true linkName symbolName namePartCount signature stringType = .user := rfl

theorem consoleWins (linkName symbolName : String) (namePartCount : UInt64)
    (signature : Option Signature) (stringType : UInt64) (callee : Callee)
    (h : consoleCallee symbolName namePartCount signature stringType = some callee) :
    resolveCallee false linkName symbolName namePartCount signature stringType = callee := by
  simp [resolveCallee, h]

end ParserProofs.InterpreterCallee
