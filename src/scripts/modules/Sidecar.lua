-- Made By FehDead
-- Sidecar
-- bpack   : all, the surplus the save cannot hold
-- slot    : all
-- layer   : 1, 2, 3
-- patches : 0, bpx_save and bpx_load are called from Lua by memory.execute
return {
    symbols = {"bpx_save", "bpx_load"},

    assembly = [[
; =============================================================================
; SIDECAR - the SURPLUS, and only the surplus.
;
; Contract: the game's save is authority over the vanilla range, the sidecar over
; whatever goes past it. Uninstalling the mod does not corrupt a save; it only
; loses what is in here.
;
; The boundary is in WORDS, not in ids. In a bitfield that means the first new id
; is vanillaWords * 16: the padding bits of the last vanilla word are wasted on
; purpose, because otherwise the Apply would overwrite them on every load.
;
; Pair key: (type << 24) | (row << 16) | word index.
;   type 0  surplus of the row's array
;   type 1  the confiscation deposit -- WHOLE, vanilla range included, because
;           saving in the middle of Nalbina cannot lose what was seized
;   type 2  bazaar state above the 128 the game's save keeps
;   type 3  surplus of descriptor+0x20 -- the quantity SOLD, one byte per id.
;           Only Loot has it. It is what unlocks a bazaar recipe
;   type 4  surplus of descriptor+0x30 -- the "new item" bitfield. Only Items
;
; Types 2, 3 and 4 hand the vanilla range back to the save block before leaving,
; for the same reason: the descriptor was repointed at a buffer of ours, so the
; original block would freeze and the game would save a stale picture.
;
; The menu list does NOT go into the sidecar, deliberately: it is rebuildable by
; bpx_adopt plus bpx_migrate, and persisting it would duplicate in JSON the whole
; vanilla inventory the save already holds.
; =============================================================================
bpx_save:
    push  rbx
    push  rsi
    push  rdi
    push  r12
    push  r13
    push  r14
    push  r15

    ; Same contract as the others: the 128 bytes go back where they came from and
    ; the save keeps opening without the mod.
    mov   rax, %bpx_battleinfo%
    mov   rax, [rax]
    test  rax, rax
    jz    bpx_save_go
    lea   rdi, [rax+%bpx_bazfield%]
    mov   rsi, %bpx_bazaarbuf%
    mov   ecx, %bpx_bazvanilla%
    call  %bpx_copy%

bpx_save_go:
    mov   rdi, %bpx_swap%
    xor   r8d, r8d                         ; pairs written
    mov   rbx, %bpx_rows%
    xor   r12d, r12d
bpx_save_row:
    cmp   r12d, %bpx_rowcount%
    jge   bpx_save_bazaar
    cmp   dword ptr [rbx+0x08], 2
    je    bpx_save_next
    mov   rsi, [rbx+0x48]
    test  rsi, rsi
    jz    bpx_save_next

    mov   r13d, [rbx+0x38]                 ; the first word that is ours
    mov   r14d, r12d
    shl   r14d, 16                         ; type 0 | row
    call  bpx_save_words

    mov   rsi, [rbx+0x60]
    test  rsi, rsi
    jz    bpx_save_sold
    xor   r13d, r13d                       ; the deposit travels whole
    mov   r14d, r12d
    shl   r14d, 16
    or    r14d, 0x01000000                 ; type 1
    call  bpx_save_words

    ; --- +0x20: the quantity sold, one byte per id (Loot only) ---
    ;
    ; Same contract as the bazaar: the vanilla range GOES BACK into the save
    ; block, so the game keeps saving what it always saved, and only the surplus
    ; travels in the sidecar. Without this the repointed descriptor froze the
    ; original block and every loot sale was lost on the next load.
bpx_save_sold:
    mov   rsi, [rbx+0xE8]
    test  rsi, rsi
    jz    bpx_save_new
    push  rdi
    mov   rdi, [rbx+0xE0]
    mov   ecx, [rbx+0x3C]                  ; vanillaMax BYTES, no division
    call  %bpx_copy%
    pop   rdi
    mov   r13d, [rbx+0x3C]
    shr   r13d, 1                          ; the boundary, in words
    mov   r14d, r12d
    shl   r14d, 16
    or    r14d, 0x03000000                 ; type 3
    mov   r15d, %bpx_soldwords%
    call  bpx_save_range

    ; --- +0x30: the "new item" bitfield, one BIT per id (Items only) ---
bpx_save_new:
    mov   rsi, [rbx+0x58]
    test  rsi, rsi
    jz    bpx_save_next
    push  rdi
    mov   rdi, [rbx+0x50]
    mov   ecx, [rbx+0x3C]
    add   ecx, 7
    shr   ecx, 3
    call  %bpx_copy%
    pop   rdi
    mov   r13d, [rbx+0x3C]
    add   r13d, 7
    shr   r13d, 4                          ; bits to words (/8 then /2)
    mov   r14d, r12d
    shl   r14d, 16
    or    r14d, 0x04000000                 ; type 4
    mov   r15d, %bpx_flagwords%
    call  bpx_save_range
bpx_save_next:
    add   rbx, %bpx_rowstride%
    inc   r12d
    jmp   bpx_save_row

bpx_save_bazaar:
    mov   rsi, %bpx_bazaarbuf%
    mov   r13d, %bpx_bazvanwords%          ; up to here the game's save rules
    mov   r14d, 0x02000000                 ; type 2
    mov   r15d, %bpx_bazwords%
    call  bpx_save_range
    mov   eax, r8d
    pop   r15
    pop   r14
    pop   r13
    pop   r12
    pop   rdi
    pop   rsi
    pop   rbx
    ret

  .align 0x10

; RSI buffer, R13D first word, R14D key base, RDI cursor, R8D counter.
bpx_save_words:
    mov   r15d, %bpx_space%
bpx_save_range:
    cmp   r13d, r15d
    jge   bpx_save_range_out
    movzx ecx, word ptr [rsi+r13*2]
    test  ecx, ecx
    jz    bpx_save_range_next
    cmp   r8d, %bpx_swappairs%
    jge   bpx_save_range_out               ; the area is full: stop rather than overflow
    mov   edx, r14d
    or    edx, r13d
    mov   [rdi], edx
    mov   [rdi+0x04], ecx
    add   rdi, 8
    inc   r8d
bpx_save_range_next:
    inc   r13d
    jmp   bpx_save_range
bpx_save_range_out:
    ret

  .align 0x10

; ECX = how many pairs Lua deposited in the swap area.
;
; Called with zero from onSaveLoad, where the point is not the pairs but the
; bpx_apply and reconcile that follow: a save with no sidecar of its own still
; needs its counters adopted and its menu lists rebuilt.
bpx_load:
    push  rbx
    push  rsi
    push  rdi
    push  r12
    push  r13

    mov   r12d, ecx
    call  %bpx_apply%                      ; a load fills the blob but does not rebind

    mov   rsi, %bpx_swap%
bpx_load_pair:
    test  r12d, r12d
    jz    bpx_load_migrate
    mov   eax, [rsi]
    mov   r13d, eax
    shr   r13d, 24                         ; type
    mov   edx, eax
    shr   edx, 16
    and   edx, 0xFF                        ; row
    and   eax, 0xFFFF                      ; word index

    cmp   r13d, 2
    jne   bpx_load_row
    cmp   eax, %bpx_bazwords%              ; the bazaar's is one byte per id
    jge   bpx_load_skip
    mov   rdi, %bpx_bazaarbuf%
    jmp   bpx_load_write
bpx_load_row:
    cmp   edx, %bpx_rowcount%
    jge   bpx_load_skip
    imul  edx, edx, %bpx_rowstride%
    mov   rbx, %bpx_rows%
    add   rbx, rdx
    cmp   r13d, 1
    je    bpx_load_vault
    cmp   r13d, 3
    je    bpx_load_sold
    cmp   r13d, 4
    je    bpx_load_new
    cmp   eax, %bpx_space%                 ; type 0 -- the array of counters
    jge   bpx_load_skip
    mov   rdi, [rbx+0x48]
    jmp   bpx_load_have
bpx_load_vault:
    cmp   eax, %bpx_space%
    jge   bpx_load_skip
    mov   rdi, [rbx+0x60]
    jmp   bpx_load_have
    ; FIX: every type carries its OWN word bound. Types 3 and 4 have buffers
    ; smaller than the id space (space bytes and flagbytes), so the single
    ; `index < space` test used to let a hand-edited or foreign sidecar write
    ; thousands of bytes past the type 4 buffer and past the allocator's slack,
    ; into the next allocation. The pairs bpx_save writes can never reach here,
    ; which is exactly why the file is the trust boundary and not the writer.
bpx_load_sold:
    cmp   eax, %bpx_soldwords%
    jge   bpx_load_skip
    mov   rdi, [rbx+0xE8]
    jmp   bpx_load_have
bpx_load_new:
    cmp   eax, %bpx_flagwords%
    jge   bpx_load_skip
    mov   rdi, [rbx+0x58]
bpx_load_have:
    test  rdi, rdi
    jz    bpx_load_skip
bpx_load_write:
    mov   ecx, [rsi+0x04]
    mov   word ptr [rdi+rax*2], cx
bpx_load_skip:
    add   rsi, 8
    dec   r12d
    jmp   bpx_load_pair

bpx_load_migrate:
    mov   rbx, %bpx_rows%
    xor   r12d, r12d
bpx_load_mig:
    cmp   r12d, %bpx_rowcount%
    jge   bpx_load_out
    call  %bpx_migrate%
    add   rbx, %bpx_rowstride%
    inc   r12d
    jmp   bpx_load_mig
bpx_load_out:
    pop   r13
    pop   r12
    pop   rdi
    pop   rsi
    pop   rbx
    ret
]]
}
