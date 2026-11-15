-- Made By FehDead
-- Description
-- bpack   : section_014 (actions); 018/029/030 are shells pointing at it
-- slot    : 32
-- layer   : text (text_get_by_tag)
-- patches : 1
--
-- Owns bpx_tagmap, which the installer seeds from consts.descriptionSlots.
return {
    patches = {
        -- DESCRIPTION. text_get_by_tag addresses by group = tag / 1000 and
        -- index = tag % 1000, so the local index never passes 999 no matter how
        -- many dialogs the file holds. The real validation, one instruction
        -- later, is already index < the file's count: the engine resolves 4063
        -- fine, there is simply no way to express it in the tag.
        --
        -- An EXACT fit: MOV EAX,0x10624dd3 is 5 bytes, the size of a jmp rel32.
        -- Every tag >= 0x8000 already falls into the fallback today (the highest
        -- vanilla one is 27999), so the range taken over is one the engine
        -- already considered invalid. Zero regression.
        {
            address = 0x002F9866,
            originalBytes = {0xB8, 0xD3, 0x4D, 0x62, 0x10},
            code = [[
                jmp %bpx_tag%
            ]]
        }
    },

    symbols = {"bpx_tag", "bpx_tagmap"},

    assembly = [[
; =============================================================================
; DESCRIPTION - text_get_by_tag, with a range of our own above 0x8000
;
; Our tag: 0x8000 | (slot << 12) | index. The slot becomes a real group through
; bpx_tagmap, which the installer seeds from consts.descriptionSlots.
;
; The entry point is 0x2F988B, and its contract is NOT (group, index) -- it is
; (group in EDX, TAG in EBX). Two instructions further on, 0x2F98A8 does
; EAX = -1000 * EDX and the caller adds it to EBX to extract the index. That is
; why the stub recomposes group * 1000 + index instead of handing over the raw
; index.
;
; RAX, RCX, RDX and R8 are volatile and the function has not used them yet; only
; RBX is saved, by the PUSH RBX of the prologue. R8 is overwritten by the LEA at
; 0x2F988E, so borrowing it costs nothing.
; =============================================================================
bpx_tag:
    test  ecx, 0x8000
    jnz   bpx_tag_ext
    mov   eax, 0x10624dd3                  ; the original instruction
    jmp   0x002F986B
bpx_tag_ext:
    mov   eax, ecx
    shr   eax, 12
    and   eax, 7                           ; slot 0..7
    lea   r8, [bpx_tagmap]
    mov   edx, dword ptr [r8+rax*8]        ; the real group
    mov   ebx, ecx
    and   ebx, 0xFFF                       ; index 0..4095
    imul  eax, edx, 0x3E8                  ; group * 1000
    add   ebx, eax                         ; the equivalent tag 0x2F98A8 undoes
    jmp   0x002F988B

  .align 0x10

; Eight description slots to text groups. A qword per entry so the index is
; rax*8 without depending on a 4-byte directive; only the low dword is read.
bpx_tagmap:
  .dq 0x00
  .dq 0x00
  .dq 0x00
  .dq 0x00
  .dq 0x00
  .dq 0x00
  .dq 0x00
  .dq 0x00
]]
}
