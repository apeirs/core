import Session
namespace Aegis.Wire.Link
open Intent

def readVar : Bytes → Nat × Bytes
  | [] => (0,[])
  | x :: xs =>
    if x.toNat < 128 then (x.toNat,xs) else
      let (n,tail) := readVar xs
      (x.toNat - 128 + 128 * n,tail)

theorem ungroup (n v : Nat) (rest : Bytes) (hn : 0 < n) (hv : v < 128^n) :
    readVar (groups n v ++ rest) = (v,rest) := by
  induction n generalizing v with
  | zero => omega
  | succ n ih =>
    rw [groups]
    split
    · have h : (UInt8.ofNat v).toNat = v := Nat.mod_eq_of_lt (by omega)
      simp [readVar,h]; omega
    · have h : (UInt8.ofNat (128 + v % 128)).toNat = 128 + v % 128 :=
        Nat.mod_eq_of_lt (by omega)
      have k : 0 < n := by cases n <;> simp_all
      have g := ih (v/128) k (by rw [Nat.div_lt_iff_lt_mul (by decide)]; simpa [Nat.pow_succ] using hv)
      rw [List.cons_append,readVar,h,ite_eq_right (by omega),g]
      simp [Nat.mod_add_div]

theorem size (n x : Nat) : (groups n x).length ≤ n := by
  induction n generalizing x with
  | zero => simp [groups]
  | succ n ih => rw [groups]; split <;> simp [ih]

theorem unblob (tag : Nat) (x y : Bytes) (hx : x.length < 128^10) (hy : y.length < 128^10)
    (eq : blob tag x = blob tag y) : x = y := by
  unfold blob at eq
  rw [List.append_assoc, List.append_assoc, List.append_cancel_left_eq] at eq
  have h := congrArg readVar eq
  rw [ungroup _ _ _ (by decide) hx,ungroup _ _ _ (by decide) hy] at h
  exact (Prod.mk.inj h).2

def payload (o : Output) := path 2 changePath ++ num 3 o.sats ++ num 4 4

theorem lengths (o : Output) :
    (payload o).length < 128^10 ∧ (blob 5 (payload o)).length < 128^10 := by
  have h : (path 2 changePath).length = 22 := by decide +kernel
  have hs := size 10 o.sats
  have a : (groups 10 (8*3)).length = 1 := by decide
  have b : (num 4 4).length = 2 := by decide
  have c : (payload o).length < 100 := by
    simp only [payload,List.length_append,h,b]
    unfold num
    rw [List.length_append,a]
    omega
  have u := size 10 (payload o).length
  have w := size 10 (8*5+2)
  simp only [blob,List.length_append]
  omega

theorem change_amount (x y : Output) (hx : x.valid = true) (hy : y.valid = true)
    (eq : (changeRow x).2 = (changeRow y).2) : x.sats = y.sats := by
  have h := unblob 5 _ _ (lengths x).1 (lengths y).1
    (unblob 1 _ _ (lengths x).2 (lengths y).2 eq)
  unfold payload at h
  rw [List.append_cancel_right_eq, List.append_cancel_left_eq] at h
  unfold num at h
  rw [List.append_cancel_left_eq] at h
  have xv := (of_decide_eq_true hx).2.1
  have yv := (of_decide_eq_true hy).2.1
  unfold limit at xv yv
  have e := congrArg (fun bs => readVar (bs ++ [])) h
  rw [ungroup 10 x.sats [] (by decide) (by omega), ungroup 10 y.sats [] (by decide) (by omega)] at e
  exact (Prod.mk.inj e).1


theorem change_link (ctx : Context) (p : Plan) (prev : Tx) (addr : Bytes) (o : Output)
    (l : linked ctx p prev addr = true) (h : p.change = some o) :
    ctx.derived changePath = some (script o) := by
  have g := (Bool.and_eq_true_iff.mp l).2
  simp [h] at g
  exact g

theorem valid_change (p : Plan) (v : valid p.tx = true) (o : Output) (h : p.change = some o) :
    o.valid = true := by
  simp only [valid, Plan.tx, h, Bool.and_eq_true] at v
  exact v.2.1

theorem change_agrees (ctx : Context) (p q : Plan) (u v : Tx) (a b : Bytes)
    (id : Nat) (s : Trace) (vp : valid p.tx = true) (vq : valid q.tx = true)
    (lp : linked ctx p u a = true) (lq : linked ctx q v b = true)
    (ap : audit id (expected p u a) s = true) (aq : audit id (expected q v b) s = true) :
    p.change = q.change := by
  have cp := complete _ _ _ ap
  have cq := complete _ _ _ aq
  have hdr : header p = header q := cp.2.1.symm.trans cq.2.1
  cases hp : p.change <;> cases hq : q.change
  · rfl
  · simp [header,hp,hq] at hdr
    exact False.elim ((show num 1 1 ≠ num 1 2 by decide +kernel) hdr)
  · simp [header,hp,hq] at hdr
    exact False.elim ((show num 1 2 ≠ num 1 1 by decide +kernel) hdr)
  · rename_i x y
    have xp := cp.2.2.2.2.2.2 (changeRow x).1 (changeRow x).2
      (by change changeRow x ∈ _; simp [expected,hp])
    have yq := cq.2.2.2.2.2.2 (changeRow y).1 (changeRow y).2
      (by change changeRow y ∈ _; simp [expected,hq])
    have eq := (repeated _ _ _ ap id id (request 1 (num 1 1))
      (changeRow x).2 (changeRow y).2 xp yq).2
    have vx := valid_change _ vp _ hp
    have vy := valid_change _ vq _ hq
    have scripts := Option.some.inj ((change_link _ _ _ _ _ lp hp).symm.trans
      (change_link _ _ _ _ _ lq hq))
    exact congrArg some (output_unique x y vx vy (change_amount _ _ vx vy eq) scripts)

-- A complete trace identifies at most one reviewed payload in a fixed trusted context.
theorem unique_bytes (id : Nat) (a : Instruction) (e : Evidence) (ctx : Context)
    (x y old other addr alt : Bytes) (s : Trace)
    (left : check id a e ctx x old addr s = true)
    (right : check id a e ctx y other alt s = true) : x = y := by
  cases hf : freeze a e ctx x old addr with
  | none => simp [check,hf] at left
  | some t =>
    cases hg : freeze a e ctx y other alt with
    | none => simp [check,hg] at right
    | some w =>
      simp [check,hf] at left
      simp [check,hg] at right
      obtain ⟨p,u,hp,_,_,lp,rfl⟩ := (freeze_iff _ _ _ _ _ _ _).mp hf
      obtain ⟨q,v,hq,_,_,lq,rfl⟩ := (freeze_iff _ _ _ _ _ _ _).mp hg
      obtain ⟨vp,_,np,fp,ip,jp,_⟩ := (plan_iff _ _ _ _).mp hp
      obtain ⟨vq,_,nq,fq,iq,jq,_⟩ := (plan_iff _ _ _ _).mp hq
      have ch := change_agrees _ _ _ _ _ _ _ _ _ vp vq lp lq left right
      have amt := Option.some.inj (fp.symm.trans fq)
      apply (And.right (a := p = q))
      apply agreement _ _ _ _ _ _ _ _ hp hq
      · simp [answer,np,nq,ch]
      · simp [answer,ip,iq,jp,jq,amt]
      · exact (recipient_answer _ _ _ _ hp).1.trans (recipient_answer _ _ _ _ hq).1.symm
      · simp [answer,ch]

#print axioms unique_bytes
end Aegis.Wire.Link
