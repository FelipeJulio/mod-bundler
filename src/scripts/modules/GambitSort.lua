-- Made By FehDead
-- GambitSort
-- bpack   : section_007 (conditions) + section_014 (actions)
-- slot    : 20, 32
-- layer   : 0, page and order inside the cloned data
-- patches : 0, reached only by call from Apply
return {
    symbols = {"bpx_gambit_sort_action", "bpx_gambit_sort_condition"},

    assembly = [[
; =============================================================================
; GAMBIT SORTER, THE ACTION SIDE.
;
; Rebuilds DAT_0208D308 from scratch in an array of our own, spreading the
; Actions marked -1/-1 across the real pages of their category (round robin,
; continuing from what vanilla already occupied on each page, never overwriting
; anything real). Then it redirects the pointer and overwrites DAT_0208D301 with
; the new per-page ceiling. Runs ONCE, called from bpx_apply_armed, after
; section 14 has been cloned to full size.
;
; Pages 1..5 are magicks, 6..8 items, 9..10 technicks. Two of them do not close
; on 17: page 5 ends at 13 and page 10 at 7, so the round robin continues from
; there instead. Counts measured across all 543 vanilla Actions.
;
; The array the game builds itself is left allocated. It is 374 bytes, nothing
; frees it in vanilla either, and there is no free path that could receive our
; pool pointer by mistake.
; =============================================================================
bpx_gambit_sort_action:
    push  rbx
    push  rcx
    push  rdx
    push  rsi
    push  rdi
    push  r12
    push  r13
    push  r14
    push  r15

    mov   rax, %bpx_slots%
    mov   rbx, [rax+%bpx_gambit_actionslotoff%]
    test  rbx, rbx
    jz    bpx_gsort_a_out
    mov   r12d, [rbx+0x04]                  ; total count (vanilla + marked)
    mov   r13d, [rbx+0x0C]                  ; data: an ABSOLUTE 32-bit pointer
    mov   r14d, r12d
    sub   r14d, %bpx_gambit_actionvanilla%
    jle   bpx_gsort_a_out                   ; nothing marked, nothing to do

    ; The category bases come from the generator's footer and are copied by hand.
    ; A stale value would classify magicks as items: right name on screen, another
    ; ability's behaviour. If they do not fit the section actually loaded, refuse
    ; and leave the game's own 11 x 17 array alone. A small gambit page is a
    ; visible failure; a mislabelled one is not.
    mov   eax, %bpx_gambit_actiontechnicksbase%
    cmp   eax, r12d
    jg    bpx_gsort_a_out

    mov   ecx, %bpx_gambit_actionarraybytes%
    call  %bpx_alloc%
    test  rax, rax
    jz    bpx_gsort_a_out
    mov   r15, rax                          ; the new array

    mov   rdi, r15
    mov   ecx, %bpx_gambit_actionarraywords%
    mov   eax, 0xFFFF
    call  %bpx_fill16%

    ; --- copy the VANILLA Actions that already had a real page ---
    xor   ecx, ecx
bpx_gsort_a_vanilla_loop:
    cmp   ecx, %bpx_gambit_actionvanilla%
    jge   bpx_gsort_a_vanilla_done
    mov   eax, ecx
    imul  eax, eax, %bpx_gambit_actionstride%
    add   rax, r13
    ; movzx plus a range test covers everything at once: -1 becomes 0xFF (255)
    ; and falls outside, and so does any invalid page. It avoids movsx byte,
    ; which has no precedent in this blob.
    movzx edx, byte ptr [rax+%bpx_gambit_actionpagefield%]
    cmp   edx, %bpx_gambit_actionpages%
    jge   bpx_gsort_a_vanilla_next
    movzx esi, byte ptr [rax+%bpx_gambit_actionorderfield%]
    imul  edx, edx, %bpx_gambit_actionperpage%
    add   edx, esi
    mov   word ptr [r15+rdx*2], cx
bpx_gsort_a_vanilla_next:
    inc   ecx
    jmp   bpx_gsort_a_vanilla_loop
bpx_gsort_a_vanilla_done:

    ; ---------------------------------------------------------------------
    ; The three loops below rotate the page in ROUND ROBIN with a counter, with
    ; no div and no lea with a displacement -- neither has precedent in this
    ; blob, and that kind of bet is what brought the assembler down before.
    ;
    ; ECX = the Action index, EDX = the current page, ESI = the row inside the
    ; page. The page only resets once it passes the last one of the category,
    ; and then the row advances by one. That keeps every page DENSE -- a 0xFFFF
    ; hole in the middle would make FUN_0031EB20 end the loop right there (it
    ; stops at the first id FUN_00322C50 refuses) and cut the rest of the page.
    ;
    ; PAGE GUARD, present in all six loops, always in the same shape:
    ;
    ;   EAX = (page + 1) * perPage  = the first slot of the NEXT page
    ;   if the computed index reached that slot, the page is full: do not write.
    ;
    ; Without it the mov word ptr [r15+rbx*2] writes into the start of the next
    ; page, over a vanilla entry. Not an error and not a crash -- the right name
    ; on screen with another ability's behaviour, the same symptom the note above
    ; describes as having happened once already.
    ;
    ; Today the layout closes exactly (magicks fill pages 1..4 at 231/231), so
    ; the guard changes nothing. It exists because the COUNT belongs to the
    ; modder: any pack with one more magick overflows, and actionPerPage has no
    ; slack at all. Dropping the surplus is bad; overwriting is worse.
    ;
    ; EAX is free in the three action loops and, in the condition ones, is loaded
    ; with the content id only AFTER this point.
    ; ---------------------------------------------------------------------

    ; --- ITEMS: pages 6..8, all continuing from slot 17 ---
    mov   ecx, %bpx_gambit_actionvanilla%
    mov   edx, 6
    xor   esi, esi
bpx_gsort_a_items_loop:
    cmp   ecx, %bpx_gambit_actionmagicksbase%
    jge   bpx_gsort_a_items_done
    mov   ebx, edx
    imul  ebx, ebx, %bpx_gambit_actionperpage%
    add   ebx, esi
    add   ebx, %bpx_gambit_vanillafill%
    mov   eax, edx
    inc   eax
    imul  eax, eax, %bpx_gambit_actionperpage%
    cmp   ebx, eax
    jge   bpx_gsort_a_items_skip
    mov   word ptr [r15+rbx*2], cx
bpx_gsort_a_items_skip:
    inc   ecx
    inc   edx
    cmp   edx, 9
    jl    bpx_gsort_a_items_loop
    mov   edx, 6
    inc   esi
    jmp   bpx_gsort_a_items_loop
bpx_gsort_a_items_done:

    ; --- MAGICKS: pages 1..5. Vanilla page 5 holds 13, not 17, so it continues
    ; from slot 13 -- otherwise four holes would be left and the page would die
    ; there.
    mov   ecx, %bpx_gambit_actionmagicksbase%
    mov   edx, 1
    xor   esi, esi
bpx_gsort_a_magicks_loop:
    cmp   ecx, %bpx_gambit_actiontechnicksbase%
    jge   bpx_gsort_a_magicks_done
    mov   ebx, edx
    imul  ebx, ebx, %bpx_gambit_actionperpage%
    add   ebx, esi
    add   ebx, %bpx_gambit_vanillafill%
    cmp   edx, 5
    jne   bpx_gsort_a_magicks_write
    sub   ebx, %bpx_gambit_short5delta%
bpx_gsort_a_magicks_write:
    ; the guard comes AFTER the page 5 adjustment, or it would test the wrong index
    mov   eax, edx
    inc   eax
    imul  eax, eax, %bpx_gambit_actionperpage%
    cmp   ebx, eax
    jge   bpx_gsort_a_magicks_skip
    mov   word ptr [r15+rbx*2], cx
bpx_gsort_a_magicks_skip:
    inc   ecx
    inc   edx
    cmp   edx, 6
    jl    bpx_gsort_a_magicks_loop
    mov   edx, 1
    inc   esi
    jmp   bpx_gsort_a_magicks_loop
bpx_gsort_a_magicks_done:

    ; --- TECHNICKS: pages 9..10. Vanilla page 10 holds 7, so it continues from 7.
    mov   ecx, %bpx_gambit_actiontechnicksbase%
    mov   edx, 9
    xor   esi, esi
bpx_gsort_a_technicks_loop:
    cmp   ecx, r12d
    jge   bpx_gsort_a_technicks_done
    mov   ebx, edx
    imul  ebx, ebx, %bpx_gambit_actionperpage%
    add   ebx, esi
    add   ebx, %bpx_gambit_vanillafill%
    cmp   edx, 10
    jne   bpx_gsort_a_technicks_write
    sub   ebx, %bpx_gambit_short10delta%
bpx_gsort_a_technicks_write:
    mov   eax, edx
    inc   eax
    imul  eax, eax, %bpx_gambit_actionperpage%
    cmp   ebx, eax
    jge   bpx_gsort_a_technicks_skip
    mov   word ptr [r15+rbx*2], cx
bpx_gsort_a_technicks_skip:
    inc   ecx
    inc   edx
    cmp   edx, 11
    jl    bpx_gsort_a_technicks_loop
    mov   edx, 9
    inc   esi
    jmp   bpx_gsort_a_technicks_loop
bpx_gsort_a_technicks_done:

    mov   ecx, %bpx_gambit_actionperpage%
    mov   rax, %bpx_addr_actionarray%
    mov   [rax], r15
    mov   rax, %bpx_addr_actionperpage%
    mov   byte ptr [rax], cl

bpx_gsort_a_out:
    pop   r15
    pop   r14
    pop   r13
    pop   r12
    pop   rdi
    pop   rsi
    pop   rdx
    pop   rcx
    pop   rbx
    ret

  .align 0x10

; =============================================================================
; GAMBIT SORTER, THE CONDITION SIDE. A mirror of the action one; the 15 pages
; (8 Foe / 4 Ally / 3 Self) are uniform and vanilla closes exactly on a multiple
; of 17 in all three (136/68/51), so there is no special page here.
; =============================================================================
bpx_gambit_sort_condition:
    push  rbx
    push  rcx
    push  rdx
    push  rsi
    push  rdi
    push  r12
    push  r13
    push  r14
    push  r15

    mov   rax, %bpx_slots%
    mov   rbx, [rax+%bpx_gambit_conditionslotoff%]
    test  rbx, rbx
    jz    bpx_gsort_c_out
    mov   r12d, [rbx+0x04]
    mov   r13d, [rbx+0x0C]                  ; an ABSOLUTE 32-bit pointer
    mov   r14d, r12d
    sub   r14d, %bpx_gambit_conditionvanilla%
    jle   bpx_gsort_c_out

    ; same refusal as the action side
    mov   eax, %bpx_gambit_conditionselfbase%
    cmp   eax, r12d
    jg    bpx_gsort_c_out

    mov   ecx, %bpx_gambit_conditionarraybytes%
    call  %bpx_alloc%
    test  rax, rax
    jz    bpx_gsort_c_out
    mov   r15, rax

    mov   rdi, r15
    mov   ecx, %bpx_gambit_conditionarraywords%
    mov   eax, 0xFFFF
    call  %bpx_fill16%

    ; --- copy the VANILLA Gambits that already had a real page (255 is the sentinel) ---
    xor   ecx, ecx
bpx_gsort_c_vanilla_loop:
    cmp   ecx, %bpx_gambit_conditionvanilla%
    jge   bpx_gsort_c_vanilla_done
    mov   eax, ecx
    imul  eax, eax, %bpx_gambit_conditionstride%
    add   rax, r13
    movzx edx, byte ptr [rax+%bpx_gambit_conditionpagefield%]
    cmp   edx, %bpx_gambit_conditionpages%   ; the sentinel (255) and garbage land here
    jge   bpx_gsort_c_vanilla_next
    movzx esi, byte ptr [rax+%bpx_gambit_conditionorderfield%]
    imul  edx, edx, %bpx_gambit_conditionperpage%
    add   edx, esi
    ; The condition array stores a CONTENT ID (0x6000|index), not a raw index --
    ; measured live (00 60 01 60 02 60 FE 60 ...). RAX has been consumed.
    mov   eax, ecx
    or    eax, %bpx_gambit_conditionidbase%
    mov   word ptr [r15+rdx*2], ax
bpx_gsort_c_vanilla_next:
    inc   ecx
    jmp   bpx_gsort_c_vanilla_loop
bpx_gsort_c_vanilla_done:

    ; Same counter mechanics as the action side. All 15 condition pages are
    ; uniform, so every one of them continues from slot 17 and there is no
    ; special case like magicks and technicks.

    ; --- FOE: pages 0..7 ---
    mov   ecx, %bpx_gambit_conditionvanilla%
    xor   edx, edx
    xor   esi, esi
bpx_gsort_c_foe_loop:
    cmp   ecx, %bpx_gambit_conditionallybase%
    jge   bpx_gsort_c_foe_done
    mov   ebx, edx
    imul  ebx, ebx, %bpx_gambit_conditionperpage%
    add   ebx, esi
    add   ebx, %bpx_gambit_vanillafill%
    mov   eax, edx
    inc   eax
    imul  eax, eax, %bpx_gambit_conditionperpage%
    cmp   ebx, eax
    jge   bpx_gsort_c_foe_skip
    mov   eax, ecx
    or    eax, %bpx_gambit_conditionidbase%    ; content id, not a raw index
    mov   word ptr [r15+rbx*2], ax
bpx_gsort_c_foe_skip:
    inc   ecx
    inc   edx
    cmp   edx, 8
    jl    bpx_gsort_c_foe_loop
    xor   edx, edx
    inc   esi
    jmp   bpx_gsort_c_foe_loop
bpx_gsort_c_foe_done:

    ; --- ALLY: pages 8..11 ---
    mov   ecx, %bpx_gambit_conditionallybase%
    mov   edx, 8
    xor   esi, esi
bpx_gsort_c_ally_loop:
    cmp   ecx, %bpx_gambit_conditionselfbase%
    jge   bpx_gsort_c_ally_done
    mov   ebx, edx
    imul  ebx, ebx, %bpx_gambit_conditionperpage%
    add   ebx, esi
    add   ebx, %bpx_gambit_vanillafill%
    mov   eax, edx
    inc   eax
    imul  eax, eax, %bpx_gambit_conditionperpage%
    cmp   ebx, eax
    jge   bpx_gsort_c_ally_skip
    mov   eax, ecx
    or    eax, %bpx_gambit_conditionidbase%
    mov   word ptr [r15+rbx*2], ax
bpx_gsort_c_ally_skip:
    inc   ecx
    inc   edx
    cmp   edx, 12
    jl    bpx_gsort_c_ally_loop
    mov   edx, 8
    inc   esi
    jmp   bpx_gsort_c_ally_loop
bpx_gsort_c_ally_done:

    ; --- SELF: pages 12..14 ---
    mov   ecx, %bpx_gambit_conditionselfbase%
    mov   edx, 12
    xor   esi, esi
bpx_gsort_c_self_loop:
    cmp   ecx, r12d
    jge   bpx_gsort_c_self_done
    mov   ebx, edx
    imul  ebx, ebx, %bpx_gambit_conditionperpage%
    add   ebx, esi
    add   ebx, %bpx_gambit_vanillafill%
    mov   eax, edx
    inc   eax
    imul  eax, eax, %bpx_gambit_conditionperpage%
    cmp   ebx, eax
    jge   bpx_gsort_c_self_skip
    mov   eax, ecx
    or    eax, %bpx_gambit_conditionidbase%
    mov   word ptr [r15+rbx*2], ax
bpx_gsort_c_self_skip:
    inc   ecx
    inc   edx
    cmp   edx, 15
    jl    bpx_gsort_c_self_loop
    mov   edx, 12
    inc   esi
    jmp   bpx_gsort_c_self_loop
bpx_gsort_c_self_done:

    mov   ecx, %bpx_gambit_conditionperpage%
    mov   rax, %bpx_addr_conditionarray%
    mov   [rax], r15
    mov   rax, %bpx_addr_conditionperpage%
    mov   byte ptr [rax], cl

bpx_gsort_c_out:
    pop   r15
    pop   r14
    pop   r13
    pop   r12
    pop   rdi
    pop   rsi
    pop   rdx
    pop   rcx
    pop   rbx
    ret
]]
}
