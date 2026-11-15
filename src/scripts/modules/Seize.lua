-- Made By FehDead
-- Seize
-- bpack   : section_018 (items) + section_013 (equipment)
-- slot    : 25, 24
-- layer   : 1
-- patches : 4
return {
    patches = {
        -- Nalbina's confiscation. Entry points, not byte patches: the
        -- confiscation stores the inventory in a fixed 0x83C byte area with
        -- immediate offsets, and reads the array straight out of the save blob
        -- instead of the descriptor. None of that survives the expansion.
        {
            address = 0x0030FBE0,
            originalBytes = {0x48, 0x89, 0x5C, 0x24, 0x10},
            code = [[
                jmp %bpx_seize_enter%
            ]]
        }, {
            address = 0x0030FCF6,
            originalBytes = {0x48, 0x8B, 0x5C, 0x24, 0x48},
            code = [[
                jmp %bpx_seize_leave%
            ]]
        }, {
            address = 0x0030FAA0,
            originalBytes = {0x40, 0x53, 0x48, 0x83, 0xEC, 0x30},
            code = [[
                jmp %bpx_give_enter%
                nop 0x01
            ]]
        }, {
            address = 0x0030FB5C,
            originalBytes = {0x48, 0x8B, 0x7C, 0x24, 0x50},
            code = [[
                jmp %bpx_give_leave%
            ]]
        }
    },

    symbols = {"bpx_seize_enter", "bpx_seize_leave", "bpx_give_enter", "bpx_give_leave"},

    assembly = [[
; =============================================================================
; NALBINA'S CONFISCATION
;
; With zero words the if (0 < DAT_01eebcd0) never enters and both inventory loops
; of the confiscation disappear whole -- they read the save blob directly, by
; immediate, and the destination area cannot hold an expanded inventory.
; Unequipping, the backup at ch+0x5A, re-equipping and the final memset all keep
; running normally.
;
; On the giving-back side the loops are bounded by +0x3C instead.
;
; Both "after the loops" points sit BEFORE the re-equip loop, preserving the
; original order: the inventory comes back first, the gear is equipped after.
; =============================================================================

; Zeroes the field that bounds each loop. R10D = the field's offset in the
; descriptor.
bpx_seize_gate:
    push  rax
    push  rbx
    push  rcx
    push  rdx
    mov   rbx, %bpx_rows%
    xor   ecx, ecx
bpx_seize_gate_row:
    cmp   ecx, %bpx_rowcount%
    jge   bpx_seize_gate_out
    cmp   dword ptr [rbx+0x14], 0
    je    bpx_seize_gate_next
    mov   eax, [rbx+0x00]
    imul  eax, eax, 0x58
    add   eax, r10d
    mov   rdx, %bpx_desc%
    mov   dword ptr [rdx+rax], 0
bpx_seize_gate_next:
    add   rbx, %bpx_rowstride%
    inc   ecx
    jmp   bpx_seize_gate_row
bpx_seize_gate_out:
    pop   rdx
    pop   rcx
    pop   rbx
    pop   rax
    ret

  .align 0x10

bpx_seize_enter:
    push  r10
    mov   r10d, 0x10                       ; consts.descriptor.wordCount
    call  bpx_seize_gate
    pop   r10
    mov   [rsp+0x10], rbx
    jmp   0x0030FBE5

  .align 0x10

; Stores the inventory in the deposit and zeroes the original through the
; official path, so the menu list follows. Then it gives the limit back.
;
; The loop index lives in R14 and NOT in a volatile: inv_modifyContent destroys
; RAX, RCX, RDX and R8-R11 by calling convention.
bpx_seize_leave:
    push  rax
    push  rbx
    push  rcx
    push  rdx
    push  r8
    push  r9
    push  r10
    push  r11
    push  r12
    push  r13
    push  r14
    mov   r12, %bpx_rows%
    xor   r13d, r13d
bpx_seize_leave_row:
    cmp   r13d, %bpx_rowcount%
    jge   bpx_seize_leave_out
    cmp   dword ptr [r12+0x14], 0
    je    bpx_seize_leave_next
    push  rsi
    push  rdi
    mov   rdi, [r12+0x60]
    mov   rsi, [r12+0x48]
    mov   ecx, %bpx_space2%
    call  %bpx_copy%
    pop   rdi
    pop   rsi
    xor   r14d, r14d
bpx_seize_leave_id:
    cmp   r14d, %bpx_space%
    jge   bpx_seize_leave_restore
    mov   rax, [r12+0x48]
    movzx eax, word ptr [rax+r14*2]
    and   eax, 0x3FF
    test  eax, eax
    jz    bpx_seize_leave_id_next
    mov   ecx, [r12+0x00]
    shl   ecx, 12
    or    ecx, r14d
    xor   edx, edx
    call  %bpx_modify%
bpx_seize_leave_id_next:
    inc   r14d
    jmp   bpx_seize_leave_id
bpx_seize_leave_restore:
    mov   eax, [r12+0x00]
    imul  eax, eax, 0x58
    mov   rdx, %bpx_desc%
    mov   ecx, %bpx_space%
    mov   [rdx+rax+0x10], ecx
bpx_seize_leave_next:
    add   r12, %bpx_rowstride%
    inc   r13d
    jmp   bpx_seize_leave_row
bpx_seize_leave_out:
    pop   r14
    pop   r13
    pop   r12
    pop   r11
    pop   r10
    pop   r9
    pop   r8
    pop   rdx
    pop   rcx
    pop   rbx
    pop   rax
    mov   rbx, [rsp+0x48]
    jmp   0x0030FCFB

  .align 0x10

bpx_give_enter:
    push  r10
    mov   r10d, 0x3C                       ; consts.descriptor.maxIdCount
    call  bpx_seize_gate
    pop   r10
    push  rbx
    sub   rsp, 0x30
    jmp   0x0030FAA6

  .align 0x10

; The deposit keeps the whole u16, equipped bits included, but the give-back
; passes only the quantity: the re-equip loop that follows this site restores the
; equipped count through the game's own path.
bpx_give_leave:
    push  rax
    push  rbx
    push  rcx
    push  rdx
    push  r8
    push  r9
    push  r10
    push  r11
    push  r12
    push  r13
    push  r14
    mov   r12, %bpx_rows%
    xor   r13d, r13d
bpx_give_leave_row:
    cmp   r13d, %bpx_rowcount%
    jge   bpx_give_leave_out
    cmp   dword ptr [r12+0x14], 0
    je    bpx_give_leave_next
    ; restoring the limit BEFORE the loop lets the give-back go through the
    ; official path, with the menu list following
    mov   eax, [r12+0x00]
    imul  eax, eax, 0x58
    mov   rdx, %bpx_desc%
    mov   ecx, %bpx_space%
    mov   [rdx+rax+0x3C], ecx
    xor   r14d, r14d
bpx_give_leave_id:
    cmp   r14d, %bpx_space%
    jge   bpx_give_leave_wipe
    mov   rax, [r12+0x60]
    movzx eax, word ptr [rax+r14*2]
    and   eax, 0x3FF
    test  eax, eax
    jz    bpx_give_leave_id_next
    mov   edx, eax
    mov   ecx, [r12+0x00]
    shl   ecx, 12
    or    ecx, r14d
    call  %bpx_modify%
bpx_give_leave_id_next:
    inc   r14d
    jmp   bpx_give_leave_id
bpx_give_leave_wipe:
    push  rsi
    push  rdi
    mov   rdi, [r12+0x60]
    xor   eax, eax
    mov   ecx, %bpx_space%
    call  %bpx_fill16%
    pop   rdi
    pop   rsi
bpx_give_leave_next:
    add   r12, %bpx_rowstride%
    inc   r13d
    jmp   bpx_give_leave_row
bpx_give_leave_out:
    pop   r14
    pop   r13
    pop   r12
    pop   r11
    pop   r10
    pop   r9
    pop   r8
    pop   rdx
    pop   rcx
    pop   rbx
    pop   rax
    mov   rdi, [rsp+0x50]
    jmp   0x0030FB61
]]
}
