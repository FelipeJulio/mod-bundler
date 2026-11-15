-- Made By FehDead
-- Apply
-- bpack   : all, orchestrates Section, Layers and GambitSort
-- slot    : all
-- layer   : all
-- patches : 2
--
-- Owns bpx_ready. MenuLists reads it through %symbol% to know whether the
-- buffers exist yet.
return {
    patches = {
        -- The return of the bind. Two sites because boot (FUN_00233C10) and new
        -- game (FUN_00238A80) arrive by different paths, and the mod has to be
        -- standing with no save loaded. Both sit AFTER the call to
        -- inv_bindTablePointers at 0x30B6A0, or the bind would rewrite the very
        -- pointers we just swapped.
        --
        -- Neither site can be placed after FUN_00237DF0, which resets all twelve
        -- menu lists on its way through FUN_003047F0. That is not repaired here
        -- but in MenuLists, at the single point every reset path converges on --
        -- there are seven of them and only two are binds.
        {
            address = 0x00233C3F,
            originalBytes = {0xE8, 0xAC, 0x41, 0x00, 0x00},
            code = [[
                jmp %bpx_bind_a%
            ]]
        }, {
            address = 0x00238AA2,
            originalBytes = {0xE9, 0x49, 0xF3, 0xFF, 0xFF},
            code = [[
                jmp %bpx_bind_b%
            ]]
        }
    },

    symbols = {"bpx_apply", "bpx_ready", "bpx_bind_a", "bpx_bind_b"},

    assembly = [[
; =============================================================================
; APPLY - runs on the return of the bind, which happens at boot and on new game,
; so the mod is fully standing with no save at all. Idempotent: a load calls it
; again.
; =============================================================================
bpx_apply:
    push  rbx
    push  rsi
    push  rdi
    push  r12
    push  r14

    cmp   dword ptr [bpx_ready], 0
    jne   bpx_apply_dynamic

    ; ---- once: clone, relink, reserve ----
    mov   rbx, %bpx_rows%
    xor   r12d, r12d
bpx_apply_static:
    cmp   r12d, %bpx_rowcount%
    jge   bpx_apply_armed
    call  %bpx_clone%
    test  eax, eax
    jz    bpx_apply_out                    ; nothing is armed: the Apply tries again
    call  %bpx_relink%
    call  %bpx_reserve%
    test  eax, eax
    jz    bpx_apply_out
    add   rbx, %bpx_rowstride%
    inc   r12d
    jmp   bpx_apply_static
bpx_apply_armed:
    mov   dword ptr [bpx_ready], 1
    ; once, after sections 14 and 07 have been cloned to full size: spread the
    ; Actions and Gambits marked -1/255 across the real pages.
    call  %bpx_gambit_sort_action%
    call  %bpx_gambit_sort_condition%

    ; ---- every time: bring the vanilla range over and repoint ----
bpx_apply_dynamic:
    mov   rbx, %bpx_rows%
    xor   r12d, r12d
bpx_apply_row:
    cmp   r12d, %bpx_rowcount%
    jge   bpx_apply_bazaar
    call  %bpx_adopt%
    add   rbx, %bpx_rowstride%
    inc   r12d
    jmp   bpx_apply_row

bpx_apply_bazaar:
    ; The bind clears the vanilla 128 bytes in the old place, which nobody reads
    ; any more. Our buffer is ours to clear: the surplus leaves clean here and
    ; the load puts it back straight after, so a new game does not inherit the
    ; previous one's bazaar.
    mov   rax, %bpx_battleinfo%
    mov   r14, [rax]
    test  r14, r14
    jz    bpx_apply_out
    mov   rdi, %bpx_bazaarbuf%
    xor   eax, eax
    mov   ecx, %bpx_bazwords%
    call  %bpx_fill16%
    mov   rdi, %bpx_bazaarbuf%
    lea   rsi, [r14+%bpx_bazfield%]
    mov   ecx, %bpx_bazvanilla%
    call  %bpx_copy%

bpx_apply_out:
    pop   r14
    pop   r12
    pop   rdi
    pop   rsi
    pop   rbx
    ret

  .align 0x10

; --- the two bind points, both AFTER the call to inv_bindTablePointers ---
;
; bind_a replaces a CALL and reissues it; bind_b replaces the tail JMP of
; FUN_00238A80 and keeps it as the last thing it does.
bpx_bind_a:
    call  0x00237DF0
    call  bpx_apply
    jmp   0x00233C44

  .align 0x10

bpx_bind_b:
    call  bpx_apply
    jmp   0x00237DF0

  .align 0x10

; Zero until the static pass has cloned and reserved every row. MenuLists refuses
; to repoint anything while this is zero, because the buffers do not exist yet.
bpx_ready:
  .dq 0x00
]]
}
