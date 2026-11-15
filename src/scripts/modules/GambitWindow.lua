-- Made By FehDead
-- GambitWindow
-- bpack   : section_007 (conditions) + section_014 (actions)
-- slot    : 20, 32
-- layer   : 2 + 4
-- patches : 10
--
-- Owns the two ribbon buffers and their capacities.
return {
    patches = {
        -- ===================================================================
        -- THE GAMBIT LIST WINDOW. Each ribbon has a fixed 17-row cache embedded
        -- in the menu object (+0xE0), and the page copy does not check that
        -- ceiling. With perPage above 17 -- which Gambit Page / Gambit Page Order
        -- already allow -- the copy overflows into the ribbon's colour table
        -- (+0x300) and the string after it, without crashing at the time.
        --
        -- FUN_0056BC70 (conditions) and FUN_0056A890 (actions) share the same
        -- shape in the first three sites at different addresses:
        -- LEA reg,[RCX+0xE0], memset 0x220, sentinel loop 0xFFFF x0x11.
        --
        -- An earlier attempt fixed only the condition side, with ONE buffer
        -- shared by both ribbons -- so the action tab read a buffer nothing ever
        -- wrote. Here each side has its OWN buffer, sized from its own global
        -- (DAT_0208D311 for conditions, DAT_0208D301 for actions), never crossed.
        -- ===================================================================
        {
            address = 0x0056BCA4,
            originalBytes = {0x48, 0x8D, 0x99, 0xE0, 0x00, 0x00, 0x00},
            code = [[
                jmp %bpx_glist_site1c%
                nop 0x02
            ]]
        }, {
            address = 0x0056BCB3,
            originalBytes = {0x41, 0xB8, 0x20, 0x02, 0x00, 0x00},
            code = [[
                jmp %bpx_glist_site2c%
                nop 0x01
            ]]
        }, {
            address = 0x0056BCDE,
            originalBytes = {0x41, 0xB8, 0x11, 0x00, 0x00, 0x00},
            code = [[
                jmp %bpx_glist_site3c%
                nop 0x01
            ]]
        }, {
            address = 0x0056A8C4,
            originalBytes = {0x48, 0x8D, 0x99, 0xE0, 0x00, 0x00, 0x00},
            code = [[
                jmp %bpx_glist_site1a%
                nop 0x02
            ]]
        }, {
            address = 0x0056A8D3,
            originalBytes = {0x41, 0xB8, 0x20, 0x02, 0x00, 0x00},
            code = [[
                jmp %bpx_glist_site2a%
                nop 0x01
            ]]
        }, {
            address = 0x0056A901,
            originalBytes = {0x41, 0xB8, 0x11, 0x00, 0x00, 0x00},
            code = [[
                jmp %bpx_glist_site3a%
                nop 0x01
            ]]
        }, -- FUN_0056BBD0 / FUN_0056A780, the two row formatters the virtualised
        -- list box calls by ABSOLUTE index while scrolling. They computed
        -- (index + 7) * 0x20 + menuObject, which is index * 0x20 + 0xE0 +
        -- menuObject -- the fixed cache -- and now compute
        -- index * 0x20 + the ribbon's own buffer. Each serves only ITS ribbon, so
        -- no runtime check is needed: the callback is already exclusive.
        {
            address = 0x0056BBE6,
            originalBytes = {
                0x49, 0x63, 0xF9, 0x48, 0x83, 0xC7, 0x07, 0x48, 0xC1, 0xE7, 0x05, 0x48, 0x8B, 0x18, 0x48, 0x03, 0xF9
            },
            code = [[
                jmp %bpx_glist_site4%
                nop 0x0C
            ]]
        }, {
            address = 0x0056A796,
            originalBytes = {
                0x49, 0x63, 0xD9, 0x48, 0x83, 0xC3, 0x07, 0x48, 0xC1, 0xE3, 0x05, 0x48, 0x8B, 0x38, 0x48, 0x03, 0xD9
            },
            code = [[
                jmp %bpx_glist_site5%
                nop 0x0C
            ]]
        }, -- Two sites SHARED by both ribbons -- here a runtime check is required.
        --
        -- FUN_0056B4D0 case 0xC (messages 0x8000/8001/8002/8005). RDI already
        -- carries the raw index (no +7) on entry, RSI is the menu object (the
        -- same one throughout the function). [RSI+0x588] == 1 is conditions,
        -- anything else is actions.
        {
            address = 0x0056BA4A,
            originalBytes = {0x48, 0x83, 0xC7, 0x07, 0x48, 0xC1, 0xE7, 0x05, 0x48, 0x03, 0xFE},
            code = [[
                jmp %bpx_glist_site6%
                nop 0x06
            ]]
        }, -- FUN_00568460, the tooltip's position. RCX is the function's first
        -- parameter, tested nearby ((RCX-1) < 2, LEA EAX,[RCX-1] at 0x005684B8)
        -- and never rewritten before this point. RCX == 1 conditions, RCX == 2
        -- actions. RAX is already the sign-extended index (MOVSXD RAX,EDX just
        -- before the site).
        {
            address = 0x005684C7,
            originalBytes = {0x48, 0x83, 0xC0, 0x07, 0x48, 0xC1, 0xE0, 0x05, 0x4C, 0x8B, 0x14, 0x38},
            code = [[
                jmp %bpx_glist_site7%
                nop 0x07
            ]]
        }
    },

    symbols = {
        "bpx_glist_site1c", "bpx_glist_site2c", "bpx_glist_site3c", "bpx_glist_site1a", "bpx_glist_site2a",
        -- The two buffers are not registered: only this module reads them, and it
        -- reads them rip-relative.
        "bpx_glist_site3a", "bpx_glist_site4", "bpx_glist_site5", "bpx_glist_site6", "bpx_glist_site7"
    },

    assembly = [[
; =============================================================================
; PER-RIBBON BUFFER. It never shrinks: perPage is fixed once per session (it is
; derived from the pack at boot), so the allocation happens on each side's first
; call and never again.
;
; If the pool is exhausted the ensure returns the menu object's own 17-row cache,
; which is the path back to vanilla. That case is only reachable if perPage is
; still 17 -- a larger perPage means the sorter allocated successfully moments
; earlier at boot -- so the fallback is consistent with the sizes the memset and
; sentinel sites below will compute.
; =============================================================================
bpx_glist_ensure_cond:
    push  rcx
    push  rdx
    mov   rdx, %bpx_addr_conditionperpage%
    movzx ecx, byte ptr [rdx]               ; conditions per page
    cmp   ecx, dword ptr [bpx_glistcap_c]
    jbe   bpx_glist_have_c
    mov   eax, ecx
    shl   eax, 5                            ; 0x20 per row
    mov   ecx, eax
    call  %bpx_alloc%
    test  rax, rax
    jz    bpx_glist_fail_c
    mov   [bpx_glistbuf_c], rax
    mov   rdx, %bpx_addr_conditionperpage%
    movzx ecx, byte ptr [rdx]
    mov   [bpx_glistcap_c], ecx
bpx_glist_have_c:
    mov   rax, [bpx_glistbuf_c]
    jmp   bpx_glist_out_c
bpx_glist_fail_c:
    xor   eax, eax                          ; the site falls back to the object's cache
bpx_glist_out_c:
    pop   rdx
    pop   rcx
    ret

  .align 0x10

bpx_glist_ensure_action:
    push  rcx
    push  rdx
    mov   rdx, %bpx_addr_actionperpage%
    movzx ecx, byte ptr [rdx]               ; actions per page
    cmp   ecx, dword ptr [bpx_glistcap_a]
    jbe   bpx_glist_have_a
    mov   eax, ecx
    shl   eax, 5
    mov   ecx, eax
    call  %bpx_alloc%
    test  rax, rax
    jz    bpx_glist_fail_a
    mov   [bpx_glistbuf_a], rax
    mov   rdx, %bpx_addr_actionperpage%
    movzx ecx, byte ptr [rdx]
    mov   [bpx_glistcap_a], ecx
bpx_glist_have_a:
    mov   rax, [bpx_glistbuf_a]
    jmp   bpx_glist_out_a
bpx_glist_fail_a:
    xor   eax, eax
bpx_glist_out_a:
    pop   rdx
    pop   rcx
    ret

  .align 0x10

bpx_glistbuf_c:
  .dq 0x00
bpx_glistcap_c:
  .dq 0x00
bpx_glistbuf_a:
  .dq 0x00
bpx_glistcap_a:
  .dq 0x00

  .align 0x10

; =============================================================================
; SCROLL BACK TO THE TOP on refill - RCX = the menu object in both fillers.
;
; FUN_002D48C0 (setCount) writes +0xE8 (count), +0xF0 (pages) and the content
; height, but does NOT reclamp +0xF2 (topRow). In vanilla that never showed
; because every page held 17 items; here pages differ wildly -- action page 0
; holds one item, the "Attack" sentinel, and others pass 200.
;
; FIX: the content widget is zeroed too, not just the list.
;
; Zeroing list+0xF2 alone was implemented before and did not fix the missing
; "Attack", and this is why. bpx_origin only computes the displacement itself
; when pages * rowHeight overflows a short; page 0 is one row of 40px, so it
; takes the VANILLA branch and reads content+0x9A -- which is only refreshed by
; FUN_002D4650, and the filler SKIPS that call when menuObj+0x599 is -1, the
; value FUN_0056AE80 writes when nothing on the page is assigned. So the content
; widget kept the -(40 * ~100) of the page we came from, bpx_scroll received
; -4000, and the cull rejected the only row there was.
;
; EDX carries the page and is read right after the resume (MOV EDI,EDX), so it is
; preserved.
; =============================================================================

; Site: the buffer's base in FUN_0056BC70 (conditions). Was LEA RBX,[RCX+0xE0].
bpx_glist_site1c:
    call  bpx_glist_ensure_cond
    test  rax, rax
    jnz   bpx_glist_site1c_have
    lea   rbx, [rcx+0xE0]                  ; out of pool: the object's own cache
    jmp   0x0056BCAB
bpx_glist_site1c_have:
    mov   rbx, rax
    mov   rax, [rcx+0xC0]                  ; the cursor-list
    test  rax, rax
    jz    bpx_glist_site1c_go
    push  rdx
    xor   edx, edx
    mov   word ptr [rax+0xF2], dx          ; topRow
    mov   word ptr [rax+0xF4], dx          ; cursor row inside the window
    mov   rax, [rax+0xC0]                  ; the content child
    test  rax, rax
    jz    bpx_glist_site1c_pop
    mov   word ptr [rax+0x98], dx
    mov   word ptr [rax+0x9A], dx
bpx_glist_site1c_pop:
    pop   rdx
bpx_glist_site1c_go:
    jmp   0x0056BCAB

  .align 0x10

; Site: the memset size in FUN_0056BC70 (was the immediate 0x220 = 17 * 0x20).
; R9 is volatile and free here -- the CALL 0x00861ec0 just below takes only RCX,
; EDX and R8D as arguments.
bpx_glist_site2c:
    mov   r9, %bpx_addr_conditionperpage%
    movzx r8d, byte ptr [r9]
    shl   r8d, 5
    jmp   0x0056BCB9

  .align 0x10

; Site: the count of the 0xFFFF sentinel loop in FUN_0056BC70 (was 0x11 = 17).
; R9 is free here as well -- the loop that follows uses only RAX, R13D and R8.
bpx_glist_site3c:
    mov   r9, %bpx_addr_conditionperpage%
    movzx r8d, byte ptr [r9]
    jmp   0x0056BCE4

  .align 0x10

; Site: the buffer's base in FUN_0056A890 (actions). Was LEA RBX,[RCX+0xE0].
bpx_glist_site1a:
    call  bpx_glist_ensure_action
    test  rax, rax
    jnz   bpx_glist_site1a_have
    lea   rbx, [rcx+0xE0]                  ; out of pool: the object's own cache
    jmp   0x0056A8CB
bpx_glist_site1a_have:
    mov   rbx, rax
    mov   rax, [rcx+0xC0]                  ; the cursor-list
    test  rax, rax
    jz    bpx_glist_site1a_go
    push  rdx
    xor   edx, edx
    mov   word ptr [rax+0xF2], dx          ; see the block above site1c
    mov   word ptr [rax+0xF4], dx
    mov   rax, [rax+0xC0]                  ; the content child
    test  rax, rax
    jz    bpx_glist_site1a_pop
    mov   word ptr [rax+0x98], dx
    mov   word ptr [rax+0x9A], dx
bpx_glist_site1a_pop:
    pop   rdx
bpx_glist_site1a_go:
    jmp   0x0056A8CB

  .align 0x10

bpx_glist_site2a:
    mov   r9, %bpx_addr_actionperpage%
    movzx r8d, byte ptr [r9]
    shl   r8d, 5
    jmp   0x0056A8D9

  .align 0x10

bpx_glist_site3a:
    mov   r9, %bpx_addr_actionperpage%
    movzx r8d, byte ptr [r9]
    jmp   0x0056A907

  .align 0x10

; Site: FUN_0056BBD0, the CONDITION row formatter. Result in RDI.
bpx_glist_site4:
    mov   rbx, [rax]
    movsxd rdi, r9d
    shl   rdi, 5
    add   rdi, [bpx_glistbuf_c]
    jmp   0x0056BBF7

  .align 0x10

; Site: FUN_0056A780, the ACTION row formatter. Result in RBX.
bpx_glist_site5:
    mov   rdi, [rax]
    movsxd rbx, r9d
    shl   rbx, 5
    add   rbx, [bpx_glistbuf_a]
    jmp   0x0056A7A7

  .align 0x10

; Site: FUN_0056B4D0 case 0xC, SHARED by both ribbons. RSI = the menu object;
; [RSI+0x588] == 1 is conditions, anything else is actions. RAX must survive: the
; instruction at the resume is SUB RAX,0x8000.
bpx_glist_site6:
    shl   rdi, 5
    cmp   byte ptr [rsi+0x588], 1
    jz    bpx_glist_site6_cond
    add   rdi, [bpx_glistbuf_a]
    jmp   0x0056BA55
bpx_glist_site6_cond:
    add   rdi, [bpx_glistbuf_c]
    jmp   0x0056BA55

  .align 0x10

; Site: FUN_00568460, the tooltip, SHARED. RCX == 1 conditions, RCX == 2 actions.
; RDI is the menu object and is still needed at the resume (MOV RAX,[RDI+0xC0]),
; so it is not touched.
bpx_glist_site7:
    shl   rax, 5
    cmp   rcx, 1
    jz    bpx_glist_site7_cond
    add   rax, [bpx_glistbuf_a]
    jmp   bpx_glist_site7_read
bpx_glist_site7_cond:
    add   rax, [bpx_glistbuf_c]
bpx_glist_site7_read:
    mov   r10, [rax]
    jmp   0x005684D3
]]
}
