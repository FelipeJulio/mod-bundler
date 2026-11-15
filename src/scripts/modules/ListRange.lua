-- Made By FehDead
-- ListRange
-- bpack   : all
-- slot    : all
-- layer   : 2 (menu lists)
-- patches : 1
return {
    patches = {
        -- LIST RANGE. The build loop reads OUR buffer in full (measured: a read
        -- watchpoint fires on it and never on the game's array) and only then
        -- discards by id range. Captured live on key items: minimum 0x8060,
        -- maximum 0x8200, which is 416 ids, exactly the vanilla ones. Every
        -- index above 511 died here, AFTER ownership, buffer and migration were
        -- already correct.
        {
            address = 0x0057DB2C,
            originalBytes = {0x41, 0x3B, 0x4C, 0x24, 0x04},
            code = [[
                jmp %bpx_range%
            ]]
        }
    },

    symbols = {"bpx_range"},

    assembly = [[
; =============================================================================
; LIST RANGE - the discard that hid every new content
;
; The loop at 0x0057DB20 walks our list buffer and then filters:
;
;   cmp ecx,[r12+04] / jb  discard        ; id < minimum
;   cmp ecx,[r12]    / jae discard        ; id >= maximum
;
; r12 points at the pair {maximum u32, minimum u32}, built on the caller's stack.
;
; The game passes the category in r9d, but with an enumeration that is NOT the
; one in the rows' `lists` field (key items is lists={10} and arrives as
; r9=0x0D), so mapping by r9 would link the wrong row. Instead the stub
; identifies itself:
;
;   base = maximum - vanillaCapacity
;
; If base has its low 12 bits clear it is a category base (0x1000 | index), and
; if the id under test falls inside [base, base + fileCount) then that row owns
; the range and the maximum becomes base + fileCount. It matches the measurement:
; 0x8200 - 512 = 0x8000, and 0x8000 + 3968 = 0x8F80, which is the value that made
; the content appear in the live test.
;
; An equipment sub-list is unaffected: its range is not a whole category, so base
; does not close on 12 bits and the loop walks past. Equipment already showed new
; content before this site and still does.
;
; RDX and RBX are preserved on purpose: the caller still uses RDX (0xFFFF, the
; sentinel checked at 0x0057DB41) and RBX after this point.
; =============================================================================
bpx_range:
    ; r12 is never null here: 0x0057DB27 has already branched to 0x0057DB41 in
    ; that case, skipping this site entirely.
    push  rax
    push  rbx
    push  rdx
    push  r8
    mov   r8d, ecx
    shr   r8d, 12                          ; category of the id under test
    mov   rbx, %bpx_rows%
    mov   edx, %bpx_rowcount%
bpx_range_scan:
    cmp   [rbx+0x00], r8d
    jne   bpx_range_next                   ; this row is not that category
    ; maximum - vanillaCapacity lands on the category base when the range covers
    ; the whole category. It holds in Key Items too, where idBase is already
    ; baked into both sides: list 10's capacity is 512, which is idBase 96 plus
    ; the 416 vanilla entries, and the measured maximum is 0x8060 + 416. Adding
    ; idBase here would BREAK the test -- that was tried.
    mov   eax, [r12]
    sub   eax, [rbx+0x68]                  ; - the first list's vanilla capacity
    test  eax, 0xFFF
    jnz   bpx_range_done                   ; the range is not a whole category
    mov   eax, r8d
    shl   eax, 12
    add   eax, [rbx+0xD0]                  ; the first id OF THIS SECTION
    add   eax, [rbx+0x34]                  ; + fileCount = exclusive end
    cmp   [r12], eax
    jae   bpx_range_done                   ; already wide enough
    mov   [r12], eax
    jmp   bpx_range_done
bpx_range_next:
    add   rbx, %bpx_rowstride%
    dec   edx
    jnz   bpx_range_scan
bpx_range_done:
    pop   r8
    pop   rdx
    pop   rbx
    pop   rax
    cmp   ecx, [r12+0x04]                  ; the original instruction, replaced
    jmp   0x0057DB31
]]
}
