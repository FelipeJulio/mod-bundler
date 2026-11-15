-- Made By FehDead
-- MenuLists
-- bpack   : all
-- slot    : all
-- layer   : 2 (menu lists)
-- patches : 1
--
-- FIX. bpx_adopt repoints the twelve menu-list descriptors at our buffers, and
-- the game undoes it. FUN_00253240 rewrites each descriptor's handle and
-- capacity from hardcoded vanilla immediates (0x40, 200, 0x8C, 0x30, 0x20,
-- 0x28, 0x100, 0, 0x18, 0x51, 0x200, 0x200), zeroes the count and refills the
-- vanilla-sized array with 0xFFFF.
--
-- Seven paths reach it and only two are binds:
--
--   FUN_00237DF0 -> FUN_0023AF50 -> FUN_002370C0 -> FUN_003047F0
--                                                -> FUN_00253480 -> x12
--   FUN_00253A80 -> x12                     (new game, from FUN_002EF650)
--   FUN_0035C560 -> FUN_00253480 -> x12     (from FUN_00253970)
--
-- FUN_00237DF0 alone has five call sites, and only two of them are ours. On the
-- new-game path FUN_00238A80 runs bpx_apply and then tails into FUN_00237DF0,
-- so the repoint was undone immediately and layer 2 stayed vanilla for the whole
-- session: everything past 64 items, 200 weapons or 512 loot was dropped in
-- silence by FUN_00252E60.
--
-- Guarding every caller would be six patches and would still miss the next one.
-- The guard belongs in the one function that writes the field.
return {
    patches = {
        -- 0x0025342B is where every case of the switch converges, immediately
        -- before the epilogue, with RBX still holding the descriptor and EBP
        -- still holding the caller's `clear` argument. Exactly five bytes, so
        -- the jmp needs no padding.
        {
            address = 0x0025342B,
            originalBytes = {0x48, 0x8B, 0x5C, 0x24, 0x40},
            code = [[
                jmp %bpx_relist%
            ]]
        }
    },

    symbols = {"bpx_relist"},

    assembly = [[
; =============================================================================
; RE-ARM LAYER 2 - RBX = the list descriptor the game has just reset,
; EBP = its `clear` argument.
;
; Finding the row by comparing the DESCRIPTOR ADDRESS costs one walk of at most
; thirteen entries and needs no second table. Deriving the kind from RBX
; arithmetically would work too, but it would put the stride in a third place.
;
; Refilling with the empty slot is not optional when the game cleared: it zeroed
; the count, so a buffer still holding the previous contents would leave
; menulist_add meeting a live id at index 0 with a count of 0. When the caller
; asked for no clear, the handle and capacity still have to be restored, but the
; contents must be left exactly as they were -- which is why EBP is tested rather
; than assumed. Every caller in this build passes 1; the test costs two
; instructions and stops that from being load bearing.
;
; Nothing happens before bpx_ready, because until the static pass has run there
; are no buffers to point at and the vanilla state is the correct one.
; =============================================================================
bpx_relist:
    push  rax
    push  rcx
    push  rdx
    push  rsi
    push  rdi
    push  r8
    push  r9

    mov   rax, %bpx_ready%
    cmp   dword ptr [rax], 0
    je    bpx_relist_done

    mov   r8, %bpx_rows%
    xor   r9d, r9d
bpx_relist_row:
    cmp   r9d, %bpx_rowcount%
    jge   bpx_relist_done
    mov   ecx, [r8+0x20]                   ; listCount
    xor   edx, edx
bpx_relist_list:
    cmp   edx, ecx
    jge   bpx_relist_row_next
    mov   eax, [r8+rdx*4+0x24]             ; list kind
    imul  eax, eax, 8
    mov   rsi, %bpx_lists%
    add   rsi, rax
    cmp   rsi, rbx
    jne   bpx_relist_list_next
    mov   rax, [r8+rdx*8+0x98]             ; our buffer for that list
    test  rax, rax
    jz    bpx_relist_done

    test  ebp, ebp
    jz    bpx_relist_point                 ; the caller did not clear: contents stand
    push  rcx
    push  rdx
    mov   rdi, rax
    mov   eax, %bpx_blank%
    mov   ecx, %bpx_space%
    call  %bpx_fill16%
    pop   rdx
    pop   rcx
    mov   rax, [r8+rdx*8+0x98]

bpx_relist_point:
    mov   [rbx+0x04], eax                  ; handle == pointer: the arena base is 0
    mov   eax, %bpx_space%
    mov   [rbx+0x02], ax                   ; capacity, read as a SIGNED short
    jmp   bpx_relist_done
bpx_relist_list_next:
    inc   edx
    jmp   bpx_relist_list
bpx_relist_row_next:
    add   r8, %bpx_rowstride%
    inc   r9d
    jmp   bpx_relist_row

bpx_relist_done:
    pop   r9
    pop   r8
    pop   rdi
    pop   rsi
    pop   rdx
    pop   rcx
    pop   rax
    mov   rbx, [rsp+0x40]                  ; the instruction that was replaced
    jmp   0x00253430
]]
}
