local UnitEnvironment = ...
local checks = 0
local function expect(value, message)
    checks = checks + 1
    assert(value, message)
end

local function fixture()
    local old, root = { id="old" }, { items={} }
    local function item(condition) return { condition=condition, getCondition=function(self) return self.condition end,
        getDisplayName=function(self) return "Part "..self.condition end,
        setJobDelta=function(self, value) self.jobDelta=value end } end
    local spareA, spareB, broken, wrong = item(87), item(42), item(0), item(90)
    local items = { Tire={spareA, spareB, broken, spareA}, Wrong={wrong} }
    local eligible, installAllowed, removed = true, true, false
    local skipRemovalMutation, skipInstallMutation = false, false
    local rootContainsSpare = true
    local localPlayer, mounted, paused, mechanicCheat = true, false, false, false
    local vehicleOnSquare, uninstallDisabled = true, false
    local registeredPart = true
    local closeActions = true
    local partType, slotId, requiredPart = "Tire", "TireFrontLeft", nil
    local installPredicate="Vehicles.InstallTest.Default"
    local nativeBlocker, installedPrerequisites = nil, {}
    local predicates = 0
    local events = {}
    local part, vehicle, player, queue, menu, contextOverride
    local alternatePart
    local function list(values)
        return { size=function() return #values end, get=function(_, index) return values[index + 1] end }
    end
    local function itemTypeList()
        return list({partType})
    end
    player = {
        getInventory=function() return root end, getPlayerNum=function() return 0 end,
        isDead=function() return false end, isAsleep=function() return false end,
        getVehicle=function() return mounted and {} or nil end, isDraggingCorpse=function() return false end,
        isMechanicsCheat=function() return mechanicCheat end,
    }
    local square = { getMovingObjects=function() return list(vehicleOnSquare and {vehicle} or {}) end }
    part = {
        getVehicle=function() return vehicle end, getId=function() return slotId end,
        getInventoryItem=function() return old end, getItemType=itemTypeList,
        getTable=function(_, name)
            if name == "install" then
                return { time=10, test=installPredicate, requireInstalled=requiredPart }
            end
            if name == "uninstall" then return {} end
        end,
        getScriptPart=function() return {} end,
    }
    alternatePart = {
        getVehicle=function() return vehicle end, getId=function() return "TireFrontRight" end,
        getInventoryItem=function() return old end, getItemType=itemTypeList,
        getTable=part.getTable,
        getScriptPart=part.getScriptPart,
    }
    vehicle = {
        getSquare=function() return square end,
        getPartById=function(_, id)
            if id == slotId then return registeredPart and part or nil end
            if id == "TireFrontRight" then return alternatePart end
        end,
        canUninstallPart=function() return eligible end,
        canInstallPart=function() return installAllowed end,
    }
    local Base = {}
    function Base:new(character)
        return setmetatable({ character=character }, { __index=self })
    end
    function Base:perform()
        local q = self.queue
        if q then
            for index, action in ipairs(q.queue) do
                if action == self then table.remove(q.queue, index); break end
            end
        end
        self.performed = (self.performed or 0) + 1
    end
    function Base:beginAddingActions() self._isAddingActions, self._numAddedActions = true, 0 end
    function Base:endAddingActions() self._isAddingActions, self._numAddedActions = nil, nil end
    local queueApi = { queues={} }
    local function getQueue(character)
        if not queueApi.queues[character] then
            local q = { queue={} }
            function q:removeFromQueue(action)
                for index, entry in ipairs(self.queue) do
                    if entry == action then table.remove(self.queue, index); return true end
                end
                return false
            end
            function q:resetQueue() self.queue={} end
            queueApi.queues[character] = q
        end
        return queueApi.queues[character]
    end
    function queueApi.add(action)
        local q = getQueue(action.character)
        action.queue = q
        local current = q.queue[1]
        if current and current._isAddingActions then
            table.insert(q.queue, 2 + current._numAddedActions, action)
            current._numAddedActions = current._numAddedActions + 1
        else
            q.queue[#q.queue + 1] = action
        end
        return q
    end
    function queueApi.hasAction(action)
        local q = getQueue(action.character)
        for _, entry in ipairs(q.queue) do if entry == action then return true end end
        return false
    end
    local function newNative(kind, item)
        return { Type=kind, character=player, vehicle=vehicle, part=part, item=item,
            perform=function(self) Base.perform(self) end,
            complete=function(self)
                if kind == "ISUninstallVehiclePart" then
                    events[#events+1]="remove"
                    if not skipRemovalMutation then part.item=nil end
                else
                    events[#events+1]="install"
                    if not skipInstallMutation then part.item=item end
                end
                return true
            end }
    end
    part.item = old
    part.getInventoryItem = function() return part.item end
    local function preparation(label) return { Type="preparation", character=player,
        perform=function(self) events[#events+1]=label; Base.perform(self) end } end
    local function cleanup(label) return { Type="cleanup", character=player,
        perform=function(self) events[#events+1]=label; Base.perform(self) end } end
    local function add(action) queueApi.add(action) end
    local nativeMenu = {
        onUninstallPart=function()
            add(preparation("prepare-remove"))
            add(newNative("ISUninstallVehiclePart"))
            if closeActions then add(cleanup("close-remove")) end
        end,
        onInstallPart=function(_, _, chosen)
            add(preparation("prepare-install"))
            add(newNative("ISInstallVehiclePart", chosen))
            if closeActions then add(cleanup("close-install")) end
        end,
    }
    local function context()
        local value = { options={} }
        function value:addOption(text, target, callback, ...)
            local args={...}
            local option={name=text,target=target,onSelect=callback,param1=args[1],param2=args[2]}
            self.options[#self.options+1]=option
            return option
        end
        function value:addSubMenu(option, submenu) option.submenu=submenu end
        return value
    end
    menu = context()
    local mechanics = { doPartContextMenu=function(self, targetPart)
        local target=contextOverride or menu
        self.context=target
        local option=target:addOption("Uninstall", player, nativeMenu.onUninstallPart, targetPart)
        option.notAvailable=uninstallDisabled
        return "native-return", nil, 3
    end }
    mechanics.cheat=false
    mechanics.chr=player
    local itemsRoot={}
    local Globals = {
        Vehicles={InstallTest={Default=function(_, facade)
            predicates=predicates+1
            expect(part.item == old, "real part stays occupied during projection")
            expect(facade:getInventoryItem() == nil, "projection reads vacant")
            if not eligible or requiredPart == slotId or nativeBlocker then return false end
            if requiredPart then
                for name in tostring(requiredPart):gmatch("[^;]+") do
                    if installedPrerequisites[name] == false then return false end
                end
            end
            return true
        end }},
        VehicleUtils={getItems=function() return items end},
        ISVehicleMechanics=mechanics,
        ISVehiclePartMenu=nativeMenu,
        ISBaseTimedAction=Base,
        ISTimedActionQueue=queueApi,
        ISContextMenu={get=function() return menu end,getNew=function() return context() end},
        getPlayerContextMenu=function() return menu end,
        getSpecificPlayer=function() return player end,
        UIManager={getSpeedControls=function() return {getCurrentGameSpeed=function() return paused and 0 or 1 end} end},
        getText=function(key, value)
            if key == "ContextMenu_ModelusReplaceVehiclePartWith" then return "Replace part with "..value end
            if key == "ContextMenu_ModelusReplaceVehiclePart" then return "Replace part" end
            return key
        end,
    }
    local inventory={
        root=function() return root end, isLocalSinglePlayer=function(candidate) return candidate==player and localPlayer end,
        containsDirect=function(container, item) return container==root and item==spareA and rootContainsSpare end,
    }
    local lists={values=function(source)
        local result={}
        if source then for i=0,source:size()-1 do result[#result+1]=source:get(i) end end
        return result
    end}
    local varargs={pack=function(...) return {n=select("#",...),...} end,
        unpack=function(value) return unpack(value,1,value.n) end}
    local env=UnitEnvironment.new(Globals,{
        ["modelus-core/Inventory"]=inventory,["modelus-core/Lists"]=lists,
        ["modelus-core/Varargs"]=varargs,["modelus-core/Diagnostics"]={debug=function() end},
    })
    local replacement=UnitEnvironment.loadFile(
        "mods/modelus/common/media/lua/client/modelus-core/VehiclePartReplacement.lua",env)
    return {
        replacement=replacement, player=player, vehicle=vehicle, part=part, old=old, root=root,
        events=events,
        alternatePart=alternatePart,
        spareA=spareA, spareB=spareB, broken=broken, wrong=wrong, items=items,
        nativeMenu=nativeMenu, mechanics=mechanics, menu=menu, queueApi=queueApi,
        getQueue=function() return getQueue(player) end, context=context, Base=Base,
        setEligible=function(value) eligible=value end, setInstallAllowed=function(value) installAllowed=value end,
        setSkipRemovalMutation=function(value) skipRemovalMutation=value end,
        setSkipInstallMutation=function(value) skipInstallMutation=value end,
        setRootContainsSpare=function(value) rootContainsSpare=value end,
        setLocalPlayer=function(value) localPlayer=value end, setMounted=function(value) mounted=value end,
        setPaused=function(value) paused=value end, setMechanicCheat=function(value)
            mechanicCheat=value; mechanics.cheat=value
        end,
        setVehicleOnSquare=function(value) vehicleOnSquare=value end,
        setPartRegistered=function(value) registeredPart=value end,
        setCloseActions=function(value) closeActions=value end,
        setUninstallDisabled=function(value) uninstallDisabled=value end,
        setSlot=function(kind,id,required) partType,slotId,requiredPart=kind,id,required end,
        setNativeBlocker=function(value) nativeBlocker=value end,
        setPrerequisite=function(name,present) installedPrerequisites[name]=present end,
        setInstallPredicate=function(value) installPredicate=value end,
        setRoot=function(value) root=value end,
        predicates=function() return predicates end,
        setMenu=function(value) menu=value end,
        setContextOverride=function(value) contextOverride=value end,
        newNative=newNative,
    }
end

local f=fixture()
local candidates=f.replacement.getCandidates(f.player,f.vehicle,f.part)
expect(#candidates==2 and candidates[1]==f.spareA and candidates[2]==f.spareB,
    "native type buckets preserve order and deduplicate physical items count="..#candidates.." predicates="..f.predicates())
expect(candidates[1]~=f.wrong and candidates[2]~=f.wrong,
    "items from incompatible native type buckets are excluded")
expect(f.part.item==f.old, "preflight does not alter installed part")
f.part.item=nil
expect(#f.replacement.getCandidates(f.player,f.vehicle,f.part)==0,
    "vacant slots remain on the ordinary native install menu")
f.part.item=f.old
f.setEligible(false)
expect(#f.replacement.getCandidates(f.player,f.vehicle,f.part)==0, "native prerequisite denial is respected")
f.setEligible(true)
f.setInstallPredicate("Vehicles.InstallTest.Unknown")
expect(#f.replacement.getCandidates(f.player,f.vehicle,f.part)==0, "unsupported predicate fails closed")
f.setInstallPredicate(nil)
expect(#f.replacement.getCandidates(f.player,f.vehicle,f.part)==0, "missing install predicate fails closed")
f.setInstallPredicate("Vehicles.InstallTest.Default")
f.setSlot("Tire","TireFrontLeft","Other;TireFrontLeft")
expect(#f.replacement.getCandidates(f.player,f.vehicle,f.part)==0, "self-dependent projected slot is rejected")
f.setSlot("Tire","TireFrontLeft",nil)

local nativeMenuHandler=f.mechanics.doPartContextMenu
expect(f.replacement.installMenu(), "menu hook installs")
local wrappedMenuHandler=f.mechanics.doPartContextMenu
local returns={f.mechanics:doPartContextMenu(f.part)}
expect(returns[1]=="native-return" and returns[2]==nil and returns[3]==3, "native return arity and values survive")
local rows={}
for _,option in ipairs(f.menu.options) do if option.name:find("Replace part",1,true) then rows[#rows+1]=option end end
expect(#rows==1 and rows[1].submenu and #rows[1].submenu.options==2,
    "multiple physical spares create one submenu row each options="..#f.menu.options.." rows="..#rows
    .." children="..tostring(rows[1] and rows[1].submenu and #rows[1].submenu.options))
expect(rows[1].submenu.options[1].itemForTexture==f.spareA
    and rows[1].submenu.options[2].itemForTexture==f.spareB
    and rows[1].submenu.options[2].name=="Part 42 (42%)",
    "submenu rows retain physical item textures and vanilla condition labels")
expect(#f.getQueue().queue==0, "opening menu does not enqueue work")
expect(f.menu.options[1].name=="Uninstall" and f.menu.options[1].target==f.player
    and f.menu.options[1].onSelect==f.nativeMenu.onUninstallPart
    and f.menu.options[1].param1==f.part and not f.menu.options[1].notAvailable,
    "vanilla option identity, state and ordering remain unchanged")
f.menu= f.context()
f.setMenu(f.menu)
f.items.Tire={f.spareA}
expect(#f.replacement.getCandidates(f.player,f.vehicle,f.part)==1,"direct-choice candidate remains eligible")
f.mechanics:doPartContextMenu(f.part)
local direct
for _,option in ipairs(f.menu.options) do if option.name:find("Replace part with",1,true) then direct=option end end
expect(direct and direct.itemForTexture==f.spareA,
    "unique spare creates direct choice options="..#f.menu.options.." direct="..tostring(direct))
local before=f.getQueue().queue
direct.onSelect()
expect(#before==1, "direct choice submits one phase")
expect(nativeMenuHandler~=wrappedMenuHandler and f.replacement.installMenu()
    and f.mechanics.doPartContextMenu==wrappedMenuHandler, "installation wraps vanilla menu once")

local qf=fixture()
qf.items.Tire={qf.spareA}
local head={Type="head",character=qf.player,perform=function(self) qf.Base.perform(self) end}
local tail={Type="tail",character=qf.player,perform=function(self) qf.Base.perform(self) end}
qf.queueApi.add(head)
expect(qf.replacement.enqueue(qf.player,qf.vehicle,qf.part,qf.old,qf.spareA), "valid selection queues")
qf.queueApi.add(tail)
local queue=qf.getQueue().queue
queue[1]:perform()
local phase=queue[1]
phase:perform()
expect(queue[#queue]==tail, "pre-existing queue tail remains ordered")
expect(queue[1].Type=="preparation" and queue[2].Type=="ISUninstallVehiclePart"
    and queue[3].Type=="cleanup" and queue[4].phase=="install", "native removal, cleanup and gate order")
queue[1]:perform()
local remove=queue[1]
remove:perform()
remove:complete()
expect(qf.part.item==nil, "successful native removal empties exact slot")
queue[1]:perform()
queue[1]:perform()
expect(queue[1].Type=="preparation" and queue[2].Type=="ISInstallVehiclePart"
    and queue[3].Type=="cleanup", "installation begins only after removal gate")
expect(queue[2].item==qf.spareA, "exact selected spare reaches native install action")

local full=fixture()
full.items.Tire={full.spareA}
full.replacement.enqueue(full.player,full.vehicle,full.part,full.old,full.spareA)
local fullQueue=full.getQueue().queue
while #fullQueue>0 do
    local action=fullQueue[1]
    if action.Type=="ISUninstallVehiclePart" or action.Type=="ISInstallVehiclePart" then
        action:perform()
        action:complete()
    else
        action:perform()
    end
end
expect(table.concat(full.events,",")=="prepare-remove,remove,close-remove,prepare-install,install,close-install",
    "complete native workflow preserves preparation, mutation, and cleanup order")
expect(full.part.item==full.spareA, "full native sequence installs the exact chosen spare")

local noClose=fixture()
noClose.setCloseActions(false)
noClose.items.Tire={noClose.spareA}
noClose.replacement.enqueue(noClose.player,noClose.vehicle,noClose.part,noClose.old,noClose.spareA)
local ncq=noClose.getQueue().queue
ncq[1]:perform()
expect(ncq[1].Type=="preparation" and ncq[2].Type=="ISUninstallVehiclePart" and ncq[3].phase=="install",
    "queue sequencing works when native sequence has no cover-close action")

local fail=fixture()
fail.items.Tire={fail.spareA}
fail.setSkipRemovalMutation(true)
fail.replacement.enqueue(fail.player,fail.vehicle,fail.part,fail.old,fail.spareA)
local fq=fail.getQueue().queue
fq[1]:perform()
fq[1]:perform()
local failRemove=fq[1]
failRemove:perform()
failRemove:complete()
fq[1]:perform()
local gate=fq[1]
gate:perform()
expect(fail.part.item==fail.old and not (fq[1] and fq[1].Type=="preparation"),
    "native success return without empty slot does not start install")

local stale=fixture()
stale.items.Tire={stale.spareA}
stale.replacement.enqueue(stale.player,stale.vehicle,stale.part,stale.old,stale.spareA)
local sq=stale.getQueue().queue
sq[1]:perform()
sq[1]:perform()
stale.part.item={id="replacement-occupant"}
local guarded=sq[1]
guarded:perform()
guarded:complete()
expect(stale.part.item.id=="replacement-occupant", "stale removal guard preserves replacement occupant")
sq[1]:perform()
sq[1]:perform()
expect(not (sq[1] and sq[1].Type=="preparation"), "unsuccessful removal cannot authorize install")

local duplicate=fixture()
duplicate.items.Tire={duplicate.spareA,duplicate.spareB}
expect(duplicate.replacement.enqueue(duplicate.player,duplicate.vehicle,duplicate.part,duplicate.old,duplicate.spareA),
    "first request accepted")
expect(not duplicate.replacement.enqueue(duplicate.player,duplicate.vehicle,duplicate.part,duplicate.old,duplicate.spareA),
    "same slot or spare cannot be submitted twice")

local chosen=fixture()
chosen.replacement.installMenu()
chosen.mechanics:doPartContextMenu(chosen.part)
local submenu
for _,option in ipairs(chosen.menu.options) do if option.name=="Replace part" then submenu=option.submenu end end
submenu.options[2].onSelect()
local selectedRequest=chosen.getQueue().queue[1].modelusVehiclePartReplacement
expect(selectedRequest.spare==chosen.spareB, "submenu callback queues precisely the selected physical item")

for _,reject in ipairs({
    function(f) f.setLocalPlayer(false) end,
    function(f) f.setMounted(true) end,
    function(f) f.setPaused(true) end,
    function(f) f.setMechanicCheat(true) end,
    function(f) f.setVehicleOnSquare(false) end,
    function(f) f.setUninstallDisabled(true) end,
}) do
    local blocked=fixture()
    blocked.replacement.installMenu()
    reject(blocked)
    blocked.mechanics:doPartContextMenu(blocked.part)
    local offered=false
    for _,option in ipairs(blocked.menu.options) do
        if option.name=="Replace part" or option.name:find("Replace part with",1,true) then offered=true end
    end
    expect(not offered and #blocked.menu.options==1, "invalid menu/player/vehicle state suppresses only Modelus option")
end

local staleMenu=fixture()
staleMenu.replacement.installMenu()
staleMenu.setContextOverride(staleMenu.context())
staleMenu.mechanics:doPartContextMenu(staleMenu.part)
expect(#staleMenu.menu.options==0 and #staleMenu.mechanics.context.options==1,
    "a stale pooled context that is not visible receives no Modelus option")

local distinct=fixture()
distinct.items.Tire={distinct.spareA,distinct.spareB}
expect(distinct.replacement.enqueue(distinct.player,distinct.vehicle,distinct.part,distinct.old,distinct.spareA),
    "first distinct request queues")
expect(not distinct.replacement.enqueue(distinct.player,distinct.vehicle,distinct.part,distinct.old,distinct.spareB),
    "a reserved slot rejects another spare")
expect(not distinct.replacement.enqueue(distinct.player,distinct.vehicle,distinct.alternatePart,
    distinct.old,distinct.spareA), "a reserved spare cannot be submitted to another slot")
expect(distinct.replacement.enqueue(distinct.player,distinct.vehicle,distinct.alternatePart,distinct.old,distinct.spareB),
    "different slots may queue when they use different physical spares")
distinct.getQueue():resetQueue()
expect(distinct.replacement.enqueue(distinct.player,distinct.vehicle,distinct.part,distinct.old,distinct.spareA),
    "a fresh valid click is accepted after queued work clears")

local generic=fixture()
generic.setSlot("Battery","Battery",nil)
generic.items.Battery={generic.spareA}
expect(generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)[1]==generic.spareA,
    "eligibility is not limited to tire categories")
generic.setSlot("BrakeFrontLeft","BrakeFrontLeft","TireFrontLeft")
generic.items.BrakeFrontLeft={generic.spareA}
expect(generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)[1]==generic.spareA,
    "a distinct installed prerequisite is delegated to native install rules")
generic.setSlot("BrakeFrontLeft","BrakeFrontLeft","BrakeFrontLeft")
expect(#generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)==0,
    "self-referential requirement is rejected")
generic.setNativeBlocker("tool")
expect(#generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)==0,
    "native tool denial is not bypassed")
generic.setNativeBlocker("recipe")
expect(#generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)==0,
    "native recipe denial is not bypassed")
generic.setNativeBlocker("key")
expect(#generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)==0,
    "native key denial is not bypassed")
generic.setNativeBlocker(nil)
generic.setSlot("Tire","TireFrontLeft","BrakeFrontLeft;SuspensionFrontLeft")
generic.items.Tire={generic.spareA}
generic.setPrerequisite("BrakeFrontLeft",false)
expect(#generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)==0,
    "tire install denial with missing brake prerequisite remains denied")
generic.setPrerequisite("BrakeFrontLeft",true)
generic.setPrerequisite("SuspensionFrontLeft",false)
expect(#generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)==0,
    "tire install denial with missing suspension prerequisite remains denied")
generic.setPrerequisite("SuspensionFrontLeft",true)
expect(#generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)==1,
    "tire replacement is eligible when both native prerequisites exist")
generic.setSlot("BrakeFrontLeft","BrakeFrontLeft","TireFrontLeft")
generic.setPrerequisite("TireFrontLeft",false)
expect(#generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)==0,
    "brake install remains unavailable until the tire is removed")
generic.setPrerequisite("TireFrontLeft",true)
generic.setNativeBlocker("battery-engine-on")
generic.setSlot("Battery","Battery",nil)
generic.items.Battery={generic.spareA}
expect(#generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)==0,
    "battery install predicate can deny an engine-on state")
generic.setNativeBlocker("require-empty-container")
expect(#generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)==0,
    "native empty-container prerequisite is not bypassed")
generic.setNativeBlocker(nil)
generic.setSlot("Muffler","Muffler",nil)
generic.items.Muffler={generic.spareA}
expect(#generic.replacement.getCandidates(generic.player,generic.vehicle,generic.part)==1,
    "native-legal low-skill/generic part remains available without a Modelus skill threshold")

local dismounted=fixture()
dismounted.items.Tire={dismounted.spareA}
dismounted.replacement.enqueue(dismounted.player,dismounted.vehicle,dismounted.part,dismounted.old,dismounted.spareA)
dismounted.setMounted(true)
local dq=dismounted.getQueue().queue
dq[1]:perform()
expect(#dq==0 and dismounted.part.item==dismounted.old, "dismount before first gate declines without clearing later work")

local missingAfterRemoval=fixture()
missingAfterRemoval.items.Tire={missingAfterRemoval.spareA}
missingAfterRemoval.replacement.enqueue(missingAfterRemoval.player,missingAfterRemoval.vehicle,
    missingAfterRemoval.part,missingAfterRemoval.old,missingAfterRemoval.spareA)
local mq=missingAfterRemoval.getQueue().queue
mq[1]:perform()
mq[1]:perform()
local mr=mq[1]
mr:perform()
mr:complete()
mq[1]:perform()
missingAfterRemoval.items.Tire={}
mq[1]:perform()
expect(missingAfterRemoval.part.item==nil and not (mq[1] and mq[1].Type=="preparation"),
    "spare lost after successful removal leaves slot empty without retry")

local cancel=fixture()
cancel.items.Tire={cancel.spareA}
cancel.replacement.enqueue(cancel.player,cancel.vehicle,cancel.part,cancel.old,cancel.spareA)
local cq=cancel.getQueue().queue
cq[1]:perform()
cq[1]:perform()
local cancelRemove=cq[1]
cancelRemove:perform()
cancelRemove:complete()
cancel.getQueue():resetQueue()
expect(#cancel.getQueue().queue==0 and cancel.part.item==nil,
    "native queue cancellation after removal does not synthesize installation")

local partial=fixture()
partial.items.Tire={partial.spareA}
local sentinel={Type="tail",character=partial.player,perform=function(self) partial.Base.perform(self) end}
partial.nativeMenu.onUninstallPart=function()
    partial.queueApi.add({Type="partial",character=partial.player})
    error("native handler failed after partial insertion")
end
partial.replacement.enqueue(partial.player,partial.vehicle,partial.part,partial.old,partial.spareA)
partial.queueApi.add(sentinel)
local pq=partial.getQueue().queue
pq[1]:perform()
expect(#pq==1 and pq[1]==sentinel, "partial native staging removes only its own actions and preserves queue tail")

local installDenied=fixture()
installDenied.items.Tire={installDenied.spareA}
installDenied.replacement.enqueue(installDenied.player,installDenied.vehicle,
    installDenied.part,installDenied.old,installDenied.spareA)
local iq=installDenied.getQueue().queue
iq[1]:perform(); iq[1]:perform()
local ir=iq[1]; ir:perform(); ir:complete()
iq[1]:perform(); iq[1]:perform()
installDenied.setInstallAllowed(false)
iq[1]:perform()
expect(not (iq[1] and iq[1].Type=="preparation") and installDenied.part.item==nil,
    "native install denial after removal declines without fallback")

local rootLost=fixture()
rootLost.items.Tire={rootLost.spareA}
rootLost.replacement.enqueue(rootLost.player,rootLost.vehicle,rootLost.part,rootLost.old,rootLost.spareA)
local rq=rootLost.getQueue().queue
rq[1]:perform(); rq[1]:perform()
local rr=rq[1]; rr:perform(); rr:complete()
rq[1]:perform(); rq[1]:perform()
local installGate=rq[1]
installGate:perform()
local installAction
for _,action in ipairs(rq) do if action.Type=="ISInstallVehiclePart" then installAction=action end end
expect(installAction and installAction.Type=="ISInstallVehiclePart" and type(installAction.complete)=="function",
    "native install action is staged and guarded gate="..tostring(installGate.phase)
    .." queue="..tostring(rq[1] and rq[1].Type)..","..tostring(rq[2] and rq[2].Type))
installAction:perform()
rootLost.setRootContainsSpare(false)
installAction:complete()
expect(rootLost.part.item==nil and rootLost.spareA.jobDelta==0,
    "lost root inventory at native commit skips mutation and clears item job delta")

local goneVehicle=fixture()
goneVehicle.items.Tire={goneVehicle.spareA}
goneVehicle.replacement.enqueue(goneVehicle.player,goneVehicle.vehicle,goneVehicle.part,
    goneVehicle.old,goneVehicle.spareA)
goneVehicle.setPartRegistered(false)
goneVehicle.getQueue().queue[1]:perform()
expect(#goneVehicle.getQueue().queue==0 and goneVehicle.part.item==goneVehicle.old,
    "replaced or vanished slot declines a stale queued request")

local lostSpare=fixture()
lostSpare.items.Tire={lostSpare.spareA}
lostSpare.replacement.enqueue(lostSpare.player,lostSpare.vehicle,lostSpare.part,lostSpare.old,lostSpare.spareA)
lostSpare.items.Tire={}
lostSpare.getQueue().queue[1]:perform()
expect(#lostSpare.getQueue().queue==0 and lostSpare.part.item==lostSpare.old,
    "spare lost before queue front declines without removing the installed part")

local dismountBetween=fixture()
dismountBetween.items.Tire={dismountBetween.spareA}
dismountBetween.replacement.enqueue(dismountBetween.player,dismountBetween.vehicle,
    dismountBetween.part,dismountBetween.old,dismountBetween.spareA)
local dbq=dismountBetween.getQueue().queue
dbq[1]:perform(); dbq[1]:perform()
local dbr=dbq[1]; dbr:perform(); dbr:complete()
dbq[1]:perform()
dismountBetween.setMounted(true)
dbq[1]:perform()
expect(dismountBetween.part.item==nil and not (dbq[1] and dbq[1].Type=="preparation"),
    "dismount between native phases leaves the successfully removed slot empty")

local installFailure=fixture()
installFailure.items.Tire={installFailure.spareA}
installFailure.replacement.enqueue(installFailure.player,installFailure.vehicle,
    installFailure.part,installFailure.old,installFailure.spareA)
local ifq=installFailure.getQueue().queue
ifq[1]:perform(); ifq[1]:perform()
local ifr=ifq[1]; ifr:perform(); ifr:complete()
ifq[1]:perform(); ifq[1]:perform()
ifq[1]:perform()
local nativeInstall
for _,action in ipairs(ifq) do if action.Type=="ISInstallVehiclePart" then nativeInstall=action end end
expect(nativeInstall~=nil, "install phase attempts the selected native action")
local guardedComplete=nativeInstall.complete
local manualInstall=installFailure.newNative("ISInstallVehiclePart",installFailure.spareA)
local manualComplete=manualInstall.complete
installFailure.setSkipInstallMutation(true)
nativeInstall:perform()
nativeInstall:complete()
expect(installFailure.part.item==nil and nativeInstall.complete==guardedComplete,
    "native install failure leaves slot empty without a Modelus retry")
expect(manualInstall.complete==manualComplete, "per-instance guards do not alter manual native actions")

local emptyMenu=fixture()
emptyMenu.items.Tire={}
emptyMenu.replacement.installMenu()
emptyMenu.mechanics:doPartContextMenu(emptyMenu.part)
expect(#emptyMenu.menu.options==1 and emptyMenu.menu.options[1].notAvailable==false,
    "no candidates omit Modelus option without changing vanilla option flags")

local partialInstall=fixture()
partialInstall.items.Tire={partialInstall.spareA}
partialInstall.replacement.enqueue(partialInstall.player,partialInstall.vehicle,
    partialInstall.part,partialInstall.old,partialInstall.spareA)
local installTail={Type="tail",character=partialInstall.player}
partialInstall.queueApi.add(installTail)
partialInstall.nativeMenu.onInstallPart=function()
    partialInstall.queueApi.add({Type="partial-install",character=partialInstall.player})
    error("native install handler failed after partial insertion")
end
local piq=partialInstall.getQueue().queue
piq[1]:perform(); piq[1]:perform()
local pir=piq[1]; pir:perform(); pir:complete()
piq[1]:perform(); piq[1]:perform()
expect(#piq==1 and piq[1]==installTail,
    "partial install staging cleanup preserves unrelated queue tail")

local rootReplaced=fixture()
rootReplaced.items.Tire={rootReplaced.spareA}
rootReplaced.replacement.enqueue(rootReplaced.player,rootReplaced.vehicle,
    rootReplaced.part,rootReplaced.old,rootReplaced.spareA)
rootReplaced.setRoot({})
rootReplaced.getQueue().queue[1]:perform()
expect(#rootReplaced.getQueue().queue==0 and rootReplaced.part.item==rootReplaced.old,
    "root-inventory replacement invalidates the captured request before mutation")

return checks
