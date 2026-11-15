-- Made By FehDead
-- Reconcile
-- bpack   : all
-- slot    : all
-- layer   : 1 -> 2, self-heals the count and rebuilds the list
-- patches : 0, reached only by call from Sidecar
return {
    symbols = {"bpx_migrate"},

    assembly = [[
; =============================================================================
; MIGRATION - RBX = row.
;
; A menu list is PERSISTENT STATE, not a cache: nothing rebuilds it from the
; counters, and an item dropped because the list was full stays invisible for
; good.
;
; Two things happen here:
;
;   self-heal  the list's COUNT lives in Menu Info, which the game saves; the
;              CONTENT lives in our buffer, which nobody saves. A save made with
;              the mod loads an inflated count with nothing backing it, and then
;              menulist_add meets 0xFFFF before the end and silently drops every
;              addition. A count above the vanilla capacity is a count the save
;              never had a way to fill, so zeroing and rebuilding is the repair.
;
;   migrate    everything the counter has and the list does not comes in through
;              the bridge. The presence bitmap is built before the loop so this
;              does not become O(n^2).
;
; Both halves are idempotent, which is what lets onSaveLoad and the sidecar's
; load handler both call into here without coordinating.
; =============================================================================
bpx_migrate:
    mov   eax, [rbx+0x00]
    cmp   eax, -1
    je    bpx_mig_ret
    cmp   dword ptr [rbx+0x08], 2
    je    bpx_mig_ret
    cmp   dword ptr [rbx+0x20], 0
    je    bpx_mig_ret                      ; no menu list, nothing to migrate

    push  rsi
    push  rdi
    push  r12
    push  r13
    push  r14
    push  r15

    mov   r14d, [rbx+0x20]
    xor   r12d, r12d
bpx_mig_heal:
    cmp   r12d, r14d
    jge   bpx_mig_clear
    mov   r13d, [rbx+r12*4+0x24]
    call  %bpx_listcount%
    cmp   eax, [rbx+r12*4+0x68]
    jbe   bpx_mig_heal_next
    mov   rdi, [rbx+r12*8+0x98]
    mov   eax, %bpx_blank%
    mov   ecx, %bpx_space%
    call  %bpx_fill16%
    xor   eax, eax
    call  %bpx_setlistcount%
bpx_mig_heal_next:
    inc   r12d
    jmp   bpx_mig_heal

bpx_mig_clear:
    mov   rdi, %bpx_present%
    xor   eax, eax
    mov   ecx, %bpx_presentwords%
    call  %bpx_fill16%

    xor   r12d, r12d
bpx_mig_scan:
    cmp   r12d, r14d
    jge   bpx_mig_add
    mov   r13d, [rbx+r12*4+0x24]
    call  %bpx_listcount%
    mov   r15d, eax
    mov   rsi, [rbx+r12*8+0x98]
    xor   edi, edi
bpx_mig_slot:
    cmp   edi, r15d
    jge   bpx_mig_scan_next
    movzx eax, word ptr [rsi+rdi*2]
    mov   edx, eax
    shr   edx, 12
    cmp   edx, [rbx+0x00]
    jne   bpx_mig_slot_next                ; another category does not count
    and   eax, 0x0FFF
    mov   rcx, rax
    mov   rax, %bpx_present%
    bts   qword ptr [rax], rcx
bpx_mig_slot_next:
    inc   edi
    jmp   bpx_mig_slot
bpx_mig_scan_next:
    inc   r12d
    jmp   bpx_mig_scan

bpx_mig_add:
    mov   rsi, [rbx+0x48]
    mov   r15, %bpx_present%
    xor   r12d, r12d
bpx_mig_id:
    cmp   r12d, %bpx_space%
    jge   bpx_mig_out
    cmp   dword ptr [rbx+0x08], 1
    je    bpx_mig_bit
    ; the low 10 bits hold the quantity; the top 6 hold how many are equipped
    movzx eax, word ptr [rsi+r12*2]
    and   eax, 0x3FF
    jmp   bpx_mig_test
bpx_mig_bit:
    ; inv_modifyBit indexes word (id & 0xFFF) >> 4, bit id & 0xF
    mov   ecx, r12d
    shr   ecx, 4
    movzx eax, word ptr [rsi+rcx*2]
    mov   ecx, r12d
    and   ecx, 0x0F
    shr   eax, cl
    and   eax, 1
bpx_mig_test:
    test  eax, eax
    jz    bpx_mig_next
    mov   rcx, r12
    bt    qword ptr [r15], rcx
    jc    bpx_mig_next
    mov   ecx, [rbx+0x00]
    shl   ecx, 12
    or    ecx, r12d
    call  %bpx_syncmenu%
bpx_mig_next:
    inc   r12d
    jmp   bpx_mig_id
bpx_mig_out:
    pop   r15
    pop   r14
    pop   r13
    pop   r12
    pop   rdi
    pop   rsi
bpx_mig_ret:
    ret
]]
}
