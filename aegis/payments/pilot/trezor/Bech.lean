import Wire

namespace Aegis.Wire.Bech

-- Fixed profile: tb, witness version 0, precisely 160 bits and Bech32 checksum.
def alphabet : Bytes := "qpzry9x8gf2tvdw0s3jn54khce6mua7l".toUTF8.data.toList
def symbol (i : Nat) : UInt8 := alphabet[i]?.getD 0
def val (c : UInt8) : Nat := alphabet.idxOf c

theorem inverse (i : Nat) (h : i < 32) : val (symbol i) = i := by
  have all : ∀ j : Fin 32, val (symbol j.val) = j.val := by decide +kernel
  exact all ⟨i,h⟩

def digits : Nat → Nat → Bytes
  | 0, _ => []
  | n+1, x => symbol (x % 32) :: digits n (x / 32)

def unpack : Bytes → Nat
  | [] => 0
  | c :: cs => val c + 32 * unpack cs

theorem width (n x : Nat) : (digits n x).length = n := by
  induction n generalizing x <;> simp_all [digits]

theorem back (n x : Nat) (h : x < 32^n) : unpack (digits n x) = x := by
  induction n generalizing x with
  | zero => simp at h; simp [digits,unpack]; omega
  | succ n ih =>
    rw [digits, unpack, inverse _ (Nat.mod_lt _ (by decide)),
      ih _ (by rw [Nat.div_lt_iff_lt_mul (by decide)]; simpa [Nat.pow_succ] using h)]
    exact Nat.mod_add_div _ _

def step (state d : Nat) : Nat :=
  let top := state / 33554432
  let low := (state % 33554432) * 32 + d
  low ^^^ (if top &&& 1 = 0 then 0 else 0x3b6a57b2) ^^^
    (if top &&& 2 = 0 then 0 else 0x26508e6d) ^^^
    (if top &&& 4 = 0 then 0 else 0x1ea119fa) ^^^
    (if top &&& 8 = 0 then 0 else 0x3d4233dd) ^^^
    (if top &&& 16 = 0 then 0 else 0x2a1462b3)

def checksum (data : Bytes) : Bytes :=
  let values := [3,3,0,20,2,0] ++ data.map val ++ [0,0,0,0,0,0]
  (digits 6 (values.foldl step 1 ^^^ 1)).reverse

def address (k : Nat) : Bytes :=
  let body := (digits 32 k).reverse
  [116,98,49,113] ++ (body ++ checksum body)

def parse (bs : Bytes) : Option Nat :=
  let k := unpack ((bs.drop 4).take 32).reverse
  if k < 32^32 ∧ address k = bs then some k else none

theorem roundtrip (bs : Bytes) (k : Nat) :
    parse bs = some k ↔ k < 32^32 ∧ address k = bs := by
  constructor
  · simp only [parse]
    split
    · intro h; cases h; assumption
    · simp
  · rintro ⟨h,rfl⟩
    have l : (digits 32 k).reverse.length = 32 := by rw [List.length_reverse,width]
    have body : ((address k).drop 4).take 32 = (digits 32 k).reverse :=
      List.take_left' (l₂ := checksum (digits 32 k).reverse) l
    simp only [parse,body,List.reverse_reverse,back _ _ h, h, and_self, ite_true]

#print axioms roundtrip
end Aegis.Wire.Bech
