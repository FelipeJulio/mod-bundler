-- Made By FehDead
-- Bridges
-- bpack   : all ten
-- slot    : all
-- layer   : the bridge from 1 to 2 (inv_syncMenuList / inv_modifyContent)
-- patches : 0, reached only by call from other modules
return {
    symbols = {"bpx_syncmenu", "bpx_modify", "bpx_listcount", "bpx_setlistcount"},

    assembly = [[
; =============================================================================
; BRIDGES INTO THE GAME
;
; Explicit alignment because these stubs are reached from game code with
; whatever RSP it had. `and rsp,-16` gives the ABI what it requires at a call
; boundary, and rbp hands the original back untouched.
; =============================================================================

; ECX = content id. Entering through the bridge instead of menulist_add leaves
; the choice of sub-list to the game, which takes it from byte +0x09 of the
; battlepack. That is what makes Equipment work with four sub-lists without
; replicating the menu's table on our side.
bpx_syncmenu:
    push  rbp
    mov   rbp, rsp
    and   rsp, -16
    sub   rsp, 0x20
    xor   edx, edx                         ; did not have it
    mov   r8d, 1                           ; has it now
    mov   rax, %bpx_syncfn%
    call  rax
    mov   rsp, rbp
    pop   rbp
    ret

  .align 0x10

; ECX = content id, EDX = quantity. Absolute and mode 1: it sets the quantity
; instead of adding to it, and it goes through inv_syncMenuList, so the menu
; list follows.
bpx_modify:
    push  rbp
    mov   rbp, rsp
    and   rsp, -16
    sub   rsp, 0x30
    mov   r8d, 1
    mov   r9d, 1
    mov   dword ptr [rsp+0x20], 0
    mov   rax, %bpx_modifyfn%
    call  rax
    mov   rsp, rbp
    pop   rbp
    ret

  .align 0x10

; R13D = list kind. Returns the count in EAX.
bpx_listcount:
    push  rcx
    mov   rax, %bpx_menuinfo%
    mov   rax, [rax]
    mov   ecx, r13d
    mov   eax, [rax+rcx*4+%bpx_counts%]
    pop   rcx
    ret

  .align 0x10

; R13D = list kind, EAX = the new count.
bpx_setlistcount:
    push  rcx
    push  rdx
    mov   rdx, %bpx_menuinfo%
    mov   rdx, [rdx]
    mov   ecx, r13d
    mov   [rdx+rcx*4+%bpx_counts%], eax
    pop   rdx
    pop   rcx
    ret
]]
}
