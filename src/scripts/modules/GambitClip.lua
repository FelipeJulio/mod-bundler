-- Made By FehDead
-- GambitClip
-- bpack   : section_007 + section_014 BY IDENTITY -- it reads neither section,
--           it only clips the two popups bpx_glist_mark recorded
-- slot    : 20, 32
-- layer   : 4 (scissor)
-- patches : 3
return {
    patches = {
        -- FUN_0056B4D0 case 1, exclusive to the gambit screen. RCX is the
        -- CURSOR-LIST object (menuObj+0xC0), and it is the very one that reaches
        -- FUN_002D28E0 as param_3.
        {
            address = 0x0056B689,
            originalBytes = {0x48, 0x89, 0x81, 0x20, 0x01, 0x00, 0x00},
            code = [[
                jmp %bpx_glist_mark%
                nop 0x02
            ]]
        }, -- The scissor of the gambit list: it kills the bleed while scrolling.
        -- Without it the row entering from below and the one leaving at the top
        -- draw outside the container -- still it looks right, scrolling it bleeds.
        {
            address = 0x002D2AC0,
            originalBytes = {0x49, 0x8B, 0x40, 0x40, 0x48, 0x89, 0x44, 0x24, 0x48},
            code = [[
                jmp %bpx_glist_clip_on%
                nop 0x04
            ]]
        }, {
            address = 0x002D2CC9,
            originalBytes = {0x4C, 0x8B, 0xA4, 0x24, 0xB8, 0x02, 0x00, 0x00},
            code = [[
                jmp %bpx_glist_clip_off%
                nop 0x03
            ]]
        }
    },

    symbols = {"bpx_glist_mark", "bpx_glist_clip_on", "bpx_glist_clip_off"},

    assembly = [[
; =============================================================================
; THE GAMBIT LIST SCISSOR - the bleed while scrolling.
;
; Symptom: standing still the list is right; SCROLLING, the row entering from
; below and the one leaving at the top draw OUTSIDE the container. It is missing
; clipping: the engine does not clip that node, and mid-animation the row is
; outside the box.
;
; The game's own per-row clip ([widget+0x2D] & 4, in FUN_0029FBD0) does not
; serve: its rectangle is the whole container, but the Y it adds is the text
; glyph's (widget+0xE), not the row's position in the list, so every row clips at
; nearly the same Y. That bit was made for ONE loose element, not to run per row
; over a list.
;
; Here it is ONE scissor, of the whole container, turned on before the list draws
; and off after. FUN_00249FD0(short *rect) builds the command and, with a NULL
; pointer, returns to full screen -- both read in the decompilation.
;
; LOCKED BY IDENTITY, never by heuristic: FUN_002D28E0 draws EVERY list in the
; game (inventory, shop, save list). Only when it matches ours -- recorded by
; bpx_glist_mark when the dialog opened -- does the scissor turn on. If it does
; not match, or the dialog never opened, nothing happens and today's behaviour
; stands: it fails to the safe side, and never clips another system's list.
; =============================================================================

; RCX = the cursor-list. That this is the same object FUN_002D28E0 receives is
; proved by the offsets: param_3 reads +0xE8/+0xEC/+0xF0 (exactly what
; FUN_002D48C0 writes) and calls param_3[0x24], which is the +0x120 the original
; instruction here has just filled in. Pointer identity, not heuristic.
;
; There are TWO lists -- conditions and actions -- and both pass through here.
; Keeping only one left the other unclipped and, when the marked one was the
; action list, it received the wrong rectangle and vanished entirely. So the last
; two DISTINCT ones are kept: only these two popups reach this site, so the two
; slots end up being exactly conditions and actions.
;
; +0x588 (which ribbon) is NOT filled in at this point -- case 1 writes it later
; -- which is why the distinction is by pointer and not by type.
bpx_glist_mark:
    mov   [rcx+0x120], rax                 ; the original instruction
    mov   rax, [bpx_glistwidget]
    cmp   rax, rcx
    je    bpx_glist_mark_done              ; already this one, do not push
    mov   [bpx_glistwidget2], rax
    mov   [bpx_glistwidget], rcx
bpx_glist_mark_done:
    jmp   0x0056B690

  .align 0x10

bpx_glistwidget:
  .dq 0x00
bpx_glistwidget2:
  .dq 0x00
; On and off travel in PAIR through this flag, never by re-testing a register: if
; the off did not run, the scissor would bleed into the rest of the frame.
bpx_gclipped:
  .dq 0x00

  .align 0x10

; WHY IT BLEEDS: the engine draws ALL the rows (+0xF0 is the whole count,
; measured at 68) and relies on FUN_00249EE0 to skip the invisible ones. But that
; test only DISCARDS a row that falls entirely outside -- a row partly outside is
; drawn whole. Hence the bleed appearing only while scrolling, on the row coming
; in at the bottom and the one going out at the top. The scissor cuts that
; overhang at the border.
;
; THE RECTANGLE, measured live, not deduced:
;
;   list+0x98    = (128, 6, 700, 680)     700x680 = 17 rows of 40 (+0x100 = 40)
;   menuObj+0x98 = (1278, 302, 800, 720)  the whole dialog
;
; list+0x98 is LOCAL, and list+0x114/+0x116 (the rows' base) is (0,0) -- the rows
; and the param_1[8] the engine tests live in LOCAL space. But FUN_00249FD0 wants
; SCREEN coordinates. Passing [r8+0x40] raw cut the list in half, and using
; menuObj+0x98 clipped at the dialog (40px taller than the list) -- both mistakes
; already made in practice. The right answer is the sum:
;
;   absolute = menuObj.xy + list.xy , size = list.wh
;
; menuObj comes from list+0xD8, which case 1 fills in ([listWidget+0xD8] =
; param_1) at 0x0056B697, seven bytes after the mark site -- so it is set before
; anything draws. No second global needed.
;
; RSI = param_3 (the cursor-list), written at 0x002D290B and preserved.
bpx_glist_clip_on:
    mov   rax, [r8+0x40]                   ; the two original instructions, with
    mov   [rsp+0x48], rax                  ; RSP still untouched
    ; Matches EITHER ribbon. Zero never matches (RSI is a real object), so with no
    ; mark at all the scissor stays off: it fails to the safe side.
    mov   rax, [bpx_glistwidget]
    cmp   rsi, rax
    je    bpx_glist_clip_on_go
    mov   rax, [bpx_glistwidget2]
    cmp   rsi, rax
    jne   bpx_glist_clip_on_out
bpx_glist_clip_on_go:
    ; The extra CALL destroys the volatiles, and the original instruction right
    ; after the resume (CALL 0x00202C70) needs the RCX that came from before this
    ; site.
    push  rcx
    push  rdx
    push  r8
    push  r9
    push  r10
    push  r11
    ; The rectangle comes from the list BEING DRAWN (RSI), never from a global:
    ; with two popups the global could be the other one's.
    mov   r9, [rsi+0xD8]                   ; the menu object that owns the list
    sub   rsp, 0x10                        ; the rectangle: 4 shorts on the stack
    ; +0xAC/+0xAD is the widget's padding (measured: 6 and 6). Without it the clip
    ; is born 6px above where it belongs: overhang bleeding at the top and an
    ; unwanted cut at the bottom. Adding it matches EXACTLY the container measured
    ; independently, (98+6, 308+6) = (104, 314). The size does not move -- 680 is
    ; 17 x 40 on the nose.
    movsx ecx, word ptr [rsi+0x98]
    movsx edx, word ptr [r9+0x98]
    add   ecx, edx
    movzx eax, byte ptr [rsi+0xAC]
    add   ecx, eax
    mov   word ptr [rsp], cx               ; screen X
    movsx ecx, word ptr [rsi+0x9A]
    movsx edx, word ptr [r9+0x9A]
    add   ecx, edx
    movzx eax, byte ptr [rsi+0xAD]
    add   ecx, eax
    mov   word ptr [rsp+0x2], cx           ; screen Y
    movsx ecx, word ptr [rsi+0x9C]
    mov   word ptr [rsp+0x4], cx           ; width, from the list
    movsx ecx, word ptr [rsi+0x9E]
    mov   word ptr [rsp+0x6], cx           ; height, from the list
    mov   rcx, rsp                         ; RCX -> the rectangle
    sub   rsp, 0x20                        ; the shadow space the x64 ABI requires
    call  0x00249FD0
    add   rsp, 0x20
    add   rsp, 0x10
    pop   r11
    pop   r10
    pop   r9
    pop   r8
    pop   rdx
    pop   rcx
    mov   rax, [rsp+0x48]                  ; hand RAX back as the original left it
    mov   dword ptr [bpx_gclipped], 1
bpx_glist_clip_on_out:
    jmp   0x002D2AC9

  .align 0x10

; 0x002D2CC9 sits immediately before the cookie check at 0x002D2CD1. It is the
; single exit reachable after the clip was turned on: the outer loop ends at
; 0x002D2B14, and both of its paths -- the deferred pass and the direct one --
; converge on 0x002D2CB6, which falls through here. The only other way out,
; 0x002D29A4 jumping straight to 0x002D2CD1, happens BEFORE the clip site.
bpx_glist_clip_off:
    cmp   dword ptr [bpx_gclipped], 0
    jz    bpx_glist_clip_off_out
    mov   dword ptr [bpx_gclipped], 0
    push  rcx
    push  rdx
    push  r8
    push  r9
    push  r10
    push  r11
    sub   rsp, 0x20                        ; 6 pushes + 0x20 = 0x50, aligned
    xor   ecx, ecx                         ; null = back to full screen
    call  0x00249FD0
    add   rsp, 0x20
    pop   r11
    pop   r10
    pop   r9
    pop   r8
    pop   rdx
    pop   rcx
bpx_glist_clip_off_out:
    mov   r12, [rsp+0x2B8]                 ; the original instruction, RSP restored
    jmp   0x002D2CD1
]]
}
