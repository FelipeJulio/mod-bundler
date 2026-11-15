-- Made By FehDead
-- Section
-- bpack   : all ten, clones the section and repoints its slot
-- slot    : 4, 9, 12, 18, 20, 22, 23, 24, 25, 32
-- layer   : 0 (battlepack)
-- patches : 0, reached only by call from Apply
return {
    symbols = {"bpx_clone", "bpx_relink"},

    assembly = [[
; =============================================================================
; SECTION CLONE - RBX = row.
;
; ST2E header: magic +0x00, count +0x04, stride +0x08 (u16), data +0x0C, size
; 0x20. At runtime `data` is an ABSOLUTE 32-bit pointer, not the file-relative
; offset stored on disk, which is why the pool has to come from allocExe.
;
; The header is copied WHOLE. Sections 13 and 57 keep a second pointer at +0x18
; (the attribute block / the bazaar's secondary block) that still points into the
; battlepack's original arena, and that is exactly what is wanted: that block
; does not change size and was not moved.
; =============================================================================
bpx_clone:
    push  rsi
    push  rdi
    push  r12
    push  r13
    push  r14
    push  r15

    mov   eax, [rbx+0x04]                  ; slot
    mov   r15, %bpx_slots%
    lea   r15, [r15+rax*8]
    mov   r12, [r15]                       ; the original header
    test  r12, r12
    jz    bpx_clone_fail
    mov   eax, [r12]
    cmp   eax, %bpx_magic%
    jne   bpx_clone_fail                   ; section without the st2e magic

    mov   r13d, [r12+0x04]                 ; the file's count
    mov   [rbx+0x34], r13d                 ; what relink walks

    ; The end of the ammunition scan is the largest id whose CATEGORY is
    ; ammunition, not the end of the section: ammunitionBase + fileCount treated
    ; all 4096 equipment entries as ammunition, and that loop runs twice per
    ; candidate inside Optimize, which already scans the whole category.
    ;
    ; The scan covers the entries FROM THE FILE, which is now everything the
    ; section declares, so it covers the section entirely.
    cmp   dword ptr [rbx+0x10], 0
    je    bpx_clone_noammo
    push  rax
    push  rcx
    push  rdx
    push  r8
    push  r9
    push  r11
    mov   r8d, [r12+0x0C]                  ; the file's data
    movzx r9d, word ptr [r12+0x08]         ; stride
    xor   ecx, ecx
    mov   edx, -1                          ; last ammunition index seen
bpx_clone_ammo:
    cmp   ecx, r13d
    jge   bpx_clone_ammo_done
    mov   eax, ecx
    imul  eax, r9d
    add   eax, r8d
    movzx eax, byte ptr [rax+%bpx_catoff%]
    sub   eax, %bpx_ammocat%
    cmp   eax, %bpx_ammocatn%
    jae   bpx_clone_ammo_next
    mov   edx, ecx
bpx_clone_ammo_next:
    inc   ecx
    jmp   bpx_clone_ammo
bpx_clone_ammo_done:
    cmp   edx, 0
    jl    bpx_clone_ammo_out               ; no ammunition: the vanilla value stands
    add   edx, [rbx+0x10]                  ; + the category base
    inc   edx                              ; EXCLUSIVE end, like the original CMP
    ; The two scalars live in Ammunition, which is a separate assembly unit, so
    ; the address arrives as an immediate instead of rip-relative. One extra
    ; instruction, once per boot.
    mov   r11, %bpx_ammoend%
    mov   [r11], edx
    sub   edx, %bpx_ammofirst%
    dec   edx                              ; the window compares with <=
    mov   r11, %bpx_ammospan%
    mov   [r11], edx
bpx_clone_ammo_out:
    pop   r11
    pop   r9
    pop   r8
    pop   rdx
    pop   rcx
    pop   rax
bpx_clone_noammo:
    movzx r14d, word ptr [r12+0x08]        ; stride: u16, and the next u16 is NOT part of it

    mov   eax, [rbx+0x0C]
    cmp   eax, r13d
    jbe   bpx_clone_ok                     ; the file is already large enough

    add   eax, [rbx+0x18]                  ; target entries + wildcard slack
    imul  eax, r14d
    add   eax, 0x20
    mov   ecx, eax
    call  %bpx_alloc%
    test  rax, rax
    jz    bpx_clone_fail
    mov   rdi, rax

    mov   rsi, r12
    mov   ecx, 0x20
    call  %bpx_copy%
    lea   rax, [rdi+0x20]
    mov   [rdi+0x0C], eax                  ; data: an absolute 32-bit pointer

    mov   esi, [r12+0x0C]                  ; the file's entries
    mov   ecx, r14d
    imul  ecx, r13d
    push  rdi
    add   rdi, 0x20
    call  %bpx_copy%
    pop   rdi

    ; THE CLONE INVENTS NO CONTENT. The section declares what the FILE brought,
    ; not the ceiling: the allocation is generous to cover equipment's wildcard
    ; slack, but the entryCount stays honest.
    ;
    ; An earlier version declared the target count and padded the tail with
    ; copies of entry 0, so that every id would be valid even with a vanilla
    ; pack. On screen the effect is the opposite of what the mod exists for:
    ; Items with 278 real entries answered 3968 and the list filled with Potion,
    ; magicks with Cure, technicks with First Aid, equipment with Unarmed. And
    ; the copies never pass through relink, so the shell-to-Action link keeps the
    ; old byte read as a u16 (0x2C00) and the description comes out blank.
    mov   [rdi+0x04], r13d                 ; count = what the file brought

    mov   [r15], rdi
bpx_clone_ok:
    mov   eax, 1
    jmp   bpx_clone_out
bpx_clone_fail:
    xor   eax, eax
bpx_clone_out:
    pop   r15
    pop   r14
    pop   r13
    pop   r12
    pop   rdi
    pop   rsi
    ret

  .align 0x10

; =============================================================================
; SHELL -> ACTION LINK - RBX = row. Runs on the ALREADY CLONED section.
;
; Only the entries that came from the FILE are rewritten: above that is clone
; padding, and there is no corresponding Action to point at.
;
; The order inside the loop is mandatory: the icon leaves +0x03 BEFORE the u16
; is written over +0x02..+0x03. In items there is no overlap -- the old value
; lives at +0x07 -- but the loop is the same one.
; =============================================================================
bpx_relink:
    cmp   dword ptr [rbx+0xB8], -1
    je    bpx_relink_ret
    push  rsi
    push  rdi
    push  r12
    push  r13
    push  r14

    mov   eax, [rbx+0x04]
    mov   r12, %bpx_slots%
    mov   r12, [r12+rax*8]
    mov   esi, [r12+0x0C]                  ; the clone's data
    movzx r13d, word ptr [r12+0x08]        ; stride
    mov   r14d, [rbx+0x34]                 ; the file's entries
    xor   edi, edi
bpx_relink_entry:
    cmp   edi, r14d
    jge   bpx_relink_out
    mov   ecx, edi
    imul  ecx, r13d
    mov   rax, rsi
    add   rax, rcx                         ; the entry
    ; iconFrom zero means "this row does not move an icon". There is no separate
    ; boolean for it.
    cmp   dword ptr [rbx+0xC0], 0
    je    bpx_relink_noicon
    mov   ecx, [rbx+0xC0]
    movzx edx, byte ptr [rax+rcx]
    mov   ecx, [rbx+0xC4]
    mov   byte ptr [rax+rcx], dl
bpx_relink_noicon:
    ; Below the vanilla count the file's link still holds: those are the original
    ; entries and their index already fitted in a byte.
    mov   ecx, [rbx+0xB8]
    movzx edx, byte ptr [rax+rcx]
    cmp   edi, [rbx+0xCC]
    jl    bpx_relink_write
    mov   edx, edi
    sub   edx, [rbx+0xCC]
    add   edx, [rbx+0xC8]
bpx_relink_write:
    mov   ecx, [rbx+0xBC]
    mov   word ptr [rax+rcx], dx
    inc   edi
    jmp   bpx_relink_entry
bpx_relink_out:
    pop   r14
    pop   r13
    pop   r12
    pop   rdi
    pop   rsi
bpx_relink_ret:
    ret
]]
}
