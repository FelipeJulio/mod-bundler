-- Made By FehDead
-- DataPatches
-- bpack   : section_013 (bitmap, optimize) + section_014 (shell -> Action link)
--           + section_035 (key item bounds) + section_057 (shop limits)
-- slot    : 24, 32, 9, 4
-- layer   : 0, 1, 3
-- patches : 0 -- a data patch has no stub, so nothing forces it to travel with
--           assembly. What it does own is the two pointer slots the repointed
--           RIP loads now read.
--
-- `consts` arrives through the module environment, so the numbers here are the
-- same objects the installer publishes to the assembly.
-- Constants in .text and in the game's own tables. Same nature as a trampoline:
-- none of them depends on runtime state.
--
-- `offset` writes `value` as an imm32 at that displacement into the instruction;
-- `bytes` writes the sequence, `word` appends a u16 right after it and `pad`
-- fills the rest with NOP. The number lives ONCE, as a number.
local patchSites = {
    -- The key item resolver's bound is an index INTO SECTION 35, not a content
    -- id: the test is 0x19F < (ushort)(id + 0x7FA0), which is id - 0x8060 >
    -- bound. With 3968 entries the last valid index is 3967. The comparison is
    -- 16-bit (MOV EAX,0x19F / CMP CX,AX), and 3967 fits.
    {
        name = "keyItemBound",
        address = 0x0031D47A,
        originalBytes = {0xB8, 0x9F, 0x01, 0x00, 0x00},
        offset = 1,
        value = consts.declaredEntries - 1
    }, -- In the same resolver, ownership and equipped counts are only consulted
    -- when the id is below 0x11A4; above that the screen shows 0/0 and the shop
    -- refuses the sale. The MOV EDI feeds BOTH comparisons (CMP CX,DI at
    -- 0x0031C988 and 0x0031C99F), so one immediate covers them.
    {
        name = "gearCountGate",
        address = 0x0031C978,
        originalBytes = {0xBF, 0xA4, 0x11, 0x00, 0x00},
        offset = 1,
        value = 0x2000
    }, -- An INLINE array of 128 u16 slots at +0x168 of the shop object, which is
    -- 0x268 bytes -- 128 is section 57's vanilla entryCount. The 129th available
    -- recipe wrote over the next heap block.
    {
        name = "shopWidget",
        address = 0x0057B86D,
        originalBytes = {0xB9, 0x68, 0x02, 0x00, 0x00},
        offset = 1,
        value = consts.shop.scratch + consts.idSpace * 2
    }, -- FUN_002497E0(2, 2000) at +0x160: the list of each Buy tab and of the
    -- bazaar. Same problem, higher ceiling.
    {
        name = "shopTab",
        address = 0x0057B8DC,
        originalBytes = {0xBA, 0xD0, 0x07, 0x00, 0x00},
        offset = 1,
        value = consts.idSpace * 2
    }, -- THE KEY ITEM BOUND HAS TWO SITES, ON DIFFERENT PATHS.
    --
    -- keyItemBound (0x0031D47A) sits in the ROW resolver (FUN_0031C5D0) and
    -- releases name, price and icon. This one sits in the TEXT RENDERER and is
    -- what releases the DESCRIPTION -- patching only the first gives exactly the
    -- symptom that cost a whole session: the list shows "Key Item 3839" with the
    -- right name and icon, and the description panel never appears.
    --
    --     00292c3f  ADD  AX,CX        ; id + 0x7FA0 = the index into section 35
    --     00292c42  MOV  ECX,0x19F    ; 415, the last vanilla key item
    --     00292c47  CMP  AX,CX
    --     00292c4a  JBE  draw
    --     00292c50  XOR  EAX,EAX      ; above -> LEAVES, drawing nothing
    --
    -- The XOR EAX,EAX and the exit explain why the panel disappears WHOLE
    -- instead of coming out blank: it never reaches the Description field at all.
    -- Proved by experiment -- swapping a new key item's Description for that of a
    -- vanilla one that works changed nothing, which is what pointed at a cut
    -- before the field was ever read.
    {
        name = "keyItemTextBound",
        address = 0x00292C42,
        originalBytes = {0xB9, 0x9F, 0x01, 0x00, 0x00},
        offset = 1,
        value = consts.declaredEntries - 1
    }, -- THE KEY ITEM RANGE, WRITTEN AS AN IMMEDIATE -- two sites.
    --
    -- 0x8xxx concatenates Maps (64), Teleport (32) and Key Items, and the game
    -- builds a {maximum u32, minimum u32} pair on the stack per sub-range, with
    -- all three limits written as immediates:
    --
    --     Maps      {0x8040, 0x8000}
    --     Teleport  {0x8060, 0x8040}
    --     Key Items {0x8200, 0x8060}     <- 0x8060 + 416, the vanilla end
    --
    -- The pair becomes the filter that discards out-of-range ids. bpx_range
    -- repairs the one at 0x0057D9FD at runtime, inside the loop -- that is what
    -- made new content appear IN THE LIST. The one at 0x0057D45E belongs to
    -- FUN_0057CF20, reached from FUN_005655F0 and FUN_00565720.
    --
    -- HONESTY ABOUT SCOPE: these two are NOT what fixed the key item
    -- description; keyItemTextBound above is. They stay because the limit they
    -- write is real and vanilla, and fixing it at the source beats bpx_range's
    -- runtime repair.
    --
    -- Maps and Teleport do not change size, so the other four immediates stay.
    {
        name = "keyItemRangeA",
        address = 0x0057D45E,
        originalBytes = {0xC7, 0x44, 0x24, 0x38, 0x00, 0x82, 0x00, 0x00},
        offset = 4,
        value = 0x8060 + consts.declaredEntries
    }, {
        name = "keyItemRangeB",
        address = 0x0057D9FD,
        originalBytes = {0xC7, 0x44, 0x24, 0x78, 0x00, 0x82, 0x00, 0x00},
        offset = 4,
        value = 0x8060 + consts.declaredEntries
    }, -- FUN_0057BEE0 measures the name of every item of every tab and keeps the
    -- longest in a single UI field -- measured at 1069 against roughly 300 in
    -- vanilla. The column then takes the whole row and pushes the icon, the price
    -- and the divider off the edge, in all three tabs. The CMOVG that accumulated
    -- the maximum becomes a fixed MOV DI, imm16.
    --
    -- A fixed width rather than a ceiling over the calculation. If some shop ends
    -- up short, consts.shop.columnWidth goes up.
    {
        name = "shopColumn",
        address = 0x0057BFAB,
        originalBytes = {0x66, 0x0F, 0x4F, 0x7C, 0x24, 0x20},
        bytes = {0x66, 0xBF},
        word = consts.shop.columnWidth,
        pad = 2
    }, -- FUN_0057A300 builds the post-purchase box and tests the index with
    -- CMP AX,0x7F -- the same 128 written a second time. The recipe was bought
    -- and delivered (another path, with no gate) but the box never appeared.
    -- CMP AX,imm16 occupies the SAME 4 bytes.
    --
    -- AX is (id - 0xD000) computed as 0x3000 + id truncated to 16 bits, so the
    -- comparison really is against the index inside the category.
    {
        name = "bazaarPopup",
        address = 0x0057A310,
        originalBytes = {0x66, 0x83, 0xF8, 0x7F},
        bytes = {0x66, 0x3D},
        word = consts.idSpace - 1
    }
}

-- The five CMPs of layer 3. Found with search_byte_patterns, never by xref:
-- Ghidra did not disassemble part of 0x282A00..0x282F80.
--
-- Each block is the same shape: ECX = id - 0x1000, compare, JA to the next
-- range. Widening only the first sends 0x1000..0x4FFF through it with
-- index = id - 0x1000 and leaves the imm8 branches unreachable.
local maskRanges = {
    {
        address = 0x00282825,
        originalBytes = {0x81, 0xF9, 0xA4, 0x01, 0x00, 0x00},
        offset = 2,
        value = consts.equipMask.limit
    }, {
        address = 0x00282937,
        originalBytes = {0x3D, 0xA4, 0x01, 0x00, 0x00},
        offset = 1,
        value = consts.equipMask.limit
    }, {
        address = 0x00282B65,
        originalBytes = {0x3D, 0xA4, 0x01, 0x00, 0x00},
        offset = 1,
        value = consts.equipMask.limit
    }, {
        address = 0x00282C7A,
        originalBytes = {0x81, 0xF9, 0xA4, 0x01, 0x00, 0x00},
        offset = 2,
        value = consts.equipMask.limit
    }, {
        address = 0x00282F19,
        originalBytes = {0x3D, 0xA4, 0x01, 0x00, 0x00},
        offset = 1,
        value = consts.equipMask.limit
    }
}

-- THE SHELL -> ACTION LINK, from u8 to u16.
--
-- Items, Magicks and Technicks hold almost nothing: the content lives in section
-- 14 and the entry only points at it through actionDescriptionLink. The name is
-- misleading -- the Action carries formula, power, MP, elements, statuses,
-- animations and gambit page, so the field decides BEHAVIOUR, not just text. It
-- is a u8 and the first 256 Actions are already taken: without this, new content
-- becomes a copy of the template.
--
-- Nine sites, 0F B6 -> 0F B7, none changing size. Section 26 (Mist) already
-- reads the same field as a u16 at 0x3063C1.
local shellLinks = {
    {
        address = 0x0031C821,
        originalBytes = {0x0F, 0xB6, 0x45, 0x07},
        bytes = {0x0F, 0xB7, 0x45, 0x02}
    }, {
        address = 0x0031CD57,
        originalBytes = {0x0F, 0xB6, 0x45, 0x03},
        bytes = {0x0F, 0xB6, 0x45, 0x07}
    }, {
        address = 0x0031CD65,
        originalBytes = {0x0F, 0xB6, 0x45, 0x02},
        bytes = {0x0F, 0xB7, 0x45, 0x02}
    }, -- THE MAGICK'S SCHOOL: a second read of the link in the same block, and
    -- the easiest one to miss. It indexes section 14 to fetch Action[+0x2C] & 7,
    -- which decides the sub-tab. Without it the tabs come out shuffled, with the
    -- names and descriptions correct.
    {
        address = 0x0031CDB5,
        originalBytes = {0x0F, 0xB6, 0x4D, 0x02},
        bytes = {0x0F, 0xB7, 0x4D, 0x02}
    }, {
        address = 0x0031CEF6,
        originalBytes = {0x0F, 0xB6, 0x45, 0x03},
        bytes = {0x0F, 0xB6, 0x45, 0x07}
    }, {
        address = 0x0031CF04,
        originalBytes = {0x0F, 0xB6, 0x45, 0x02},
        bytes = {0x0F, 0xB7, 0x45, 0x02}
    }, {
        address = 0x00306457,
        originalBytes = {0x0F, 0xB6, 0x51, 0x02},
        bytes = {0x0F, 0xB7, 0x51, 0x02}
    }, {
        address = 0x00300ABD,
        originalBytes = {0x44, 0x0F, 0xB6, 0x47, 0x02},
        bytes = {0x44, 0x0F, 0xB7, 0x47, 0x02}
    }, {
        address = 0x00300B27,
        originalBytes = {0x0F, 0xB6, 0x5B, 0x02},
        bytes = {0x0F, 0xB7, 0x5B, 0x02}
    }
}

-- The four ranges Optimize scans, one per slot. It is a DATA TABLE read with
-- MOVDQA, not an instruction, which is why it lives at 0x00D0xxxx and not in
-- .text. Read as two rows of four dwords: starts then ends, paired by column.
--
-- They are only a scan window: inside the loop, equip_canCharUse already filters
-- by slot type, ownership, job mask and licence. Widening all four is safe.
-- Accessories are not in this table -- the loop runs four slots, not five -- and
-- that is vanilla behaviour, not something the widening changes.
local optimizeRanges = {
    {
        name = "starts",
        address = 0x00D0F9C0,
        originalBytes = {0x00, 0x10, 0x00, 0x00, 0xC8, 0x10, 0x00, 0x00},
        value = 0x1000,
        count = 4
    }, {
        name = "ends",
        address = 0x00D0F9D0,
        originalBytes = {0xC8, 0x10, 0x00, 0x00, 0xA4, 0x11, 0x00, 0x00},
        value = 0x1000 + consts.idSpace,
        count = 4
    }
}

return {
    dataPatches = {
        {
            name = "patch",
            sites = patchSites
        }, {
            name = "mask range",
            sites = maskRanges
        }, {
            name = "shell link",
            sites = shellLinks
        }, {
            name = "optimize range",
            sites = optimizeRanges
        }
    },

    -- The pointer loads that serve the bitmap and the bazaar state. Each one was
    -- disassembled: the register they load is used only by the access that
    -- immediately follows.
    --
    -- They are MOV reg,[rip+disp32] -- they read a POINTER, not an immediate --
    -- so they are repointed at a .dq of ours holding the buffer ALREADY OFFSET by
    -- the field. The [reg + index + field] of the instructions stays untouched,
    -- and that is what spares all seventeen accesses. `from` is the original
    -- target, checked before the swap.
    ripBases = {
        {
            name = "bitmap",
            from = consts.address.equipMaskStruct,
            to = "bpx_maskptr",
            sites = {
                {
                    address = 0x00282861,
                    originalBytes = {0x48, 0x8B, 0x15}
                }, {
                    address = 0x002828A0,
                    originalBytes = {0x48, 0x8B, 0x15}
                }, {
                    address = 0x00282975,
                    originalBytes = {0x48, 0x8B, 0x15}
                }, {
                    address = 0x0028299E,
                    originalBytes = {0x48, 0x8B, 0x15}
                }, {
                    address = 0x00282BA0,
                    originalBytes = {0x48, 0x8B, 0x15}
                }, {
                    address = 0x00282BDF,
                    originalBytes = {0x48, 0x8B, 0x15}
                }, {
                    address = 0x00282CB9,
                    originalBytes = {0x48, 0x8B, 0x15}
                }, {
                    address = 0x00282CE2,
                    originalBytes = {0x48, 0x8B, 0x15}
                }, {
                    address = 0x00282F59,
                    originalBytes = {0x48, 0x8B, 0x05}
                }
            }
        }, {
            name = "bazaar",
            from = consts.address.battleInfo,
            to = "bpx_bazptr",
            sites = {
                {
                    address = 0x0030B1C1,
                    originalBytes = {0x48, 0x03, 0x35}
                }, -- purchase: clears bit 1
                {
                    address = 0x0030B335,
                    originalBytes = {0x48, 0x8B, 0x3D}
                }, -- evaluator: reads and unlocks
                {
                    address = 0x0030B4EA,
                    originalBytes = {0x48, 0x8B, 0x05}
                }, -- getter for bit 2
                {
                    address = 0x0030B54A,
                    originalBytes = {0x48, 0x8B, 0x05}
                }, -- getter for bit 1
                {
                    address = 0x0030B5FC,
                    originalBytes = {0x48, 0x8B, 0x05}
                }, -- setter for bit 1
                {
                    address = 0x0030B668,
                    originalBytes = {0x48, 0x8B, 0x05}
                }, -- setter for bit 2
                {
                    address = 0x0031D963,
                    originalBytes = {0x4C, 0x03, 0x35}
                } -- resolver: bits to row
            }
        }
    },

    symbols = {"bpx_maskptr", "bpx_bazptr"},

    -- The two slots those loads now read. They hold the buffer MINUS the field
    -- offset, so bpx_bazptr legitimately points below the pool: it is only ever
    -- used as a base for +0x59C8, and every one of the seven sites was checked to
    -- use no other displacement.
    assembly = [[
bpx_maskptr:
  .dq 0x00
bpx_bazptr:
  .dq 0x00
]]
}
