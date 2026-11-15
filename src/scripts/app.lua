-- Made By FehDead
if not (checkMinVersion and checkMinVersion(1, 10, 0)) then
    print("Expanded Battlepack: LUA Loader v1.10.0 or higher required.")
    return
end

-- Expanded Battlepack opens FFXII TZA from 1901 to 3968 contents per category,
-- repairs everything the expansion breaks, and removes the line ceiling of the
-- UI list engine.
--
-- It does NOT create content. Content is authored in battle_pack.bin with the
-- Insurgent's Workshop; this mod makes that content fit the game's structures
-- and reach the screen.
--
-- WHY THE BODY INSTALLS. Nothing here reads game state: the patch sites are
-- .text bytes and the pool is our own. The blob is armed before the player can
-- reach anything, and the one bind that could run before us -- the boot bind in
-- FUN_00233C10 -- has nothing to adopt anyway, because at boot there is no save
-- loaded. Every path that does have something to adopt (loading a save, or
-- starting a new game through FUN_00238A80) calls bpx_apply again.
--
-- THE TWO NUMBERS, and why there are two. idSpace = 4096 is the ID SPACE:
-- kind = id >> 12 (FUN_00309440), 4 bits of category and 12 of index. It is
-- arithmetic, not a choice, and it sizes every buffer and every loop.
-- declaredEntries = 3968 is what the mod writes into each section's entryCount:
-- 128 IDs of margin, because FUN_00322C50 validates base <= id < base +
-- entryCount and one entry too many makes Equipment accept 0x2387, which is
-- Loot. Silent corruption, no crash and no warning.
--
-- 3968 is the largest value that needs no exception in Key Items:
-- Maps 64 + Teleport 32 + 3968 = 4064 <= 4096.
--
-- THE DIVISION. All logic lives in the assembly, and the assembly owns its own
-- data: scalars sit in .dq blocks inside the module that reads them. Lua is the
-- installer. Four things stay in Lua because they cannot be anywhere else:
--   1. allocExe belongs to the loader; assembly cannot ask for memory
--   2. .text is PAGE_EXECUTE_READ (measured); only the loader's guarded write
--      reaches it
--   3. the category table is DATA the assembly walks
--   4. the sidecar. registerSaveHandler wants a Lua table and a blob cannot
--      produce one. The scan and the apply are the blob's; Lua only ferries pairs

local consts = {
    -- The sidecar id predates the rename. It is not user visible and changing
    -- it would orphan any sidecar already written next to a save.
    sidecarId = "expanded_battlepack",
    name = "Expanded Battlepack",
    readyFlag = "expandedbattlepack.ready",
    moduleFolder = "scripts/ExpandedBattlepack/",

    -- Image base 0x00120000, no ASLR shift on this build, so every address
    -- below is absolute and valid in both Ghidra and the live process. There is
    -- no explicit base check: with a shifted base every originalBytes mismatches
    -- and the install refuses on the first site.

    -- ID SPACE: id & 0xFFF. Format arithmetic, not a choice. Sizes every
    -- buffer, every loop and the descriptor's maxIdCount.
    idSpace = 4096,
    -- Declared in each section's entryCount. See the header note.
    declaredEntries = 3968,

    poolSize = 0x00800000, -- 8 MB of the loader's 32 MB executable arena
    sectionMagic = 0x65327473, -- "st2e", little endian
    shortCeiling = 0x7FFF,
    emptySlot = 0xFFFF,

    vanillaAmmunitionEnd = 0x11A4, -- exclusive end of the game's own ammunition
    firstAmmunition = 0x1184, -- the window in FUN_003096F0 starts here
    -- Category byte (entry+0x09) that marks ammunition. Derived from
    -- (byte)(weapon[+0x11] - 0x17) < 4 in FUN_002F7C80, and the scan matches
    -- weapon[+0x11] == ammunition[+0x09].
    ammunitionCategory = 0x17,
    ammunitionCategoryCount = 4,
    categoryOffset = 0x09,

    -- Icon atlas: 8 pages of 64 cells. tableIndex = (value >> 6) + 2 <= 9.
    -- There is no way to extend it: the mask at pack+0x168 lives in the padding
    -- of slot 9.
    maximumIconIndex = 511,

    -- The cull does not discard a row: it writes a coordinate the intersection
    -- that already exists rejects. That is what keeps the diff at ten
    -- instructions.
    cullReject = 0x7000,

    -- Slack on every allocation, never declared to the game. The game indexes
    -- out of range without checking for a sentinel; in vanilla that lands in a
    -- large arena and nobody notices.
    allocationSlack = 0x1000,
    -- 0xFFFF - 0x1000: the largest index the empty-ammunition-slot bug in
    -- FUN_002F7C80 produces. Allocated entries that entryCount does not count.
    equipmentWildSlack = 0xF000,

    address = {
        sectionSlots = 0x02EBF038, -- section pointers, stride 8
        battleInfo = 0x02EBF190,
        descriptors = 0x01EEBCC0, -- layer 1, stride 0x58
        menuLists = 0x02092760, -- layer 2, stride 8
        menuInfo = 0x020927C0,
        equipMaskStruct = 0x0209AC30, -- menu struct, original target of the 9 RIP loads
        syncMenuList = 0x00325F40, -- (id, had, has)
        modifyContent = 0x003008A0, -- (id, value, absolute, mode, flags)
        cursorListHandler = 0x002D2DB0,
        contentChildHandler = 0x002D1420,
        gambitActionPageCount = 0x0208D300,
        gambitActionPerPage = 0x0208D301,
        gambitActionArray = 0x0208D308,
        gambitConditionPageCount = 0x0208D310,
        gambitConditionPerPage = 0x0208D311,
        gambitConditionArray = 0x0208D318
    },

    -- ST2E header. At runtime `data` is an ABSOLUTE 32-bit pointer, not the
    -- file-relative offset stored on disk.
    sectionHeader = {
        magic = 0x00,
        count = 0x04,
        stride = 0x08,
        data = 0x0C,
        size = 0x20
    },

    -- Layer 1 descriptor. The "new item" bitfield has TWO homes and the
    -- category decides: Items uses +0x28/+0x30, Loot uses +0x18/+0x20. Measured,
    -- and confirmed by FUN_002FD8D0(id, 3), which reads +0x20 as ONE BYTE PER
    -- ID. Treating only one leaves the other with 64 bytes for 512 IDs.
    descriptor = {
        stride = 0x58,
        arrayPointer = 0x08,
        auxiliaryPointer = 0x20,
        wordCount = 0x10,
        flagsPointer = 0x30,
        maxIdCount = 0x3C
    },

    -- Layer 2 descriptor. The handle IS the pointer: the game's arena base is 0.
    menuList = {
        stride = 0x08,
        capacity = 0x02,
        handle = 0x04,
        counts = 0x47B8
    },

    -- One row of the category table. From fileCount onward the blob fills it in
    -- on the first pass: vanillaWords is the sidecar boundary and arrayOrigin
    -- is the eternal source of the copy.
    row = {
        category = 0x00, -- -1 = support section, no counter
        slot = 0x04, -- index into the section pointer table, NOT the file number
        storage = 0x08, -- 0 u16, 1 bit, 2 no ownership
        entries = 0x0C,
        ammunitionBase = 0x10, -- Equipment only
        seized = 0x14,
        slack = 0x18, -- entries allocated and not declared
        listCount = 0x20,
        lists = 0x24, -- 4 x u32
        fileCount = 0x34,
        linkOffset = 0xB8, -- shell to Action link; -1 = no link
        linkWide = 0xBC,
        iconFrom = 0xC0, -- 0 = this row does not move an icon
        iconTo = 0xC4,
        actionBase = 0xC8,
        actionVanilla = 0xCC,
        -- Offset of this section's FIRST id inside its category. Only Key Items
        -- uses it: 0x8xxx concatenates four sections and the one that grows
        -- starts at 0x8060. bpx_range needs it not to cut the tail.
        idBase = 0xD0,
        stride = 0x100,
        -- assembly only from here down
        vanillaWords = 0x38,
        vanillaMax = 0x3C,
        arrayOrigin = 0x40,
        array = 0x48,
        flagsOrigin = 0x50, -- Items "new item" bitfield
        flags = 0x58,
        vault = 0x60, -- confiscation deposit
        capacityVanilla = 0x68, -- 4 x u32
        listOrigin = 0x78, -- 4 x u64
        listBuffer = 0x98, -- 4 x u64
        auxiliaryOrigin = 0xE0, -- Loot "sold" array
        auxiliary = 0xE8
    },

    -- Large fixed regions of the pool. Scalar state is not here: it lives in
    -- the .dq block of the module that owns it.
    pool = {
        present = 0x0000, -- migration bitmap, 4096 bits
        rows = 0x0200, -- 10 x 0x100
        equipMask = 0x1000, -- equipability bitmap
        bazaar = 0x5000, -- unlock state, one byte per id
        swap = 0x6000, -- sidecar pairs (key u32, value u32)
        pairCount = 16384,
        free = 0x6000 + 16384 * 8 -- end of the fixed regions; the blob slices from here
    },

    -- LAYER 3. The game flattens Equipment/Technicks/Magicks into one index
    -- through three ranges whose limits are written into the instructions. Only
    -- the first branch of each block compares in 32 bits; the others are imm8
    -- and cannot exceed 127. Widening the first to 0x3FFF sends every id from
    -- 0x1000 to 0x4FFF through it with index = id - 0x1000, and the imm8
    -- branches become dead code. 0x3FFF is also exactly the last byte of the
    -- 0x4000 buffer, so the fit has no margin and none to spare.
    equipMask = {
        field = 0xB2E,
        size = 0x4000,
        limit = 0x3FFF
    },

    -- Bazaar state: ONE BYTE per recipe at BattleInfoNew + 0x59C8, three bits,
    -- a fixed array of 128. FUN_0030B270 walks the section's entryCount, which
    -- comes from the file, and with the section expanded it paints past the 128
    -- and over the step counters that follow.
    bazaar = {
        field = 0x59C8,
        size = 0x1000,
        vanilla = 0x80
    },

    -- The shop object is 0x268 bytes with an inline 128-slot u16 array at
    -- +0x168.
    shop = {
        scratch = 0x168,
        columnWidth = 300
    },

    -- MOV reg,[rip+disp32]
    ripLoad = {
        length = 7,
        displacement = 3
    },

    -- DESCRIPTION SLOT to TEXT GROUP. bpx_tag reroutes
    -- 0x8000 | (slot << 12) | index to text_get_by_tag with the real group.
    -- Eight slots of 4096 = 32768 descriptions, and that is the ceiling of the
    -- scheme: bit 15 is the marker and three bits of slot remain.
    --
    -- THE GENERATOR MUST USE THIS SAME TABLE. A vanilla entry keeps its original
    -- tag, so without the mod it still resolves the right description.
    --
    --   0 g04 help_action           Actions, battle description
    --   1 g10 listhelp_action       Actions, menu description
    --   2 g14 listhelp_eventitem    Loot
    --   3 g16 listhelp_targetchip   Gambits
    --   4 g20 listhelp_daijinamono  Key Items
    --   5 g22 menu00                Bazaar
    --   6 and 7 reserved: group 0 is never loaded, so they fall into the empty
    --   fallback instead of returning somebody else's text.
    descriptionSlots = {4, 10, 14, 16, 20, 22, 0, 0},

    -- GAMBIT SORTER. Distributes the Actions/Gambits the generator marked -1/255
    -- across the real pages, once, at boot. It rebuilds the flat array
    -- (DAT_0208D308 / DAT_0208D318) from scratch and redirects the pointer.
    -- Appending is impossible because the array is indexed by
    -- page * perPage + order with a SINGLE stride for every page.
    --
    -- THESE FOLLOW THE GENERATOR. They must match the --dry-run footer of each
    -- script, exactly like actionBase/actionVanilla in `rows`. Today's counts:
    -- items 214, magicks 1070 (5 schools), technicks 214; gambits Foe 408,
    -- Ally 204, Self 153.
    --
    -- A stale value here staples magicks and technicks to the wrong Action:
    -- right name on screen, another ability's behaviour. The sorters refuse to
    -- distribute when these do not fit the section they measure, so a stale
    -- value costs a missing page instead of silent corruption.
    gambit = {
        actionSlot = 32, -- section 14's slot in the pointer table
        conditionSlot = 20, -- section 07's slot
        actionVanilla = 543, -- first new Action
        conditionVanilla = 256, -- first new Gambit (255 real + 1 sentinel)
        actionMagicksBase = 757, -- first new magick (items come first, 543..756)
        actionTechnicksBase = 1827, -- first new technick
        conditionAllyBase = 664, -- first new Ally (Foe comes first, 256..663)
        conditionSelfBase = 868, -- first new Self
        actionStride = 0x3C, -- section 14
        conditionStride = 0x20, -- section 07
        actionPageField = 0x38, -- section14.md
        conditionPageField = 0x16, -- section07.md
        -- New per-page ceiling. It has to hold the fullest category. Actions:
        -- magicks is the largest (1070 new over 5 pages), 17 vanilla +
        -- ceil(1070/5) = 214, so 231.
        actionPerPage = 231,
        -- Conditions: 17 vanilla + 51 new = 68 on every one of the 15 pages,
        -- and 765 new over 15 pages is 51 exactly. 68 is the count, not 69: a
        -- 69th slot is a hole no page ever reaches, because FUN_0031EB20 stops
        -- at the first id FUN_00322C50 refuses.
        conditionPerPage = 68,
        -- Number of dots on each ribbon, the same DAT_0208D300/0310 the game
        -- derives from the pack. These do NOT change: the sorter grows what
        -- fits INSIDE a page, never the number of pages.
        actionPages = 11,
        conditionPages = 15,
        -- Where the vanilla entries stop on each page, so the round robin
        -- continues from a dense slot. Two action pages do not close on 17:
        -- page 5 ends at 13 and page 10 at 7.
        vanillaFill = 17,
        actionShortPage5 = 13,
        actionShortPage10 = 7
    }
}

-- THE CATEGORIES: the whole configuration of the mod. Every field is read by
-- the assembly.
--
-- `slot` is the index in the section pointer table, checked against the globals
-- bpack_isValidContentId reads per category. It is NOT the file number: items
-- is section_018 on disk and slot 25 at runtime.
--
-- `lists` is plural because of Equipment: one category, four sub-lists. Which
-- one receives a piece comes from byte +0x09 of the battlepack and
-- inv_syncMenuList resolves it, so no table is replicated on our side.
--
-- `idBase` only in Key Items: 0x8xxx concatenates four sections and the first
-- two (Maps 64 + Teleport 32) occupy up to 0x805F. The section that grows is
-- indexed by id - 0x8060, so it receives target - 0x60 entries.
--
-- `actionBase`/`actionVanilla` come from the generator
-- (popupate_items-magicks_technicks.py prints them at the end) and describe how
-- the pack was built. With actionBase = 0 the section keeps only what the file
-- brought.
local rows = {
    -- Items move no field: +0x02/+0x03 have no reader and are zero in the 64
    -- vanilla entries. section18.md maps 0x00, 0x04, 0x07, 0x08 and 0x0A only,
    -- which is the authoritative version of that claim. The link comes from
    -- +0x07 and becomes a u16 at +0x02.
    {
        name = "items",
        category = 0,
        slot = 25,
        storage = 0,
        seized = 1,
        lists = {0},
        linkOffset = 0x07,
        linkWide = 0x02,
        actionBase = 543,
        actionVanilla = 64
    }, {
        name = "equipment",
        category = 1,
        slot = 24,
        storage = 0,
        seized = 1,
        lists = {1, 2, 3, 4},
        slack = consts.equipmentWildSlack,
        ammunitionBase = 0x1000
    }, {
        name = "loot",
        category = 2,
        slot = 12,
        storage = 0,
        lists = {11}
    }, -- Magicks and technicks have stride 8 and only +0x07 free
    -- (section29.md / section30.md map 0x00, 0x02, 0x03, 0x04 and 0x06). The
    -- icon moves from +0x03 to +0x07 BEFORE the u16 is written over
    -- +0x02..+0x03.
    {
        name = "magicks",
        category = 3,
        slot = 23,
        storage = 1,
        lists = {9},
        linkOffset = 0x02,
        linkWide = 0x02,
        iconFrom = 0x03,
        iconTo = 0x07,
        actionBase = 757,
        actionVanilla = 81
    }, {
        name = "technicks",
        category = 4,
        slot = 22,
        storage = 1,
        lists = {8},
        linkOffset = 0x02,
        linkWide = 0x02,
        iconFrom = 0x03,
        iconTo = 0x07,
        actionBase = 1827,
        actionVanilla = 24
    }, {
        name = "gambits",
        category = 6,
        slot = 20,
        storage = 1,
        lists = {6}
    }, {
        name = "keyItems",
        category = 8,
        slot = 9,
        storage = 1,
        lists = {10},
        idBase = 0x60
    }, {
        name = "mist",
        category = 12,
        slot = 18,
        storage = 1,
        lists = {}
    }, {
        name = "bazaar",
        category = 13,
        slot = 4,
        storage = 2,
        lists = {}
    }, -- Support: it grows with the rest but it is not a category. Section 14
    -- holds the name, effect and description of Items, Magicks and Technicks,
    -- which are shells pointing at it.
    {
        name = "actions",
        category = -1,
        slot = 32,
        storage = 2,
        lists = {}
    }
}

-- Bring-up switch. Prints one line per boot and per load with what the blob
-- measured: whether it armed, where ammunition really ends, how much pool was
-- taken, and how many entries each section brought FROM THE FILE. That last
-- number is what catches a stale generator, an old .bin copied by deploy, and a
-- clone that never ran. It comes out for release.
local verboseDiagnostics = true

-- Each module is loaded into a FRESH environment table with __index = _G, so
-- reads fall through to the globals and a forgotten `local` cannot leak into
-- _G or into the next module. "t" refuses precompiled bytecode.
local function loadModule(fileName)
    local path = consts.moduleFolder .. fileName .. ".lua"
    local chunk, reason = loadfile(path, "t", setmetatable({
        consts = consts
    }, {
        __index = _G
    }))
    if not chunk then
        print(consts.name .. ": " .. tostring(reason))
        return nil
    end
    return chunk()
end

-- ORDER IS LOAD BEARING, not style. Each module is assembled on its own, so a
-- label only becomes a %symbol% AFTER its module has been assembled. A module
-- that calls or reads another must come later in this list.
--
--   CoreAllocator   owes nothing
--   Bridges         owes nothing
--   Ammunition      owns bpx_ammoend / bpx_ammospan; Section writes them
--   Section         calls alloc/copy, writes the ammunition scalars
--   Layers          calls alloc/copy/fill16
--   Reconcile       calls fill16 and the bridges
--   GambitSort      calls alloc/fill16
--   Apply           calls clone/relink/reserve/adopt/sort; owns bpx_ready
--   Sidecar         calls apply/migrate/copy/fill16
--   Seize           calls copy/fill16/modify
--   MenuLists       reads bpx_ready, calls fill16
--   the rest are leaves: no cross-module reference
--
-- Removing ListGeometry from this list is the bisection switch: layers 0 to 3
-- stay armed and the geometry is left vanilla, so a long list draws wrong but
-- must not crash. That separates "it is the content" from "it is the drawing".
local moduleNames = {
    "CoreAllocator", "Bridges", "Ammunition", "Section", "Layers", "Reconcile", "GambitSort", "Apply", "Sidecar",
    "Seize", "MenuLists", "EquipMask", "Icon", "Description", "ListRange", "ListGeometry", "GambitWindow", "GambitClip",
    "DataPatches"
}

local modules = {}
for _, fileName in ipairs(moduleNames) do
    local module = loadModule(fileName)
    if not module then return end
    modules[#modules + 1] = {
        name = fileName,
        content = module
    }
end

-- Every trampoline, in module order. A patch record carries its own assembly,
-- so the site and the stub it jumps to can never drift apart.
local patches = {}
for _, module in ipairs(modules) do
    for _, patch in ipairs(module.content.patches or {}) do
        patch.module = module.name
        patches[#patches + 1] = patch
    end
end

-- Data patches have no stub, so nothing forces them to travel with assembly.
-- They are groups of records: an immediate rewritten in place, or a
-- MOV reg,[rip+disp32] repointed at one of our own .dq slots.
local dataPatches, ripBases = {}, {}
for _, module in ipairs(modules) do
    for _, group in ipairs(module.content.dataPatches or {}) do dataPatches[#dataPatches + 1] = group end
    for _, group in ipairs(module.content.ripBases or {}) do ripBases[#ripBases + 1] = group end
end

local function reportFailure(format, ...)
    print(consts.name .. ": " .. format:format(...))
    return false
end

local function bytesMatch(address, expected)
    local found = memory.readArray(address, #expected)
    for index = 1, #expected do if found[index] ~= expected[index] then return false end end
    return true
end

-- In a RIP-relative load the displacement differs at every site, so what is
-- checked is the resolved target, not the bytes of the operand.
local function ripTarget(site)
    return site.address + consts.ripLoad.length + memory.readU32(site.address + consts.ripLoad.displacement)
end

local function pointRipAt(site, target)
    memory.writeU32(site.address + consts.ripLoad.displacement,
        (target - (site.address + consts.ripLoad.length)) & 0xFFFFFFFF)
end

-- All or nothing, across every site. One divergent byte and NOTHING is written:
-- a different build or a conflicting mod are the likely causes, and a
-- half-patched game is the hardest failure mode there is to diagnose.
local function everySiteMatches()
    for _, patch in ipairs(patches) do
        if not bytesMatch(patch.address, patch.originalBytes) then
            return reportFailure("modified at 0x%X (%s).", patch.address, patch.module)
        end
    end
    for _, group in ipairs(dataPatches) do
        for _, site in pairs(group.sites) do
            if not bytesMatch(site.address, site.originalBytes) then
                return reportFailure("modified at 0x%X (%s).", site.address, group.name)
            end
        end
    end
    for _, group in ipairs(ripBases) do
        for _, site in ipairs(group.sites) do
            if not (bytesMatch(site.address, site.originalBytes) and ripTarget(site) == group.from) then
                return reportFailure("modified at 0x%X (%s base).", site.address, group.name)
            end
        end
    end
    return true
end

local function zeroRegion(address, bytes)
    local blank = {}
    for index = 1, 0x1000 do blank[index] = 0 end
    while bytes >= 0x1000 do
        memory.writeArray(address, blank)
        address, bytes = address + 0x1000, bytes - 0x1000
    end
    if bytes > 0 then memory.writeArray(address, {table.unpack(blank, 1, bytes)}) end
end

-- ONE allocation: the blob slices the rest itself, because allocExe belongs to
-- the loader. allocExe is also the only allocator guaranteed inside the low
-- 2 GB, and a section's data field is an absolute 32-bit pointer, so nothing
-- here may come from memory.alloc.
local function allocatePool()
    local base = memory.allocExe(consts.poolSize)
    if base == 0 then return nil end
    -- Only the fixed regions are born clean; bpx_alloc zeroes what it hands out.
    zeroRegion(base, consts.pool.free)
    return base
end

local function rowAddress(poolBase, index) return poolBase + consts.pool.rows + (index - 1) * consts.row.stride end

-- Fields copied straight across as u32 with no arithmetic. Adding a plain field
-- to a row is adding one word here.
local plainRowFields = {
    "slot", "storage", "ammunitionBase", "seized", "slack", "linkWide", "iconFrom", "iconTo", "actionBase",
    "actionVanilla", "idBase"
}

local function fillRowTable(poolBase)
    for index, row in ipairs(rows) do
        local at = rowAddress(poolBase, index)
        for _, field in ipairs(plainRowFields) do memory.writeU32(at + consts.row[field], row[field] or 0) end
        memory.writeU32(at + consts.row.category, row.category & 0xFFFFFFFF)
        -- `entries` is an ALLOCATION ceiling, not the section's entryCount. What
        -- goes into entryCount is the FILE's count: bpx_clone does
        -- mov [rdi+0x04], r13d. Here the value only sizes the clone.
        --
        -- Do NOT declare `entries` in the header "so every id is valid". That
        -- was tried and the effect is the opposite of what the mod exists for:
        -- Items with 278 real entries answered 3968 and the list filled with
        -- Potion. See the bpx_clone comment in Section.lua.
        memory.writeU32(at + consts.row.entries, consts.declaredEntries)
        memory.writeU32(at + consts.row.linkOffset, (row.linkOffset or -1) & 0xFFFFFFFF)
        memory.writeU32(at + consts.row.listCount, #row.lists)
        for listIndex, kind in ipairs(row.lists) do
            memory.writeU32(at + consts.row.lists + (listIndex - 1) * 4, kind)
        end
    end
end

-- Every constant the assembly also uses becomes a symbol, so the same number is
-- never written in two languages.
local function publishSymbols(poolBase)
    local gambit = consts.gambit
    local values = {
        bpx_rows = poolBase + consts.pool.rows,
        bpx_present = poolBase + consts.pool.present,
        bpx_maskbuf = poolBase + consts.pool.equipMask,
        bpx_bazaarbuf = poolBase + consts.pool.bazaar,
        bpx_swap = poolBase + consts.pool.swap,
        bpx_swappairs = consts.pool.pairCount,
        bpx_rowcount = #rows,
        bpx_rowstride = consts.row.stride,
        bpx_slots = consts.address.sectionSlots,
        bpx_desc = consts.address.descriptors,
        bpx_lists = consts.address.menuLists,
        bpx_menuinfo = consts.address.menuInfo,
        bpx_battleinfo = consts.address.battleInfo,
        bpx_counts = consts.menuList.counts,
        bpx_syncfn = consts.address.syncMenuList,
        bpx_modifyfn = consts.address.modifyContent,
        bpx_handler = consts.address.contentChildHandler,
        bpx_listhandler = consts.address.cursorListHandler,
        bpx_magic = consts.sectionMagic,
        -- Everything that sizes a buffer, a loop or a descriptor field uses the
        -- ID SPACE, never the declared count: in Key Items the index reaches
        -- 4063 (0x8FDF) because the content starts at 0x8060, and declaring
        -- 3968 here would cut the tail off maxIdCount, the bitfield and the
        -- migration.
        bpx_space = consts.idSpace,
        bpx_space2 = consts.idSpace * 2,
        bpx_flagbytes = consts.idSpace // 8,
        bpx_presentwords = consts.idSpace // 16,
        -- Word counts of the two buffers that are SMALLER than the id space,
        -- so the sidecar can bound each pair type against its own buffer
        -- instead of against the largest one.
        bpx_soldwords = consts.idSpace // 2,
        bpx_flagwords = consts.idSpace // 16,
        bpx_iconmax = consts.maximumIconIndex,
        bpx_catoff = consts.categoryOffset,
        bpx_ammocat = consts.ammunitionCategory,
        bpx_ammocatn = consts.ammunitionCategoryCount,
        bpx_ammofirst = consts.firstAmmunition,
        bpx_blank = consts.emptySlot,
        bpx_slack = consts.allocationSlack,
        bpx_ceiling = consts.shortCeiling,
        bpx_reject = consts.cullReject,
        bpx_maskwords = consts.equipMask.size // 2,
        bpx_bazfield = consts.bazaar.field,
        bpx_bazwords = consts.bazaar.size // 2,
        bpx_bazvanilla = consts.bazaar.vanilla,
        bpx_bazvanwords = consts.bazaar.vanilla // 2,
        -- The globals the gambit pages live in. As symbols rather than
        -- immediates in the assembly, so the address exists once.
        bpx_addr_actionperpage = consts.address.gambitActionPerPage,
        bpx_addr_actionarray = consts.address.gambitActionArray,
        bpx_addr_conditionperpage = consts.address.gambitConditionPerPage,
        bpx_addr_conditionarray = consts.address.gambitConditionArray,
        -- Byte displacement ALREADY MULTIPLIED. The assembler does not resolve
        -- %sym% * 8 inside [reg+...]; that is what brought the whole blob down
        -- once with "Error while parsing assembly ... InvalidAddress".
        bpx_gambit_actionslotoff = gambit.actionSlot * 8,
        bpx_gambit_conditionslotoff = gambit.conditionSlot * 8,
        -- A condition's content id is category 6 << 12 | index. The condition
        -- array stores the FULL id (0x60xx), measured live; the action array
        -- stores a RAW Action index. Two different encodings.
        bpx_gambit_conditionidbase = 0x6000,
        bpx_gambit_actionvanilla = gambit.actionVanilla,
        bpx_gambit_conditionvanilla = gambit.conditionVanilla,
        bpx_gambit_actionmagicksbase = gambit.actionMagicksBase,
        bpx_gambit_actiontechnicksbase = gambit.actionTechnicksBase,
        bpx_gambit_conditionallybase = gambit.conditionAllyBase,
        bpx_gambit_conditionselfbase = gambit.conditionSelfBase,
        bpx_gambit_actionstride = gambit.actionStride,
        bpx_gambit_conditionstride = gambit.conditionStride,
        bpx_gambit_actionpagefield = gambit.actionPageField,
        bpx_gambit_conditionpagefield = gambit.conditionPageField,
        bpx_gambit_actionorderfield = gambit.actionPageField + 1,
        bpx_gambit_conditionorderfield = gambit.conditionPageField + 1,
        bpx_gambit_actionperpage = gambit.actionPerPage,
        bpx_gambit_conditionperpage = gambit.conditionPerPage,
        bpx_gambit_actionpages = gambit.actionPages,
        bpx_gambit_conditionpages = gambit.conditionPages,
        bpx_gambit_vanillafill = gambit.vanillaFill,
        -- The sorter adds vanillaFill and then subtracts a delta on the two
        -- short pages. The assembler resolves a symbol to a number and never
        -- evaluates an expression, so the subtraction is done here.
        bpx_gambit_short5delta = gambit.vanillaFill - gambit.actionShortPage5,
        bpx_gambit_short10delta = gambit.vanillaFill - gambit.actionShortPage10,
        -- The page count comes from consts, never from a literal: with 11 and
        -- 15 written into the assembly, changing actionPages would leave the
        -- sorter distributing over N pages with the buffer sized for another N,
        -- and the symptom would be a write past the buffer, not an error.
        bpx_gambit_actionarraywords = gambit.actionPages * gambit.actionPerPage,
        bpx_gambit_actionarraybytes = gambit.actionPages * gambit.actionPerPage * 2,
        bpx_gambit_conditionarraywords = gambit.conditionPages * gambit.conditionPerPage,
        bpx_gambit_conditionarraybytes = gambit.conditionPages * gambit.conditionPerPage * 2
    }
    for name, value in pairs(values) do
        if not memory.registerSymbol(name, value) then return reportFailure("couldn't register %s.", name) end
    end
    return true
end

-- One assemble per module, in the order of moduleNames. Parsing first means a
-- bad operand names its own file instead of failing at the write, and a label
-- only becomes a %symbol% after its module has been assembled, which is why the
-- order is load bearing.
local function assembleModules()
    local totalBytes = 0
    for _, module in ipairs(modules) do
        local assembly = module.content.assembly
        if assembly then
            local parsed, reason = memory.parse(assembly)
            if not parsed then return reportFailure("bad assembly in %s: %s", module.name, tostring(reason)) end
            local address, size = memory.assemble(assembly, module.content.symbols or {})
            if address == 0 then return reportFailure("couldn't assemble %s.", module.name) end
            totalBytes = totalBytes + size
        end
    end
    if verboseDiagnostics then print(consts.name .. (": blob %d bytes."):format(totalBytes)) end
    return true
end

-- The .dq slots are seeded BEFORE any trampoline exists: if the game entered
-- our code with the allocator zeroed, the clone would fail and the apply would
-- abort.
--
-- top and bottom are born PERMISSIVE. The cull reads them for every list, and
-- between the assemble and the traversal's first visit they would be zero,
-- which would reject every row with a y other than 0.
local function seedModuleData(poolBase)
    local seeds = {
        {"bpx_next", poolBase + consts.pool.free, memory.writeU64},
        {"bpx_end", poolBase + consts.poolSize, memory.writeU64},
        {"bpx_maskptr", poolBase + consts.pool.equipMask - consts.equipMask.field, memory.writeU64},
        {"bpx_bazptr", poolBase + consts.pool.bazaar - consts.bazaar.field, memory.writeU64},
        {"bpx_top", -consts.shortCeiling, memory.writeS32}, {"bpx_bottom", consts.shortCeiling, memory.writeS32},
        -- Until the clone runs, ammunition is the game's own and so is the
        -- behaviour. The span compares with <=, hence the - 1.
        {"bpx_ammoend", consts.vanillaAmmunitionEnd, memory.writeU32},
        {"bpx_ammospan", consts.vanillaAmmunitionEnd - consts.firstAmmunition - 1, memory.writeU32}
    }
    for _, seed in ipairs(seeds) do
        local at = memory.getSymbol(seed[1])
        if at == 0 then return reportFailure("symbol %s did not resolve.", seed[1]) end
        seed[3](at, seed[2])
    end

    -- The slot to text-group map lives in the blob but the truth is Lua's: the
    -- content generator reads consts.descriptionSlots, and having the number in
    -- two places is what produced descriptions in somebody else's group.
    local map = memory.getSymbol("bpx_tagmap")
    if map == 0 then return reportFailure("symbol bpx_tagmap did not resolve.") end
    for index, group in ipairs(consts.descriptionSlots) do memory.writeU64(map + (index - 1) * 8, group) end
    return true
end

-- Writes one data site in any of its four forms: `count` dwords of the same
-- value, one imm32 at `offset`, or a byte sequence with an optional trailing
-- u16 and NOP padding.
local function writeDataSite(site)
    if site.count then
        for index = 0, site.count - 1 do memory.writeU32(site.address + index * 4, site.value) end
        return
    end
    if site.offset then return memory.writeU32(site.address + site.offset, site.value) end
    memory.writeArray(site.address, site.bytes)
    local at = site.address + #site.bytes
    if site.word then
        memory.writeU16(at, site.word)
        at = at + 2
    end
    for index = 0, (site.pad or 0) - 1 do memory.writeU8(at + index, 0x90) end
end

local function writeDataPatches()
    for _, group in ipairs(dataPatches) do for _, site in pairs(group.sites) do writeDataSite(site) end end
    for _, group in ipairs(ripBases) do
        local target = memory.getSymbol(group.to)
        if target == 0 then return reportFailure("symbol %s did not resolve.", group.to) end
        for _, site in ipairs(group.sites) do pointRipAt(site, target) end
    end
    return true
end

-- The point of no return: from here the game enters our code.
local function writeTrampolines()
    for _, patch in ipairs(patches) do
        if memory.assemble(patch.code, patch.address) == 0 then
            return reportFailure("couldn't write the trampoline at 0x%X (%s).", patch.address, patch.module)
        end
    end
    return true
end

-- Read for the log, never for logic. The script runs before the battlepack
-- exists in memory, so at start-up the section pointer table is zeroed; the
-- numbers belong to the blob, in the fileCount it captures inside bpx_clone.
local function printInstallReport(poolBase, note)
    if not verboseDiagnostics then return end
    local counts = {}
    for index, row in ipairs(rows) do
        counts[#counts + 1] = ("%s %d"):format(row.name,
                                  memory.readU32(rowAddress(poolBase, index) + consts.row.fileCount))
    end
    print(consts.name ..
              (": %s | armed %d | ammunition %X..%X | pool %X/%X"):format(note, memory.readU32(
                  memory.getSymbol("bpx_ready")), consts.firstAmmunition,
                  memory.readU32(memory.getSymbol("bpx_ammoend")), memory.readU64(memory.getSymbol("bpx_next")) -
                      poolBase, consts.poolSize))
    print(consts.name .. ": " .. table.concat(counts, " | "))
end

-- The only Lua boundary in the mod, and it is a boundary of TYPE, not of logic:
-- registerSaveHandler calls a Lua function and expects a table to serialise,
-- and a blob does not produce Lua tables. The scan and the apply live in
-- bpx_save / bpx_load; here only pairs are ferried.
local function attachSidecar(poolBase)
    -- memory.execute only accepts a symbol BY NAME in its one-argument form;
    -- the form with a return type and an argument list wants an ADDRESS.
    local pack, unpack = memory.getSymbol("bpx_save"), memory.getSymbol("bpx_load")
    if pack == 0 or unpack == 0 then return reportFailure("bpx_save / bpx_load did not resolve.") end

    local swap = poolBase + consts.pool.swap

    event.registerSaveHandler(consts.sidecarId, function()
        local out = {}
        for index = 0, memory.execute(pack, arg.s32, {}, {}) - 1 do
            out[tostring(memory.readU32(swap + index * 8))] = memory.readU32(swap + index * 8 + 4)
        end
        return out
    end)

    -- A numeric key comes back from JSON as a string.
    event.registerLoadHandler(consts.sidecarId, function(_, data)
        local count = 0
        for key, value in pairs(data or {}) do
            local index = tonumber(key)
            if index and count < consts.pool.pairCount then
                memory.writeU32(swap + count * 8, index)
                memory.writeU32(swap + count * 8 + 4, value)
                count = count + 1
            end
        end
        memory.execute(unpack, arg.void, {arg.s32}, {count})
        printInstallReport(poolBase, ("sidecar %d pairs"):format(count))
    end)

    -- The load handler only fires for a save that carries our key. onSaveLoad
    -- fires for every load, so a save written before the mod existed still gets
    -- its counters adopted and its menu lists rebuilt. bpx_load re-runs
    -- bpx_apply and the reconcile pass, and both are idempotent, so the two
    -- paths overlapping costs one wasted scan and nothing else.
    event.registerEventAsync("onSaveLoad", function() memory.execute(unpack, arg.void, {arg.s32}, {0}) end)
    return true
end

-- Nothing that changes the game runs until everything that can fail has
-- succeeded. Every refusal returns early, so the success line is reached only
-- by a fully armed install.
local function installMod()
    if not everySiteMatches() then return false end

    local poolBase = allocatePool()
    if not poolBase then return reportFailure("couldn't allocate the %X byte pool.", consts.poolSize) end

    fillRowTable(poolBase)
    if not publishSymbols(poolBase) then return false end
    if not assembleModules() then return false end
    if not seedModuleData(poolBase) then return false end

    -- Parse both sides. The assemble above guards a write into memory the game
    -- has never seen; this guards the write over the game's own instructions. A
    -- typo in a patch's code would otherwise fail at the write, with earlier
    -- trampolines already applied.
    for _, patch in ipairs(patches) do
        local valid, reason = memory.parse(patch.code, patch.address)
        if not valid then
            return reportFailure("bad trampoline at 0x%X (%s): %s", patch.address, patch.module, tostring(reason))
        end
    end

    if not writeDataPatches() then return false end
    if not writeTrampolines() then return false end

    -- Handlers come after the trampolines: a save handler registered over a
    -- failed install is a handler reading a block nothing wrote.
    if not attachSidecar(poolBase) then return false end
    event.createFlag(consts.readyFlag, true)

    print(consts.name ..
              (": installed. %d trampolines, %d rows, %d entries in %d ids."):format(#patches, #rows,
                  consts.declaredEntries, consts.idSpace))
    return true
end

installMod()
