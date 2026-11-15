-- Made By FehDead
-- Icon
-- bpack   : all, every entry has an icon field
-- slot    : all
-- layer   : a UI consumer (the 8 x 64 atlas)
-- patches : 1
return {
    patches = {
        -- ICON. widget+0x102C8 is an index into an atlas of 8 pages of 64 cells;
        -- above 511 the resolver FUN_00292050 reads past the array of 10 tables
        -- and returns a garbage pointer. This is the only site that writes a
        -- REAL index: the other two writers of the field, 0x0029257A and
        -- 0x00292915, both store the 0xFFFF sentinel, so one clamp covers every
        -- reader. EAX dies right after -- both successors begin with
        -- MOV RAX,[RSI+0x60] -- so the clamp preserves nothing.
        {
            address = 0x00292518,
            originalBytes = {0x66, 0x89, 0x86, 0xC8, 0x02, 0x01, 0x00},
            code = [[
                jmp %bpx_icon%
                nop 0x02
            ]]
        }
    },

    symbols = {"bpx_icon"},

    assembly = [[
; =============================================================================
; ICON - the clamp that turns a crash into a missing icon
;
; The consumer computes tableIndex = (value >> 6) + 2 and the array has 10 slots,
; butted against the mask at pack+0x168, so there is no way to extend it. Above
; 511 the resolver's own guard does not protect: SHL EAX,CL uses CL mod 32 and
; aliases onto a valid bit, and MOVZX EAX,AX truncates the mask.
;
; 0xFFFF is the sentinel the engine already handles: TEST AX,AX / JS skips the
; icon. Nothing is discarded -- a value the game already knows to ignore is
; written instead.
; =============================================================================
bpx_icon:
    ; EAX came from MOVZX EAX,[R14+2]: the top 16 bits are zero, so the 32-bit
    ; comparison is the same as the 16-bit one and needs no prefix.
    cmp   eax, %bpx_iconmax%
    jbe   bpx_icon_ok
    mov   eax, %bpx_blank%
bpx_icon_ok:
    mov   word ptr [rsi+0x102C8], ax
    jmp   0x0029251F
]]
}
