-- Made By FehDead
-- EquipMask
-- bpack   : section_013 (equipment)
-- slot    : 24
-- layer   : 3 (equipability bitmap)
-- patches : 1
return {
    patches = {
        -- Replaces the prologue of mainmenu_build, whose memset(+0x408, 0,
        -- 0x938) used to cover the bitmap while it still lived inside the menu
        -- struct. The original memset keeps running: it clears other fields of
        -- that struct too, and the bitmap simply is not there any more.
        {
            address = 0x002826F0,
            originalBytes = {0x48, 0x89, 0x5C, 0x24, 0x08},
            code = [[
                jmp %bpx_mask_clear%
            ]]
        }
    },

    symbols = {"bpx_mask_clear"},

    assembly = [[
; =============================================================================
; LAYER 3 - clears the bitmap in the new buffer.
;
; The nine RIP loads that reach the bitmap are repointed by DataPatches at a
; slot holding poolBase + equipMask - 0xB2E, so the [reg + index + 0xB2E] of all
; seventeen accesses stays exactly as the game wrote it.
;
; With the first range widened to 0x3FFF the index runs 0..0x3FFF, which is
; 0x4000 bytes -- the buffer's exact size, with nothing to spare on either end.
; =============================================================================
bpx_mask_clear:
    push  rax
    push  rcx
    push  rdi
    mov   rdi, %bpx_maskbuf%
    xor   eax, eax
    mov   ecx, %bpx_maskwords%
    call  %bpx_fill16%
    pop   rdi
    pop   rcx
    pop   rax
    mov   [rsp+0x08], rbx
    jmp   0x002826F5
]]
}
