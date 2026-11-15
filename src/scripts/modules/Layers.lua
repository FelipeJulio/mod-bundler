-- Made By FehDead
-- Layers
-- bpack   : all, reserve and adopt
-- slot    : all
-- layer   : 1 (counters) + 2 (menu lists)
-- patches : 0, reached only by call from Apply
return {
    symbols = {"bpx_reserve", "bpx_adopt"},

    assembly = [[
; =============================================================================
; RESERVE - RBX = row. Once per row, on the Apply's first pass.
;
; The vanilla values must be captured BEFORE widening: after this, +0x10 and
; +0x3C already hold the ceiling and the originals are gone for good. And the
; SOURCE of the copy has to be the vanilla address saved here, never the
; descriptor's current pointer -- after the first pass that pointer is already
; our buffer, the copy becomes a no-op, and the save's inventory never reaches
; the screen.
; =============================================================================
bpx_reserve:
    mov   eax, [rbx+0x00]
    cmp   eax, -1
    je    bpx_reserve_none                 ; support section: it has no counter
    cmp   dword ptr [rbx+0x08], 2
    je    bpx_reserve_none                 ; no ownership: only maxId moves

    push  r13
    push  r14
    push  r15

    imul  eax, eax, 0x58
    mov   r13, %bpx_desc%
    add   r13, rax

    mov   eax, [r13+0x10]
    mov   [rbx+0x38], eax                  ; vanilla words: the sidecar boundary
    mov   eax, [r13+0x3C]
    mov   [rbx+0x3C], eax                  ; vanilla maxId
    mov   rax, [r13+0x08]
    mov   [rbx+0x40], rax                  ; the array's eternal source
    mov   rax, [r13+0x30]
    mov   [rbx+0x50], rax                  ; source of the Items "new item" bitfield
    mov   rax, [r13+0x20]
    mov   [rbx+0xE0], rax                  ; source of the Loot "sold" array

    mov   ecx, %bpx_space2%
    call  %bpx_alloc%
    test  rax, rax
    jz    bpx_reserve_fail
    mov   [rbx+0x48], rax

    ; Both pairs are zero outside Items and Loot: no other category has a "new
    ; item" record, and the descriptor carries zero in both.
    cmp   qword ptr [rbx+0x50], 0
    je    bpx_reserve_aux
    mov   ecx, %bpx_flagbytes%
    call  %bpx_alloc%
    test  rax, rax
    jz    bpx_reserve_fail
    mov   [rbx+0x58], rax

bpx_reserve_aux:
    ; descriptor+0x20 is NOT a bitfield: it is ONE BYTE PER ID, the quantity of
    ; each loot already sold. FUN_002FD8D0(id,3) does *(byte*)(base + (id &
    ; 0xFFF)) and FUN_0030B270 consults it to decide whether a bazaar recipe
    ; unlocks. Only Loot has this array; only Items has the +0x30 bitfield.
    ;
    ; An earlier version allocated space/8 here -- eight times too little -- and
    ; the game wrote 3456 bytes past the buffer, saved from corruption only by
    ; the allocator's slack.
    cmp   qword ptr [rbx+0xE0], 0
    je    bpx_reserve_lists
    mov   ecx, %bpx_space%
    call  %bpx_alloc%
    test  rax, rax
    jz    bpx_reserve_fail
    mov   [rbx+0xE8], rax

bpx_reserve_lists:
    mov   r14d, [rbx+0x20]
    xor   r15d, r15d
bpx_reserve_list:
    cmp   r15d, r14d
    jge   bpx_reserve_vault
    mov   eax, [rbx+r15*4+0x24]            ; list kind
    imul  eax, eax, 8
    mov   rdx, %bpx_lists%
    add   rdx, rax
    movzx eax, word ptr [rdx+0x02]
    mov   [rbx+r15*4+0x68], eax            ; vanilla capacity
    mov   eax, [rdx+0x04]                  ; handle == pointer: the arena base is 0
    mov   [rbx+r15*8+0x78], rax
    mov   ecx, %bpx_space2%
    call  %bpx_alloc%
    test  rax, rax
    jz    bpx_reserve_fail
    mov   [rbx+r15*8+0x98], rax
    inc   r15d
    jmp   bpx_reserve_list

bpx_reserve_vault:
    ; The save's confiscation area is 0x83C bytes for both categories together.
    ; It does not fit, so the deposit is ours and travels whole in the sidecar.
    cmp   dword ptr [rbx+0x14], 0
    je    bpx_reserve_done
    mov   ecx, %bpx_space2%
    call  %bpx_alloc%
    test  rax, rax
    jz    bpx_reserve_fail
    mov   [rbx+0x60], rax
bpx_reserve_done:
    mov   eax, 1
bpx_reserve_pop:
    pop   r15
    pop   r14
    pop   r13
    ret
bpx_reserve_fail:
    xor   eax, eax
    jmp   bpx_reserve_pop
bpx_reserve_none:
    mov   eax, 1
    ret

  .align 0x10

; =============================================================================
; ADOPT - RBX = row. Every pass of the Apply.
;
; Brings the vanilla range out of the save into our buffer and repoints the
; descriptor. It runs again on every load because a load fills the blob WITHOUT
; rebinding: FUN_00233C10 only binds at boot and FUN_00238A80 only on new game.
; =============================================================================
bpx_adopt:
    mov   eax, [rbx+0x00]
    cmp   eax, -1
    je    bpx_adopt_ret
    cmp   dword ptr [rbx+0x08], 2
    jne   bpx_adopt_full
    imul  eax, eax, 0x58
    mov   rdx, %bpx_desc%
    mov   ecx, %bpx_space%
    mov   [rdx+rax+0x3C], ecx
bpx_adopt_ret:
    ret

bpx_adopt_full:
    push  rsi
    push  rdi
    push  r13
    push  r14
    push  r15

    imul  eax, eax, 0x58
    mov   r13, %bpx_desc%
    add   r13, rax

    ; --- the array of counters ---
    mov   rdi, [rbx+0x48]
    xor   eax, eax
    mov   ecx, %bpx_space%
    call  %bpx_fill16%
    mov   rdi, [rbx+0x48]
    mov   rsi, [rbx+0x40]
    mov   ecx, [rbx+0x38]
    add   ecx, ecx
    call  %bpx_copy%
    mov   rax, [rbx+0x48]
    mov   [r13+0x08], rax

    ; `words` is NOT the ceiling in every category: in a bitfield it is one bit
    ; per id, so it is ceiling / 16 words. Declaring 4096 here would make the
    ; clear-all (FUN_003047F0) and the confiscation loops treat the bitfield as
    ; 65536 ids.
    mov   eax, %bpx_space%
    cmp   dword ptr [rbx+0x08], 1
    jne   bpx_adopt_words
    shr   eax, 4
bpx_adopt_words:
    mov   [r13+0x10], eax
    mov   eax, %bpx_space%
    mov   [r13+0x3C], eax

    ; --- the "new item" bitfield, in both of its possible homes ---
    ; The game writes maxId / 8 bytes into it: raising maxId without growing the
    ; buffer makes it paint over whatever follows in the save blob.
    cmp   qword ptr [rbx+0x50], 0
    je    bpx_adopt_aux
    mov   rdi, [rbx+0x58]
    mov   rsi, [rbx+0x50]
    call  bpx_adopt_bits
    mov   rax, [rbx+0x58]
    mov   [r13+0x30], rax

bpx_adopt_aux:
    cmp   qword ptr [rbx+0xE0], 0
    je    bpx_adopt_lists
    mov   rdi, [rbx+0xE8]
    mov   rsi, [rbx+0xE0]
    call  bpx_adopt_sold
    mov   rax, [rbx+0xE8]
    mov   [r13+0x20], rax

bpx_adopt_lists:
    mov   r14d, [rbx+0x20]
    xor   r15d, r15d
bpx_adopt_list:
    cmp   r15d, r14d
    jge   bpx_adopt_out
    ; born full of empty slots, then given whatever the save already held
    mov   rdi, [rbx+r15*8+0x98]
    mov   eax, %bpx_blank%
    mov   ecx, %bpx_space%
    call  %bpx_fill16%
    mov   rdi, [rbx+r15*8+0x98]
    mov   rsi, [rbx+r15*8+0x78]
    mov   ecx, [rbx+r15*4+0x68]
    add   ecx, ecx
    call  %bpx_copy%
    mov   eax, [rbx+r15*4+0x24]
    imul  eax, eax, 8
    mov   rdx, %bpx_lists%
    add   rdx, rax
    mov   rax, [rbx+r15*8+0x98]
    mov   [rdx+0x04], eax
    mov   eax, %bpx_space%
    mov   [rdx+0x02], ax
    inc   r15d
    jmp   bpx_adopt_list
bpx_adopt_out:
    pop   r15
    pop   r14
    pop   r13
    pop   rdi
    pop   rsi
    ret

  .align 0x10

; RDI = our buffer, RSI = the source in the save, RBX = row. Clears the whole
; buffer and brings vanillaMax bits across, rounding up.
bpx_adopt_bits:
    push  rdi
    xor   eax, eax
    mov   ecx, %bpx_flagbytes%
    shr   ecx, 1
    call  %bpx_fill16%
    pop   rdi
    mov   ecx, [rbx+0x3C]
    add   ecx, 7
    shr   ecx, 3
    call  %bpx_copy%
    ret

  .align 0x10

; RDI = our buffer, RSI = the source in the save, RBX = row. ONE BYTE PER ID:
; the buffer holds `space` bytes and the vanilla range is vanillaMax bytes, with
; no division by 8. Dividing was what erased the sold count of loots 64..511 and
; killed the bazaar.
bpx_adopt_sold:
    push  rdi
    xor   eax, eax
    mov   ecx, %bpx_space%
    shr   ecx, 1
    call  %bpx_fill16%
    pop   rdi
    mov   ecx, [rbx+0x3C]
    call  %bpx_copy%
    ret
]]
}
