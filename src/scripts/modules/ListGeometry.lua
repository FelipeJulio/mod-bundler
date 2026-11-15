-- Made By FehDead
-- ListGeometry
-- bpack   : none, pure UI, valid for every list in the game
-- slot    : none
-- layer   : 4 (geometry)
-- patches : 10
--
-- Owns bpx_scroll, bpx_top and bpx_bottom. They live here and nowhere else on
-- purpose: the cull reads all three once per row per frame, and a scalar in this
-- same assembly unit stays rip-relative, which costs no register and no extra
-- instruction on the hottest path in the mod.
--
-- Removing this module from the main file's list is the bisection switch:
-- layers 0 to 3 stay armed and the geometry is left vanilla.
return {
    patches = {
        -- LAYER 4. MOV RAX,[RCX+0x98] in FUN_00246480 is the SINGLE point from
        -- which the traversal takes both the drawing origin and the translation
        -- of the parent's clip.
        {
            address = 0x00246499,
            originalBytes = {0x48, 0x8B, 0x81, 0x98, 0x00, 0x00, 0x00},
            code = [[
                jmp %bpx_origin%
                nop 0x02
            ]]
        }, -- ADD CX,[list+0x116] -- where the 32 bits of the IMUL become 16. Two
        -- sites because FUN_002D1420 message 4 chooses the path by
        -- list+0xE0 & 0x2000000, and that bit is a CONSTRUCTION flag, not a size
        -- one. The second copy lives in FUN_002D2600, the same loop with RBX in
        -- place of RSI.
        {
            address = 0x002D2B9D,
            originalBytes = {0x66, 0x03, 0x8E, 0x16, 0x01, 0x00, 0x00},
            code = [[
                jmp %bpx_cull_paged%
                nop 0x02
            ]]
        }, {
            address = 0x002D27E0,
            originalBytes = {0x66, 0x03, 0x8B, 0x16, 0x01, 0x00, 0x00},
            code = [[
                jmp %bpx_cull_plain%
                nop 0x02
            ]]
        }, -- Saturates the content height: without it the widget's own rectangle is
        -- born negative and zeroes the node's clip. The add [list+0x9E], pad at
        -- 0x2D49AB lands on the LIST widget, not this one, so saturating at the
        -- ceiling does not overflow.
        {
            address = 0x002D4914,
            originalBytes = {0x66, 0x41, 0x89, 0x91, 0x9E, 0x00, 0x00, 0x00},
            code = [[
                jmp %bpx_fit_plain%
                nop 0x03
            ]]
        }, {
            address = 0x002D499B,
            originalBytes = {0x66, 0x41, 0x89, 0x92, 0x9E, 0x00, 0x00, 0x00},
            code = [[
                jmp %bpx_fit_padded%
                nop 0x03
            ]]
        }, -- A game bug the count exposes: FUN_002D46F0 compares a sign-extended
        -- short against an int and stores truncated, so above topRow 682 the test
        -- never matches and the engine convinces itself 60 times a second that
        -- the list has just moved.
        {
            address = 0x002D473F,
            originalBytes = {0x0F, 0xBF, 0x82, 0x9A, 0x00, 0x00, 0x00},
            code = [[
                jmp %bpx_settle%
                nop 0x02
            ]]
        }, -- Scroll indicators. All of them read the pair content+0x9A / +0x9E,
        -- broken on both sides. Rebuilt from pages, topRow and rowHeight.
        {
            address = 0x002D2F80,
            originalBytes = {0x66, 0x3B, 0xBA, 0x9A, 0x00, 0x00, 0x00},
            code = [[
                jmp %bpx_fade_top%
                nop 0x02
            ]]
        }, -- One site covers BOTH loads: 0x2D324F is 7 bytes and ends exactly where
        -- the second one begins.
        {
            address = 0x002D324F,
            originalBytes = {0x0F, 0xBF, 0x88, 0x9E, 0x00, 0x00, 0x00, 0x0F, 0xBF, 0x80, 0x9A, 0x00, 0x00, 0x00},
            code = [[
                jmp %bpx_fade%
                nop 0x09
            ]]
        }, {
            address = 0x002D3557,
            originalBytes = {0x44, 0x0F, 0xB7, 0xBF, 0x9E, 0x00, 0x00, 0x00},
            code = [[
                jmp %bpx_bar_span%
                nop 0x03
            ]]
        }, {
            address = 0x002D35DD,
            originalBytes = {0x0F, 0xBF, 0x87, 0x9A, 0x00, 0x00, 0x00},
            code = [[
                jmp %bpx_bar_pos%
                nop 0x02
            ]]
        }
    },

    symbols = {
        "bpx_origin", "bpx_cull_paged", "bpx_cull_plain", "bpx_fit_plain", "bpx_fit_padded", "bpx_settle",
        -- bpx_scroll is deliberately absent: nothing outside this module reads it,
        -- and symbols share one namespace across every loaded mod.
        "bpx_fade_top", "bpx_fade", "bpx_bar_span", "bpx_bar_pos", "bpx_top", "bpx_bottom"
    },

    assembly = [[
; =============================================================================
; LAYER 4 - GEOMETRY
;
; The engine keeps a drawing coordinate in a SIGNED short and scrolls by MOVING
; the content widget: content+0x9A = -(rowHeight * topRow). With 974 rows of 48px
; that reaches -46752, which does not fit, and every defect of this layer is a
; consequence of that single overflow.
;
; The repair has two halves and both are necessary:
;
;   1. bpx_origin takes the scroll out of the transform and PUBLISHES the exact
;      displacement in 32 bits. FUN_00246480 is the single point from which the
;      traversal takes both the drawing origin and the parent's clip translation.
;
;   2. bpx_cull_* adds that displacement to the rowHeight * row that already
;      exists in 32 bits one instruction before it is truncated, and decides in
;      32 bits whether the row is in. It is the ONE repair in the mod that cannot
;      live in Lua: it decides once PER ROW, PER FRAME -- 2048 rows at 60fps is
;      123 thousand calls a second.
;
; With both, rowY never depends on the count and the ceiling becomes pages (s16).
; Without the second, rowHeight * (row - topRow) mod 65536 re-enters the visible
; band every 65536 / rowHeight rows -- 1365 at 48px -- and draws a ghost over the
; top. That was the previous version's ceiling.
;
; Order is guaranteed by construction, with no table indexed by list:
;   FUN_00245E60 visits the content child
;     -> FUN_00246480   publishes the geometry OF THAT LIST
;     -> msg 4 -> FUN_002D1420 -> FUN_002D28E0   draws the rows OF THAT LIST
; No two lists draw at the same time, so there is nothing to switch on.
;
; Measured across six screens -- inventory, shop buy and sell, bazaar, the gambit
; shop and the grids: all of them use handler 0x2D1420. One pair of caves covers
; the game.
; =============================================================================

; RCX = the widget being visited. It publishes only when that widget is the
; content child of a real cursor-list: the child's handler AND the parent's are
; both checked, and the parent comes from +0x10, which is where ui_add_child
; (0x244960) writes it.
;
; A list that FITS in 16 bits leaves here with the game's own animated value, so
; vanilla passes through untouched, easing ramp included. Only a list that
; overflows trades the ramp for the exact destination -- it loses the ease-out
; and gains the list.
bpx_origin:
    push  r10
    push  r11
    mov   r11, %bpx_handler%
    cmp   [rcx], r11
    jne   bpx_origin_plain
    mov   r11, [rcx+0x10]
    test  r11, r11
    jz    bpx_origin_plain
    mov   r10, %bpx_listhandler%
    cmp   [r11], r10
    jne   bpx_origin_plain

    push  rax
    movzx r10d, word ptr [r11+0x100]       ; rowHeight
    movzx eax, word ptr [r11+0xF0]         ; pages
    imul  eax, r10d
    cmp   eax, %bpx_ceiling%
    jle   bpx_origin_vanilla
    movsx eax, word ptr [r11+0xF2]         ; topRow
    imul  eax, r10d
    neg   eax
    jmp   bpx_origin_publish
bpx_origin_vanilla:
    movsx eax, word ptr [rcx+0x9A]         ; the live displacement, ramp included
bpx_origin_publish:
    mov   [bpx_scroll], eax
    ; +0x116 is added by the hit test's row placer (0x367D88) and is written by
    ; no cursor-list. Keeping it in sync leaves the cursor in the same space as
    ; the drawing.
    mov   word ptr [r11+0x116], ax
    neg   r10d
    mov   [bpx_top], r10d                  ; top: -rowHeight
    movsx eax, word ptr [r11+0x9E]
    mov   [bpx_bottom], eax                ; bottom: the viewport height
    pop   rax

    mov   rax, [rcx+0x98]
    mov   r11, 0xFFFFFFFF0000FFFF
    and   rax, r11                         ; zero the y: the scroll leaves the transform
    pop   r11
    pop   r10
    jmp   0x002464A0

bpx_origin_plain:
    mov   rax, [rcx+0x98]
    pop   r11
    pop   r10
    jmp   0x002464A0

  .align 0x10

; ECX = rowHeight * row, exact in 32 bits. Out of range it writes a value the
; following intersection rejects, so neither the CALL nor the JZ is touched.
bpx_cull_paged:
    add   ecx, [bpx_scroll]
    cmp   ecx, [bpx_top]
    jl    bpx_cull_paged_kill
    cmp   ecx, [bpx_bottom]
    jle   bpx_cull_paged_back
bpx_cull_paged_kill:
    mov   ecx, %bpx_reject%
bpx_cull_paged_back:
    jmp   0x002D2BA4

  .align 0x10

bpx_cull_plain:
    add   ecx, [bpx_scroll]
    cmp   ecx, [bpx_top]
    jl    bpx_cull_plain_kill
    cmp   ecx, [bpx_bottom]
    jle   bpx_cull_plain_back
bpx_cull_plain_kill:
    mov   ecx, %bpx_reject%
bpx_cull_plain_back:
    jmp   0x002D27E7

  .align 0x10

; Saturates the content height instead of letting it overflow: without this the
; widget's own rectangle is born negative and the traversal's intersection zeroes
; the whole node. The product arrives intact in EDX -- the truncation would only
; happen at the instruction.
bpx_fit_plain:
    cmp   edx, %bpx_ceiling%
    jbe   bpx_fit_plain_ok
    mov   edx, %bpx_ceiling%
bpx_fit_plain_ok:
    mov   word ptr [r9+0x9E], dx
    jmp   0x002D491C

  .align 0x10

bpx_fit_padded:
    cmp   edx, %bpx_ceiling%
    jbe   bpx_fit_padded_ok
    mov   edx, %bpx_ceiling%
bpx_fit_padded_ok:
    mov   word ptr [r10+0x9E], dx
    jmp   0x002D49A3

  .align 0x10

; FUN_002D46F0 stores truncated (MOV word [RAX+0x9A], CX) but compares whole, so
; above topRow 682 the target is -32784 or less and the test NEVER matches: every
; frame the engine decides the list has just moved and runs
; AND byte [RDX+0x80], 0xFE. Truncating the target matches the widths; on a
; vanilla list it is a no-op, because there both sides already fit.
bpx_settle:
    movsx eax, word ptr [rdx+0x9A]
    movsx ecx, cx
    jmp   0x002D4746

  .align 0x10

; Top gradient: topRow > 0 is the exact condition for "there is content above",
; with no pixel involved. A list that fits in 16 bits redoes the original test.
bpx_fade_top:
    push  rax
    push  rcx
    movzx eax, word ptr [rbx+0xF0]
    movzx ecx, word ptr [rbx+0x100]
    imul  eax, ecx
    cmp   eax, %bpx_ceiling%
    jle   bpx_fade_top_vanilla
    cmp   word ptr [rbx+0xF2], 0
    pop   rcx
    pop   rax
    jg    0x002D2F8D
    jmp   0x002D3232
bpx_fade_top_vanilla:
    pop   rcx
    pop   rax
    cmp   di, word ptr [rdx+0x9A]
    jg    0x002D2F8D
    jmp   0x002D3232

  .align 0x10

; Bottom gradient: one stub covers BOTH loads. At 0x2D325D the game adds
; ECX + EAX and compares against the viewport -- both land in 32-bit registers and
; nothing truncates afterwards, so the real value fits and the arithmetic is
; exact.
bpx_fade:
    push  rdx
    movzx ecx, word ptr [rbx+0xF0]
    movzx edx, word ptr [rbx+0x100]
    imul  ecx, edx
    cmp   ecx, %bpx_ceiling%
    jle   bpx_fade_vanilla
    movsx eax, word ptr [rbx+0xF2]
    imul  eax, edx
    neg   eax
    pop   rdx
    jmp   0x002D325D
bpx_fade_vanilla:
    pop   rdx
    movsx ecx, word ptr [rax+0x9E]
    movsx eax, word ptr [rax+0x9A]
    jmp   0x002D325D

  .align 0x10

; Scrollbar. The denominator goes back to 16 bits at 0x2D3602, so the height is
; pinned at the ceiling and the numerator is scaled to match it -- what the bar
; draws is only the ratio, and that stays exact:
;
;     position / (ceiling - viewportH)  =  topRow / (pages - visibleRows)
;
; The thumb's size does not pass through here; it comes straight from pages and
; rowHeight.
;
; Without the size filter the ceiling would make the existence test always pass
; and EVERY list would get a bar, the eight-item sidebar included.
bpx_bar_span:
    push  rax
    push  rcx
    movzx eax, word ptr [rbx+0xF0]
    movzx ecx, word ptr [rbx+0x100]
    imul  eax, ecx
    cmp   eax, %bpx_ceiling%
    jle   bpx_bar_span_vanilla
    mov   r15d, %bpx_ceiling%
    pop   rcx
    pop   rax
    jmp   0x002D355F
bpx_bar_span_vanilla:
    movzx r15d, word ptr [rdi+0x9E]
    pop   rcx
    pop   rax
    jmp   0x002D355F

  .align 0x10

; rowHeight can never be zero on the overflow path: the product tested just above
; would then be zero, which is below the ceiling, and the vanilla branch is taken
; before either idiv is reached.
bpx_bar_pos:
    push  rcx
    push  rdx
    push  r10
    push  r11
    movzx eax, word ptr [rbx+0xF0]
    movzx ecx, word ptr [rbx+0x100]
    imul  eax, ecx
    cmp   eax, %bpx_ceiling%
    jle   bpx_bar_pos_vanilla
    movsx r10d, word ptr [rbx+0x9E]        ; viewportH
    mov   eax, r10d
    cdq
    idiv  ecx                              ; visible rows
    movzx r11d, word ptr [rbx+0xF0]
    sub   r11d, eax                        ; scrollable rows
    cmp   r11d, 1
    jge   bpx_bar_pos_ok
    mov   r11d, 1
bpx_bar_pos_ok:
    mov   eax, %bpx_ceiling%
    sub   eax, r10d                        ; the rail
    movsx ecx, word ptr [rbx+0xF2]
    imul  eax, ecx
    neg   eax
    cdq
    idiv  r11d
    pop   r11
    pop   r10
    pop   rdx
    pop   rcx
    jmp   0x002D35E4
bpx_bar_pos_vanilla:
    movsx eax, word ptr [rdi+0x9A]
    pop   r11
    pop   r10
    pop   rdx
    pop   rcx
    jmp   0x002D35E4

  .align 0x10

; The three scalars the cull reads. They are born PERMISSIVE, seeded by the
; installer: the cull reads them for every list, and between the assemble and the
; traversal's first visit they would be zero, which would reject every row with a
; y other than 0.
bpx_scroll:
  .dq 0x00
bpx_top:
  .dq 0x00
bpx_bottom:
  .dq 0x00
]]
}
