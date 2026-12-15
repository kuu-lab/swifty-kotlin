import Init.Data.String

namespace ParserProofs.InterpreterCallee

inductive Callee where
  | unsupported
  | user
  | builtin
  | stdlibInit
  | print
  | printString
  | println
  | printlnString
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

private def supportedBuiltins : List String :=
  [ "kk_unbox_int_static", "kk_unbox_bool_static", "kk_unbox_long_static",
    "kk_box_int", "kk_box_bool", "kk_box_long", "kk_box_long_nonnull",
    "kk_box_int_static", "kk_box_bool_static", "kk_box_long_static",
    "kk_box_long_nonnull_static", "kk_box_byte_static", "kk_box_short_static",
    "kk_unbox_int", "kk_unbox_bool", "kk_unbox_long",
    "kk_int_narrow", "kk_uint_narrow",
    "kk_op_add", "kk_op_sub", "kk_op_mul", "kk_op_div", "kk_op_mod", "kk_op_rem",
    "kk_op_eq", "kk_op_ne", "kk_op_lt", "kk_op_le", "kk_op_gt", "kk_op_ge",
    "kk_double_equals", "kk_float_equals",
    "kk_nullable_double_equals", "kk_nullable_float_equals",
    "kk_nullable_primitive_eq", "kk_nullable_primitive_ne",
    "kk_op_and", "kk_op_or", "kk_op_not",
    "kk_bitwise_and", "kk_bitwise_or", "kk_bitwise_xor",
    "kk_op_ishl", "kk_op_ishr",
    "__kk_int_range_induction_le", "__kk_int_range_induction_add",
    "__kk_string_concat_flat", "kk_any_to_string",
    "__kk_print_raw", "__kk_println_raw",
    "kk_coroutine_current_context", "kk_native_heap_get", "kk_coroutine_current_is_active" ]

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
    if supportedBuiltins.contains linkName then .builtin
    else if isStdlibInit linkName then .stdlibInit
    else .unsupported

theorem bodyWins (linkName symbolName : String) (namePartCount : UInt64)
    (signature : Option Signature) (stringType : UInt64) :
    resolveCallee true linkName symbolName namePartCount signature stringType = .user := rfl

theorem consoleWins (linkName symbolName : String) (namePartCount : UInt64)
    (signature : Option Signature) (stringType : UInt64) (callee : Callee)
    (h : consoleCallee symbolName namePartCount signature stringType = some callee) :
    resolveCallee false linkName symbolName namePartCount signature stringType = callee := by
  simp [resolveCallee, h]

end ParserProofs.InterpreterCallee
