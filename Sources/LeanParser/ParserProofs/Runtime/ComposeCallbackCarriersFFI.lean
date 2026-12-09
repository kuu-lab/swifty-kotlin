import ParserProofs.ComposeCallbackCarriers

namespace ParserProofs.Runtime.ComposeCallbackCarriersFFI

@[export kswiftk_lean_compose_callback_carriers_compute]
def compute (descriptors : Array String) (callbacks : Array Nat) (leading : USize) : Bool :=
  let count := descriptors.size / 2
  ComposeCallbackCarriers.matchesSignature (descriptors.extract 0 count) (descriptors.extract count descriptors.size)
    callbacks leading.toNat

end ParserProofs.Runtime.ComposeCallbackCarriersFFI
