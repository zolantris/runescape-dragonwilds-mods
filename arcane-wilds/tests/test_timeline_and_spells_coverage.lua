-- ArcaneWilds - Comprehensive Coverage Tests for timeline_parser, custom_spells, and timeline_runner
local T = require("test_harness")
local Mock = require("ue4ss_mock")
local TimelineParser = require("timeline_parser")
local TimelineRunner = require("timeline_runner")
local CustomSpells = require("custom_spells")

-- ============================================================================
-- Suite 1: timeline_parser.lua
-- ============================================================================
T.Suite("timeline_parser_coverage", function()

T.Test("ParseTiming handles all modes, anchors, units, and invalid tokens", function()
    Mock.Reset()

    local tEmpty = TimelineParser.ParseTiming("")
    T.AssertEq(tEmpty.mode, "abs")
    T.AssertEq(tEmpty.offset, 0.0)

    local tAbs = TimelineParser.ParseTiming("@0.35s")
    T.AssertEq(tAbs.mode, "abs")
    T.AssertNear(tAbs.offset, 0.35, 1e-4)

    local tPlus = TimelineParser.ParseTiming("+0.25s")
    T.AssertEq(tPlus.mode, "sync_start")
    T.AssertEq(tPlus.anchor, "prev")
    T.AssertNear(tPlus.offset, 0.25, 1e-4)

    local tAmp = TimelineParser.ParseTiming("&")
    T.AssertEq(tAmp.mode, "sync_start")
    T.AssertEq(tAmp.anchor, "prev")
    T.AssertEq(tAmp.offset, 0.0)

    local tAmpOff = TimelineParser.ParseTiming("&-0.05")
    T.AssertEq(tAmpOff.mode, "sync_start")
    T.AssertEq(tAmpOff.anchor, "prev")
    T.AssertNear(tAmpOff.offset, -0.05, 1e-4)

    local tAmpPrevOff = TimelineParser.ParseTiming("&prev+0.15")
    T.AssertEq(tAmpPrevOff.mode, "sync_start")
    T.AssertEq(tAmpPrevOff.anchor, "prev")
    T.AssertNear(tAmpPrevOff.offset, 0.15, 1e-4)

    local tAmpPrev = TimelineParser.ParseTiming("&prev")
    T.AssertEq(tAmpPrev.mode, "sync_start")
    T.AssertEq(tAmpPrev.anchor, "prev")
    T.AssertEq(tAmpPrev.offset, 0.0)

    local tAmpIdOff = TimelineParser.ParseTiming("&Slash1+0.2")
    T.AssertEq(tAmpIdOff.mode, "sync_start")
    T.AssertEq(tAmpIdOff.anchor, "id")
    T.AssertEq(tAmpIdOff.anchorId, "slash1")
    T.AssertNear(tAmpIdOff.offset, 0.2, 1e-4)

    local tAmpId = TimelineParser.ParseTiming("&Slash1")
    T.AssertEq(tAmpId.mode, "sync_start")
    T.AssertEq(tAmpId.anchor, "id")
    T.AssertEq(tAmpId.anchorId, "slash1")
    T.AssertEq(tAmpId.offset, 0.0)

    local tGt = TimelineParser.ParseTiming(">")
    T.AssertEq(tGt.mode, "after_end")
    T.AssertEq(tGt.anchor, "lane")

    local tGtOff = TimelineParser.ParseTiming(">-0.12")
    T.AssertEq(tGtOff.mode, "after_end")
    T.AssertEq(tGtOff.anchor, "lane")
    T.AssertNear(tGtOff.offset, -0.12, 1e-4)

    local tGtPrevOff = TimelineParser.ParseTiming(">prev+0.1")
    T.AssertEq(tGtPrevOff.mode, "after_end")
    T.AssertEq(tGtPrevOff.anchor, "prev")
    T.AssertNear(tGtPrevOff.offset, 0.1, 1e-4)

    local tGtLaneOff = TimelineParser.ParseTiming(">lane-0.05")
    T.AssertEq(tGtLaneOff.mode, "after_end")
    T.AssertEq(tGtLaneOff.anchor, "lane")
    T.AssertNear(tGtLaneOff.offset, -0.05, 1e-4)

    local tGtIdOff = TimelineParser.ParseTiming(">Slash1-0.1")
    T.AssertEq(tGtIdOff.mode, "after_end")
    T.AssertEq(tGtIdOff.anchor, "id")
    T.AssertEq(tGtIdOff.anchorId, "slash1")
    T.AssertNear(tGtIdOff.offset, -0.1, 1e-4)

    local tGtPrev = TimelineParser.ParseTiming(">prev")
    T.AssertEq(tGtPrev.anchor, "prev")

    local tGtLane = TimelineParser.ParseTiming(">lane")
    T.AssertEq(tGtLane.anchor, "lane")

    local tGtId = TimelineParser.ParseTiming(">Slash1")
    T.AssertEq(tGtId.anchor, "id")
    T.AssertEq(tGtId.anchorId, "slash1")

    local tPlain = TimelineParser.ParseTiming("0.45")
    T.AssertEq(tPlain.mode, "abs")
    T.AssertNear(tPlain.offset, 0.45, 1e-4)

    local tBad = TimelineParser.ParseTiming("nonsense")
    T.AssertEq(tBad.mode, "abs")
    T.AssertNotNil(tBad.parseWarning)
end)

T.Test("ParseCueLine covers all cue options, patterns, vectors, ranges, and generic cue type", function()
    Mock.Reset()

    local nilCue, err = TimelineParser.ParseCueLine("anim", "")
    T.AssertNil(nilCue)
    T.AssertNotNil(err)

    local isCue, ct, dt = TimelineParser.ClassifyKey("unknownkey", "@0 | foo")
    T.AssertFalse(isCue)
    T.AssertNil(ct)
    T.AssertNil(dt)

    -- Generic "cue" key with mapped subtype and unknown subtype
    local c1 = TimelineParser.ParseCueLine("cue", "weaponanim | @0.1 | AM_Swing | id=w1 | rate=1.5 | start=0.05 | dur=auto | slot=rightArm | section=SecA | blendIn=0.1 | blendOut=0.2 | loop=2 | stopAll=true | syncTo=leader | attach=weapon | socket=hand_r | offset=10 | rot=45 | scale=2 | size=100,200,300 | pattern=ring:8:250 | vol=0.8 | pitch=1.2 | allowUnsafeSpawn=true | scaleWithSpeed=false | trackImpact=true | impactTimeout=3.5 | asset=AM_Override | customExtra=hello")
    T.AssertEq(c1.type, "anim")
    T.AssertEq(c1.asset, "AM_Override")
    T.AssertEq(c1.id, "w1")
    T.AssertEq(c1.params.target, "weapon_right")
    T.AssertNear(c1.params.rate, 1.5, 1e-4)
    T.AssertTrue(c1.params.durAuto)
    T.AssertEq(c1.params.slot, "rightArm")
    T.AssertEq(c1.params.section, "SecA")
    T.AssertNear(c1.params.blendIn, 0.1, 1e-4)
    T.AssertNear(c1.params.blendOut, 0.2, 1e-4)
    T.AssertEq(c1.params.loop, 2)
    T.AssertTrue(c1.params.stopAll)
    T.AssertEq(c1.params.syncTo, "leader")
    T.AssertEq(c1.params.offset.X, 10)
    T.AssertEq(c1.params.offset.Y, 10)
    T.AssertEq(c1.params.rot.Yaw, 45)
    T.AssertEq(c1.params.scale.X, 2)
    T.AssertEq(c1.params.pattern.kind, "ring")
    T.AssertEq(c1.params.pattern.count, 8)
    T.AssertEq(c1.params.customextra, "hello")

    local c2 = TimelineParser.ParseCueLine("cue", "customtype | @0 | MyAsset | offset=1,2,3 | rot=10,20,30 | pattern=line:5:120")
    T.AssertEq(c2.type, "customtype")
    T.AssertEq(c2.params.offset.Z, 3)
    T.AssertEq(c2.params.rot.Pitch, 10)
    T.AssertEq(c2.params.rot.Roll, 30)
    T.AssertEq(c2.params.pattern.kind, "line")

    -- Hit cue with all combat & CC params
    local cHit = TimelineParser.ParseCueLine("hit", "@0.2 | target=player | radius=350 | cone=120 | maxTargets=4 | dmg=50-20 | scale=staff | dmgScale=staff | class=magic | force=300 | stun=1.5 | root=2.0 | pushback=400 | launchZ=180 | slow=0.4:3.0 | slowDuration=2.5 | slowMultiplier=0.5 | interrupt=false | ge=GE_Dmg | vfx=NS_Hit | sfx=SW_Hit | innerRadius=50 | outerRadius=300 | falloff=1.5 | dur=0.5 | pattern=arc:5:200:90")
    T.AssertEq(cHit.type, "hit")
    T.AssertEq(cHit.params.dmgMin, 20)
    T.AssertEq(cHit.params.dmgMax, 50)
    T.AssertEq(cHit.params.dmgScale, "staff")
    T.AssertEq(cHit.params.damageClass, "magic")
    T.AssertNear(cHit.params.stun, 1.5, 1e-4)
    T.AssertNear(cHit.params.root, 2.0, 1e-4)
    T.AssertNear(cHit.params.pushback, 400, 1e-4)
    T.AssertNear(cHit.params.launchZ, 180, 1e-4)
    T.AssertNear(cHit.params.slowDuration, 2.5, 1e-4)
    T.AssertNear(cHit.params.slowMultiplier, 0.5, 1e-4)
    T.AssertFalse(cHit.params.interrupt)
    T.AssertEq(cHit.params.pattern.kind, "arc")

    -- Hit cue with single dmg, slow scalar, dmgMin/dmgMax, point pattern, chainstrike params, vfxFloat/vfxVec
    local cChain = TimelineParser.ParseCueLine("chainstrike", "@0 | NS_Bolt | dmg=42 | dmgMin=30 | dmgMax=60 | slow=1.5 | pattern=point | range=900 | requireLock=false | los=false | skill=magic | baseStrikes=2 | levelsPerStrike=15 | maxStrikes=8 | interval=0.12 | chainRadius=500 | preferUnique=false | vfxFloat=Scale:0.5;Width:0.2 | vfxVec=Color:1,0.5,0")
    T.AssertEq(cChain.params.dmgMin, 30)
    T.AssertEq(cChain.params.dmgMax, 60)
    T.AssertNear(cChain.params.slowDuration, 1.5, 1e-4)
    T.AssertEq(cChain.params.pattern.kind, "point")
    T.AssertEq(cChain.params.range, 900)
    T.AssertFalse(cChain.params.requireLock)
    T.AssertFalse(cChain.params.los)
    T.AssertEq(cChain.params.baseStrikes, 2)
    T.AssertEq(#cChain.params.vfxFloats, 2)
    T.AssertEq(#cChain.params.vfxVecs, 1)

    -- Invalid dmg range
    local cBadDmg = TimelineParser.ParseCueLine("hit", "@0 | dmg=notanumber")
    T.AssertNil(cBadDmg.params.dmgMin)
end)

T.Test("ParseJsonCue covers all JSON types, timing objects, patterns, ranges, and CC fields", function()
    Mock.Reset()

    local cErr1, e1 = TimelineParser.ParseJsonCue("not_a_table")
    T.AssertNil(cErr1)
    T.AssertNotNil(e1)

    local cErr2, e2 = TimelineParser.ParseJsonCue({})
    T.AssertNil(cErr2)
    T.AssertNotNil(e2)

    -- Test all JSON timing variants
    local cT1 = TimelineParser.ParseJsonCue({ type = "vfx", at = 0.5, asset = "NS_A", offset = 5, rot = 90, scale = 1.5, pattern = "ring:4:100" })
    T.AssertEq(cT1.timing.mode, "abs")
    T.AssertNear(cT1.timing.offset, 0.5, 1e-4)
    T.AssertEq(cT1.params.offset.X, 5)
    T.AssertEq(cT1.params.rot.Yaw, 90)
    T.AssertEq(cT1.params.scale.Y, 1.5)

    local cT2 = TimelineParser.ParseJsonCue({ type = "vfx", at = { after = "lane", offset = 0.1 }, offset = "1,2,3", rot = "10,20,30", pattern = { kind = "line", count = 3, step = 100 } })
    T.AssertEq(cT2.timing.mode, "after_end")
    T.AssertEq(cT2.timing.anchor, "lane")
    T.AssertEq(cT2.params.pattern.kind, "line")

    local cT3 = TimelineParser.ParseJsonCue({ type = "vfx", at = { after = "prev" }, offset = { 7 }, rot = { 45 }, pattern = { kind = "arc", count = 4, radius = 150, arcDeg = 90 } })
    T.AssertEq(cT3.timing.anchor, "prev")
    T.AssertEq(cT3.params.offset.Z, 7)
    T.AssertEq(cT3.params.rot.Yaw, 45)
    T.AssertEq(cT3.params.pattern.kind, "arc")

    local cT4 = TimelineParser.ParseJsonCue({ type = "vfx", at = { syncWith = "prev" }, offset = { 1, 2, 3 }, rot = { 5, 10, 15 }, pattern = { kind = "point" } })
    T.AssertEq(cT4.timing.mode, "sync_start")
    T.AssertEq(cT4.timing.anchor, "prev")
    T.AssertEq(cT4.params.pattern.kind, "point")

    local cT5 = TimelineParser.ParseJsonCue({ type = "vfx", at = { syncWith = "c1", offset = 0.2 }, offset = { x = 4, y = 5, z = 6 }, rot = { pitch = 1, yaw = 2, roll = 3 }, pattern = 123 })
    T.AssertEq(cT5.timing.anchor, "id")
    T.AssertEq(cT5.timing.anchorId, "c1")
    T.AssertEq(cT5.params.offset.X, 4)
    T.AssertEq(cT5.params.rot.Roll, 3)
    T.AssertNil(cT5.params.pattern)

    local cT6 = TimelineParser.ParseJsonCue({ type = "vfx", at = { mode = "abs", offset = 0.3, anchor = "prev", anchorId = "x" } })
    T.AssertEq(cT6.timing.mode, "abs")
    T.AssertNear(cT6.timing.offset, 0.3, 1e-4)

    local cT7, w7 = TimelineParser.ParseJsonCue({ type = "vfx", at = true })
    T.AssertEq(cT7.timing.mode, "abs")
    T.AssertNotNil(w7)

    -- Test all JSON hit/CC/anim fields
    local cFull = TimelineParser.ParseJsonCue({
        type = "hit",
        id = "h1",
        target = "player",
        rate = 1.2,
        start = 0.1,
        duration = "auto",
        slot = "upperBody",
        section = "S1",
        blendIn = 0.1,
        blendOut = 0.2,
        loop = 2,
        stopAll = true,
        syncTo = "c1",
        attach = "socket",
        socket = "hand_r",
        scale = "staff",
        damageScaling = "staff",
        size = { 10, 20, 30 },
        volume = 0.7,
        pitch = 1.1,
        radius = 250,
        cone = 90,
        maxTargets = 5,
        damage = { 40, 20 },
        damageMin = 25,
        damageMax = 55,
        class = "magic",
        damageClass = "fire",
        force = 200,
        stun = 1.0,
        stunDuration = 1.2,
        root = 1.5,
        rootDuration = 1.8,
        snare = 2.0,
        pushback = 300,
        launchZ = 150,
        slow = { multiplier = 0.4, duration = 2.5 },
        slowDuration = 3.0,
        slowMultiplier = 0.35,
        interrupt = false,
        ge = "GE_Test",
        vfx = "NS_Test",
        sfx = "SW_Test",
        innerRadius = 50,
        outerRadius = 250,
        falloff = 1.2,
        allowUnsafeSpawn = true,
        scaleWithSpeed = false,
        trackImpact = true,
        impactTimeout = 2.0,
        range = 800,
        requireLock = true,
        los = true,
        skill = "magic",
        baseStrikes = 2,
        levelsPerStrike = 10,
        maxStrikes = 6,
        interval = 0.15,
        chainRadius = 400,
        preferUnique = true,
    })
    T.AssertEq(cFull.params.dmgMin, 25)
    T.AssertEq(cFull.params.dmgMax, 55)
    T.AssertEq(cFull.params.damageClass, "fire")
    T.AssertNear(cFull.params.slowDuration, 3.0, 1e-4)
    T.AssertNear(cFull.params.slowMultiplier, 0.35, 1e-4)

    -- Test alternate damage/slow/knockback/knockup/dmgScale shapes
    local cAlt1 = TimelineParser.ParseJsonCue({ type = "hit", damage = 50, slow = 2.0, knockback = 100, knockup = 50, dmgScale = "none" })
    T.AssertEq(cAlt1.params.dmgMin, 50)
    T.AssertEq(cAlt1.params.dmgMax, 50)
    T.AssertNear(cAlt1.params.slowDuration, 2.0, 1e-4)
    T.AssertNear(cAlt1.params.pushback, 100, 1e-4)
    T.AssertNear(cAlt1.params.launchZ, 50, 1e-4)

    local cAlt2 = TimelineParser.ParseJsonCue({ type = "hit", damage = "10..30", slow = "0.5:4.0" })
    T.AssertEq(cAlt2.params.dmgMin, 10)
    T.AssertEq(cAlt2.params.dmgMax, 30)
    T.AssertNear(cAlt2.params.slowMultiplier, 0.5, 1e-4)
    T.AssertNear(cAlt2.params.slowDuration, 4.0, 1e-4)

    local cAlt3 = TimelineParser.ParseJsonCue({ type = "hit", damage = { min = 15 }, slow = "2.5" })
    T.AssertEq(cAlt3.params.dmgMin, 15)
    T.AssertEq(cAlt3.params.dmgMax, 15)
    T.AssertNear(cAlt3.params.slowDuration, 2.5, 1e-4)

    local cAlt4 = TimelineParser.ParseJsonCue({ type = "hit", damage = true })
    T.AssertNil(cAlt4.params.dmgMin)
end)

T.Test("CompileLegacyDef, BuildTimeline warnings, and Serialize* round-trips", function()
    Mock.Reset()

    -- Empty legacy def
    T.AssertEq(#TimelineParser.CompileLegacyDef(nil), 0)
    T.AssertEq(#TimelineParser.CompileLegacyDef({}), 0)

    -- Full legacy def with actor, sfx, vfx, montage, hit, extra spell
    local legacyDef = {
        name = "LegacyFull",
        montage = "AM_Swing",
        spawnActor = "/Game/BP_Test.BP_Test_C",
        allowUnsafeSpawn = true,
        sfx = "SW_Boom",
        vfx = "NS_Boom",
        spinHitbox = true,
        hitDelaySec = 0.2,
        hitRadius = 300,
        hitDamageMin = 40,
        hitDamageMax = 80,
        damageSpell = "DA_Spell_AoE",
        extraAoEDelaySec = 0.3,
    }
    local legacyCues = TimelineParser.CompileLegacyDef(legacyDef)
    T.AssertEq(#legacyCues, 6)

    -- BuildTimeline warnings: duplicate id, unknown &anchor, unknown >anchor, >prev, syncTo found & missing, invalid overlapPolicy
    local tl, warns = TimelineParser.BuildTimeline({
        name = "WarnTest",
        overlapPolicy = "bogus_policy",
        rawCues = {
            { cueType = "anim", rawVal = "@0 | AM_1 | id=dup", defaultTarget = "player" },
            { cueType = "vfx", rawVal = "&missing | NS_1 | id=dup | syncTo=dup", defaultTarget = "player" },
            { cueType = "sfx", rawVal = ">missing | SW_1 | syncTo=nope", defaultTarget = "player" },
            { cueType = "sfx", rawVal = ">prev | SW_2", defaultTarget = "player" },
        }
    })
    T.AssertNotNil(tl)
    T.AssertEq(tl.overlapPolicy, "replace")
    T.AssertTrue(#warns >= 4)

    -- SerializeTiming all branches
    T.AssertEq(TimelineParser.SerializeTiming(nil), "@0")
    T.AssertEq(TimelineParser.SerializeTiming({ mode = "abs", offset = 0.25 }), "@0.25")
    T.AssertEq(TimelineParser.SerializeTiming({ mode = "sync_start", anchor = "prev", offset = 0 }), "&")
    T.AssertEq(TimelineParser.SerializeTiming({ mode = "sync_start", anchor = "prev", offset = 0.1 }), "&+0.1")
    T.AssertEq(TimelineParser.SerializeTiming({ mode = "sync_start", anchor = "id", anchorIdRaw = "a1", offset = -0.05 }), "&a1-0.05")
    T.AssertEq(TimelineParser.SerializeTiming({ mode = "after_end", anchor = "lane", offset = 0 }), ">")
    T.AssertEq(TimelineParser.SerializeTiming({ mode = "after_end", anchor = "prev", offset = 0.2 }), ">prev+0.2")
    T.AssertEq(TimelineParser.SerializeTiming({ mode = "after_end", anchor = "id", anchorIdRaw = "a1", offset = 0 }), ">a1")
    T.AssertEq(TimelineParser.SerializeTiming({ mode = "unknown" }), "@0")

    -- SerializeCue & SerializeSpell
    T.AssertEq(TimelineParser.SerializeCue(nil), "")
    T.AssertEq(TimelineParser.SerializeSpell(nil), "")

    local cTargetAnim = TimelineParser.ParseCueLine("anim", "@0 | AM_Hit", "targets")
    T.AssertContains(TimelineParser.SerializeCue(cTargetAnim), "TargetAnim")

    local cCustom = TimelineParser.ParseCueLine("cue", "mycustom | @0 | AssetX")
    T.AssertContains(TimelineParser.SerializeCue(cCustom), "Cue")

    local cRich = TimelineParser.ParseCueLine("hit", "@0.1 | id=h1 | slot=upper | section=S1 | rate=1.5 | start=0.1 | dur=0.5 | blendIn=0.1 | blendOut=0.2 | loop=2 | stopAll=true | syncTo=a1 | attach=world | socket=root | offset=1,2,3 | rot=4,5,6 | size=10,20,30 | pattern=ring:4:100 | vol=0.5 | pitch=1.2 | radius=200 | cone=90 | maxTargets=3 | dmg=10..20 | scale=staff | class=magic | force=100 | stun=1 | root=1 | pushback=50 | launchZ=50 | slow=0.5:2 | interrupt=false | ge=GE_1 | vfx=NS_1 | sfx=SW_1 | innerRadius=10 | outerRadius=100 | falloff=1 | allowUnsafeSpawn=true | scaleWithSpeed=false | trackImpact=true | impactTimeout=2 | range=500 | requireLock=false | los=false | skill=magic | baseStrikes=2 | levelsPerStrike=10 | maxStrikes=5 | interval=0.1 | chainRadius=300 | preferUnique=false | vfxFloat=A:1 | vfxVec=B:1,2,3")
    local serRich = TimelineParser.SerializeCue(cRich)
    T.AssertContains(serRich, "dmg=10..20")
    T.AssertContains(serRich, "slow=0.5:2")
    T.AssertContains(serRich, "requireLock=false")
    T.AssertContains(serRich, "los=false")

    local spellDef = {
        name = "FullSerSpell",
        suppressBaseSpell = true,
        category = "Air",
        speed = 1.5,
        clamp = true,
        runeCost = "air",
        runeCount = 3,
        displayName = "Full Ser Spell",
        requiredSkill = "Attack",
        requiredMagicLevel = 20,
        scaleWithStaff = true,
        damageScaling = "staff",
        staffBaselineTier = 2,
        staffTierStep = 0.15,
        staffBonus = "tier3:1.2",
        timelineDuration = 2.0,
        stepAdvanceAt = 0.8,
        cancelOnRelease = true,
        overlapPolicy = "parallel",
        scaleTimelineWithSpeed = false,
        rawCues = {
            { cueType = "anim", rawVal = "@0 | AM_Wep", defaultTarget = "weapon_right" },
            { cueType = "vfx", rawVal = "@0 | NS_Vfx | scale=2,2,2 | requireLock=true | los=true", defaultTarget = "player" },
            { cueType = "hit", rawVal = "@0.2 | dmg=25", defaultTarget = "player" },
        }
    }
    local serialized = TimelineParser.SerializeSpell(spellDef)
    T.AssertContains(serialized, "[FullSerSpell]")
    T.AssertContains(serialized, "BaseSpell        = none")
    T.AssertContains(serialized, "WeaponAnim")
    T.AssertContains(serialized, "OverlapPolicy    = parallel")
    T.AssertContains(serialized, "ScaleTimelineWithSpeed = false")

    -- Also test non-suppressed baseSpell + unlockedByDefault=false
    local spellDef2 = {
        name = "BaseSerSpell",
        baseSpell = "DA_Spell_Primary_Air_01",
        unlockedByDefault = false,
    }
    local ser2 = TimelineParser.SerializeSpell(spellDef2)
    T.AssertContains(ser2, "BaseSpell        = DA_Spell_Primary_Air_01")
    T.AssertContains(ser2, "UnlockedByDefault = false")
end)

end)
