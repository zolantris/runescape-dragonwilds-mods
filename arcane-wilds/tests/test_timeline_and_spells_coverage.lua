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

-- ============================================================================
-- Suite 2: custom_spells.lua
-- ============================================================================
T.Suite("custom_spells_coverage", function()

local function safeName(o)
    if not o then return "" end
    local ok, n = pcall(function() return o:GetFullName() end)
    return (ok and n) or tostring(o)
end

local function extractShort(full)
    if not full then return "" end
    local a = full:match(":([^:]+)$") or full
    local b = a:match("%.([^%.]+)$") or a
    return (b:match("/([^/]+)$") or b)
end

local function makeTArray(items)
    return {
        ForEach = function(_, cb)
            for i, v in ipairs(items) do
                cb(i, { get = function() return v end })
            end
        end
    }
end

T.Test("FindAssetByKeywordOnDemand covers subsystem lightning, scoring, montage paths, and cache", function()
    Mock.Reset()
    CustomSpells.ClearCache()

    -- 1. LightningSubsystem CDO path
    local vfxAsset = Mock.MakeUObject("NiagaraSystem /Game/VFX/NS_Lightning_Strike.NS_Lightning_Strike")
    local cdo = Mock.MakeUObject("Default__ALightning", {
        TriggerDamageVFX = Mock.MakeUObject("NiagaraComponent", { Asset = vfxAsset })
    })
    local lightCls = Mock.MakeUObject("Class /Script/Dominion.Lightning", {
        GetDefaultObject = function() return cdo end
    })
    Mock.RegisterClassInstance("LightningSubsystem", Mock.MakeUObject("LightningSubsystem", {
        LoadedLightningClass = lightCls
    }))
    local found1 = CustomSpells.FindAssetByKeywordOnDemand("NiagaraSystem", "lightning", safeName)
    T.AssertEq(found1, vfxAsset)
    -- Cached hit
    T.AssertEq(CustomSpells.FindAssetByKeywordOnDemand("NiagaraSystem", "lightning", safeName), vfxAsset)

    -- 2. Fallback to FindAllOf("Lightning")
    Mock.Reset()
    CustomSpells.ClearCache()
    local vfx2 = Mock.MakeUObject("NiagaraSystem /Game/VFX/NS_Storm_Bolt.NS_Storm_Bolt")
    Mock.RegisterClassInstance("Lightning", Mock.MakeUObject("ALightning_1", {
        TriggerDamageVFX = Mock.MakeUObject("NiagaraComponent", { Asset = vfx2 })
    }))
    T.AssertEq(CustomSpells.FindAssetByKeywordOnDemand("NiagaraSystem", "storm", safeName), vfx2)

    -- 3. AnimMontage direct greatsword path
    Mock.Reset()
    CustomSpells.ClearCache()
    local gsMont = Mock.MakeUObject("AnimMontage /Game/Art/Animation/PlayerM/Greatsword/AM_PlayerM_Attack_2H_Greatsword_Secondary.AM_PlayerM_Attack_2H_Greatsword_Secondary")
    Mock.RegisterPath("/Game/Art/Animation/PlayerM/Greatsword/AM_PlayerM_Attack_2H_Greatsword_Secondary.AM_PlayerM_Attack_2H_Greatsword_Secondary", gsMont)
    T.AssertEq(CustomSpells.FindAssetByKeywordOnDemand("AnimMontage", "greatsword", safeName), gsMont)

    -- 4. FindAllOf + ScoreVfxCandidate (default__ skipped, rain penalized, strike boosted, telegraph penalized, weather keyword fallback)
    Mock.Reset()
    CustomSpells.ClearCache()
    local badCdo = Mock.MakeUObject("Default__NS_Lightning")
    local rainVfx = Mock.MakeUObject("NiagaraSystem /Game/VFX/NS_Rain_Lightning_Telegraph")
    local goodVfx = Mock.MakeUObject("NiagaraSystem /Game/VFX/NS_Lightning_Impact")
    local sparkVfx = Mock.MakeUObject("NiagaraSystem /Game/VFX/NS_Electric_Spark")
    Mock.RegisterClassInstance("NiagaraSystem", badCdo)
    Mock.RegisterClassInstance("NiagaraSystem", rainVfx)
    Mock.RegisterClassInstance("NiagaraSystem", goodVfx)
    Mock.RegisterClassInstance("NiagaraSystem", sparkVfx)
    T.AssertEq(CustomSpells.FindAssetByKeywordOnDemand("NiagaraSystem", "lightning", safeName), goodVfx)
    -- Weather keyword fallback ("thunder" matches "spark" via WEATHER_KEYWORDS)
    Mock.Reset()
    CustomSpells.ClearCache()
    Mock.RegisterClassInstance("NiagaraSystem", sparkVfx)
    T.AssertEq(CustomSpells.FindAssetByKeywordOnDemand("NiagaraSystem", "thunder", safeName), sparkVfx)

    -- 5. Full path lookup + LoadAsset fallback + negative cache
    local directVfx = Mock.MakeUObject("NiagaraSystem /Game/VFX/NS_Direct.NS_Direct")
    Mock.RegisterPath("/Game/VFX/NS_Direct.NS_Direct", directVfx)
    T.AssertEq(CustomSpells.FindAssetByKeywordOnDemand("NiagaraSystem", "/Game/VFX/NS_Direct.NS_Direct", safeName), directVfx)
    T.AssertNil(CustomSpells.FindAssetByKeywordOnDemand("NiagaraSystem", "nonexistent_xyz", safeName))
    T.AssertNil(CustomSpells.FindAssetByKeywordOnDemand("NiagaraSystem", "nonexistent_xyz", safeName))
end)

T.Test("ParseJsonDefinitions and ParseDefinitions cover all JSON and INI fields and error paths", function()
    Mock.Reset()

    -- Empty / invalid JSON
    local emptyDefs, emptyErr = CustomSpells.ParseJsonDefinitions("")
    T.AssertNil(emptyErr)
    T.AssertNotNil(emptyDefs)

    local _, errNotObj = CustomSpells.ParseJsonDefinitions("123")
    T.AssertNotNil(errNotObj)

    local _, errNoSpells = CustomSpells.ParseJsonDefinitions('{"schemaVersion": 1, "foo": 1}')
    T.AssertNotNil(errNoSpells)

    -- spells as array
    local arrDefs, arrErr = CustomSpells.ParseJsonDefinitions('{"schemaVersion":1,"spells":[{"name":"ArrSpell","baseSpell":"none","vfx":"NS_A","runeCost":{"type":"air","count":2},"autoTarget":{"range":600,"cone":90},"requiredSkill":"Magic:25","timelineDuration":"auto"}]}')
    T.AssertNil(arrErr)
    T.AssertNotNil(arrDefs["arrspell"])
    T.AssertEq(arrDefs["arrspell"].runeCost, "air")
    T.AssertEq(arrDefs["arrspell"].runeCount, 2)
    T.AssertEq(arrDefs["arrspell"].autoTargetRange, 600)
    T.AssertEq(arrDefs["arrspell"].requiredMagicLevel, 25)
    T.AssertFalse(arrDefs["arrspell"].unlockedByDefault)

    -- spells as array with all fields
    local rootArr, rootErr = CustomSpells.ParseJsonDefinitions('{"schemaVersion":1,"spells":[{"name":"RootArrSpell","vfx":"NS_B","runeCost":"fire","runeCount":3,"timelineDuration":1.5,"stepAdvanceAt":0.5,"cancelOnRelease":true,"overlapPolicy":"parallel","scaleTimelineWithSpeed":false,"autoTargetRange":500,"autoTargetCone":60,"requiredSkill":"Attack","requiredMagicLevel":10,"unlockedByDefault":true,"scaleWithStaff":true,"damageScaling":"staff","staffBaselineTier":2,"staffTierStep":0.2,"staffBonus":"t3:1.3","displayName":"Root Arr","category":"Fire","speed":1.2,"clamp":true,"sfx":"SW_B","montage":"AM_B","skipMontage":false,"spawnActor":"BP_B","allowUnsafeSpawn":true,"spinHitbox":true,"hitRadius":300,"hitDamageMin":20,"hitDamageMax":40,"hitDelaySec":0.1,"hitVfx":"NS_H","hitSfx":"SW_H","damageSpell":"DA_AoE","extraAoEDelaySec":0.2,"damageMode":"direct","suppressDirectHealth":false,"damageGE":"GE_B","damageClass":"melee","damageForce":200,"floatieOffsetZ":80,"forceFloatie":true,"bridgeBlueprint":"/Game/BP_Bridge","impactAoE":"DA_Imp","impactLightning":"lightning","impactVfx":"NS_Imp","impactSfx":"SW_Imp","impactDamageMin":50,"impactDamageMax":90,"impactRadius":250}]}')
    T.AssertNil(rootErr)
    T.AssertNotNil(rootArr["rootarrspell"])
    T.AssertEq(rootArr["rootarrspell"].displayName, "Root Arr")
    T.AssertEq(rootArr["rootarrspell"].impactRadius, 250)

    -- Legacy INI with all keys
    local ini = [[
# comment
[IniFullSpell]
BaseSpell = none
SuppressBaseSpell = true
Category = Air
VFX = NS_Ini # inline comment
SFX = SW_Ini
Montage = AM_Ini
Speed = 1.4
Clamp = true
RuneCost = air
RuneCount = 2
TimelineDuration = auto
StepAdvanceAt = 0.4
CancelOnRelease = true
OverlapPolicy = parallel
ScaleTimelineWithSpeed = false
AutoTargetRange = 700
AutoTargetCone = 110
ImpactAoE = DA_Imp
ImpactLightning = lightning
ImpactVfx = NS_Imp
ImpactSfx = SW_Imp
ImpactDamageMin = 30
ImpactDamageMax = 60
ImpactRadius = 320
SpawnActor = BP_Ini
AllowUnsafeSpawn = true
SkipMontage = false
SpinHitbox = true
HitRadius = 350
HitDamageMin = 25
HitDamageMax = 55
HitDelaySec = 0.15
HitVfx = NS_Hit
HitSfx = SW_Hit
DamageSpell = DA_Extra
ExtraAoEDelaySec = 0.25
DamageMode = direct
SuppressDirectHealth = false
DamageGE = GE_Ini
DamageClass = magic
DamageForce = 250
FloatieOffsetZ = 95
ForceFloatie = true
BridgeBlueprint = /Game/BP_Bridge
RequiredMagicLevel = 15
RequiredSkill = Attack:20
UnlockedByDefault = false
DisplayName = Ini Full
ScaleWithStaff = true
DamageScaling = staff
StaffBaselineTier = 1
StaffTierStep = 0.15
StaffBonus = t2:1.1
]]
    local iniDefs = CustomSpells.ParseDefinitions(ini)
    local d = iniDefs["inifullspell"]
    T.AssertNotNil(d)
    T.AssertEq(d.category, "Air")
    T.AssertEq(d.requiredSkill, "Attack")
    T.AssertEq(d.requiredMagicLevel, 20)
    T.AssertEq(d.displayName, "Ini Full")
end)

T.Test("BuildCustomRegistryEntries covers category fallback, specials probe, montage extraction, runes, and impact/hit fields", function()
    Mock.Reset()
    CustomSpells.ClearCache()

    local montObj = Mock.MakeUObject("AnimMontage /Game/AM_Extracted.AM_Extracted")
    local playMontMod = Mock.MakeUObject("SpellModule_PlayMontage /Game/Mod1", { Montage = montObj })
    local baseSpellObj = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Air_01.DA_Spell_Primary_Air_01", {
        Modules = {
            Modules = makeTArray({ { Module = playMontMod } })
        }
    })
    local runeObj = Mock.MakeUObject("ItemData /Game/DA_Rune_Air.DA_Rune_Air")
    local vfxObj = Mock.MakeUObject("NiagaraSystem /Game/NS_Hit.NS_Hit")
    local sfxObj = Mock.MakeUObject("SoundWave /Game/SW_Hit.SW_Hit")
    Mock.RegisterClassInstance("NiagaraSystem", vfxObj)
    Mock.RegisterClassInstance("SoundWave", sfxObj)
    Mock.RegisterClassInstance("PlayerController", Mock.MakeUObject("PlayerController_0"))

    local spellRegistry = {
        ["da_spell_primary_air_01"] = {
            spellObj = baseSpellObj,
            categoryTag = "Air",
            shortName = "DA_Spell_Primary_Air_01",
            fullName = safeName(baseSpellObj),
            costItems = { { itemData = runeObj, itemName = "DA_Rune_Air", count = 1 } }
        }
    }

    local defs = {
        ["catfallback"] = {
            name = "CatFallback", nameLower = "catfallback",
            category = "Air", runeCost = "air", runeCount = 2,
            vfx = "da_spell_primary_air_01",
            impactAoE = "DA_Spell_Primary_Air_01",
            impactLightning = "/Game/NS_Hit.NS_Hit",
            impactVfx = "/Game/NS_Hit.NS_Hit",
            impactSfx = "/Game/SW_Hit.SW_Hit",
            impactDamageMin = 40, impactDamageMax = 80, impactRadius = 300,
            spinHitbox = true, hitDamageMin = 30, hitDamageMax = 60, hitRadius = 350,
            hitVfx = "NS_Hit", hitSfx = "SW_Hit",
            rawCues = {}
        },
        ["suppresspc"] = {
            name = "SuppressPC", nameLower = "suppresspc",
            suppressBaseSpell = true,
            vfx = "NS_Hit",
            rawCues = {}
        }
    }
    local entries = CustomSpells.BuildCustomRegistryEntries(defs, spellRegistry, {}, { air = runeObj }, safeName, extractShort)
    T.AssertNotNil(entries["catfallback"])
    T.AssertEq(entries["catfallback"].montageObj, montObj)
    T.AssertEq(entries["catfallback"].costItems[1].count, 2)
    T.AssertTrue(entries["catfallback"].spinHitbox)
    T.AssertNotNil(entries["suppresspc"])
end)

T.Test("ArmProjectileImpactAoE and TickProjectileImpactAoE track actor and fire AoE + VFX + SFX + damage", function()
    Mock.Reset()
    CustomSpells.ClearCache()

    local spawnedVfx = 0
    local playedSfx = 0
    local triggeredAbility = 0
    local radialDmgCalls = 0

    Mock.RegisterPath("/Script/Niagara.Default__NiagaraFunctionLibrary", Mock.MakeUObject("Default__NiagaraFunctionLibrary", {
        SpawnSystemAtLocation = function() spawnedVfx = spawnedVfx + 1 end
    }))
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        PlaySoundAtLocation = function() playedSfx = playedSfx + 1 end,
        ApplyRadialDamage = function() radialDmgCalls = radialDmgCalls + 1 end,
    }))
    Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", Mock.MakeUObject("Default__DominionRuntimeBlueprintLibrary", {
        TriggerModularAbilityForPlayer = function() triggeredAbility = triggeredAbility + 1 end
    }))

    local playMontMod = Mock.MakeUObject("SpellModule_PlayMontage_0", { bShouldBlockMovement = true, MaxMovementSpeedDuringMontage = 0 })
    local aoeSpell = Mock.MakeUObject("DominionSpellData /Game/DA_AoE.DA_AoE", {
        Modules = { Modules = makeTArray({ { Module = playMontMod } }) }
    })
    local lightVfx = Mock.MakeUObject("NiagaraSystem /Game/NS_Light.NS_Light")
    local impVfx = Mock.MakeUObject("NiagaraSystem /Game/NS_Imp.NS_Imp")
    local impSfx = Mock.MakeUObject("SoundWave /Game/SW_Imp.SW_Imp")
    Mock.RegisterPath("/Game/NS_Light.NS_Light", lightVfx)
    Mock.RegisterPath("/Game/NS_Imp.NS_Imp", impVfx)
    Mock.RegisterPath("/Game/SW_Imp.SW_Imp", impSfx)

    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_0", {
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end
    })
    local projActor = Mock.MakeUObject("BP_SpellProjectile_0", {
        K2_GetActorLocation = function() return { X = 500, Y = 0, Z = 50 } end
    })
    local combatMagic = Mock.MakeUObject("CombatMagicComp", { CurrentSpellActor = projActor })
    local state = { SpellRegistry = { ["da_aoe"] = { spellObj = aoeSpell } } }
    local entry = {
        shortName = "StormBolt",
        impactAoEName = "DA_AoE",
        impactLightningName = "/Game/NS_Light.NS_Light",
        impactVfxName = "/Game/NS_Imp.NS_Imp",
        impactSfxName = "/Game/SW_Imp.SW_Imp",
        impactDamageMin = 50,
        impactDamageMax = 75,
        impactRadius = 350
    }

    CustomSpells.ArmProjectileImpactAoE(state, pawn, entry, safeName, extractShort)
    T.AssertNotNil(state.PendingImpactAoE)

    -- Tick 1: projectile still flying
    CustomSpells.TickProjectileImpactAoE(state, pawn, combatMagic, {})
    T.AssertNotNil(state.PendingImpactAoE)
    T.AssertTrue(state.PendingImpactAoE.sawActor)
    T.AssertEq(state.PendingImpactAoE.lastKnownLoc.X, 500)

    -- Tick 2: projectile impacted (CurrentSpellActor = nil) -> fires AoE!
    combatMagic.CurrentSpellActor = nil
    CustomSpells.TickProjectileImpactAoE(state, pawn, combatMagic, {})
    T.AssertNil(state.PendingImpactAoE)
    T.AssertEq(triggeredAbility, 1)
    T.AssertEq(spawnedVfx, 2)
    T.AssertEq(playedSfx, 1)
    T.AssertEq(radialDmgCalls, 1)
    T.AssertFalse(playMontMod.bShouldBlockMovement)
end)

T.Test("PlayEntryMontageOnPawn and StopForcedMontage manage RootMotionMode cleanly", function()
    Mock.Reset()

    local playedRate = nil
    local animInst = Mock.MakeUObject("AnimInstance_0", {
        RootMotionMode = 3,
        Montage_Play = function(_, mont, rate) playedRate = rate; return 1.0 end
    })
    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_0", {
        Mesh = Mock.MakeUObject("SkeletalMeshComponent_0", {
            GetAnimInstance = function() return animInst end
        })
    })
    local mont = Mock.MakeUObject("AnimMontage /Game/AM_Greatsword_Special.AM_Greatsword_Special", {
        RateScale = 2.0,
        bEnableRootMotionTranslation = true,
        bEnableRootMotionRotation = true
    })
    Mock.RegisterPath("/Game/AM_Greatsword_Special.AM_Greatsword_Special", mont)

    local state = {}
    local entry = {
        montageName = "AM_Greatsword_Special",
        customDef = { montage = "/Game/AM_Greatsword_Special.AM_Greatsword_Special" }
    }
    T.AssertTrue(CustomSpells.PlayEntryMontageOnPawn(pawn, entry, 2.0, state))
    T.AssertNear(playedRate, 1.35, 1e-4) -- greatsword clamped to 1.35
    T.AssertEq(mont.RateScale, 1.0)
    T.AssertFalse(mont.bEnableRootMotionTranslation)

    -- Simulate StopForcedMontage restoring saved RootMotionMode
    state._SavedRootMotionMode = 3
    animInst.RootMotionMode = 1
    CustomSpells.StopForcedMontage(state, pawn)
    T.AssertEq(animInst.RootMotionMode, 3)
    T.AssertNil(state.LastForcedMontageObj)

    -- skipMontage returns false
    T.AssertFalse(CustomSpells.PlayEntryMontageOnPawn(pawn, { customDef = { skipMontage = true } }, 1.0, state))
end)

T.Test("ApplyDominionBlueprintDamage covers Tier 1 bridge, Tier 2 health fallback, floaties, and damage classes", function()
    Mock.Reset()
    CustomSpells.ClearCache()

    local floatieCalls = 0
    Mock.RegisterClassInstance("DamageFloatiesSubsystem", Mock.MakeUObject("DamageFloatiesSubsystem_0", {
        DisplayDamage = function() floatieCalls = floatieCalls + 1 end
    }))

    local hp = 100
    local hComp = Mock.MakeUObject("HealthComp_0", {
        GetAuthoritativeHealth = function() return hp end,
        DecreaseHealth = function(_, amt) hp = hp - amt end
    })
    local dComp = Mock.MakeUObject("DamageComp_0", {
        bShowDamageFloaties = false,
        SetCanShowDamageFloaties = function(self, v) self.bShowDamageFloaties = v end
    })
    local enemy = Mock.MakeUObject("DominionAICharacter_0", {
        GetAiHealthComponent = function() return hComp end,
        GetDamageComponent = function() return dComp end
    })
    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_0")

    -- Tier 2 fallback (no bridge loaded)
    local ok2, trace2 = CustomSpells.ApplyDominionBlueprintDamage(enemy, pawn, 25, { X = 10, Y = 0, Z = 0 }, { X = 0, Y = 0, Z = 0 }, { shortName = "TestSword", customDef = { damageClass = "melee" } }, function() end)
    T.AssertTrue(ok2)
    T.AssertEq(hp, 75)
    T.AssertTrue(dComp.bShowDamageFloaties)
    T.AssertEq(floatieCalls, 1)
    T.AssertContains(trace2, "HealthFallback")

    -- Tier 1 bridge CDO
    CustomSpells.ClearCache()
    local bridgeCalls = 0
    local bridgeCdo = Mock.MakeUObject("Default__BFL_ArcaneWildsDamage_C", {
        ApplyArcaneWildsDamage = function() bridgeCalls = bridgeCalls + 1; hp = hp - 30; return true end
    })
    Mock.RegisterPath("/Game/Mods/ArcaneWilds/BFL_ArcaneWildsDamage.Default__BFL_ArcaneWildsDamage_C", bridgeCdo)
    local ok1, trace1 = CustomSpells.ApplyDominionBlueprintDamage(enemy, pawn, 30, { X = 10, Y = 0, Z = 0 }, { X = 0, Y = 0, Z = 0 }, { shortName = "TestBolt", customDef = { damageClass = "ranged", forceDamageFloatie = true } }, function() end)
    T.AssertTrue(ok1)
    T.AssertEq(bridgeCalls, 1)
    T.AssertEq(floatieCalls, 2)
    T.AssertContains(trace1, "BPBridge")
end)

T.Test("TriggerCustomPresentation, ExecuteHitPulse, ApplyGameplayEffectByName, and ClearAllCrowdControl", function()
    Mock.Reset()
    CustomSpells.ClearCache()

    local spawnedActor = false
    local vfxCount = 0
    local sfxCount = 0
    local trigCount = 0
    local geCount = 0
    local impulseCount = 0

    Mock.RegisterPath("/Script/Niagara.Default__NiagaraFunctionLibrary", Mock.MakeUObject("Default__NiagaraFunctionLibrary", {
        SpawnSystemAtLocation = function() vfxCount = vfxCount + 1 end
    }))
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        PlaySoundAtLocation = function() sfxCount = sfxCount + 1 end,
        BeginDeferredActorSpawnFromClass = function() return Mock.MakeUObject("SpawnedActor_0") end,
        FinishSpawningActor = function() spawnedActor = true end,
    }))
    Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", Mock.MakeUObject("Default__DominionRuntimeBlueprintLibrary", {
        TriggerModularAbilityForPlayer = function() trigCount = trigCount + 1 end
    }))

    local geCls = Mock.MakeUObject("Class /Game/GE_Burn.GE_Burn_C")
    Mock.RegisterPath("/Game/GE_Burn.GE_Burn_C", geCls)
    local actorCls = Mock.MakeUObject("Class /Game/BP_Actor.BP_Actor_C")
    Mock.RegisterClassInstance("Class", actorCls)
    local extraSpell = Mock.MakeUObject("DominionSpellData /Game/DA_Extra.DA_Extra", {
        Modules = { Modules = makeTArray({ { Module = Mock.MakeUObject("SpellModule_PlayMontage_1", { Montage = Mock.MakeUObject("AM_1") }) } }) }
    })
    Mock.RegisterPath("/Game/DA_Extra.DA_Extra", extraSpell)

    local hp = 100
    local moveComp = Mock.MakeUObject("CharMove_0", {
        MaxWalkSpeed = 400,
        StopMovementImmediately = function() end,
        AddImpulse = function() impulseCount = impulseCount + 1 end
    })
    local enemy = Mock.MakeUObject("DominionAICharacter_Enemy1", {
        K2_GetActorLocation = function() return { X = 100, Y = 0, Z = 0 } end,
        HealthComponent = Mock.MakeUObject("HealthComp_1", {
            GetLocalHealth = function() return hp end,
            ModifyAuthoritativeHealth = function(_, delta) hp = hp + delta end
        }),
        CharacterMovement = moveComp,
        GameplayEffectsComponent = Mock.MakeUObject("GEComp_1", {
            InstantiateGameplayEffect = function() return "handle1" end,
            ApplyGameplayEffect = function() geCount = geCount + 1; return true end
        }),
        SetAttacksDisabled = function() end,
        SetMovementDisabled = function() end,
    })
    Mock.RegisterClassInstance("DominionAICharacter", enemy)

    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_0", {
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })

    local hitVfx = Mock.MakeUObject("NiagaraSystem /Game/NS_Spin.NS_Spin")
    local hitSfx = Mock.MakeUObject("SoundWave /Game/SW_Spin.SW_Spin")
    Mock.RegisterPath("/Game/NS_Spin.NS_Spin", hitVfx)
    Mock.RegisterPath("/Game/SW_Spin.SW_Spin", hitSfx)

    local entry = {
        shortName = "SpinTest",
        isCustomSpell = true,
        spinHitbox = true,
        hitRadius = 400,
        hitDamageMin = 20,
        hitDamageMax = 20,
        hitDelaySec = 0.0,
        hitVfxObj = hitVfx,
        hitSfxObj = hitSfx,
        customVfxObj = hitVfx,
        customSfxObj = hitSfx,
        customDef = {
            spawnActor = "BP_Actor",
            allowUnsafeSpawn = true,
            damageGE = "/Game/GE_Burn.GE_Burn_C",
            damageSpell = "/Game/DA_Extra.DA_Extra",
            extraAoEDelaySec = 0.0,
            damageClass = "none"
        }
    }

    CustomSpells.TriggerCustomPresentation(pawn, entry, safeName, {})
    T.AssertTrue(spawnedActor)
    T.AssertEq(trigCount, 1)
    T.AssertEq(geCount, 1)
    T.AssertTrue(vfxCount >= 2)
    T.AssertTrue(sfxCount >= 2)

    -- ExecuteHitPulse with cone, maxTargets, vfx, sfx, GE, and CC (slow via MaxWalkSpeed + pushback via AddImpulse)
    local hitCount = CustomSpells.ExecuteHitPulse(
        pawn, { X = 0, Y = 0, Z = 0 }, { Pitch = 0, Yaw = 0, Roll = 0 },
        { radius = 300, cone = 90, maxTargets = 1, dmgMin = 15, dmgMax = 15, vfx = "/Game/NS_Spin.NS_Spin", sfx = "/Game/SW_Spin.SW_Spin", ge = "/Game/GE_Burn.GE_Burn_C", stun = 1.0, root = 1.0, slowDuration = 2.0, slowMultiplier = 0.5, pushback = 300 },
        entry, safeName, function() end, {}
    )
    T.AssertEq(hitCount, 1)
    T.AssertEq(impulseCount, 1)
    T.AssertNear(moveComp.MaxWalkSpeed, 200, 1e-4)

    -- ClearAllCrowdControl restores MaxWalkSpeed
    CustomSpells.ClearAllCrowdControl(function() end)
    T.AssertNear(moveComp.MaxWalkSpeed, 400, 1e-4)
end)

T.Test("Additional custom_spells edge paths: delayed hitbox, impact hitting AI, bridge FindFirstOf, FindObjectFast", function()
    Mock.Reset()
    CustomSpells.ClearCache()

    -- FindObjectFast exported wrapper
    local obj = Mock.MakeUObject("AnimMontage /Game/AM_Fast.AM_Fast")
    Mock.RegisterPath("/Game/AM_Fast.AM_Fast", obj)
    local fObj, fFull, fShort = CustomSpells.FindObjectFast("/Game/AM_Fast.AM_Fast")
    T.AssertEq(fObj, obj)
    T.AssertEq(fShort, "AM_Fast")
    -- Cached hit
    T.AssertEq(CustomSpells.FindObjectFast("/Game/AM_Fast.AM_Fast"), obj)

    -- GetDamageBridgeCDO via FindFirstOf fallback
    local bridgeInst = Mock.MakeUObject("BP_ArcaneWildsDamageBridge_C_0")
    Mock.RegisterClassInstance("BP_ArcaneWildsDamageBridge_C", bridgeInst)
    local bCdo = CustomSpells.GetDamageBridgeCDO({ customDef = { bridgeBlueprint = "/Game/MissingBridge" } })
    T.AssertEq(bCdo, bridgeInst)

    -- Delayed hitbox + extraAoEDelaySec > 0 + impact hitting an actual AI
    local hp = 100
    local enemy = Mock.MakeUObject("DominionAICharacter_ImpEnemy", {
        K2_GetActorLocation = function() return { X = 100, Y = 0, Z = 0 } end,
        AiDamageComponent = Mock.MakeUObject("AiDmgComp", { bShowDamageFloaties = true }),
        HealthComponent = Mock.MakeUObject("HComp", {
            GetAuthoritativeHealth = function() return hp end,
            DecreaseHealth = function(_, amt) hp = hp - amt end
        })
    })
    Mock.RegisterClassInstance("DominionAICharacter", enemy)
    Mock.RegisterClassInstance("Character", enemy)

    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_0", {
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })

    local delayedEntry = {
        shortName = "DelayedSpin",
        isCustomSpell = true,
        spinHitbox = true,
        hitRadius = 400,
        hitDamageMin = 10,
        hitDamageMax = 20,
        hitDelaySec = 0.05,
        customDef = { damageSpell = "/Game/MissingSpell", extraAoEDelaySec = 0.05 }
    }
    CustomSpells.TriggerCustomPresentation(pawn, delayedEntry, safeName, {})
    T.AssertTrue(hp < 100)

    -- Impact AoE hitting actual enemy
    local state = { SpellRegistry = {} }
    local impEntry = { shortName = "ImpHit", impactDamageMin = 15, impactDamageMax = 25, impactRadius = 300 }
    CustomSpells.ArmProjectileImpactAoE(state, pawn, impEntry, safeName, extractShort)
    state.PendingImpactAoE.sawActor = true
    local hpBefore = hp
    CustomSpells.TickProjectileImpactAoE(state, pawn, nil, {})
    T.AssertTrue(hp < hpBefore)
end)

end)

-- ============================================================================
-- Suite 3: timeline_runner.lua + final custom_spells.lua edge cases
-- ============================================================================
T.Suite("timeline_runner_coverage", function()

local function safeName(o)
    if not o then return "" end
    local ok, n = pcall(function() return o:GetFullName() end)
    return (ok and n) or tostring(o)
end

local function makeTArray(items)
    return {
        ForEach = function(_, cb)
            for i, v in ipairs(items) do
                cb(i, { get = function() return v end })
            end
        end
    }
end

local function registerCoreClasses()
    local classes = {
        "/Script/CoreUObject.Class",
        "/Script/Engine.AnimMontage",
        "/Script/Engine.AnimSequenceBase",
        "/Script/Niagara.NiagaraSystem",
        "/Script/Engine.SoundBase",
        "/Script/Dominion.DominionSpellData",
        "/Script/Engine.MaterialInterface",
        "/Script/Engine.Actor",
        "/Script/Engine.CameraShakeBase",
        "/Script/Dominion.DominionAICharacter",
    }
    local map = {}
    for _, path in ipairs(classes) do
        local cls = Mock.MakeUObject("Class " .. path)
        Mock.RegisterPath(path, cls)
        map[path] = cls
    end
    Mock.RegisterPath("/Script/Engine.Default__KismetMathLibrary", Mock.MakeUObject("Default__KismetMathLibrary", {
        ClassIsChildOf = function(_, testCls, parentCls)
            if not testCls or not parentCls then return false end
            local pName = parentCls:GetFullName() or ""
            return testCls._parentClassName and pName:find(testCls._parentClassName, 1, true) ~= nil
        end
    }))
    return map
end

local function isAName(substr)
    return function(_, c)
        if not c then return false end
        local n = c:GetFullName() or ""
        return n:find(substr, 1, true) ~= nil
    end
end

T.Test("InspectPlayerAnimSlotsAndMontages logs slots, weapons, and active montage metadata", function()
    Mock.Reset()
    local logs = {}
    local logFn = function(m) table.insert(logs, m) end

    local mgr = Mock.MakeUObject("PlayerAnimationManager_0", {
        LegSlotName = FName("Legs"),
        PelvisSlotName = FName("Pelvis"),
        SpineSlotName = FName("UpperBody"),
        HeadSlotName = FName("Head"),
        CurvesSlotName = FName("Curves"),
        RightArmSlotName = FName("RightArm"),
        LeftArmSlotName = FName("LeftArm"),
    })
    local rMesh = Mock.MakeUObject("SkeletalMeshComponent_RightWep")
    local lMesh = Mock.MakeUObject("SkeletalMeshComponent_LeftWep")
    local rActor = Mock.MakeUObject("HeldWepRight", { GetMesh = function() return rMesh end })
    local lActor = Mock.MakeUObject("HeldWepLeft", { MeshComponent = lMesh })
    local equipComp = Mock.MakeUObject("PlayerEquipmentComponent_0", {
        GetHeldEquipmentActorRight = function() return rActor end,
        HeldEquipmentActorLeft = lActor,
    })
    local curMont = Mock.MakeUObject("AnimMontage /Game/AM_Active.AM_Active", {
        SequenceLength = 1.25,
        SlotAnimTracks = makeTArray({ { SlotName = FName("UpperBody") } }),
        CompositeSections = makeTArray({ { SectionName = FName("Default") } }),
    })
    local animInst = Mock.MakeUObject("AnimInstance_0", {
        GetCurrentActiveMontage = function() return curMont end
    })
    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_0", {
        PlayerAnimationManager = mgr,
        PlayerEquipmentComponent = equipComp,
        Mesh = Mock.MakeUObject("SkeletalMeshComponent_Player", {
            GetAnimInstance = function() return animInst end
        })
    })

    TimelineRunner.InspectPlayerAnimSlotsAndMontages(pawn, logFn)
    local joined = table.concat(logs, "\n")
    T.AssertContains(joined, "RightArmSlotName=RightArm")
    T.AssertContains(joined, "AM_Active")
    T.AssertContains(joined, "UpperBody")
end)

T.Test("LoadVfxCatalogFile and ExportLoadedVfxFile categorize all VFX buckets and merge with existing file", function()
    Mock.Reset()
    local tmpDir = os.getenv("TEMP") or os.getenv("TMP") or "."
    local tmpPath = tmpDir .. "/aw_test_vfx_catalog_" .. tostring(math.floor(os.clock() * 100000)) .. ".txt"

    local ok, err = pcall(function()
        -- Seed existing file
        local f = io.open(tmpPath, "w")
        T.AssertNotNil(f)
        f:write("# comment\nNS_OldFire = /Game/VFX/NS_OldFire.NS_OldFire\n")
        f:close()

        -- Register LightningSubsystem + NiagaraSystems for all 8 buckets + DominionSpellData + SpellVFXActor
        local trigVfx = Mock.MakeUObject("NiagaraSystem /Game/VFX/NS_Lightning_Strike.NS_Lightning_Strike")
        local teleVfx = Mock.MakeUObject("NiagaraSystem /Game/VFX/NS_Lightning_Telegraph.NS_Lightning_Telegraph")
        local trigSfx = Mock.MakeUObject("SoundWave /Game/SFX/SW_Thunder.SW_Thunder")
        local cdo = Mock.MakeUObject("Default__ALightning", {
            TriggerDamageVFX = Mock.MakeUObject("NC1", { Asset = trigVfx }),
            TelegraphDamageVFX = Mock.MakeUObject("NC2", { Asset = teleVfx }),
            TriggerDamageSound = trigSfx,
        })
        Mock.RegisterClassInstance("LightningSubsystem", Mock.MakeUObject("LightningSubsystem_0", {
            LoadedLightningClass = Mock.MakeUObject("Class /Game/BP_Lightning.BP_Lightning_C", {
                GetDefaultObject = function() return cdo end
            })
        }))

        local sampleVfx = {
            "NiagaraSystem /Game/VFX/NS_Fire_Burst.NS_Fire_Burst",
            "NiagaraSystem /Game/VFX/NS_Ice_Wave.NS_Ice_Wave",
            "NiagaraSystem /Game/VFX/NS_Wind_Gust.NS_Wind_Gust",
            "NiagaraSystem /Game/VFX/NS_Earth_Rock.NS_Earth_Rock",
            "NiagaraSystem /Game/VFX/NS_Magic_Impact.NS_Magic_Impact",
            "NiagaraSystem /Game/VFX/NS_Misc_Sparkle.NS_Misc_Sparkle",
            "NiagaraSystem /Engine/VFX/NS_SkipEngine.NS_SkipEngine",
        }
        for _, fn in ipairs(sampleVfx) do
            Mock.RegisterClassInstance("NiagaraSystem", Mock.MakeUObject(fn))
        end

        local vfxActorCls = Mock.MakeUObject("BlueprintGeneratedClass /Game/VFX/BP_SpellVFX_Beam.BP_SpellVFX_Beam_C")
        Mock.RegisterClassInstance("DominionSpellData", Mock.MakeUObject("DominionSpellData /Game/DA_Sp.DA_Sp", {
            Modules = { Modules = makeTArray({ { Module = Mock.MakeUObject("Mod1", { SpellVFXActorClass = vfxActorCls }) } }) }
        }))
        Mock.RegisterClassInstance("SpellVFXActor", Mock.MakeUObject("BP_SpellVFX_Orb /Game/VFX/BP_SpellVFX_Orb.BP_SpellVFX_Orb"))

        local logs = {}
        local lookup, total, added = TimelineRunner.ExportLoadedVfxFile(tmpPath, function(m) table.insert(logs, m) end, {
            ns_existing = "/Game/VFX/NS_Existing.NS_Existing"
        })
        T.AssertTrue(total >= 10)
        T.AssertTrue(added >= 8)
        T.AssertNotNil(lookup["ns_fire_burst"])
        T.AssertNotNil(lookup["ns_oldfire"])

        -- Re-read via LoadVfxCatalogFile
        local reloaded = TimelineRunner.LoadVfxCatalogFile(tmpPath)
        T.AssertNotNil(reloaded["ns_ice_wave"])
        T.AssertNotNil(reloaded["ns_wind_gust"])
    end)

    pcall(os.remove, tmpPath)
    if not ok then error(err) end
end)

T.Test("ExecuteCueOnGameThread covers anim (player/weapon/actor/targets/dynamic/single-node/skeleton), vfx, sfx, actor, decal, shake, hit, and cancel", function()
    Mock.Reset()
    CustomSpells.ClearCache()
    TimelineRunner.ClearValidationCache()
    local cls = registerCoreClasses()

    local counts = {
        montPlay = 0, dynPlay = 0, singlePlay = 0, syncFollow = 0, jumpSec = 0,
        stopSlot = 0, montStop = 0, vfxAtt = 0, vfxLoc = 0, vfxDeact = 0, vfxDestroy = 0,
        sfx2d = 0, sfxAtt = 0, sfxLoc = 0, sfxFade = 0,
        actorSafe = 0, actorUnsafe = 0, actorAttach = 0, actorDestroy = 0,
        decal = 0, shake = 0, hitPulse = 0
    }

    local skelA = Mock.MakeUObject("Skeleton /Game/SK_Player.SK_Player")
    local skelB = Mock.MakeUObject("Skeleton /Game/SK_Monster.SK_Monster")

    local animInst = Mock.MakeUObject("AnimInstance_Player", {
        CurrentSkeleton = skelA,
        Montage_Play = function() counts.montPlay = counts.montPlay + 1; return 0.6 end,
        Montage_JumpToSection = function() counts.jumpSec = counts.jumpSec + 1 end,
        Montage_IsPlaying = function() return false end,
        Montage_Stop = function() counts.montStop = counts.montStop + 1 end,
        MontageSync_Follow = function() counts.syncFollow = counts.syncFollow + 1 end,
        PlaySlotAnimationAsDynamicMontage = function()
            counts.dynPlay = counts.dynPlay + 1
            return Mock.MakeUObject("AnimMontage_Dyn", { SequenceLength = 0.5 })
        end,
        StopSlotAnimation = function() counts.stopSlot = counts.stopSlot + 1 end,
    })

    local wepMesh = Mock.MakeUObject("SkeletalMeshComponent_Wep", {
        GetAnimInstance = function() return nil end,
        PlayAnimation = function() counts.singlePlay = counts.singlePlay + 1 end,
        SetPlayRate = function() end,
    })
    local wepActor = Mock.MakeUObject("HeldWep", {
        GetMesh = function() return wepMesh end,
        K2_GetActorLocation = function() return { X = 10, Y = 5, Z = 50 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })

    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_0", {
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
        Mesh = Mock.MakeUObject("SkeletalMeshComponent_Player", {
            GetAnimInstance = function() return animInst end
        }),
        PlayerAnimationManager = Mock.MakeUObject("PlayerAnimationManager_0", {
            RightArmSlotName = FName("RightArm")
        }),
        PlayerEquipmentComponent = Mock.MakeUObject("PlayerEquipmentComponent_0", {
            GetHeldEquipmentActorRight = function() return wepActor end,
            GetHeldEquipmentActorLeft = function() return wepActor end,
        })
    })

    -- Enemy for targets/nearest_enemy
    local enemy = Mock.MakeUObject("DominionAICharacter_E1", {
        IsA = isAName("DominionAICharacter"),
        K2_GetActorLocation = function() return { X = 200, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 180, Roll = 0 } end,
        Mesh = Mock.MakeUObject("SkeletalMeshComponent_Enemy", {
            GetAnimInstance = function() return animInst end
        })
    })
    Mock.RegisterClassInstance("DominionAICharacter", enemy)

    -- Assets
    local montGood = Mock.MakeUObject("AnimMontage /Game/AM_Good.AM_Good", {
        IsA = isAName("AnimMontage"),
        Skeleton = skelA,
        SequenceLength = 0.6,
        GetFirstAnimReference = function() return Mock.MakeUObject("AnimSequence /Game/AS_Good", { Skeleton = skelA, SequenceLength = 0.5 }) end
    })
    local montBadSkel = Mock.MakeUObject("AnimMontage /Game/AM_BadSkel.AM_BadSkel", {
        IsA = isAName("AnimMontage"),
        Skeleton = skelB,
    })
    local vfxGood = Mock.MakeUObject("NiagaraSystem /Game/NS_Good.NS_Good", {
        IsA = isAName("NiagaraSystem"),
    })
    local sfxGood = Mock.MakeUObject("SoundWave /Game/SW_Good.SW_Good", {
        IsA = isAName("SoundBase"),
    })
    local actorCls = Mock.MakeUObject("BlueprintGeneratedClass /Game/BP_Prop.BP_Prop_C", {
        IsA = isAName("CoreUObject.Class"),
        _parentClassName = "Engine.Actor"
    })
    local matGood = Mock.MakeUObject("Material /Game/M_Decal.M_Decal", {
        IsA = isAName("MaterialInterface"),
    })
    local shakeCls = Mock.MakeUObject("BlueprintGeneratedClass /Game/CS_Shake.CS_Shake_C", {
        IsA = isAName("CoreUObject.Class"),
        _parentClassName = "CameraShakeBase"
    })

    Mock.RegisterPath("/Game/AM_Good.AM_Good", montGood)
    Mock.RegisterPath("/Game/AM_BadSkel.AM_BadSkel", montBadSkel)
    Mock.RegisterPath("/Game/NS_Good.NS_Good", vfxGood)
    Mock.RegisterPath("/Game/SW_Good.SW_Good", sfxGood)
    Mock.RegisterPath("/Game/BP_Prop.BP_Prop_C", actorCls)
    Mock.RegisterPath("/Game/M_Decal.M_Decal", matGood)
    Mock.RegisterPath("/Game/CS_Shake.CS_Shake_C", shakeCls)

    local makeVfxComp = function()
        return Mock.MakeUObject("NiagaraComponent_0", {
            SetForceLocalPlayerEffect = function() end,
            SetForceSolo = function() end,
            SetRelativeScale3D = function() end,
            SetWorldScale3D = function() end,
            SetVariableFloat = function() end,
            SetVariableVec3 = function() end,
            Deactivate = function() counts.vfxDeact = counts.vfxDeact + 1 end,
            K2_DestroyComponent = function() counts.vfxDestroy = counts.vfxDestroy + 1 end,
        })
    end
    local makeAudioComp = function()
        return Mock.MakeUObject("AudioComponent_0", {
            FadeOut = function() counts.sfxFade = counts.sfxFade + 1 end,
        })
    end
    local makeSpawnedActor = function()
        return Mock.MakeUObject("SpawnedProp_0", {
            K2_GetActorLocation = function() return { X = 50, Y = 0, Z = 0 } end,
            K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
            Mesh = Mock.MakeUObject("SkeletalMeshComponent_Prop", { GetAnimInstance = function() return animInst end }),
            K2_AttachToComponent = function() counts.actorAttach = counts.actorAttach + 1 end,
            K2_DestroyActor = function() counts.actorDestroy = counts.actorDestroy + 1 end,
        })
    end

    Mock.RegisterPath("/Script/Niagara.Default__NiagaraFunctionLibrary", Mock.MakeUObject("Default__NiagaraFunctionLibrary", {
        SpawnSystemAttached = function() counts.vfxAtt = counts.vfxAtt + 1; return makeVfxComp() end,
        SpawnSystemAtLocation = function() counts.vfxLoc = counts.vfxLoc + 1; return makeVfxComp() end,
    }))
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        SpawnSound2D = function() counts.sfx2d = counts.sfx2d + 1; return makeAudioComp() end,
        SpawnSoundAttached = function() counts.sfxAtt = counts.sfxAtt + 1; return makeAudioComp() end,
        SpawnSoundAtLocation = function() counts.sfxLoc = counts.sfxLoc + 1; return makeAudioComp() end,
        BeginDeferredActorSpawnFromClass = function() counts.actorUnsafe = counts.actorUnsafe + 1; return makeSpawnedActor() end,
        FinishSpawningActor = function() end,
        SpawnDecalAtLocation = function() counts.decal = counts.decal + 1; return Mock.MakeUObject("DecalComp_0") end,
        PlayWorldCameraShake = function() counts.shake = counts.shake + 1 end,
    }))

    local customSpellsMock = {
        FindObjectFast = CustomSpells.FindObjectFast,
        FindAssetByKeywordOnDemand = CustomSpells.FindAssetByKeywordOnDemand,
        GetDamageBridgeCDO = function() return nil end,
        ExecuteHitPulse = function() counts.hitPulse = counts.hitPulse + 1; return 1, { { actor = enemy, loc = { X = 200, Y = 0, Z = 0 } } } end,
    }

    local def = {
        name = "MegaTimeline",
        overlapPolicy = "ignore",
        cancelOnRelease = true,
        stepAdvanceAt = 0.5,
        rawCues = {
            { cueType = "anim", rawVal = "@0 | /Game/AM_Good.AM_Good | id=lead | section=Sec1 | dur=0.4", defaultTarget = "player" },
            { cueType = "anim", rawVal = "&lead | /Game/AM_Good.AM_Good | slot=rightArm | syncTo=lead | dur=0.4", defaultTarget = "player" },
            { cueType = "anim", rawVal = "& | /Game/AM_BadSkel.AM_BadSkel", defaultTarget = "player" },
            { cueType = "anim", rawVal = "& | /Game/AM_Good.AM_Good", defaultTarget = "weapon_right" },
            { cueType = "anim", rawVal = "& | /Game/AM_Good.AM_Good | radius=500", defaultTarget = "targets" },
            { cueType = "actor", rawVal = "@0 | /Game/BP_Prop.BP_Prop_C | id=prop1 | allowUnsafeSpawn=true | attach=player | dur=1.0", defaultTarget = "world" },
            { cueType = "anim", rawVal = "&prop1 | /Game/AM_Good.AM_Good | target=actor:prop1", defaultTarget = "player" },
            { cueType = "vfx", rawVal = "@0 | /Game/NS_Good.NS_Good | attach=player | socket=hand_r | scale=2,2,2 | vfxFloat=A:1 | vfxVec=B:1,2,3 | dur=1.0", defaultTarget = "player" },
            { cueType = "vfx", rawVal = "@0 | /Game/NS_Good.NS_Good | target=forward:150 | pattern=ring:3:100 | dur=1.0", defaultTarget = "player" },
            { cueType = "vfx", rawVal = "@0 | /Game/NS_Good.NS_Good | target=weapon_left | pattern=line:2:50", defaultTarget = "player" },
            { cueType = "vfx", rawVal = "@0 | /Game/NS_Good.NS_Good | target=actor:prop1 | pattern=arc:2:80:90", defaultTarget = "player" },
            { cueType = "sfx", rawVal = "@0 | /Game/SW_Good.SW_Good | target=2d | dur=1.0", defaultTarget = "player" },
            { cueType = "sfx", rawVal = "@0 | /Game/SW_Good.SW_Good | attach=player | socket=root | dur=1.0", defaultTarget = "player" },
            { cueType = "sfx", rawVal = "@0 | /Game/SW_Good.SW_Good | target=weapon_right", defaultTarget = "player" },
            { cueType = "hit", rawVal = "@0 | radius=400 | dmg=20", defaultTarget = "player" },
            { cueType = "vfx", rawVal = "& | /Game/NS_Good.NS_Good | target=hit_targets", defaultTarget = "player" },
            { cueType = "decal", rawVal = "@0 | /Game/M_Decal.M_Decal | dur=2.0", defaultTarget = "player" },
            { cueType = "shake", rawVal = "@0 | /Game/CS_Shake.CS_Shake_C | innerRadius=100 | outerRadius=800", defaultTarget = "player" },
            -- Type mismatch test (VFX asset in Anim cue)
            { cueType = "anim", rawVal = "@0 | /Game/NS_Good.NS_Good", defaultTarget = "player" },
        }
    }
    local tl = TimelineParser.BuildTimeline(def)
    local entry = { shortName = "MegaTimeline", timeline = tl, customDef = def }
    local state = {}

    local inst = TimelineRunner.StartSpellTimeline({}, state, pawn, nil, entry, 1.0, customSpellsMock, safeName, function() end)
    T.AssertNotNil(inst)
    T.AssertTrue(TimelineRunner.IsSpellTimelineBusy(state, entry, inst.startedAt + 0.1))
    T.AssertFalse(TimelineRunner.IsSpellTimelineBusy(state, entry, inst.startedAt + 0.6))

    -- Overlap policy "ignore" returns existing instance
    local inst2 = TimelineRunner.StartSpellTimeline({}, state, pawn, nil, entry, 1.0, customSpellsMock, safeName, function() end)
    T.AssertEq(inst2, inst)

    T.AssertTrue(counts.montPlay >= 1)
    T.AssertTrue(counts.dynPlay >= 1)
    T.AssertTrue(counts.singlePlay >= 1)
    T.AssertTrue(counts.jumpSec >= 1)
    T.AssertTrue(counts.vfxAtt >= 1)
    T.AssertTrue(counts.vfxLoc >= 3)
    T.AssertTrue(counts.sfx2d >= 1)
    T.AssertTrue(counts.sfxAtt >= 1)
    T.AssertTrue(counts.sfxLoc >= 1)
    T.AssertTrue(counts.actorUnsafe >= 1)
    T.AssertTrue(counts.actorAttach >= 1)
    T.AssertTrue(counts.decal >= 1)
    T.AssertTrue(counts.shake >= 1)
    T.AssertEq(counts.hitPulse, 1)

    -- CancelTimelines cleans up all active handles
    TimelineRunner.CancelTimelines(state, pawn, "test-cancel", true, "megatimeline")
    T.AssertTrue(counts.vfxDeact >= 1)
    T.AssertTrue(counts.vfxDestroy >= 1)
    T.AssertTrue(counts.sfxFade >= 1)
    T.AssertTrue(counts.actorDestroy >= 1)
end)

T.Test("ChainStrike multi-strike ticking, skill scaling, LOS, and Spell impact collision tracking", function()
    Mock.Reset()
    CustomSpells.ClearCache()
    TimelineRunner.ClearValidationCache()
    local cls = registerCoreClasses()

    local dmgCalls = 0
    local vfxDeact = 0
    local spellTriggered = 0

    local skillData = Mock.MakeUObject("SkillData /Game/SK_Magic.SK_Magic", {
        GetSkillType = function() return 8 end -- Magic
    })
    local skillComp = Mock.MakeUObject("SkillComponent_0", {
        Skills = makeTArray({ { SkillData = skillData } }),
        GetSkillLevel = function() return 30 end, -- 1 + floor(30/10) = 4 strikes!
    })
    local pc = Mock.MakeUObject("DominionPlayerController_0", {
        GetPlayerSkillComponent = function() return skillComp end,
        LineOfSightTo = function() return true end,
    })

    local enemy1 = Mock.MakeUObject("DominionAICharacter_C1", {
        IsA = isAName("DominionAICharacter"),
        K2_GetActorLocation = function() return { X = 300, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 180, Roll = 0 } end,
    })
    local enemy2 = Mock.MakeUObject("DominionAICharacter_C2", {
        IsA = isAName("DominionAICharacter"),
        K2_GetActorLocation = function() return { X = 400, Y = 100, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 180, Roll = 0 } end,
    })
    Mock.RegisterClassInstance("DominionAICharacter", enemy1)
    Mock.RegisterClassInstance("DominionAICharacter", enemy2)

    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_0", {
        Controller = pc,
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
        GetEnemyTargetor = function()
            return Mock.MakeUObject("Targetor_0", { CurrentWorldActor = enemy1 })
        end
    })

    local vfxObj = Mock.MakeUObject("NiagaraSystem /Game/NS_Bolt.NS_Bolt", {
        IsA = isAName("NiagaraSystem"),
    })
    local sfxObj = Mock.MakeUObject("SoundWave /Game/SW_Bolt.SW_Bolt", {
        IsA = isAName("SoundBase"),
    })
    Mock.RegisterPath("/Game/NS_Bolt.NS_Bolt", vfxObj)
    Mock.RegisterPath("/Game/SW_Bolt.SW_Bolt", sfxObj)
    Mock.RegisterPath("/Script/Niagara.Default__NiagaraFunctionLibrary", Mock.MakeUObject("Default__NiagaraFunctionLibrary", {
        SpawnSystemAtLocation = function()
            return Mock.MakeUObject("NC_Strike", {
                Deactivate = function() vfxDeact = vfxDeact + 1 end
            })
        end
    }))
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        SpawnSoundAtLocation = function() end
    }))

    local customSpellsMock = {
        FindObjectFast = CustomSpells.FindObjectFast,
        FindAssetByKeywordOnDemand = CustomSpells.FindAssetByKeywordOnDemand,
        ApplyDominionBlueprintDamage = function() dmgCalls = dmgCalls + 1; return true, "ok" end,
        ApplyCrowdControl = function() end,
    }

    local def = {
        name = "ChainTest",
        rawCues = {
            { cueType = "chainstrike", rawVal = "@0 | /Game/NS_Bolt.NS_Bolt | sfx=/Game/SW_Bolt.SW_Bolt | baseStrikes=4 | levelsPerStrike=10 | maxStrikes=4 | interval=0.1 | dur=0.2 | dmg=20..30", defaultTarget = "lock" }
        }
    }
    local tl = TimelineParser.BuildTimeline(def)
    local entry = { shortName = "ChainTest", timeline = tl, customDef = def }
    local state = {}

    local inst = TimelineRunner.StartSpellTimeline({}, state, pawn, nil, entry, 1.0, customSpellsMock, safeName, function() end)
    T.AssertNotNil(inst)
    T.AssertEq(dmgCalls, 1)

    -- Tick through remaining 3 strikes + VFX expiry
    local t = inst.startedAt
    for step = 1, 6 do
        t = t + 0.15
        TimelineRunner.Tick(t, {}, state, pawn, nil, customSpellsMock, safeName, function() end)
    end
    T.AssertEq(dmgCalls, 4)
    T.AssertTrue(vfxDeact >= 1)

    -- Now test Spell cue with impact tracking (CollisionPoint + SpawnActor + snap to enemy)
    local spellObj = Mock.MakeUObject("DominionSpellData /Game/DA_Bolt.DA_Bolt", {
        IsA = isAName("DominionSpellData"),
    })
    Mock.RegisterPath("/Game/DA_Bolt.DA_Bolt", spellObj)
    Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", Mock.MakeUObject("Default__DominionRuntimeBlueprintLibrary", {
        TriggerModularAbilityForPlayer = function() spellTriggered = spellTriggered + 1 end
    }))

    local colMod = Mock.MakeUObject("SpellModule_CollisionRuntime_0", {
        CollisionList = makeTArray({
            { bCollisionOccurred = true, CollisionEvent = { CollisionPoint = { X = 290, Y = 0, Z = 0 } } }
        })
    })
    local spellActor = Mock.MakeUObject("ADominionSpellActor_0", {
        K2_GetActorLocation = function() return { X = 290, Y = 0, Z = 0 } end,
        SpellInstance = Mock.MakeUObject("SpellInst_0", {
            Graph = { ReplicatedRuntimeModules = makeTArray({ colMod }) }
        })
    })
    local combatMagic = Mock.MakeUObject("CombatMagic_0", { CurrentSpellActor = nil })

    local defSpell = {
        name = "SpellImpactTest",
        timelineDuration = 2.0,
        rawCues = {
            { cueType = "spell", rawVal = "@0 | /Game/DA_Bolt.DA_Bolt | id=bolt | trackImpact=true", defaultTarget = "player" },
            { cueType = "vfx", rawVal = ">bolt | /Game/NS_Bolt.NS_Bolt | target=impact", defaultTarget = "player" },
        }
    }
    local tlS = TimelineParser.BuildTimeline(defSpell)
    local entryS = { shortName = "SpellImpactTest", timeline = tlS, customDef = defSpell }
    local stateS = {}
    local instS = TimelineRunner.StartSpellTimeline({}, stateS, pawn, combatMagic, entryS, 1.0, customSpellsMock, safeName, function() end)
    T.AssertNotNil(instS)
    T.AssertEq(spellTriggered, 1)

    -- Spawn the SpellActor, tick while flying, then invalidate it to trigger impact snap to enemy1!
    combatMagic.CurrentSpellActor = spellActor
    TimelineRunner.Tick(instS.startedAt + 0.05, {}, stateS, pawn, combatMagic, customSpellsMock, safeName, function() end)
    spellActor._valid = false
    TimelineRunner.Tick(instS.startedAt + 0.20, {}, stateS, pawn, combatMagic, customSpellsMock, safeName, function() end)
    T.AssertEq(instS.impactActor, enemy1)
    -- Tick again to fire >bolt VFX cue
    TimelineRunner.Tick(instS.startedAt + 0.2, {}, stateS, pawn, combatMagic, customSpellsMock, safeName, function() end)
    -- Tick past hardDur (2.0s) to exercise finish_timeline
    TimelineRunner.Tick(instS.startedAt + 2.5, {}, stateS, pawn, combatMagic, customSpellsMock, safeName, function() end)
    T.AssertTrue(instS.finished)
end)

T.Test("Final custom_spells.lua edge cases to exceed 90%", function()
    Mock.Reset()
    CustomSpells.ClearCache()

    -- ResolveTargetDamageComponent via GetAiDamageComponent and GetComponentByClass
    local dmgCls = Mock.MakeUObject("Class /Script/Dominion.DamageComponent")
    Mock.RegisterPath("/Script/Dominion.DamageComponent", dmgCls)
    local e1 = Mock.MakeUObject("DominionAICharacter_D1", {
        GetAiDamageComponent = function() return Mock.MakeUObject("DmgC1") end,
        HealthComponent = Mock.MakeUObject("HC1", {
            GetAuthoritativeHealth = function() return 100 end,
            DecreaseHealth = function(_, _, arg2)
                if type(arg2) ~= "string" then error("need string") end
            end
        })
    })
    local e2 = Mock.MakeUObject("DominionAICharacter_D2", {
        GetComponentByClass = function(_, c) return c == dmgCls and Mock.MakeUObject("DmgC2") or nil end,
        HealthComponent = Mock.MakeUObject("HC2", {
            GetAuthoritativeHealth = function() return 50 end,
        })
    })
    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_0")
    -- e1 exercises DecreaseHealth string-retry path
    CustomSpells.ApplyDominionBlueprintDamage(e1, pawn, 10, { X = 0, Y = 0, Z = 0 }, { X = 0, Y = 0, Z = 0 }, { shortName = "Test" }, function() end)
    -- e2 exercises GetComponentByClass + no DecreaseHealth method error
    CustomSpells.ApplyDominionBlueprintDamage(e2, pawn, 10, { X = 0, Y = 0, Z = 0 }, { X = 0, Y = 0, Z = 0 }, { shortName = "Test" }, function() end)

    -- ClearAllCrowdControl with ResetOverrideRunSpeed + TickCrowdControl with dead AI
    local resetCalled = false
    local deadHp = 100
    local aiSlow = Mock.MakeUObject("DominionAICharacter_Slow", {
        HealthComponent = Mock.MakeUObject("HCSlow", { GetAuthoritativeHealth = function() return deadHp end }),
        CharacterMovement = Mock.MakeUObject("CMSlow", {
            GetRunSpeed = function() return 500 end,
            OverrideMaxRunSpeed = function() end,
            ResetOverrideRunSpeed = function() resetCalled = true end,
        }),
        SetAttacksDisabled = function() end,
        SetMovementDisabled = function() end,
    })
    CustomSpells.ApplyCrowdControl(aiSlow, pawn, nil, nil, { stun = 2.0, slowDuration = 2.0, slowMultiplier = 0.5 }, function() end, 10.0)
    CustomSpells.ClearAllCrowdControl(function() end)
    T.AssertTrue(resetCalled)

    -- Apply CC again, then kill AI and tick -> clears immediately
    CustomSpells.ApplyCrowdControl(aiSlow, pawn, nil, nil, { stun = 2.0, slowDuration = 2.0 }, function() end, 20.0)
    deadHp = 0
    CustomSpells.TickCrowdControl(20.1, function() end)

    -- Exercise BuildCustomRegistryEntries with Specials path probe & baseEntry.costItems copy
    local specSpell = Mock.MakeUObject("DominionSpellData /Game/Gameplay/Character/Player/Spells/Specials/TestSpec/DA_TestSpec_Special.DA_TestSpec_Special")
    Mock.RegisterPath("/Game/Gameplay/Character/Player/Spells/Specials/TestSpec/DA_TestSpec_Special.DA_TestSpec_Special", specSpell)
    local baseSp = Mock.MakeUObject("DominionSpellData /Game/DA_Base.DA_Base")
    local reg = {
        ["da_base"] = {
            spellObj = baseSp,
            shortName = "DA_Base",
            fullName = safeName(baseSp),
            costItems = { { itemData = Mock.MakeUObject("Rune"), itemName = "Rune", count = 2 } }
        }
    }
    local built = CustomSpells.BuildCustomRegistryEntries({
        ["spec1"] = { name = "Spec1", nameLower = "spec1", baseSpell = "DA_TestSpec_Special", rawCues = {} },
        ["basecopy"] = { name = "BaseCopy", nameLower = "basecopy", baseSpell = "DA_Base", rawCues = {} },
    }, reg, {}, {}, safeName, function(s) return s:match("%.([^%.]+)$") or s end)
    T.AssertNotNil(built["spec1"])
    T.AssertEq(#built["basecopy"].costItems, 1)
end)

T.Test("TimelineRunner additional coverage: lock-on ray, fallbacks, poll_anim_done, negative crossfade, bridge SpawnActorSafe, projectile tracking", function()
    Mock.Reset()
    CustomSpells.ClearCache()
    TimelineRunner.ClearValidationCache()
    registerCoreClasses()

    -- 1. Lock-on ray match & AttachedToActor & IsLockOnCurrentlyActive fallback paths
    local enemy = Mock.MakeUObject("DominionAICharacter_LockE", {
        IsA = isAName("DominionAICharacter"),
        K2_GetActorLocation = function() return { X = 500, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 180, Roll = 0 } end,
    })
    Mock.RegisterClassInstance("DominionAICharacter", enemy)

    local lockCam = Mock.MakeUObject("LockCam_0", {
        Camera = Mock.MakeUObject("CamComp_0", {
            IsActive = function() return true end,
            K2_GetComponentLocation = function() return { X = 0, Y = 0, Z = 60 } end,
            K2_GetComponentRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
        })
    })
    local lockComp = Mock.MakeUObject("LockComp_0", {
        LockOnCameraActor = lockCam,
        MaxTargetDistance = 2000.0,
    })
    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_0", {
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
        GetLockOnTargetingComponent = function() return lockComp end,
    })

    -- Ray match via LockOnCameraActor.Camera (and IsActive fallback)
    local resolvedA, resolvedL = TimelineRunner.ResolveLockedOnEnemy(pawn, 3000)
    T.AssertEq(resolvedA, enemy)
    T.AssertNotNil(resolvedL)

    -- AttachedToActor fast path
    lockCam.AttachedToActor = enemy
    local attA = TimelineRunner.ResolveLockedOnEnemy(pawn, 3000)
    T.AssertEq(attA, enemy)
    lockCam.AttachedToActor = nil

    -- TargetingWidgetInstance with IsVisible + IsInViewport
    lockComp.TargetingWidgetInstance = Mock.MakeUObject("Widget_0", {
        IsInViewport = function() return true end,
        IsVisible = function() return true end,
    })
    T.AssertTrue(TimelineRunner.IsLockOnCurrentlyActive(pawn, lockComp, lockCam))

    -- 2. poll_anim_done + negative crossfade (>-0.10) + bridge SpawnActorSafe + PlaySound2D/PlaySoundAtLocation fallbacks + missing asset logs
    local isPlaying = true
    local animInst = Mock.MakeUObject("AnimInst_Poll", {
        Montage_Play = function() return 0.5 end,
        Montage_IsPlaying = function() return isPlaying end,
        Montage_Stop = function() end,
    })
    pawn.Mesh = Mock.MakeUObject("Mesh_Poll", { GetAnimInstance = function() return animInst end })

    local mont = Mock.MakeUObject("AnimMontage /Game/AM_Poll.AM_Poll", { IsA = isAName("AnimMontage"), SequenceLength = 0.5 })
    local sfx = Mock.MakeUObject("SoundWave /Game/SW_Fallback.SW_Fallback", { IsA = isAName("SoundBase") })
    local actorCls = Mock.MakeUObject("BlueprintGeneratedClass /Game/BP_BridgeA.BP_BridgeA_C", {
        IsA = isAName("CoreUObject.Class"),
        _parentClassName = "Engine.Actor"
    })
    Mock.RegisterPath("/Game/AM_Poll.AM_Poll", mont)
    Mock.RegisterPath("/Game/SW_Fallback.SW_Fallback", sfx)
    Mock.RegisterPath("/Game/BP_BridgeA.BP_BridgeA_C", actorCls)

    local play2dCount, playLocCount, safeSpawnCount = 0, 0, 0
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        PlaySound2D = function() play2dCount = play2dCount + 1 end,
        PlaySoundAtLocation = function() playLocCount = playLocCount + 1 end,
    }))
    local bridgeCdo = Mock.MakeUObject("BridgeCDO", {
        SpawnActorSafe = function() safeSpawnCount = safeSpawnCount + 1; return Mock.MakeUObject("SafeActor_0") end
    })
    local csMock = {
        FindObjectFast = CustomSpells.FindObjectFast,
        FindAssetByKeywordOnDemand = CustomSpells.FindAssetByKeywordOnDemand,
        GetDamageBridgeCDO = function() return bridgeCdo end,
    }

    local def2 = {
        name = "PollAndFallback",
        rawCues = {
            { cueType = "anim", rawVal = "@0 | /Game/AM_Poll.AM_Poll | id=a1", defaultTarget = "player" },
            { cueType = "sfx", rawVal = ">a1-0.10 | /Game/SW_Fallback.SW_Fallback | target=2d", defaultTarget = "player" },
            { cueType = "sfx", rawVal = "@0 | /Game/SW_Fallback.SW_Fallback | target=player", defaultTarget = "player" },
            { cueType = "actor", rawVal = "@0 | /Game/BP_BridgeA.BP_BridgeA_C", defaultTarget = "world" },
            -- Missing assets for anim/vfx/sfx/actor/spell
            { cueType = "anim", rawVal = "@0 | MissingAnim_XYZ", defaultTarget = "player" },
            { cueType = "vfx", rawVal = "@0 | MissingVfx_XYZ", defaultTarget = "player" },
            { cueType = "sfx", rawVal = "@0 | MissingSfx_XYZ", defaultTarget = "player" },
            { cueType = "actor", rawVal = "@0 | MissingActor_XYZ", defaultTarget = "world" },
            { cueType = "spell", rawVal = "@0 | MissingSpell_XYZ | trackImpact=true | impactTimeout=0.3", defaultTarget = "player" },
        }
    }
    local tl2 = TimelineParser.BuildTimeline(def2)
    local entry2 = { shortName = "PollAndFallback", timeline = tl2, customDef = def2, isClamped = true }
    local state2 = {}

    -- Register a flying DominionSpellProjectile for projectile tracking
    local proj = Mock.MakeUObject("DominionSpellProjectile_1", {
        K2_GetActorLocation = function() return { X = 350, Y = 0, Z = 50 } end
    })
    local inst2 = TimelineRunner.StartSpellTimeline({ EnableFinisherSpeedClamp = true, MaxFinisherSpeedClamp = 2.0 }, state2, pawn, nil, entry2, 1.0, csMock, safeName, function() end)
    T.AssertNotNil(inst2)
    T.AssertEq(safeSpawnCount, 1)
    T.AssertEq(playLocCount, 1)

    Mock.RegisterClassInstance("DominionSpellProjectile", proj)
    -- Tick at +0.20 (polls anim_done while stillPlaying=true, tracks projectile)
    TimelineRunner.Tick(inst2.startedAt + 0.20, {}, state2, pawn, nil, csMock, safeName, function() end)
    -- Now anim stops playing and crossfade >a1-0.10 fires PlaySound2D, and spell impact times out
    isPlaying = false
    TimelineRunner.Tick(inst2.startedAt + 0.45, {}, state2, pawn, nil, csMock, safeName, function() end)
    TimelineRunner.Tick(inst2.startedAt + 0.55, {}, state2, pawn, nil, csMock, safeName, function() end)
    T.AssertEq(play2dCount, 1)

    -- Tick with invalid pawn cancels timelines cleanly
    local state3 = { ActiveTimelines = { { finished = false, spellKey = "x", timeline = { cues = {} }, cueStates = {} } } }
    TimelineRunner.Tick(os.clock(), {}, state3, nil, nil, csMock, safeName, function() end)
    T.AssertEq(#state3.ActiveTimelines, 0)
end)

T.Test("Final polish for >= 90% on custom_spells and timeline_runner", function()
    Mock.Reset()
    CustomSpells.ClearCache()
    TimelineRunner.ClearValidationCache()
    registerCoreClasses()

    -- custom_spells polish
    T.AssertEq(next(CustomSpells.ParseDefinitions("")), nil)
    T.AssertEq(next(CustomSpells.BuildCustomRegistryEntries(nil, {}, {}, {}, safeName, function(s) return s end)), nil)
    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_0", {
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 90, Roll = 0 } end,
    })
    local okSelf, reasonSelf = CustomSpells.ApplyDominionBlueprintDamage(pawn, pawn, 10, nil, nil, nil, nil)
    T.AssertFalse(okSelf)
    T.AssertEq(reasonSelf, "invalid-target")
    -- ApplyCrowdControl with same origin & target loc -> uses instigatorPawn:K2_GetActorRotation()
    local launchVel = nil
    local enemyCC = Mock.MakeUObject("DominionAICharacter_CC", {
        IsA = isAName("DominionAICharacter"),
        K2_GetActorLocation = function() return { X = 100, Y = 0, Z = 0 } end,
        LaunchCharacter = function(_, v) launchVel = v end
    })
    local okCC = CustomSpells.ApplyCrowdControl(enemyCC, pawn, { X = 0, Y = 0, Z = 0 }, { X = 0, Y = 0, Z = 0 }, { pushback = 200 }, nil, 1.0)
    T.AssertTrue(okCC)
    T.AssertNotNil(launchVel)

    -- timeline_runner polish: GetComponentByClass fallbacks, CurrentTargetable:GetOwner, PendingViewTarget, CDO rejection, ChainStrike no-LOS & preferUnique=false
    local animMgrCls = Mock.MakeUObject("Class /Script/Dominion.PlayerAnimationManager")
    local equipCls = Mock.MakeUObject("Class /Script/Dominion.PlayerEquipmentComponent")
    local skCls = Mock.MakeUObject("Class /Script/Engine.SkeletalMeshComponent")
    Mock.RegisterPath("/Script/Dominion.PlayerAnimationManager", animMgrCls)
    Mock.RegisterPath("/Script/Dominion.PlayerEquipmentComponent", equipCls)
    Mock.RegisterPath("/Script/Engine.SkeletalMeshComponent", skCls)

    local wepMesh = Mock.MakeUObject("SK_Wep")
    local wepActor = Mock.MakeUObject("WepActor", {
        GetComponentByClass = function(_, c) return c == skCls and wepMesh or nil end,
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })
    local equipComp = Mock.MakeUObject("EquipComp", { HeldEquipmentActorRight = wepActor })
    local animMgr = Mock.MakeUObject("AnimMgr", { RightArmSlotName = FName("RightArm") })

    local enemy2 = Mock.MakeUObject("DominionAICharacter_Targetable", {
        IsA = isAName("DominionAICharacter"),
        K2_GetActorLocation = function() return { X = 300, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 180, Roll = 0 } end,
        GetComponentByClass = function(_, c) return c == skCls and Mock.MakeUObject("SK_Enemy") or nil end,
    })
    Mock.RegisterClassInstance("DominionAICharacter", enemy2)

    local losCalls = 0
    local pc = Mock.MakeUObject("PC_Polish", {
        GetControlRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
        LineOfSightTo = function() losCalls = losCalls + 1; return false end,
        PlayerCameraManager = Mock.MakeUObject("PCM_0", {
            PendingViewTarget = { Target = Mock.MakeUObject("LockCam_Pending") }
        })
    })
    local pawn2 = Mock.MakeUObject("BP_PlayerCharacter_C_Polish", {
        Controller = pc,
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
        GetComponentByClass = function(_, c)
            if c == animMgrCls then return animMgr end
            if c == equipCls then return equipComp end
            return nil
        end,
        TargetorComponent = Mock.MakeUObject("Targetor_Owner", {
            CurrentTargetable = Mock.MakeUObject("TargetableComp", { GetOwner = function() return enemy2 end })
        })
    })

    -- ResolveLockedOnEnemy via CurrentTargetable:GetOwner()
    local resolvedT = TimelineRunner.ResolveLockedOnEnemy(pawn2, 3000)
    T.AssertEq(resolvedT, enemy2)

    -- IsLockOnCurrentlyActive via PendingViewTarget and IsInViewport-only widget
    local pendCam = pc.PlayerCameraManager.PendingViewTarget.Target
    T.AssertTrue(TimelineRunner.IsLockOnCurrentlyActive(pawn2, Mock.MakeUObject("LC1"), pendCam))
    T.AssertTrue(TimelineRunner.IsLockOnCurrentlyActive(pawn2, Mock.MakeUObject("LC2", {
        TargetingWidgetInstance = Mock.MakeUObject("W_Vp", { IsInViewport = function() return true end })
    }), Mock.MakeUObject("OtherCam")))

    -- InspectPlayerAnimSlotsAndMontages exercises GetComponentByClass for AnimMgr and EquipComp
    TimelineRunner.InspectPlayerAnimSlotsAndMontages(pawn2, function() end)

    -- ChainStrike blocked by LOS (also exercises all 3 LOS rays!)
    local defNoLos = {
        name = "NoLosChain",
        rawCues = { { cueType = "chainstrike", rawVal = "@0 | NS_X | requireLock=false | los=true", defaultTarget = "lock" } }
    }
    local tlNoLos = TimelineParser.BuildTimeline(defNoLos)
    local resNoLos = TimelineRunner.StartSpellTimeline({ RequireLockOnForChainSpells = false }, {}, pawn2, nil, { shortName = "NoLosChain", timeline = tlNoLos, customDef = defNoLos }, 1.0, CustomSpells, safeName, function() end)
    T.AssertNil(resNoLos)
    T.AssertTrue(losCalls >= 2)

    -- ChainStrike with preferUnique=false and los=false, plus CDO rejection and target=impact/lock/hit_area/nearest_enemy
    local cdoVfx = Mock.MakeUObject("Default__NS_CDO", { IsA = isAName("NiagaraSystem") })
    local goodVfx = Mock.MakeUObject("NiagaraSystem /Game/NS_Ok.NS_Ok", { IsA = isAName("NiagaraSystem") })
    Mock.RegisterPath("/Game/Default__NS_CDO.Default__NS_CDO", cdoVfx)
    Mock.RegisterPath("/Game/NS_Ok.NS_Ok", goodVfx)
    Mock.RegisterPath("/Script/Niagara.Default__NiagaraFunctionLibrary", Mock.MakeUObject("Default__NiagaraFunctionLibrary", {
        SpawnSystemAtLocation = function() return Mock.MakeUObject("NC_Ok") end
    }))
    local stopCount = 0
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        ObjectIsA = function() return true end,
        SpawnSoundAtLocation = function() return Mock.MakeUObject("AudioStopOnly", { Stop = function() stopCount = stopCount + 1 end }) end,
    }))
    local sfxNoIsA = Mock.MakeUObject("SoundWave /Game/SW_NoIsA.SW_NoIsA")
    Mock.RegisterPath("/Game/SW_NoIsA.SW_NoIsA", sfxNoIsA)
    local montFull = Mock.MakeUObject("AnimMontage /Game/AM_Full.AM_Full", { IsA = isAName("AnimMontage"), SequenceLength = 0.5 })
    Mock.RegisterPath("/Game/AM_Full.AM_Full", montFull)
    local wepAnimInst = Mock.MakeUObject("WepAnimInst", {
        PlaySlotAnimationAsDynamicMontage = function() return Mock.MakeUObject("DynWep", { SequenceLength = 0.4 }) end,
        StopSlotAnimation = function() end,
    })
    wepMesh.GetAnimInstance = function() return wepAnimInst end

    local defModes = {
        name = "ModesTest",
        overlapPolicy = "replace",
        rawCues = {
            { cueType = "vfx", rawVal = "@0 | /Game/Default__NS_CDO.Default__NS_CDO", defaultTarget = "player" },
            { cueType = "vfx", rawVal = "@0 | /Game/NS_Ok.NS_Ok | target=impact", defaultTarget = "player" },
            { cueType = "vfx", rawVal = "@0 | /Game/NS_Ok.NS_Ok | target=lock", defaultTarget = "player" },
            { cueType = "vfx", rawVal = "@0 | /Game/NS_Ok.NS_Ok | target=lock", defaultTarget = "player" },
            { cueType = "vfx", rawVal = "@0 | /Game/NS_Ok.NS_Ok | target=hit_area", defaultTarget = "player" },
            { cueType = "vfx", rawVal = "@0 | /Game/NS_Ok.NS_Ok | target=nearest_enemy", defaultTarget = "player" },
            { cueType = "sfx", rawVal = "@0 | /Game/SW_NoIsA.SW_NoIsA | dur=1.0", defaultTarget = "player" },
            { cueType = "anim", rawVal = "@0 | /Game/AM_Full.AM_Full | target=weapon_right | slot=fullbody | dur=1.0", defaultTarget = "weapon_right" },
            { cueType = "anim", rawVal = "@0 | /Game/AM_Full.AM_Full | target=weapon_right | slot=CustomSlot | dur=1.0", defaultTarget = "weapon_right" },
            { cueType = "chainstrike", rawVal = "@0 | /Game/NS_Ok.NS_Ok | requireLock=false | los=false | preferUnique=false | baseStrikes=2 | maxStrikes=2 | interval=0.05", defaultTarget = "lock" },
        }
    }
    local tlModes = TimelineParser.BuildTimeline(defModes)
    local stModes = {}
    local entryModes = { shortName = "ModesTest", timeline = tlModes, customDef = defModes }
    local instModes = TimelineRunner.StartSpellTimeline({ RequireLockOnForChainSpells = false }, stModes, pawn2, nil, entryModes, 1.0, CustomSpells, safeName, function() end)
    T.AssertNotNil(instModes)
    T.AssertTrue(TimelineRunner.IsSpellTimelineBusy(stModes, entryModes, instModes.startedAt))
    -- Starting again with overlapPolicy="replace" cancels the first timeline and calls audio Stop() + weapon StopSlotAnimation()
    local instModes2 = TimelineRunner.StartSpellTimeline({ RequireLockOnForChainSpells = false }, stModes, pawn2, nil, entryModes, 1.0, CustomSpells, safeName, function() end)
    T.AssertNotNil(instModes2)
    T.AssertTrue(stopCount >= 1)
    TimelineRunner.Tick(instModes2.startedAt + 0.1, {}, stModes, pawn2, nil, CustomSpells, safeName, function() end)

    -- Exercise GetTargetInfo() on trackedSpellActor + cone on targets anim
    local spTargetActor = Mock.MakeUObject("ADominionSpellActor_TI", {
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        GetTargetInfo = function() return { Location = { X = 400, Y = 50, Z = 10 } } end,
    })
    local cmTI = Mock.MakeUObject("CM_TI", { CurrentSpellActor = nil })
    local spDataTI = Mock.MakeUObject("DominionSpellData /Game/DA_TI.DA_TI", { IsA = isAName("DominionSpellData") })
    Mock.RegisterPath("/Game/DA_TI.DA_TI", spDataTI)
    local defTI = {
        name = "TargetInfoTest",
        rawCues = {
            { cueType = "spell", rawVal = "@0 | /Game/DA_TI.DA_TI | trackImpact=true | impactTimeout=0.2", defaultTarget = "player" },
            { cueType = "anim", rawVal = "@0 | /Game/AM_Full.AM_Full | target=targets | radius=500 | cone=120 | maxTargets=1", defaultTarget = "targets" },
        }
    }
    local tlTI = TimelineParser.BuildTimeline(defTI)
    local stTI = {}
    local instTI = TimelineRunner.StartSpellTimeline({}, stTI, pawn2, cmTI, { shortName = "TargetInfoTest", timeline = tlTI, customDef = defTI }, 1.0, CustomSpells, safeName, function() end)
    cmTI.CurrentSpellActor = spTargetActor
    TimelineRunner.Tick(instTI.startedAt + 0.05, {}, stTI, pawn2, cmTI, CustomSpells, safeName, function() end)
    TimelineRunner.Tick(instTI.startedAt + 0.30, {}, stTI, pawn2, cmTI, CustomSpells, safeName, function() end)
    T.AssertNotNil(instTI.impactLoc)
end)

T.Test("regression: spell cues apply scaled montage play rate on frame 0 and tick, and honor stepAdvanceAt before finishing", function()
    Mock.Reset()
    CustomSpells.ClearCache()

    local safeName = function(o) return o and o:GetFullName() or "nil" end
    local isAName = function(expected)
        return function(_, cls)
            local n = cls and cls:GetFullName() or ""
            return n:find(expected, 1, true) ~= nil
        end
    end

    local spClass = Mock.MakeUObject("Class /Script/Dominion.DominionSpellData")
    Mock.RegisterPath("/Script/Dominion.DominionSpellData", spClass)

    local triggeredSpells = {}
    local activeMontage = Mock.MakeUObject("AnimMontage /Game/AM_Air04.AM_Air04", { RateScale = 2.0 })
    local setPlayRateCalls = {}

    local animInst = Mock.MakeUObject("AnimInstance_Cataclysm", {
        GetCurrentActiveMontage = function() return activeMontage end,
        Montage_SetPlayRate = function(_, mont, rate)
            table.insert(setPlayRateCalls, { mont = mont, rate = rate })
        end
    })
    local mesh = Mock.MakeUObject("SkeletalMesh_Cataclysm", {
        GetAnimInstance = function() return animInst end
    })
    local pawn = Mock.MakeUObject("BP_Player_Cataclysm", {
        Mesh = mesh,
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })

    local spAir = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Air_04.DA_Spell_Primary_Air_04", { IsA = isAName("DominionSpellData") })
    local spWater = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Water_04.DA_Spell_Primary_Water_04", { IsA = isAName("DominionSpellData") })
    local spEarth = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Earth_04_NEW.DA_Spell_Primary_Earth_04_NEW", { IsA = isAName("DominionSpellData") })
    local spFire = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Fire_04.DA_Spell_Primary_Fire_04", { IsA = isAName("DominionSpellData") })

    Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", Mock.MakeUObject("Default__DominionRuntimeBlueprintLibrary", {
        TriggerModularAbilityForPlayer = function(_, _, spObj)
            table.insert(triggeredSpells, spObj:GetFullName())
        end
    }))

    local def = {
        name = "ElementalCataclysm",
        stepAdvanceAt = 2.55,
        cancelOnRelease = false,
        overlapPolicy = "replace",
        rawCues = {
            { cueType = "spell", rawVal = "@0.00 | DA_Spell_Primary_Air_04", defaultTarget = "player" },
            { cueType = "spell", rawVal = "@0.65 | DA_Spell_Primary_Water_04", defaultTarget = "player" },
            { cueType = "spell", rawVal = "@1.30 | DA_Spell_Primary_Earth_04_NEW", defaultTarget = "player" },
            { cueType = "spell", rawVal = "@1.95 | DA_Spell_Primary_Fire_04", defaultTarget = "player" },
        }
    }
    local tl = TimelineParser.BuildTimeline(def)
    local state = {
        SpellRegistry = {
            da_spell_primary_air_04 = { spellObj = spAir },
            da_spell_primary_water_04 = { spellObj = spWater },
            da_spell_primary_earth_04_new = { spellObj = spEarth },
            da_spell_primary_fire_04 = { spellObj = spFire },
        }
    }
    local entry = {
        shortName = "ElementalCataclysm",
        customOverrideSpeed = 1.5,
        isClamped = true,
        timeline = tl,
        customDef = def,
    }
    local cfg = { EnableFinisherSpeedClamp = true, MaxFinisherSpeedClamp = 2.0 }

    -- Start timeline at 1.5x (QuickCast path: no ActiveMacro)
    local inst = TimelineRunner.StartSpellTimeline(cfg, state, pawn, nil, entry, 1.5, CustomSpells, safeName, function() end)
    T.AssertNotNil(inst)
    T.AssertEq(#triggeredSpells, 1, "air_slam should fire on frame 0")
    T.AssertTrue(#setPlayRateCalls >= 1, "Montage_SetPlayRate must be called on frame 0 for spell cue")
    T.AssertNear(setPlayRateCalls[1].rate, 1.5, 0.001, "spell cue montage rate must match stageSpeed 1.5x")
    T.AssertNear(activeMontage.RateScale, 1.0, 0.001, "RateScale must be normalized to 1.0")

    -- Tick through Water (0.433s), Earth (0.867s), Fire (1.300s)
    local prevCalls = #setPlayRateCalls
    TimelineRunner.Tick(inst.startedAt + 0.45, cfg, state, pawn, nil, CustomSpells, safeName, function() end)
    T.AssertEq(#triggeredSpells, 2, "water_tsunami should fire at 0.65 / 1.5 = 0.433s")
    T.AssertTrue(#setPlayRateCalls > prevCalls, "Montage_SetPlayRate should be maintained on ticks")

    TimelineRunner.Tick(inst.startedAt + 0.90, cfg, state, pawn, nil, CustomSpells, safeName, function() end)
    T.AssertEq(#triggeredSpells, 3, "earth_boulder should fire at 1.30 / 1.5 = 0.867s")

    TimelineRunner.Tick(inst.startedAt + 1.35, cfg, state, pawn, nil, CustomSpells, safeName, function() end)
    T.AssertEq(#triggeredSpells, 4, "fire_explosion should fire at 1.95 / 1.5 = 1.300s")

    -- At 1.40s (< stepAdvanceAt 2.55 / 1.5 = 1.70s), timeline must still be alive so fire_explosion finishes at 1.5x
    TimelineRunner.Tick(inst.startedAt + 1.40, cfg, state, pawn, nil, CustomSpells, safeName, function() end)
    T.AssertFalse(inst.finished, "timeline must stay alive until scaled stepAdvanceAt (1.70s)")
    T.AssertTrue(TimelineRunner.IsSpellTimelineBusy(state, entry, inst.startedAt + 1.40))

    -- At 1.75s (>= 1.70s), timeline completes cleanly
    TimelineRunner.Tick(inst.startedAt + 1.75, cfg, state, pawn, nil, CustomSpells, safeName, function() end)
    T.AssertTrue(inst.finished, "timeline should finish once scaled stepAdvanceAt elapses")
    T.AssertFalse(TimelineRunner.IsSpellTimelineBusy(state, entry, inst.startedAt + 1.75))
end)

T.Test("regression: back-to-back spell cues chain on sped-up cast animation without cancelling or waiting on impact", function()
    Mock.Reset()
    TimelineRunner.ClearValidationCache()

    local spellClass = Mock.MakeUObject("Class /Script/Dominion.DominionSpellData")
    Mock.RegisterPath("/Script/Dominion.DominionSpellData", spellClass)

    local sp1 = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01", { IsA = function(_, c) return c and c:GetFullName():find("DominionSpellData", 1, true) ~= nil end })
    local sp2 = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Fire_02.DA_Spell_Primary_Fire_02", { IsA = function(_, c) return c and c:GetFullName():find("DominionSpellData", 1, true) ~= nil end })

    local mont1 = Mock.MakeUObject("AnimMontage /Game/AM_Fire_01.AM_Fire_01", { SequenceLength = 0.90, RateScale = 1.0 })
    local mont2 = Mock.MakeUObject("AnimMontage /Game/AM_Fire_02.AM_Fire_02", { SequenceLength = 0.90, RateScale = 1.0 })
    local sa1 = Mock.MakeUObject("BP_FireSpellActor_1", {
        K2_GetActorLocation = function() return { X = 400, Y = 0, Z = 0 } end,
    })
    local sa2 = Mock.MakeUObject("BP_FireSpellActor_2", {
        K2_GetActorLocation = function() return { X = 700, Y = 0, Z = 0 } end,
    })

    local currentMontage = nil
    local playingMontages = {}
    local animInst = Mock.MakeUObject("AnimInstance /Game/ABP_Player.ABP_Player", {
        GetCurrentActiveMontage = function() return currentMontage end,
        Montage_IsPlaying = function(_, m) return playingMontages[m] == true end,
        Montage_SetPlayRate = function(_, _, _) end,
    })
    local mesh = Mock.MakeUObject("SkeletalMeshComponent /Game/Mesh", {
        GetAnimInstance = function() return animInst end,
    })
    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C /Game/Player", {
        Mesh = mesh,
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })
    local combatMagic = Mock.MakeUObject("PlayerCombatMagicComponent /Game/CombatMagic", {
        CurrentSpellActor = nil,
    })

    local triggeredSpells = {}
    local bpLib = Mock.MakeUObject("Default__DominionRuntimeBlueprintLibrary", {
        TriggerModularAbilityForPlayer = function(_, _, spObj)
            table.insert(triggeredSpells, spObj:GetFullName())
            if spObj == sp1 then
                currentMontage = mont1
                playingMontages[mont1] = true
                combatMagic.CurrentSpellActor = sa1
            elseif spObj == sp2 then
                currentMontage = mont2
                playingMontages[mont2] = true
                combatMagic.CurrentSpellActor = sa2
            end
        end,
    })
    Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

    local sfxClass = Mock.MakeUObject("Class /Script/Engine.SoundBase")
    Mock.RegisterPath("/Script/Engine.SoundBase", sfxClass)
    local sfxObj = Mock.MakeUObject("SoundWave /Game/SW_Impact.SW_Impact", { IsA = function(_, c) return c and c:GetFullName():find("SoundBase", 1, true) ~= nil end })
    Mock.RegisterPath("/Game/SW_Impact.SW_Impact", sfxObj)
    local sfxPlays = 0
    local gpStatics = Mock.MakeUObject("Default__GameplayStatics", {
        PlaySoundAtLocation = function() sfxPlays = sfxPlays + 1 end,
    })
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", gpStatics)

    local def = {
        jsonCues = {
            { type = "spell", id = "proj1", at = "@0.00", asset = "DA_Spell_Primary_Fire_01", trackImpact = true, impactTimeout = 1.5, rate = 3 },
            { type = "spell", id = "proj2", at = ">",     asset = "DA_Spell_Primary_Fire_02", trackImpact = true, impactTimeout = 3.0, rate = 3 },
            { type = "sfx",   at = ">proj1,proj2", asset = "/Game/SW_Impact.SW_Impact", target = "impact", requireImpact = true },
        },
        overlapPolicy = "parallel",
    }
    local tl = TimelineParser.BuildTimeline(def)
    T.AssertNotNil(tl)
    T.AssertEq(#tl.cues, 4, "multi-ID >proj1,proj2 expands into 2 sfx cues")

    local state = {
        SpellRegistry = {
            da_spell_primary_fire_01 = { spellObj = sp1 },
            da_spell_primary_fire_02 = { spellObj = sp2 },
        }
    }
    local entry = {
        shortName = "DemoDoubleFireImpactEffect",
        customOverrideSpeed = 1.0,
        timeline = tl,
        customDef = def,
    }
    local cfg = {}

    local inst = TimelineRunner.StartSpellTimeline(cfg, state, pawn, combatMagic, entry, 1.0, CustomSpells, safeName, function() end)
    T.AssertNotNil(inst)
    T.AssertEq(#triggeredSpells, 1, "only proj1 should fire on frame 0")
    T.AssertFalse(inst.cueStates[1].castDone, "proj1 cast animation is still playing")
    T.AssertTrue(inst.cueStates[1].trackingImpact, "proj1 tracks impact in background")
    T.AssertNear(inst.cueStates[1].castExpectedDur, 0.30, 0.001, "0.90s montage at rate=3 -> 0.30s")

    -- Mid-animation (0.15s < 0.30s): proj2 must NOT fire yet (no cancelling proj1)
    TimelineRunner.Tick(inst.startedAt + 0.15, cfg, state, pawn, combatMagic, CustomSpells, safeName, function() end)
    T.AssertEq(#triggeredSpells, 1, "proj2 must wait while proj1 cast animation is still playing")
    T.AssertEq(sfxPlays, 0, "impact SFX must not fire before impact")

    -- Sped-up animation done (0.31s >= 0.30s), while proj1 projectile is STILL flying (impactTimeout=1.5s)
    playingMontages[mont1] = false
    currentMontage = nil
    TimelineRunner.Tick(inst.startedAt + 0.31, cfg, state, pawn, combatMagic, CustomSpells, safeName, function() end)
    T.AssertTrue(inst.cueStates[1].castDone, "proj1 cast animation should be marked done")
    T.AssertEq(inst.cueStates[1].status, "active", "proj1 must remain active while tracking impact")
    -- Next tick fires proj2 immediately after proj1 cast animation finished (well before 1.5s impactTimeout!)
    TimelineRunner.Tick(inst.startedAt + 0.32, cfg, state, pawn, combatMagic, CustomSpells, safeName, function() end)
    T.AssertEq(#triggeredSpells, 2, "proj2 must fire right after proj1 cast animation finishes without waiting for impact")
    T.AssertEq(sfxPlays, 0, "impact SFX must still wait for actual projectile impact")
    T.AssertTrue(inst.cueStates[1].trackedSpellActor == sa1, "proj1 keeps its own SpellActor")
    T.AssertTrue(inst.cueStates[2].trackedSpellActor == sa2, "proj2 claims its own SpellActor without stealing proj1's")

    -- Now proj1 impacts (sa1 becomes invalid / disappears after flying)
    sa1._valid = false
    TimelineRunner.Tick(inst.startedAt + 0.60, cfg, state, pawn, combatMagic, CustomSpells, safeName, function() end)
    T.AssertEq(inst.cueStates[1].status, "done", "proj1 completes on projectile impact")
    T.AssertTrue(inst.cueStates[1].impactOccurred, "proj1 recorded real impact")
    TimelineRunner.Tick(inst.startedAt + 0.61, cfg, state, pawn, combatMagic, CustomSpells, safeName, function() end)
    T.AssertEq(sfxPlays, 1, "proj1 impact SFX fires on proj1 impact")

    -- Now proj2 impacts (sa2 disappears)
    sa2._valid = false
    TimelineRunner.Tick(inst.startedAt + 0.90, cfg, state, pawn, combatMagic, CustomSpells, safeName, function() end)
    T.AssertEq(inst.cueStates[2].status, "done", "proj2 completes on projectile impact")
    TimelineRunner.Tick(inst.startedAt + 0.91, cfg, state, pawn, combatMagic, CustomSpells, safeName, function() end)
    T.AssertEq(sfxPlays, 2, "proj2 impact SFX fires on proj2 impact")
end)

T.Test("back-to-back spell cues without trackImpact wait on montage and handle late/missing montages", function()
    Mock.Reset()
    TimelineRunner.ClearValidationCache()

    local spellClass = Mock.MakeUObject("Class /Script/Dominion.DominionSpellData")
    Mock.RegisterPath("/Script/Dominion.DominionSpellData", spellClass)
    local sp1 = Mock.MakeUObject("DominionSpellData /Game/DA_S1.DA_S1", { IsA = function(_, c) return c and c:GetFullName():find("DominionSpellData", 1, true) ~= nil end })
    local sp2 = Mock.MakeUObject("DominionSpellData /Game/DA_S2.DA_S2", { IsA = function(_, c) return c and c:GetFullName():find("DominionSpellData", 1, true) ~= nil end })
    local montLate = Mock.MakeUObject("AnimMontage /Game/AM_Late.AM_Late", { SequenceLength = 0.0, RateScale = 1.0 })

    local currentMontage = nil
    local playing = false
    local animInst = Mock.MakeUObject("AnimInstance /Game/ABP_Player2.ABP_Player2", {
        GetCurrentActiveMontage = function() return currentMontage end,
        Montage_IsPlaying = function(_, m) return playing and m == montLate end,
        Montage_SetPlayRate = function() end,
    })
    local mesh = Mock.MakeUObject("SkeletalMeshComponent /Game/Mesh2", {
        GetAnimInstance = function() return animInst end,
    })
    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C /Game/Player2", {
        Mesh = mesh,
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })

    local fired = {}
    local bpLib = Mock.MakeUObject("Default__DominionRuntimeBlueprintLibrary", {
        TriggerModularAbilityForPlayer = function(_, _, spObj)
            table.insert(fired, spObj:GetFullName())
        end,
    })
    Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

    local def = {
        jsonCues = {
            { type = "spell", id = "s1", at = "@0.00", asset = "DA_S1" },
            { type = "spell", id = "s2", at = ">",     asset = "DA_S2" },
        },
    }
    local tl = TimelineParser.BuildTimeline(def)
    local state = { SpellRegistry = { da_s1 = { spellObj = sp1 }, da_s2 = { spellObj = sp2 } } }
    local entry = { shortName = "ChainNoImpact", customOverrideSpeed = 1.0, timeline = tl, customDef = def }

    local inst = TimelineRunner.StartSpellTimeline({}, state, pawn, nil, entry, 1.0, CustomSpells, safeName, function() end)
    T.AssertEq(#fired, 1)
    T.AssertFalse(inst.cueStates[1].trackingImpact, "non-impact spell chain must not force impact tracking")
    T.AssertFalse(inst.cueStates[1].castDone, "waits for late montage latch")

    -- Montage starts 0.05s after trigger
    currentMontage = montLate
    playing = true
    TimelineRunner.Tick(inst.startedAt + 0.05, {}, state, pawn, nil, CustomSpells, safeName, function() end)
    T.AssertTrue(inst.cueStates[1].castMontage == montLate, "late montage latched")
    T.AssertFalse(inst.cueStates[1].castDone, "still playing")
    T.AssertEq(#fired, 1)

    -- Montage finishes at 0.25s
    playing = false
    currentMontage = nil
    TimelineRunner.Tick(inst.startedAt + 0.25, {}, state, pawn, nil, CustomSpells, safeName, function() end)
    T.AssertTrue(inst.cueStates[1].castDone, "castDone set when Montage_IsPlaying returns false")
    TimelineRunner.Tick(inst.startedAt + 0.26, {}, state, pawn, nil, CustomSpells, safeName, function() end)
    T.AssertEq(#fired, 2, "s2 fires right after s1 montage finishes")
end)

T.Test("custom_spell runtime guards block circular references, max nesting depth, and missing registry entries", function()
    Mock.Reset()
    TimelineRunner.ClearValidationCache()

    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C /Game/PlayerGuard", {
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })

    local logs = {}
    local function debugLog(msg) table.insert(logs, tostring(msg)) end

    -- 1. Circular reference (CycleSpell -> CycleSpell) + missing custom spell
    local cycleDef = {
        jsonCues = {
            { type = "custom_spell", at = "@0.00", asset = "CycleSpell" },
            { type = "custom_spell", at = "@0.00", asset = "DoesNotExistSpell" },
        },
    }
    local cycleTl = TimelineParser.BuildTimeline(cycleDef)
    local cycleEntry = {
        shortName = "CycleSpell",
        isCustomSpell = true,
        suppressBaseSpell = true,
        customOverrideSpeed = 1.0,
        timeline = cycleTl,
        customDef = cycleDef,
    }

    -- 2. Max nesting depth chain: Depth0 -> Depth1 -> ... -> Depth7 (capped at depth 6)
    local state = {
        SpellRegistry = {
            cyclespell = cycleEntry,
        }
    }
    local reachedDepth7 = false
    local sfxClass = Mock.MakeUObject("Class /Script/Engine.SoundBase")
    Mock.RegisterPath("/Script/Engine.SoundBase", sfxClass)
    local sfxObj = Mock.MakeUObject("SoundWave /Game/SW_Depth7.SW_Depth7", {
        IsA = function(_, c) return c and c:GetFullName():find("SoundBase", 1, true) ~= nil end
    })
    Mock.RegisterPath("/Game/SW_Depth7.SW_Depth7", sfxObj)
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        PlaySoundAtLocation = function() reachedDepth7 = true end,
    }))

    for i = 0, 6 do
        local def = {
            jsonCues = {
                { type = "custom_spell", at = "@0.00", asset = "Depth" .. tostring(i + 1) },
            },
        }
        state.SpellRegistry["depth" .. tostring(i)] = {
            shortName = "Depth" .. tostring(i),
            isCustomSpell = true,
            suppressBaseSpell = true,
            customOverrideSpeed = 1.0,
            timeline = TimelineParser.BuildTimeline(def),
            customDef = def,
        }
    end
    local def7 = {
        jsonCues = {
            { type = "sfx", at = "@0.00", asset = "/Game/SW_Depth7.SW_Depth7" },
        },
    }
    state.SpellRegistry["depth7"] = {
        shortName = "Depth7",
        isCustomSpell = true,
        suppressBaseSpell = true,
        customOverrideSpeed = 1.0,
        timeline = TimelineParser.BuildTimeline(def7),
        customDef = def7,
    }

    local instCycle = TimelineRunner.StartSpellTimeline({}, state, pawn, nil, cycleEntry, 1.0, CustomSpells, safeName, debugLog)
    T.AssertNotNil(instCycle)
    T.AssertEq(instCycle.cueStates[1].expectedDur, 0.0, "circular custom_spell cue skipped with 0 duration")
    T.AssertEq(instCycle.cueStates[2].expectedDur, 0.0, "missing custom_spell cue skipped with 0 duration")

    local instDepth = TimelineRunner.StartSpellTimeline({}, state, pawn, nil, state.SpellRegistry["depth0"], 1.0, CustomSpells, safeName, debugLog)
    T.AssertNotNil(instDepth)
    T.AssertFalse(reachedDepth7, "nesting depth >= 6 must stop before executing Depth7")
end)

T.Test("requireImpact=true cancels cue without impact and staminaCost logs debug output", function()
    Mock.Reset()
    TimelineRunner.ClearValidationCache()

    local vfxClass = Mock.MakeUObject("Class /Script/Niagara.NiagaraSystem")
    Mock.RegisterPath("/Script/Niagara.NiagaraSystem", vfxClass)
    local vfxObj = Mock.MakeUObject("NiagaraSystem /Game/NS_ReqImp.NS_ReqImp", {
        IsA = function(_, c) return c and c:GetFullName():find("NiagaraSystem", 1, true) ~= nil end
    })
    Mock.RegisterPath("/Game/NS_ReqImp.NS_ReqImp", vfxObj)

    local spawnedVfx = 0
    Mock.RegisterPath("/Script/Niagara.Default__NiagaraFunctionLibrary", Mock.MakeUObject("Default__NiagaraFunctionLibrary", {
        SpawnSystemAtLocation = function() spawnedVfx = spawnedVfx + 1 end,
    }))

    local staminaSpent = 0
    local stamComp = Mock.MakeUObject("StaminaComponent_0", {
        ConsumeStamina = function(_, amt) staminaSpent = staminaSpent + amt end,
    })
    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C /Game/PlayerStam", {
        StaminaComponent = stamComp,
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })

    local logs = {}
    local function debugLog(msg) table.insert(logs, tostring(msg)) end

    local def = {
        jsonCues = {
            { type = "vfx", at = "@0.00", asset = "/Game/NS_ReqImp.NS_ReqImp", requireImpact = true },
            { type = "stamina", at = "@0.00", staminaCost = 15 },
        },
    }
    local tl = TimelineParser.BuildTimeline(def)
    local entry = { shortName = "ReqImpactAndStam", customOverrideSpeed = 1.0, timeline = tl, customDef = def }

    local inst = TimelineRunner.StartSpellTimeline({}, { SpellRegistry = {} }, pawn, nil, entry, 1.0, CustomSpells, safeName, debugLog)
    T.AssertNotNil(inst)
    T.AssertEq(spawnedVfx, 0, "requireImpact=true must cancel VFX when no impact occurred")
    T.AssertEq(inst.cueStates[1].status, "done", "cancelled requireImpact cue marked done")
    T.AssertEq(staminaSpent, 15, "stamina cue consumes configured staminaCost")

    local sawCancelLog = false
    local sawStamLog = false
    for _, l in ipairs(logs) do
        if l:find("requireImpact=true", 1, true) then sawCancelLog = true end
        if l:find("stamina cost", 1, true) then sawStamLog = true end
    end
    T.AssertTrue(sawCancelLog, "debug log records requireImpact cancellation")
    T.AssertTrue(sawStamLog, "debug log records stamina cost")
end)

T.Test("actor cue attaches to weapon_right, weapon_left, and actor:<id>", function()
    Mock.Reset()
    CustomSpells.ClearCache()
    TimelineRunner.ClearValidationCache()

    local uClass = Mock.MakeUObject("Class /Script/CoreUObject.Class")
    Mock.RegisterPath("/Script/CoreUObject.Class", uClass)
    local baseActorClass = Mock.MakeUObject("Class /Script/Engine.Actor")
    Mock.RegisterPath("/Script/Engine.Actor", baseActorClass)
    Mock.RegisterPath("/Script/Engine.Default__KismetMathLibrary", Mock.MakeUObject("Default__KismetMathLibrary", {
        ClassIsChildOf = function(_, child, parent)
            return child ~= nil and parent ~= nil and parent:GetFullName():find("Engine.Actor", 1, true) ~= nil
        end,
    }))
    local actorClass = Mock.MakeUObject("BlueprintGeneratedClass /Game/BP_AttachTest.BP_AttachTest_C", {
        IsA = function(_, c) return c and c:GetFullName():find("CoreUObject.Class", 1, true) ~= nil end,
    })
    Mock.RegisterPath("/Game/BP_AttachTest.BP_AttachTest_C", actorClass)

    local attachedTargets = {}
    local spawnIdx = 0
    local gpStatics = Mock.MakeUObject("Default__GameplayStatics", {
        BeginDeferredActorSpawnFromClass = function()
            spawnIdx = spawnIdx + 1
            local rootComp = Mock.MakeUObject("SceneComponent_Root_" .. tostring(spawnIdx))
            return Mock.MakeUObject("BP_AttachTest_C_" .. tostring(spawnIdx), {
                RootComponent = rootComp,
                K2_AttachToComponent = function(_, comp, socketName)
                    table.insert(attachedTargets, { comp = comp, socket = tostring(socketName) })
                end,
            })
        end,
        FinishSpawningActor = function(_, a) return a end,
    })
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", gpStatics)

    local rightMesh = Mock.MakeUObject("SkeletalMeshComponent_RightHand")
    local leftMesh = Mock.MakeUObject("SkeletalMeshComponent_LeftHand")
    local equipComp = Mock.MakeUObject("PlayerEquipmentComponent_0", {
        GetHeldEquipmentActorRight = function() return Mock.MakeUObject("RightWeaponActor", { GetMesh = function() return rightMesh end }) end,
        GetHeldEquipmentActorLeft = function() return Mock.MakeUObject("LeftWeaponActor", { GetMesh = function() return leftMesh end }) end,
    })
    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C /Game/PlayerAttach", {
        PlayerEquipmentComponent = equipComp,
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })

    local def = {
        allowUnsafeSpawn = true,
        jsonCues = {
            { type = "actor", id = "parent1", at = "@0.00", asset = "/Game/BP_AttachTest.BP_AttachTest_C", attach = "weapon_right", socket = "TipSocket", allowUnsafeSpawn = true },
            { type = "actor", id = "left1",   at = "@0.00", asset = "/Game/BP_AttachTest.BP_AttachTest_C", attach = "weapon_left", allowUnsafeSpawn = true },
            { type = "actor", id = "child1",  at = "@0.00", asset = "/Game/BP_AttachTest.BP_AttachTest_C", attach = "actor:parent1", allowUnsafeSpawn = true },
        },
    }
    local tl = TimelineParser.BuildTimeline(def)
    local entry = { shortName = "AttachActors", customOverrideSpeed = 1.0, timeline = tl, customDef = def }

    local inst = TimelineRunner.StartSpellTimeline({}, { SpellRegistry = {} }, pawn, nil, entry, 1.0, CustomSpells, safeName, function() end)
    T.AssertNotNil(inst)
    T.AssertEq(#attachedTargets, 3, "all three actor attachments should call K2_AttachToComponent")
    T.AssertTrue(attachedTargets[1].comp == rightMesh, "weapon_right attaches to right weapon mesh")
    T.AssertTrue(attachedTargets[2].comp == leftMesh, "weapon_left attaches to left weapon mesh")
    T.AssertTrue(attachedTargets[3].comp == inst.actorsById["parent1"].RootComponent, "actor:parent1 attaches to parent1 RootComponent")
end)

T.Test("StaticFindObject/LoadAsset fallbacks for vfx/sfx/chainstrike, empty-forward AutoTarget, and negative spell-chain offset", function()
    Mock.Reset()
    TimelineRunner.ClearValidationCache()

    local vfxClass = Mock.MakeUObject("Class /Script/Niagara.NiagaraSystem")
    Mock.RegisterPath("/Script/Niagara.NiagaraSystem", vfxClass)
    local sfxClass = Mock.MakeUObject("Class /Script/Engine.SoundBase")
    Mock.RegisterPath("/Script/Engine.SoundBase", sfxClass)
    local spellClass = Mock.MakeUObject("Class /Script/Dominion.DominionSpellData")
    Mock.RegisterPath("/Script/Dominion.DominionSpellData", spellClass)

    local vfxFallback = Mock.MakeUObject("NiagaraSystem /Game/NS_LoadFallback.NS_LoadFallback", {
        IsA = function(_, c) return c and c:GetFullName():find("NiagaraSystem", 1, true) ~= nil end
    })
    local sfxFallback = Mock.MakeUObject("SoundWave /Game/SW_LoadFallback.SW_LoadFallback", {
        IsA = function(_, c) return c and c:GetFullName():find("SoundBase", 1, true) ~= nil end
    })
    local origLoadAsset = _G.LoadAsset
    _G.LoadAsset = function(path)
        if path == "/Game/NS_LoadFallback.NS_LoadFallback" then
            Mock.RegisterPath(path, vfxFallback)
        elseif path == "/Game/SW_LoadFallback.SW_LoadFallback" then
            Mock.RegisterPath(path, sfxFallback)
        end
    end

    local vfxSpawns = 0
    local sfxPlays = 0
    Mock.RegisterPath("/Script/Niagara.Default__NiagaraFunctionLibrary", Mock.MakeUObject("Default__NiagaraFunctionLibrary", {
        SpawnSystemAtLocation = function() vfxSpawns = vfxSpawns + 1 end,
    }))
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        PlaySoundAtLocation = function() sfxPlays = sfxPlays + 1 end,
    }))

    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C /Game/PlayerFallback", {
        K2_GetActorLocation = function() return { X = 100, Y = 200, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })

    local logs = {}
    local function debugLog(msg) table.insert(logs, tostring(msg)) end

    -- Exercise vfx, sfx, and chainstrike LoadAsset fallback (customSpells=nil) + empty-forward AutoTarget (no enemies)
    local defFallback = {
        jsonCues = {
            { type = "vfx", at = "@0.00", asset = "/Game/NS_LoadFallback.NS_LoadFallback", target = "hit_targets" },
            { type = "sfx", at = "@0.00", asset = "/Game/SW_LoadFallback.SW_LoadFallback" },
            { type = "chainstrike", at = "@0.00", asset = "/Game/NS_LoadFallback.NS_LoadFallback", sfx = "/Game/SW_LoadFallback.SW_LoadFallback", count = 1, interval = 0.05 },
        },
    }
    local tlFallback = TimelineParser.BuildTimeline(defFallback)
    local entryFallback = { shortName = "LoadAssetFallback", customOverrideSpeed = 1.0, timeline = tlFallback, customDef = defFallback }
    local ok, err = pcall(function()
        local inst = TimelineRunner.StartSpellTimeline({}, { SpellRegistry = {} }, pawn, nil, entryFallback, 1.0, nil, safeName, debugLog)
        T.AssertNotNil(inst)
        T.AssertTrue(vfxSpawns >= 1, "vfx LoadAsset fallback spawned Niagara system")
        T.AssertTrue(sfxPlays >= 1, "sfx LoadAsset fallback played sound")
    end)
    _G.LoadAsset = origLoadAsset
    T.AssertTrue(ok, "LoadAsset fallback test should not error: " .. tostring(err))

    local sawEmptyForward = false
    for _, l in ipairs(logs) do
        if l:find("EMPTY-FORWARD", 1, true) then sawEmptyForward = true end
    end
    T.AssertTrue(sawEmptyForward, "AutoTarget with no enemies logs EMPTY-FORWARD fallback")

    -- Exercise waitOnSpellCast with negative offset (at=">-0.10") before anchor cast ends
    local mont1 = Mock.MakeUObject("AnimMontage /Game/AM_NegOff.AM_NegOff", { SequenceLength = 0.50, RateScale = 1.0 })
    local sp1 = Mock.MakeUObject("DominionSpellData /Game/DA_Neg1.DA_Neg1", {
        IsA = function(_, c) return c and c:GetFullName():find("DominionSpellData", 1, true) ~= nil end,
        Modules = { Modules = makeTArray({ { Module = Mock.MakeUObject("SpellModule_PlayMontage_Neg", { Montage = mont1 }) } }) },
    })
    local sp2 = Mock.MakeUObject("DominionSpellData /Game/DA_Neg2.DA_Neg2", {
        IsA = function(_, c) return c and c:GetFullName():find("DominionSpellData", 1, true) ~= nil end,
    })
    local animInst = Mock.MakeUObject("AnimInstance /Game/ABP_Neg", {
        GetCurrentActiveMontage = function() return mont1 end,
        Montage_IsPlaying = function(_, m) return m == mont1 end,
        Montage_SetPlayRate = function() end,
    })
    pawn.Mesh = Mock.MakeUObject("SkeletalMeshComponent /Game/MeshNeg", { GetAnimInstance = function() return animInst end })

    local fired = {}
    Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", Mock.MakeUObject("Default__DominionRuntimeBlueprintLibrary", {
        TriggerModularAbilityForPlayer = function(_, _, spObj) table.insert(fired, spObj:GetFullName()) end,
    }))

    local defNeg = {
        jsonCues = {
            { type = "spell", id = "n1", at = "@0.00", asset = "DA_Neg1" },
            { type = "spell", id = "n2", at = ">-0.10", asset = "DA_Neg2" },
        },
    }
    local tlNeg = TimelineParser.BuildTimeline(defNeg)
    local stateNeg = { SpellRegistry = { da_neg1 = { spellObj = sp1 }, da_neg2 = { spellObj = sp2 } } }
    local entryNeg = { shortName = "NegOffsetChain", customOverrideSpeed = 1.0, timeline = tlNeg, customDef = defNeg }
    local instNeg = TimelineRunner.StartSpellTimeline({}, stateNeg, pawn, nil, entryNeg, 1.0, CustomSpells, safeName, function() end)
    T.AssertEq(#fired, 1, "only n1 fires at t=0")
    -- At t=0.20 (< 0.50 - 0.10 = 0.40), n2 should not fire yet
    TimelineRunner.Tick(instNeg.startedAt + 0.20, {}, stateNeg, pawn, nil, CustomSpells, safeName, function() end)
    T.AssertEq(#fired, 1, "n2 waits until estEnd - 0.10")
    -- At t=0.42 (>= 0.40), n2 fires early while n1 cast is still running
    TimelineRunner.Tick(instNeg.startedAt + 0.42, {}, stateNeg, pawn, nil, CustomSpells, safeName, function() end)
    T.AssertEq(#fired, 2, "n2 fires at negative offset before n1 cast finishes")
end)

T.Test("regression: fixed-timestamp spell cues defer while CurrentSpellActor is active and respect 1.5s safety cap", function()
    Mock.Reset()
    local pawn = Mock.MakeUObject("PlayerCharacter /Game/P_WaterCombo")
    local combatMagic = Mock.MakeUObject("PlayerCombatMagicComponent /Game/CM_WaterCombo")
    combatMagic.CurrentSpellActor = nil

    local isSpell = function(_, c) return c and c:GetFullName():find("DominionSpellData", 1, true) ~= nil end
    local spBolt = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Water_01.DA_Spell_Primary_Water_01", { IsA = isSpell })
    local spTsunami = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Water_04.DA_Spell_Primary_Water_04", { IsA = isSpell })
    local spWaterfall = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Water_03.DA_Spell_Primary_Water_03", { IsA = isSpell })

    local fired = {}
    Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", Mock.MakeUObject("Default__DominionRuntimeBlueprintLibrary", {
        TriggerModularAbilityForPlayer = function(_, _, spObj)
            table.insert(fired, spObj:GetFullName())
            -- Simulate Dragonwilds setting CurrentSpellActor while the spell is casting
            combatMagic.CurrentSpellActor = Mock.MakeUObject("DominionSpellActor /Game/SA_" .. tostring(#fired))
        end,
    }))

    local def = {
        jsonCues = {
            { type = "spell", at = 0,    asset = "DA_Spell_Primary_Water_01", speed = 2 },
            { type = "spell", at = 0.33, asset = "DA_Spell_Primary_Water_04", speed = 2 },
            { type = "spell", at = 0.66, asset = "DA_Spell_Primary_Water_03", speed = 2 },
        },
    }
    local tl = TimelineParser.BuildTimeline(def)
    local state = {
        SpellRegistry = {
            da_spell_primary_water_01 = { spellObj = spBolt },
            da_spell_primary_water_04 = { spellObj = spTsunami },
            da_spell_primary_water_03 = { spellObj = spWaterfall },
        },
    }
    local entry = { shortName = "WaterTestCombo", customOverrideSpeed = 1.0, timeline = tl, customDef = def }

    local inst = TimelineRunner.StartSpellTimeline({}, state, pawn, combatMagic, entry, 1.0, CustomSpells, safeName, function() end)
    T.AssertEq(#fired, 1, "Water_01 fires immediately at t=0")
    T.AssertContains(fired[1], "DA_Spell_Primary_Water_01")

    -- At t=0.35, Water_01 is still casting (CurrentSpellActor is valid): Water_04 must defer, not drop
    TimelineRunner.Tick(inst.startedAt + 0.35, {}, state, pawn, combatMagic, CustomSpells, safeName, function() end)
    T.AssertEq(#fired, 1, "Water_04 defers while Water_01 CurrentSpellActor is still active")

    -- Once Water_01 finishes (CurrentSpellActor clears), Water_04 fires immediately on the next tick
    combatMagic.CurrentSpellActor = nil
    TimelineRunner.Tick(inst.startedAt + 0.45, {}, state, pawn, combatMagic, CustomSpells, safeName, function() end)
    T.AssertEq(#fired, 2, "Water_04 fires as soon as Water_01 CurrentSpellActor clears")
    T.AssertContains(fired[2], "DA_Spell_Primary_Water_04")

    -- At t=0.70, Water_04 is still casting: Water_03 defers
    TimelineRunner.Tick(inst.startedAt + 0.70, {}, state, pawn, combatMagic, CustomSpells, safeName, function() end)
    T.AssertEq(#fired, 2, "Water_03 defers while Water_04 CurrentSpellActor is still active")

    -- Even if CurrentSpellActor stayed stuck past fireAt (0.66) + 1.5s = 2.16s, safety cap allows Water_03 to fire
    TimelineRunner.Tick(inst.startedAt + 2.20, {}, state, pawn, combatMagic, CustomSpells, safeName, function() end)
    T.AssertEq(#fired, 3, "Water_03 fires once 1.5s safety cap elapses even if CurrentSpellActor remained valid")
    T.AssertContains(fired[3], "DA_Spell_Primary_Water_03")
end)

T.Test("regression: VFX cues apply world & relative transform/rotation before Activate and JSON accepts rotation/loc aliases", function()
    Mock.Reset()
    CustomSpells.ClearCache()
    TimelineRunner.ClearValidationCache()
    local cls = registerCoreClasses()

    -- 1. JSON parser supports both rot/rotation and offset/loc/location aliases
    local parsed = TimelineParser.BuildTimeline({
        jsonCues = {
            { type = "vfx", at = 0, asset = "/Game/VFX/NS_Test.NS_Test", rotation = { 15, 180, -30 }, loc = { 100, 20, 50 }, scale = 2.0 },
            { type = "vfx", at = 0, asset = "/Game/VFX/NS_Test.NS_Test", attach = "player", rot = { 10, 90, 5 }, offset = { 10, 20, 30 }, scale = { 1.5, 2.0, 2.5 } },
        },
    })
    T.AssertEq(#parsed.cues, 2, "parsed 2 vfx cues")
    T.AssertNear(parsed.cues[1].params.rot.Pitch, 15.0, 0.01, "rotation alias Pitch")
    T.AssertNear(parsed.cues[1].params.rot.Yaw, 180.0, 0.01, "rotation alias Yaw")
    T.AssertNear(parsed.cues[1].params.rot.Roll, -30.0, 0.01, "rotation alias Roll")
    T.AssertNear(parsed.cues[1].params.offset.X, 100.0, 0.01, "loc alias X")
    T.AssertNear(parsed.cues[1].params.offset.Y, 20.0, 0.01, "loc alias Y")
    T.AssertNear(parsed.cues[1].params.offset.Z, 50.0, 0.01, "loc alias Z")

    -- 2. Verify world-space SpawnSystemAtLocation & attached SpawnSystemAttached apply transform before Activate(true)
    local vfxObj = Mock.MakeUObject("NiagaraSystem /Game/VFX/NS_Test.NS_Test", {
        IsA = isAName("NiagaraSystem"),
    })
    Mock.RegisterPath("/Game/VFX/NS_Test.NS_Test", vfxObj)

    local worldOrder = {}
    local worldApplied = {}
    local attachedOrder = {}
    local attachedApplied = {}

    local nsLib = Mock.MakeUObject("Default__NiagaraFunctionLibrary", {
        SpawnSystemAtLocation = function(_, _ctx, _sys, loc, rot, scale, _autoDest, autoAct)
            worldApplied.autoActivate = autoAct
            worldApplied.spawnLoc = loc
            worldApplied.spawnRot = rot
            return Mock.MakeUObject("NC_World", {
                K2_SetWorldLocationAndRotation = function(_, l, r)
                    table.insert(worldOrder, "transform")
                    worldApplied.setLoc = l
                    worldApplied.setRot = r
                end,
                SetWorldScale3D = function(_, s)
                    table.insert(worldOrder, "scale")
                    worldApplied.setScale = s
                end,
                Activate = function(_, reset)
                    table.insert(worldOrder, "activate")
                    worldApplied.activated = reset
                end,
            })
        end,
        SpawnSystemAttached = function(_, _sys, _comp, _sock, loc, rot, _locType, _autoDest, autoAct)
            attachedApplied.autoActivate = autoAct
            attachedApplied.spawnLoc = loc
            attachedApplied.spawnRot = rot
            return Mock.MakeUObject("NC_Attached", {
                K2_SetRelativeLocationAndRotation = function(_, l, r)
                    table.insert(attachedOrder, "transform")
                    attachedApplied.setLoc = l
                    attachedApplied.setRot = r
                end,
                SetRelativeScale3D = function(_, s)
                    table.insert(attachedOrder, "scale")
                    attachedApplied.setScale = s
                end,
                Activate = function(_, reset)
                    table.insert(attachedOrder, "activate")
                    attachedApplied.activated = reset
                end,
            })
        end,
    })
    Mock.RegisterPath("/Script/Niagara.Default__NiagaraFunctionLibrary", nsLib)

    local pawnMesh = Mock.MakeUObject("SkeletalMeshComponent_Player")
    local pawn = Mock.MakeUObject("DominionPlayerCharacter_VfxTf", {
        Mesh = pawnMesh,
        K2_GetActorLocation = function() return { X = 1000, Y = 2000, Z = 100 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 90, Roll = 0 } end,
    })
    local entry = { shortName = "VfxTransformTest", customOverrideSpeed = 1.0, timeline = parsed, customDef = {} }
    TimelineRunner.StartSpellTimeline({}, {}, pawn, nil, entry, 1.0, CustomSpells, safeName, function() end)

    -- World-space VFX assertions: yaw=90 + 180 = 270, pitch=15, roll=-30; offset (100,20,50) rotated by yaw=90 -> (-20, 100, 50)
    T.AssertFalse(worldApplied.autoActivate, "SpawnSystemAtLocation spawns with bAutoActivate=false")
    T.AssertNotNil(worldApplied.setRot, "K2_SetWorldLocationAndRotation called on world VFX")
    T.AssertNear(worldApplied.setRot.Pitch, 15.0, 0.01, "world VFX Pitch applied")
    T.AssertNear(worldApplied.setRot.Yaw, 270.0, 0.01, "world VFX Yaw = pawnYaw + cueRot.Yaw")
    T.AssertNear(worldApplied.setRot.Roll, -30.0, 0.01, "world VFX Roll applied")
    T.AssertNear(worldApplied.setLoc.X, 980.0, 0.01, "world VFX X transformed by pawn yaw")
    T.AssertNear(worldApplied.setLoc.Y, 2100.0, 0.01, "world VFX Y transformed by pawn yaw")
    T.AssertNear(worldApplied.setLoc.Z, 150.0, 0.01, "world VFX Z offset applied")
    T.AssertTrue(worldApplied.activated, "world VFX Activate(true) called after transform/scale")
    T.AssertEq(worldOrder[1], "transform", "world VFX transform applied before scale/activate")
    T.AssertEq(worldOrder[2], "scale", "world VFX scale applied before activate")
    T.AssertEq(worldOrder[3], "activate", "world VFX activated last")

    -- Attached VFX assertions
    T.AssertFalse(attachedApplied.autoActivate, "SpawnSystemAttached spawns with bAutoActivate=false")
    T.AssertNotNil(attachedApplied.setRot, "K2_SetRelativeLocationAndRotation called on attached VFX")
    T.AssertNear(attachedApplied.setRot.Pitch, 10.0, 0.01, "attached VFX relative Pitch applied")
    T.AssertNear(attachedApplied.setRot.Yaw, 90.0, 0.01, "attached VFX relative Yaw applied")
    T.AssertNear(attachedApplied.setRot.Roll, 5.0, 0.01, "attached VFX relative Roll applied")
    T.AssertNear(attachedApplied.setLoc.X, 10.0, 0.01, "attached VFX relative X applied")
    T.AssertNear(attachedApplied.setLoc.Y, 20.0, 0.01, "attached VFX relative Y applied")
    T.AssertNear(attachedApplied.setLoc.Z, 30.0, 0.01, "attached VFX relative Z applied")
    T.AssertTrue(attachedApplied.activated, "attached VFX Activate(true) called after transform/scale")
    T.AssertEq(attachedOrder[1], "transform", "attached VFX transform applied before scale/activate")
    T.AssertEq(attachedOrder[2], "scale", "attached VFX scale applied before activate")
    T.AssertEq(attachedOrder[3], "activate", "attached VFX activated last")
end)

T.Test("regression: looping SFX auto-stops when timeline finishes or cancels even without explicit dur", function()
    Mock.Reset()

    -- 1. Unit checks for IsLoopingSound detection paths
    T.AssertTrue(TimelineRunner.IsLoopingSound(Mock.MakeUObject("SoundWave /Game/S1.S1", {
        IsLooping = function() return true end,
    }), "/Game/S1.S1"), "IsLooping() == true detected")
    T.AssertTrue(TimelineRunner.IsLoopingSound(Mock.MakeUObject("SoundWave /Game/S2.S2", {
        bLooping = true,
    }), "/Game/S2.S2"), "bLooping == true detected")
    T.AssertTrue(TimelineRunner.IsLoopingSound(Mock.MakeUObject("SoundWave /Game/S3.S3", {
        GetDuration = function() return 10000.0 end,
    }), "/Game/S3.S3"), "GetDuration() >= 1000 detected")
    T.AssertTrue(TimelineRunner.IsLoopingSound(Mock.MakeUObject("SoundWave /Game/S4.S4", {
        Duration = 10000.0,
    }), "/Game/S4.S4"), "Duration >= 1000 detected")
    T.AssertTrue(TimelineRunner.IsLoopingSound(nil, "/Game/Audio/SFX_Fire_Loop.SFX_Fire_Loop"), "name _loop detected")
    T.AssertFalse(TimelineRunner.IsLoopingSound(Mock.MakeUObject("SoundWave /Game/SFX_Hit.SFX_Hit", {
        IsLooping = function() return false end,
        bLooping = false,
        GetDuration = function() return 1.2 end,
        Duration = 1.2,
    }), "/Game/SFX_Hit.SFX_Hit"), "one-shot sound is not looping")

    -- 2. End-to-end: looping SFX without explicit dur is stopped when timeline finishes;
    --    non-looping one-shot SFX without explicit dur is left to finish naturally.
    local loopFadeCount = 0
    local oneShotFadeCount = 0
    local loopSound = Mock.MakeUObject("SoundWave /Game/SFX_Beam_Loop.SFX_Beam_Loop", {
        IsA = isAName("SoundBase"),
        bLooping = true,
    })
    local oneShotSound = Mock.MakeUObject("SoundWave /Game/SFX_Snap.SFX_Snap", {
        IsA = isAName("SoundBase"),
        bLooping = false,
        Duration = 0.8,
    })
    Mock.RegisterPath("/Game/SFX_Beam_Loop.SFX_Beam_Loop", loopSound)
    Mock.RegisterPath("/Game/SFX_Snap.SFX_Snap", oneShotSound)

    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        SpawnSoundAtLocation = function(_, _, soundObj)
            if soundObj == loopSound then
                return Mock.MakeUObject("AudioComp_Loop", {
                    FadeOut = function() loopFadeCount = loopFadeCount + 1 end,
                })
            end
            return Mock.MakeUObject("AudioComp_OneShot", {
                FadeOut = function() oneShotFadeCount = oneShotFadeCount + 1 end,
            })
        end,
    }))

    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_0", {
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
        GetActorForwardVector = function() return { X = 1, Y = 0, Z = 0 } end,
        GetActorRightVector = function() return { X = 0, Y = 1, Z = 0 } end,
    })
    local customSpellsMock = {
        FindObjectFast = function(path) return StaticFindObject(path) end,
    }
    local def = {
        name = "LoopSfxTest",
        rawCues = {
            { cueType = "sfx", rawVal = "@0 | /Game/SFX_Beam_Loop.SFX_Beam_Loop", defaultTarget = "player" },
            { cueType = "sfx", rawVal = "@0 | /Game/SFX_Snap.SFX_Snap", defaultTarget = "player" },
        },
    }
    local tl = TimelineParser.BuildTimeline(def)
    local entry = { shortName = "LoopSfxTest", timeline = tl, customDef = def }
    local state = {}
    local inst = TimelineRunner.StartSpellTimeline({}, state, pawn, nil, entry, 1.0, customSpellsMock, safeName, function() end)
    T.AssertNotNil(inst)

    -- Tick once so cues complete and timeline finishes
    TimelineRunner.Tick(inst.startedAt + 0.1, {}, state, pawn, nil, customSpellsMock, safeName, function() end)
    T.AssertTrue(inst.finished, "timeline finished")
    T.AssertEq(loopFadeCount, 1, "looping SFX AudioComponent was automatically faded out on timeline completion")
    T.AssertEq(oneShotFadeCount, 0, "non-looping one-shot SFX was not prematurely cut off")

    -- 3. Recasting/looping the same SFX cue cuts off the previous AudioComponent immediately,
    --    and loopInterval without explicit dur cuts off the track after loopInterval seconds.
    local fadeOrder = {}
    local spawnIdx = 0
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        SpawnSoundAtLocation = function()
            spawnIdx = spawnIdx + 1
            local id = spawnIdx
            return Mock.MakeUObject("AudioComp_Long_" .. tostring(id), {
                FadeOut = function() table.insert(fadeOrder, id) end,
            })
        end,
    }))
    local longDef = {
        name = "LongSfxLoopTest",
        rawCues = {
            { cueType = "sfx", rawVal = "@0 | /Game/SFX_Snap.SFX_Snap | loopInterval=0.4", defaultTarget = "player" },
        },
    }
    local longTl = TimelineParser.BuildTimeline(longDef)
    local longEntry = { shortName = "LongSfxLoopTest", timeline = longTl, customDef = longDef }
    local loopState = {}
    local inst1 = TimelineRunner.StartSpellTimeline({}, loopState, pawn, nil, longEntry, 1.0, customSpellsMock, safeName, function() end)
    T.AssertEq(spawnIdx, 1)
    -- Recast before 0.4s -> must immediately fade out instance 1 before spawning instance 2
    local inst2 = TimelineRunner.StartSpellTimeline({}, loopState, pawn, nil, longEntry, 1.0, customSpellsMock, safeName, function() end)
    T.AssertEq(spawnIdx, 2)
    T.AssertEq(fadeOrder[1], 1, "recasting/looping SFX immediately cuts off previous AudioComponent")
    -- Let inst2 pass loopInterval (0.4s) -> must automatically cut off instance 2
    TimelineRunner.Tick(inst2.startedAt + 0.5, {}, loopState, pawn, nil, customSpellsMock, safeName, function() end)
    T.AssertEq(fadeOrder[2], 2, "loopInterval automatically cuts off SFX track when interval elapses")

    -- 4. StopHoldAnimations immediately stops active SFX with stopOnRelease=true,
    --    while leaving regular one-shot SFX without stopOnRelease untouched.
    local stopRelFades = 0
    local normalFades = 0
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        SpawnSoundAtLocation = function(_, _, soundObj)
            if soundObj == loopSound then
                return Mock.MakeUObject("AudioComp_StopRel", {
                    FadeOut = function() stopRelFades = stopRelFades + 1 end,
                })
            end
            return Mock.MakeUObject("AudioComp_Normal", {
                FadeOut = function() normalFades = normalFades + 1 end,
            })
        end,
    }))
    local holdSfxDef = {
        name = "HoldReleaseSfxTest",
        rawCues = {
            { cueType = "sfx", rawVal = "@0 | /Game/SFX_Beam_Loop.SFX_Beam_Loop | stopOnRelease=true", defaultTarget = "player" },
            { cueType = "sfx", rawVal = "@0 | /Game/SFX_Snap.SFX_Snap", defaultTarget = "player" },
        },
    }
    local holdSfxTl = TimelineParser.BuildTimeline(holdSfxDef)
    local holdSfxEntry = { shortName = "HoldReleaseSfxTest", timeline = holdSfxTl, customDef = holdSfxDef }
    local holdState = {}
    TimelineRunner.StartSpellTimeline({}, holdState, pawn, nil, holdSfxEntry, 1.0, customSpellsMock, safeName, function() end)
    local stoppedCount = TimelineRunner.StopHoldAnimations(holdState, pawn)
    T.AssertEq(stoppedCount, 1, "StopHoldAnimations reports 1 stopped hold-release SFX")
    T.AssertEq(stopRelFades, 1, "stopOnRelease SFX immediately faded out on hold release")
    T.AssertEq(normalFades, 0, "regular one-shot SFX without stopOnRelease was not cut off on hold release")
end)

T.Test("regression: short SFX duration clips immediately via Stop() and UE5 3-arg FadeOut falls back to Stop()", function()
    Mock.Reset()
    local safeName = function(o) return (o and o.GetFullName) and o:GetFullName() or "" end
    local soundObj = Mock.MakeUObject("SoundWave /Game/Audio/Windstomp.Windstomp", {
        IsA = function() return true end,
    })
    local pawn = Mock.MakeUObject("PlayerPawn", {
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })
    local customSpellsMock = {
        FindObjectFast = function() return soundObj end,
    }

    -- 1. Very short explicit duration (0.01s) must call Stop() directly, not FadeOut(0.15)
    local stopCalls, fadeCalls = 0, 0
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        SpawnSoundAtLocation = function()
            return Mock.MakeUObject("AudioComp_ShortClip", {
                FadeOut = function() fadeCalls = fadeCalls + 1 end,
                Stop = function() stopCalls = stopCalls + 1 end,
            })
        end,
    }))
    local shortDef = {
        name = "ShortClipSfxTest",
        rawCues = {
            { cueType = "sfx", rawVal = "@0 | /Game/Audio/Windstomp.Windstomp | dur=0.01", defaultTarget = "player" },
        },
    }
    local shortTl = TimelineParser.BuildTimeline(shortDef)
    local shortState = {}
    local inst1 = TimelineRunner.StartSpellTimeline({}, shortState, pawn, nil,
        { shortName = "ShortClipSfxTest", timeline = shortTl, customDef = shortDef }, 1.0, customSpellsMock, safeName, function() end)
    TimelineRunner.Tick(inst1.startedAt + 0.02, {}, shortState, pawn, nil, customSpellsMock, safeName, function() end)
    T.AssertEq(stopCalls, 1, "dur=0.01 SFX clips immediately via Stop()")
    T.AssertEq(fadeCalls, 0, "dur=0.01 SFX does not linger with FadeOut")

    -- 2. Longer explicit duration (0.5s) passes 3 args to UE5 FadeOut(dur, vol, curve) and falls back to Stop() if FadeOut errors
    local fade3Args = nil
    local fallbackStopCalls = 0
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        SpawnSoundAtLocation = function()
            return Mock.MakeUObject("AudioComp_StrictUE5", {
                FadeOut = function(_, d, v, curve)
                    fade3Args = { d = d, v = v, curve = curve }
                    if curve == nil then error("expected 3 args") end
                end,
                Stop = function() fallbackStopCalls = fallbackStopCalls + 1 end,
            })
        end,
    }))
    local medDef = {
        name = "MedClipSfxTest",
        rawCues = {
            { cueType = "sfx", rawVal = "@0 | /Game/Audio/Windstomp.Windstomp | dur=0.5", defaultTarget = "player" },
        },
    }
    local medTl = TimelineParser.BuildTimeline(medDef)
    local medState = {}
    local inst2 = TimelineRunner.StartSpellTimeline({}, medState, pawn, nil,
        { shortName = "MedClipSfxTest", timeline = medTl, customDef = medDef }, 1.0, customSpellsMock, safeName, function() end)
    TimelineRunner.Tick(inst2.startedAt + 0.55, {}, medState, pawn, nil, customSpellsMock, safeName, function() end)
    T.AssertNotNil(fade3Args, "dur=0.5 SFX invokes FadeOut")
    T.AssertEq(fade3Args.curve, 0, "FadeOut passes UE5 3rd arg FadeCurve=0 (Linear)")
    T.AssertTrue(fade3Args.d <= 0.05, "FadeOut duration is capped for explicit dur")
    T.AssertEq(fallbackStopCalls, 0, "Stop fallback not needed when 3-arg FadeOut succeeds")

    -- 3. If FadeOut throws unconditionally, Stop() fallback still cuts off the audio
    local errStopCalls = 0
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        SpawnSoundAtLocation = function()
            return Mock.MakeUObject("AudioComp_FadeOutThrows", {
                FadeOut = function() error("simulated FadeOut failure") end,
                Stop = function() errStopCalls = errStopCalls + 1 end,
            })
        end,
    }))
    local errState = {}
    local inst3 = TimelineRunner.StartSpellTimeline({}, errState, pawn, nil,
        { shortName = "MedClipSfxTest", timeline = medTl, customDef = medDef }, 1.0, customSpellsMock, safeName, function() end)
    TimelineRunner.Tick(inst3.startedAt + 0.55, {}, errState, pawn, nil, customSpellsMock, safeName, function() end)
    T.AssertEq(errStopCalls, 1, "Stop() fallback executes when FadeOut throws")
end)

T.Test("regression: Luminance CurrentAbilityActor + AbilityInstance.Graph impact tracking fires requireImpact cues", function()
    Mock.Reset()
    local isAName = function(want)
        return function(_, cls)
            local n = type(cls) == "string" and cls or (cls and cls.GetFullName and cls:GetFullName() or "")
            return n:find(want, 1, true) ~= nil
        end
    end
    local safeName = function(o)
        if not o or not o.GetFullName then return "" end
        return o:GetFullName()
    end

    Mock.RegisterPath("/Script/Dominion.ModularAbilityData", Mock.MakeUObject("Class /Script/Dominion.ModularAbilityData"))
    Mock.RegisterPath("/Script/Dominion.DominionSpellData", Mock.MakeUObject("Class /Script/Dominion.DominionSpellData"))
    Mock.RegisterPath("/Script/Niagara.NiagaraSystem", Mock.MakeUObject("Class /Script/Niagara.NiagaraSystem"))
    Mock.RegisterPath("/Script/Engine.Default__GameplayStatics", Mock.MakeUObject("Default__GameplayStatics", {
        ObjectIsA = function() return true end,
    }))
    local airSpell = Mock.MakeUObject("ModularAbilityData /Game/DA_Spell_Primary_Air_01.DA_Spell_Primary_Air_01", {
        IsA = function(_, cls)
            local n = type(cls) == "string" and cls or (cls and cls.GetFullName and cls:GetFullName() or "")
            return n:find("ModularAbilityData", 1, true) ~= nil or n:find("DominionSpellData", 1, true) ~= nil
        end,
    })
    Mock.RegisterPath("/Game/DA_Spell_Primary_Air_01.DA_Spell_Primary_Air_01", airSpell)

    local impactVfx = Mock.MakeUObject("NiagaraSystem /Game/NS_Windstep_Launch.NS_Windstep_Launch", {
        IsA = isAName("NiagaraSystem"),
    })
    Mock.RegisterPath("/Game/NS_Windstep_Launch.NS_Windstep_Launch", impactVfx)

    local vfxSpawnedAt = nil
    Mock.RegisterPath("/Script/Niagara.Default__NiagaraFunctionLibrary", Mock.MakeUObject("Default__NiagaraFunctionLibrary", {
        SpawnSystemAtLocation = function(_, _, sys, loc)
            if sys == impactVfx then
                vfxSpawnedAt = loc
            end
            return Mock.MakeUObject("NC_WindImpact")
        end,
    }))

    local function makeTArray(items)
        return Mock.MakeUObject("TArray", {
            ForEach = function(_, cb)
                for i, v in ipairs(items) do
                    cb(i, { get = function() return v end })
                end
            end,
        })
    end

    local collisionOccurred = false
    local colMod = Mock.MakeUObject("AbilityModule_CollisionRuntime_0", {
        CollisionList = makeTArray({
            {
                bCollisionOccurred = false,
                CollisionEvent = { CollisionPoint = { X = 0, Y = 0, Z = 0 } },
            },
        }),
    })
    local abilityActor = Mock.MakeUObject("ModularAbilityActor_2147375752", {
        K2_GetActorLocation = function() return { X = 600, Y = 250, Z = 50 } end,
        AbilityInstance = Mock.MakeUObject("ModularAbilityInstance_0", {
            Graph = {
                ReplicatedRuntimeModules = makeTArray({}),
                NonReplicatedRuntimeModules = makeTArray({ colMod }),
            },
        }),
    })

    local combatMagic = Mock.MakeUObject("PlayerModularAbilityComponent_0", {
        CurrentAbilityActor = nil,
        CurrentSpellActor = nil,
    })
    Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", Mock.MakeUObject("Default__DominionRuntimeBlueprintLibrary", {
        TriggerModularAbilityForPlayer = function()
            -- Simulate Luminance spawning CurrentAbilityActor (leaving legacy CurrentSpellActor nil)
            combatMagic.CurrentAbilityActor = abilityActor
        end,
    }))

    local pawn = Mock.MakeUObject("BP_PlayerCharacter_Luminance", {
        K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
        K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end,
    })

    local stormDef = {
        name = "StormOfArmadylLuminance",
        rawCues = {
            { cueType = "spell", rawVal = "@0 | DA_Spell_Primary_Air_01 | id=bolt | trackImpact=true | impactTimeout=5", defaultTarget = "player" },
            { cueType = "vfx", rawVal = ">bolt | /Game/NS_Windstep_Launch.NS_Windstep_Launch | target=impact | requireImpact=true", defaultTarget = "impact" },
        },
    }
    local stormTl = TimelineParser.BuildTimeline(stormDef)
    local stormEntry = { shortName = "StormOfArmadylLuminance", timeline = stormTl, customDef = stormDef }
    local st = {
        SpellRegistry = {
            ["da_spell_primary_air_01"] = { spellObj = airSpell, shortName = "DA_Spell_Primary_Air_01" },
        },
    }

    local inst = TimelineRunner.StartSpellTimeline({}, st, pawn, combatMagic, stormEntry, 1.0, CustomSpells, safeName, function() end)
    T.AssertNotNil(inst, "timeline started")

    -- Before collision: projectile is flying, impact should NOT have occurred yet
    TimelineRunner.Tick(inst.startedAt + 0.15, {}, st, pawn, combatMagic, CustomSpells, safeName, function() end)
    T.AssertNil(vfxSpawnedAt, "impact VFX should wait until projectile collides")

    -- Trigger exact collision on AbilityInstance.Graph's CollisionRuntime
    collisionOccurred = true
    colMod.CollisionList = makeTArray({
        {
            bCollisionOccurred = collisionOccurred,
            CollisionEvent = { CollisionPoint = { X = 1200, Y = 500, Z = 100 } },
        },
    })
    TimelineRunner.Tick(inst.startedAt + 0.30, {}, st, pawn, combatMagic, CustomSpells, safeName, function() end)
    -- Next tick fires the >bolt VFX cue
    TimelineRunner.Tick(inst.startedAt + 0.32, {}, st, pawn, combatMagic, CustomSpells, safeName, function() end)

    T.AssertTrue(inst.impactOccurred, "real projectile impact must be recorded from CurrentAbilityActor + AbilityInstance.Graph")
    T.AssertNotNil(vfxSpawnedAt, "requireImpact=true VFX cue must fire at the impact location")
    T.AssertNear(vfxSpawnedAt.X, 1200, 1.0)
    T.AssertNear(vfxSpawnedAt.Y, 500, 1.0)
    T.AssertNear(vfxSpawnedAt.Z, 100, 1.0)
end)

end)
