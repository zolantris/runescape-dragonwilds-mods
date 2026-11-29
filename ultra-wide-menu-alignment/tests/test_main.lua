-- Tests for UltraWideMenuAlignment Scripts/config.lua and Scripts/main.lua

local T = require("test_harness")
local Mock = require("ue4ss_mock")

local function makeWidget(opts)
    local anchors = nil
    local slotAnchors = nil
    local slotOffsets = nil
    local renderTrans = nil
    local inVp = opts.inViewport or false
    local vis = opts.visibility or 0
    local fullName = opts.fullName
    local className = opts.className

    local slot = nil
    if opts.hasSlot then
        slot = {
            GetFullName = function() return "CanvasPanelSlot /Transient.Slot" end,
            GetClass = function()
                return { GetFName = function() return { ToString = function() return "CanvasPanelSlot" end } end }
            end,
            SetAnchors = function(_, a) slotAnchors = a end,
            SetOffsets = function(_, o) slotOffsets = o end,
            GetAnchors = function()
                return { Minimum = { X = 0.0, Y = 0.0 }, Maximum = { X = 1.0, Y = 1.0 } }
            end,
        }
    end

    local w = {
        Slot = slot,
        GetFullName = function() return fullName end,
        GetClass = function()
            if opts.noClass then return nil end
            return { GetFName = function() return { ToString = function() return className end } end }
        end,
        IsInViewport = function() return inVp end,
        GetVisibility = function() return vis end,
        SetAnchorsInViewport = function(_, a) anchors = a end,
        SetRenderTranslation = function(_, t) renderTrans = t end,
        _getAnchors = function() return anchors end,
        _getSlotAnchors = function() return slotAnchors end,
        _getSlotOffsets = function() return slotOffsets end,
        _getRenderTrans = function() return renderTrans end,
        _setFullName = function(n) fullName = n end,
    }
    return w
end

T.Suite("UltraWideMenuAlignment", function()
    T.Test("config.lua returns expected defaults and target panels", function()
        local cfg = require("config")
        T.AssertTrue(cfg.Enabled)
        T.AssertNear(cfg.MinX, 0.25, 1e-6)
        T.AssertNear(cfg.MaxX, 0.75, 1e-6)
        T.AssertEq(cfg.OffsetX, 0)
        T.AssertNotNil(cfg.TargetPanels.WBP_Inventory_MainPanel_C)
        T.AssertNotNil(cfg.TargetPanels.WBP_InGameScreensRoot_C)
    end)

    T.Test("main.lua loads, applies safe zones via hooks/loop, and runs all debug hotkeys", function()
        Mock.Reset()
        local hooks = {}
        local keybinds = {}
        local loopCb = nil
        local writtenFiles = {}
        local fakeConfigTxt = table.concat({
            "Enabled=1",
            "MinX=0.25",
            "MaxX=0.75",
            "OffsetX=0",
            "CenterInventory=true",
            "CenterContainers=yes",
            "CenterStations=on",
            "CenterBuildSpells=1",
            "CenterPauseMenu=1",
            "EnableDebugHotkeys=1",
            "ShowDebugBanner=0",
        }, "\n") .. "\n"

        local origRegisterHook = _G.RegisterHook
        local origRegisterKeyBind = _G.RegisterKeyBind
        local origLoopAsync = _G.LoopAsync
        local origExecuteWithDelay = _G.ExecuteWithDelay
        local origExecuteInGameThread = _G.ExecuteInGameThread
        local origIoOpen = io.open
        local origOsExecute = os.execute
        local origKey = _G.Key
        local origModKey = _G.ModifierKey

        _G.Key = {
            F7 = "F7", NUM_SEVEN = "NUM_SEVEN",
            F8 = "F8", NUM_EIGHT = "NUM_EIGHT",
            F9 = "F9", ADD = "ADD", SUBTRACT = "SUBTRACT",
        }
        _G.ModifierKey = { SHIFT = "SHIFT" }
        _G.RegisterHook = function(path, cb) hooks[path] = cb end
        _G.RegisterKeyBind = function(keyEnum, _, cb) keybinds[keyEnum] = cb end
        _G.LoopAsync = function(_, cb) loopCb = cb end
        _G.ExecuteWithDelay = function(_, cb) cb() end
        _G.ExecuteInGameThread = function(cb) cb() end
        os.execute = function() return true end

        io.open = function(path, mode)
            if type(path) == "string" and path:match("config%.txt$") then
                if mode == "r" then
                    if not fakeConfigTxt then return nil end
                    local lines = {}
                    for l in fakeConfigTxt:gmatch("[^\r\n]+") do lines[#lines + 1] = l end
                    local idx = 0
                    return {
                        lines = function()
                            return function()
                                idx = idx + 1
                                return lines[idx]
                            end
                        end,
                        close = function() end,
                    }
                elseif mode == "w" then
                    return {
                        write = function(_, s) fakeConfigTxt = s end,
                        close = function() end,
                    }
                end
            elseif type(path) == "string" and path:match("snapshot_") and mode == "w" then
                return {
                    write = function(_, s) writtenFiles[path] = s end,
                    close = function() end,
                }
            end
            return origIoOpen(path, mode)
        end

        local ok, err = pcall(function()
            package.loaded["main"] = nil
            require("main")

            -- Create mock widgets: one in viewport, one with CanvasPanelSlot, one ignored Default__, one non-target
            local invWidget = makeWidget({
                fullName = "WBP_Inventory_MainPanel_C /Transient.World.WBP_Inventory_MainPanel_C_0",
                className = "WBP_Inventory_MainPanel_C",
                inViewport = true,
                visibility = 0,
            })
            local craftWidget = makeWidget({
                fullName = "WBP_Crafting_MainPanel_C /Transient.World.WBP_Crafting_MainPanel_C_0",
                className = "WBP_Crafting_MainPanel_C",
                inViewport = false,
                hasSlot = true,
                visibility = 4,
            })
            local defaultWidget = makeWidget({
                fullName = "WBP_Inventory_MainPanel_C /Transient.Default__WBP_Inventory_MainPanel_C",
                className = "WBP_Inventory_MainPanel_C",
                inViewport = true,
            })
            local otherWidget = makeWidget({
                fullName = "WBP_Tooltip_C /Transient.WBP_Tooltip_C_0",
                className = "WBP_Tooltip_C",
                inViewport = true,
            })
            Mock.RegisterClassInstance("UserWidget", invWidget)
            Mock.RegisterClassInstance("UserWidget", craftWidget)
            Mock.RegisterClassInstance("UserWidget", defaultWidget)
            Mock.RegisterClassInstance("UserWidget", otherWidget)

            -- Before WorldReady, hooks & loop are no-ops
            T.AssertFalse(loopCb())
            hooks["/Script/UMG.UserWidget:Construct"]({ get = function() return invWidget end })
            hooks["/Script/UMG.UserWidget:AddToViewport"]({ get = function() return invWidget end })

            -- Trigger ClientRestart -> WorldReady = true, discovers & applies to cached panels
            hooks["/Script/Engine.PlayerController:ClientRestart"]()
            T.AssertNotNil(invWidget._getAnchors())
            T.AssertNear(invWidget._getAnchors().Minimum.X, 0.25, 1e-6)
            T.AssertNear(invWidget._getAnchors().Maximum.X, 0.75, 1e-6)
            T.AssertNotNil(craftWidget._getSlotAnchors())
            T.AssertNotNil(craftWidget._getSlotOffsets())

            -- Trigger Construct & AddToViewport while WorldReady
            hooks["/Script/UMG.UserWidget:Construct"]({ get = function() return invWidget end })
            hooks["/Script/UMG.UserWidget:AddToViewport"]({ get = function() return craftWidget end })
            hooks["/Script/UMG.UserWidget:Construct"]({ get = function() return defaultWidget end })
            hooks["/Script/UMG.UserWidget:Construct"]({ get = function() return otherWidget end })

            -- Trigger LoopAsync while WorldReady
            T.AssertFalse(loopCb())

            -- Trigger all debug hotkeys
            keybinds["F7"]()
            keybinds["NUM_SEVEN"]() -- second run hits [UNCHANGED]
            keybinds["F8"]()
            keybinds["NUM_EIGHT"]()
            keybinds["F9"]()
            keybinds["ADD"]()
            T.AssertEq(invWidget._getRenderTrans().X, 40)
            keybinds["SUBTRACT"]()
            T.AssertEq(invWidget._getRenderTrans().X, 0)

            -- Test stale widget eviction when GetFullName becomes ""
            craftWidget._setFullName("")
            T.AssertFalse(loopCb())

            -- Test disabled debug hotkeys
            fakeConfigTxt = "Enabled=0\nEnableDebugHotkeys=false\n"
            keybinds["F8"]()
            T.AssertFalse(loopCb())
        end)

        io.open = origIoOpen
        os.execute = origOsExecute
        _G.RegisterHook = origRegisterHook
        _G.RegisterKeyBind = origRegisterKeyBind
        _G.LoopAsync = origLoopAsync
        _G.ExecuteWithDelay = origExecuteWithDelay
        _G.ExecuteInGameThread = origExecuteInGameThread
        _G.Key = origKey
        _G.ModifierKey = origModKey
        package.loaded["main"] = nil

        if not ok then error(err) end
    end)
end)
