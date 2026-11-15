-- Made By FehDead
-- Ammunition
-- bpack   : section_013 (equipment)
-- slot    : 24
-- layer   : 0, consumers are auto-ammunition and Optimize
-- patches : 4
--
-- Owns bpx_ammoend and bpx_ammospan. Section.lua measures them inside the clone
-- and writes them through %symbol%; every reader is here, where the
-- rip-relative form still applies.
return {
    patches = {
        -- Auto-ammunition. FUN_002F7C80 picks the compatible ammunition for the
        -- weapon Optimize is scoring, and its loop ends at the last vanilla
        -- entry. A trampoline rather than an immediate because the end depends
        -- on DATA from the file: bpx_clone measures the section and writes the
        -- scalar. The real end matters -- the loop runs twice per candidate and
        -- Optimize scans the whole category: 313 turns against 3708.
        {
            address = 0x002F7E1E,
            originalBytes = {0x81, 0xFB, 0xA4, 0x11, 0x00, 0x00},
            code = [[
                jmp %bpx_ammo%
                nop 0x01
            ]]
        }, -- FUN_003096F0, "is there compatible ammunition?". It decides whether a
        -- ranged weapon is usable, and went entirely unpatched until V2. It has
        -- TWO limits: a window shortcut ((id - 0x1184) < 0x20, 32 kinds) and the
        -- full scan, which also ends at 0x11A4. Without both, new ammunition is
        -- never found and the weapon shows greyed out.
        --
        -- The window covers 6 bytes on purpose: CMP AX,0x1F is 4 and the JA is
        -- 2. The stub redoes both because a jmp rel32 does not fit in 4.
        {
            address = 0x00309775,
            originalBytes = {0x66, 0x83, 0xF8, 0x1F, 0x77, 0x60},
            code = [[
                jmp %bpx_ammow%
                nop 0x01
            ]]
        }, {
            address = 0x0030989B,
            originalBytes = {0x81, 0xFB, 0xA4, 0x11, 0x00, 0x00},
            code = [[
                jmp %bpx_ammoh%
                nop 0x01
            ]]
        }, -- FIX: the THIRD copy of the same window, inside FUN_002F9F20 (Optimize)
        -- and unpatched until now. LEA EAX,[RBX-0x1184] / CMP EAX,0x1F feeds a
        -- CMOVBE that chooses the comparison mode passed to FUN_002F7A10: 0 for
        -- ammunition (ranked by attack, through FUN_002F7C80) and the slot index
        -- otherwise (ranked by +0x18/+0x19, which are defence). New ammunition
        -- fell outside the window and was ranked by the wrong field, so Optimize
        -- equipped the wrong arrows. No crash, just a silently worse choice.
        --
        -- A byte-pattern sweep confirms there is no fourth: -0x1184 encoded as
        -- 7C EE FF FF occurs once in the whole binary, here.
        {
            address = 0x002FA021,
            originalBytes = {0x8D, 0x83, 0x7C, 0xEE, 0xFF, 0xFF, 0x83, 0xF8, 0x1F},
            code = [[
                jmp %bpx_ammoopt%
                nop 0x04
            ]]
        }
    },

    symbols = {"bpx_ammo", "bpx_ammow", "bpx_ammoh", "bpx_ammoopt", "bpx_ammoend", "bpx_ammospan"},

    assembly = [[
; =============================================================================
; AUTO-AMMUNITION - the end of the scan comes from the scalar bpx_clone filled
; in. While the clone has not run the value is the vanilla one, and so is the
; behaviour.
; =============================================================================
bpx_ammo:
    cmp   ebx, [bpx_ammoend]
    jmp   0x002F7E24

  .align 0x10

; =============================================================================
; "IS THERE COMPATIBLE AMMUNITION?" - FUN_003096F0, both of its limits.
; =============================================================================

; The shortcut: (ammunition - 0x1184) <= span. The original CMP AX,0x1F is an
; unsigned 16-bit compare, and a 32-bit one would answer differently when the
; field holds 0xFFFF, so the width is preserved.
bpx_ammow:
    cmp   ax, word ptr [bpx_ammospan]
    ja    0x003097DB
    jmp   0x0030977B

  .align 0x10

bpx_ammoh:
    cmp   ebx, [bpx_ammoend]
    jmp   0x003098A1

  .align 0x10

; =============================================================================
; OPTIMIZE'S COPY of the window. Here the original is a 32-bit compare, so the
; width is 32 bits too: for an id below 0x1184 the subtraction wraps to a large
; unsigned value and lands above the span, which is what vanilla did as well.
;
; No LEA with a displacement: that form has no precedent in this blob. The three
; instructions between the resume and the CMOVBE at 0x002FA033 are MOV, MOV and
; MOVZX, none of which touch flags, so the comparison survives to its consumer.
; =============================================================================
bpx_ammoopt:
    mov   eax, ebx
    sub   eax, %bpx_ammofirst%
    cmp   eax, [bpx_ammospan]
    jmp   0x002FA02A

  .align 0x10

; The end of the ammunition range (exclusive) and the width of the window
; (inclusive, hence one less). Seeded vanilla by the installer, then measured
; from the file by bpx_clone.
bpx_ammoend:
  .dq 0x00
bpx_ammospan:
  .dq 0x00
]]
}
