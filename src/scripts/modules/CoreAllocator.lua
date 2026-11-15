-- Made By FehDead
-- CoreAllocator
-- bpack   : none, a primitive of the blob
-- slot    : none
-- layer   : none
-- patches : 0, reached only by call from other modules
--
-- Assembled first. Everything that allocates or copies resolves %bpx_alloc%,
-- %bpx_copy% and %bpx_fill16% against the symbols this module registers, so no
-- module before it may call one.
return {
    symbols = {"bpx_alloc", "bpx_copy", "bpx_fill16", "bpx_next", "bpx_end"},

    assembly = [[
; =============================================================================
; ALLOCATOR - slices the pool. ECX = bytes. Returns RAX, or 0 when exhausted.
;
; Every request carries consts.allocationSlack more than it asked for, never
; declared to the game, and comes back ZEROED: the caller copies only the
; vanilla part, and garbage in an array of counters is an item with a random
; quantity.
;
; bpx_next and bpx_end are seeded by the installer before any trampoline exists.
; =============================================================================
bpx_alloc:
    push  rcx
    push  rdi
    push  r10
    push  r11
    mov   rax, [bpx_next]
    lea   r11, [rax+rcx]
    add   r11, %bpx_slack%
    add   r11, 0x0F
    and   r11, -0x10
    cmp   r11, [bpx_end]
    ja    bpx_alloc_fail
    mov   [bpx_next], r11
    mov   r10, rax
    mov   rdi, rax
    add   rcx, %bpx_slack%
    xor   eax, eax
    rep   stosb
    mov   rax, r10
bpx_alloc_out:
    pop   r11
    pop   r10
    pop   rdi
    pop   rcx
    ret
bpx_alloc_fail:
    xor   eax, eax
    jmp   bpx_alloc_out

  .align 0x10

; =============================================================================
; MEMCPY - RDI destination, RSI source, ECX bytes. Preserves everything.
; =============================================================================
bpx_copy:
    push  rcx
    push  rsi
    push  rdi
    rep   movsb
    pop   rdi
    pop   rsi
    pop   rcx
    ret

  .align 0x10

; =============================================================================
; MEMSET16 - RDI destination, AX value, ECX count in WORDS.
; =============================================================================
bpx_fill16:
    push  rcx
    push  rdi
    rep   stosw
    pop   rdi
    pop   rcx
    ret

  .align 0x10

; The allocator's cursor and ceiling. They live here because only this module
; reads them, which keeps the rip-relative form and costs no register.
bpx_next:
  .dq 0x00
bpx_end:
  .dq 0x00
]]
}
