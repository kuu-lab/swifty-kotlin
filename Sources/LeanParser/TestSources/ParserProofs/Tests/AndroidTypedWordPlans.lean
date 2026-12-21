import ParserProofs.Runtime.AndroidRuntime

set_option warningAsError true

namespace ParserProofs.Tests.AndroidTypedWordPlans

open ParserProofs.Runtime

private def wordBytes (text : String) : Array UInt64 :=
  text.toUTF8.data.map fun byte => UInt64.ofNat byte.toNat

private def nameWords (name : String) : Array UInt64 :=
  let bytes := wordBytes name
  #[UInt64.ofNat bytes.size] ++ bytes

example : (AndroidSDKPlatformFFI.run ⟨#[0, 0]⟩).tag = 0 := by decide +kernel

example : (AndroidSDKPlatformFFI.run ⟨#[1, 0]⟩).tag = 2 := by decide +kernel

example :
    let result := AndroidSDKPlatformFFI.run
      ⟨#[1, 3] ++ nameWords "34" ++ nameWords "35.0" ++ nameWords "35" ++ wordBytes "35"⟩
    result.valid = true ∧ result.tag = 1 ∧ result.indices = #[1] := by decide +kernel

#guard
    let result := AndroidSDKPlatformFFI.run
      ⟨#[1, 2] ++ nameWords "9" ++ nameWords "10" ++ wordBytes "99"⟩
    result.valid && result.tag == 2 && result.indices == #[1, 0]

example : (AndroidSDKPlatformFFI.run ⟨#[2, 0]⟩).valid = false := by decide +kernel
example : (AndroidSDKPlatformFFI.run ⟨#[0, 0, 1]⟩).valid = false := by decide +kernel
example : (AndroidSDKPlatformFFI.run ⟨#[0, 1, 1, 256]⟩).valid = false := by decide +kernel
example : (AndroidSDKPlatformFFI.run ⟨#[0, 1, 2, 65]⟩).valid = false := by decide +kernel

#guard
    let result := AndroidXMLAttributeOrderFFI.run
      ⟨nameWords "z" ++ nameWords "android:name" ++ nameWords "package" ++ nameWords "xmlns:android" ++
        nameWords "android:names" ++ #[5, 120, 109, 108, 110, 0]⟩
    result.valid && result.indices == #[3, 1, 2, 0, 4, 5]

#guard (AndroidXMLAttributeOrderFFI.run ⟨#[]⟩).indices == #[]
#guard (AndroidXMLAttributeOrderFFI.run ⟨#[2, 65]⟩).valid == false
#guard (AndroidXMLAttributeOrderFFI.run ⟨#[1, 128]⟩).valid == false

end ParserProofs.Tests.AndroidTypedWordPlans
