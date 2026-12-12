import ParserProofs.JVMMethodParameters

namespace ParserProofs.Runtime.JVMMethodParameterNames

open ParserProofs.JVMMethodParameters

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  fits : Bool
  validity : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  -- The Swift transport terminates each UTF-8 name with 0xff, which cannot occur in UTF-8.
  let (validity, _) := input.bytes.foldl (fun (validity, valid) byte =>
    if byte == 255 then (validity.push (if valid.getD false then 1 else 0), none)
    else (validity, checkNameByte valid byte)) (#[], none)
  match countByte validity.size with
  | none => ⟨false, #[]⟩
  | some _ => ⟨true, validity⟩

end ParserProofs.Runtime.JVMMethodParameterNames
