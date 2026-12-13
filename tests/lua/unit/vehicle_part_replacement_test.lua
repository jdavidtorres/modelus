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
    mechanics.playerNum=0
    mechanics.vehicle=vehicle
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

local function wheelFixture(targetKind, corner, trailer)
    local checks = { handlers={}, warnings=0, pathCallbacks=0, completed={}, diagnostics={},
        nativeMutations=0, queueEvents={}, capacityChecks=0, installCommitOwnership={} }
    local root = { contents={} }
    function root:hasRoomFor() checks.capacityChecks=checks.capacityChecks+1; return true end
    function root:getItems()
        local values=self.contents
        return {size=function() return #values end,get=function(_,i) return values[i+1] end}
    end
    local outsideBag={contents={}}
    function outsideBag:getItems()
        local values=self.contents
        return {size=function() return #values end,get=function(_,i) return values[i+1] end}
    end
    local function item(id, condition)
        return { id=id, condition=condition or 80, getCondition=function(self) return self.condition end,
            getFullType=function(self) return "Base."..id end, getDisplayName=function(self) return id end,
            getContainer=function(self) return self.container end,
            setJobDelta=function(self, value) self.jobDelta=value end }
    end
    local old, spare, spare2, tireItem = item("old"), item("spare"), item("spare2"),
        item("original-wheel", 77)
    local lookalikeTire=item("original-wheel",61)
    root.contents={spare,spare2,lookalikeTire}
    spare.container,spare2.container,lookalikeTire.container=root,root,root
    local parts, items = {}, { ["Base.spare"]={spare, spare2}, ["Base.spare2"]={spare2} }
    local nativeAllowed=true
    local player, vehicle
    local function part(id, current, types, install, uninstall, canRemove)
        local p = { id=id, item=current, install=install, uninstall=uninstall, canRemove=canRemove }
        function p:getVehicle() return vehicle end
        function p:getId() return self.id end
        function p:getInventoryItem() return self.item end
        function p:getItemType()
            local values={}
            for _, value in ipairs(types) do values[#values+1]=value end
            return { size=function() return #values end, get=function(_, i) return values[i+1] end }
        end
        function p:getTable(name) return self[name] end
        function p:getScriptPart() return {} end
        parts[id]=p
        return p
    end
    local targetId, tireId = targetKind..corner, "Tire"..corner
    local companionId = (targetKind=="Brake" and "Suspension" or "Brake")..corner
    local targetInstall={test="Vehicles.InstallTest.Default", area="Wheel"}
    local targetUninstall={test="Vehicles.UninstallTest.Default", area="Wheel",
        requireUninstalled=tireId}
    local tireInstall={test="Vehicles.InstallTest.Default", complete="Vehicles.InstallComplete.Tire",
        requireInstalled=trailer and ("Suspension"..corner) or ("Brake"..corner..";Suspension"..corner),
        area="Wheel"}
    local tireUninstall={test="Vehicles.UninstallTest.Default", complete="Vehicles.UninstallComplete.Tire",
        area="Wheel"}
    local target=part(targetId, old, {"Base.spare"},targetInstall,targetUninstall,false)
    local tire=part(tireId,tireItem,{"Base.original-wheel"},tireInstall,tireUninstall,true)
    local companion
    local companionItem
    if not trailer or targetKind=="Brake" then
        companionItem=item("companion")
        companion=part(companionId,companionItem,{"Base.companion"},
            {test="Vehicles.InstallTest.Default"},{test="Vehicles.UninstallTest.Default"},true)
    end
    if trailer and targetKind=="Suspension" then parts["Brake"..corner]=nil end
    local otherCorner=corner=="RearLeft" and "FrontRight" or "RearLeft"
    local otherWheelItem=item("other-corner-wheel",68)
    local otherWheel=part("Tire"..otherCorner,otherWheelItem,{"Base.other-corner"},
        {test="Vehicles.InstallTest.Default",complete="Vehicles.InstallComplete.Tire"},
        {test="Vehicles.UninstallTest.Default",complete="Vehicles.UninstallComplete.Tire"},true)
    local square={getMovingObjects=function() return {size=function() return 1 end,get=function() return vehicle end} end}
    vehicle={
        getSquare=function() return square end,
        getPartById=function(_, id) return parts[id] end,
        isSeatOccupied=function() return false end,
        canUninstallPart=function(_, _, p)
            if p==target then return tire.item==nil end
            return p.canRemove
        end,
        canInstallPart=function(_, _, p) return p.item==nil end,
    }
    player={ getInventory=function() return root end,getPlayerNum=function() return 0 end,
        isDead=function() return false end,isAsleep=function() return false end,
        getVehicle=function() return nil end,isDraggingCorpse=function() return false end,
        isMechanicsCheat=function() return false end }
    target.getVehicle=function() return vehicle end
    local function defaultPredicate(projectedVehicle, subject, actor)
        checks.predicates=(checks.predicates or 0)+1
        if not nativeAllowed then return false end
        local id=subject:getId()
        local install=subject:getTable("install")
        local emptyRequirement=install and install.requireEmpty
        if emptyRequirement then
            for requiredId in tostring(emptyRequirement):gmatch("[^;]+") do
                local requiredPart=projectedVehicle:getPartById(requiredId)
                if requiredPart and requiredPart:getInventoryItem()~=nil then return false end
            end
        end
        local projectedTarget=projectedVehicle:getPartById(targetId)
        local projectedTire=projectedVehicle:getPartById(tireId)
        if id==targetId then
            if subject:getInventoryItem()==nil then return true end
            return projectedTire:getInventoryItem()==nil
        elseif id==tireId then
            if subject:getInventoryItem()==nil then return true end
            local targetPresent=projectedTarget:getInventoryItem()~=nil
            local companionPresent=not (targetKind=="Brake" and companion)
                or projectedVehicle:getPartById(companionId):getInventoryItem()~=nil
            return targetPresent and companionPresent
        end
        return true
    end
    local Base={}
    function Base:new(character) return setmetatable({character=character},{__index=self}) end
    function Base:perform()
        local q=self.queue
        if q then
            for index, action in ipairs(q.queue) do
                if action==self then table.remove(q.queue,index); break end
            end
        end
        self.performed=(self.performed or 0)+1
    end
    function Base:beginAddingActions() self._isAddingActions=true; self._numAddedActions=0 end
    function Base:endAddingActions() self._isAddingActions=nil; self._numAddedActions=nil end
    local queueApi={queues={}}
    local function getQueue(chr)
        if not queueApi.queues[chr] then queueApi.queues[chr]={queue={}} end
        return queueApi.queues[chr]
    end
    function queueApi.add(action)
        local q=getQueue(action.character); action.queue=q
        if checks.dropContinuationAt and action.phase=="chain-"..checks.dropContinuationAt then
            return q
        end
        local current=q.queue[1]
        if current and current._isAddingActions then
            table.insert(q.queue,2+current._numAddedActions,action)
            current._numAddedActions=current._numAddedActions+1
        else q.queue[#q.queue+1]=action end
        return q
    end
    function queueApi.hasAction(action)
        for _, entry in ipairs(getQueue(action.character).queue) do if entry==action then return true end end
        return false
    end
    local function newContext()
        local value={options={}}
        function value:addOption(text,targetPlayer,callback,...)
            local a={...}; local o={name=text,target=targetPlayer,onSelect=callback,param1=a[1]}
            self.options[#self.options+1]=o; return o
        end
        function value:addSubMenu(option,sub) option.submenu=sub end
        return value
    end
    local context=newContext()
    local handlers
    local mechanics={chr=player,vehicle=vehicle,doPartContextMenu=function(self,p)
        self.context=context
        local option=context:addOption("Uninstall",player,handlers.onUninstallPart,p)
        option.notAvailable=true
        return "vanilla"
    end}
    mechanics.playerNum=0
    local function queueAction(action) queueApi.add(action) end
    local function queueMarker(kind,actor,transferItem)
        queueAction({Type=kind,character=actor,perform=function(self)
            checks.queueEvents[#checks.queueEvents+1]=kind
            if kind=="transfer" and transferItem and transferItem:getContainer()~=root then
                local source=transferItem:getContainer()
                for i=#(source.contents or {}),1,-1 do
                    if source.contents[i]==transferItem then table.remove(source.contents,i); break end
                end
                root.contents[#root.contents+1]=transferItem
                transferItem.container=root
            end
            Base.perform(self)
        end})
    end
    local function nativeSequence(kind, actor, p, chosen)
        checks.handlers[#checks.handlers+1]={kind,p,chosen}
        if checks.partialAt==#checks.handlers then
            queueMarker("partial-native-sequence",actor)
            error("native mechanics handler failed after partial insertion")
        end
        queueMarker("transfer",actor,kind=="install" and chosen or nil)
        local path={Type="ISPathFindAction",character=actor,goal={"VehicleArea",vehicle,"Wheel"}}
        function path:setOnComplete(callback,...) self.onCompleteFunc=callback; self.onCompleteArgs={...} end
        function path:perform()
            checks.queueEvents[#checks.queueEvents+1]="path"
            if checks.skipPathAt~=#checks.handlers and self.onCompleteFunc then
                checks.pathCallbacks=checks.pathCallbacks+1
                self.onCompleteFunc(unpack(self.onCompleteArgs or {}))
            end
            Base.perform(self)
        end
        local work={Type=kind=="remove" and "ISUninstallVehiclePart" or "ISInstallVehiclePart",
            character=actor,vehicle=vehicle,part=p,item=chosen}
        function work:perform()
            checks.queueEvents[#checks.queueEvents+1]="work-perform"
            if kind=="install" and checks.changeNativeItemAt==#checks.handlers then
                self.item=checks.replacementNativeItem or {}
            end
            Base.perform(self)
        end
        function work:complete()
            checks.queueEvents[#checks.queueEvents+1]="work-complete"
            checks.completed[#checks.completed+1]=kind..":"..p.id
            if kind=="install" then
                local owned=chosen:getContainer()==root
                for _,entry in ipairs(root.contents) do
                    if entry==chosen then checks.installCommitOwnership[#checks.installCommitOwnership+1]=owned end
                end
            end
            if checks.failNativeAt~=#checks.handlers then
                checks.nativeMutations=checks.nativeMutations+1
                if kind=="remove" then
                    p.item=nil
                    if p==tire then
                        if checks.dropOriginalTire then
                            checks.tireDroppedToFloor=true
                            tireItem.container=nil
                        else
                            root.contents[#root.contents+1]=tireItem
                            tireItem.container=root
                        end
                    elseif p==target then
                        root.contents[#root.contents+1]=old
                        old.container=root
                    end
                else
                    p.item=checks.wrongInstallAt==#checks.handlers and checks.wrongInstalledItem or chosen
                    if p.item==chosen then
                        for i=#root.contents,1,-1 do
                            if root.contents[i]==chosen then table.remove(root.contents,i); break end
                        end
                        chosen.container=nil
                    end
                end
            end
            return true
        end
        queueAction(path)
        queueMarker("equip",actor)
        queueAction(work)
        queueMarker("cleanup",actor)
    end
    handlers={
        onUninstallPart=function(actor,p) nativeSequence("remove",actor,p,nil) end,
        onInstallPart=function(actor,p,chosen) nativeSequence("install",actor,p,chosen) end,
    }
    local env=UnitEnvironment.new({
        Vehicles={InstallTest={Default=defaultPredicate},UninstallTest={Default=defaultPredicate}},
        VehicleUtils={getItems=function() return items end}, ISVehicleMechanics=mechanics,
        ISVehiclePartMenu=handlers, ISBaseTimedAction=Base, ISTimedActionQueue=queueApi,
        ISContextMenu={get=function() return context end,getNew=function() return newContext() end},
        getPlayerContextMenu=function() return context end,getSpecificPlayer=function() return player end,
        UIManager={getSpeedControls=function() return {getCurrentGameSpeed=function() return 1 end} end},
        getText=function(key,value) return key..(value and value or "") end,
        HaloTextHelper={addBadText=function() checks.warnings=checks.warnings+1 end},
    },{
        ["modelus-core/Inventory"]={
            root=function() return root end,
            isLocalSinglePlayer=function(p) return p==player end,
            containsDirect=function(container,candidate)
                if container~=root or candidate:getContainer()~=root then return false end
                for _,entry in ipairs(root.contents) do if entry==candidate then return true end end
                return false
            end,
        },
        ["modelus-core/Lists"]={values=function(source)
            local out={}
            if source then for i=0,source:size()-1 do out[#out+1]=source:get(i) end end
            return out
        end},
        ["modelus-core/Varargs"]={pack=function(...) return {n=select("#",...),...} end,
            unpack=function(v) return unpack(v,1,v.n) end},
        ["modelus-core/Diagnostics"]={debug=function(...) checks.diagnostics[#checks.diagnostics+1]={...} end},
    })
    local replacement=UnitEnvironment.loadFile(
        "mods/modelus/common/media/lua/client/modelus-core/VehiclePartReplacement.lua",env)
    return {replacement=replacement,player=player,vehicle=vehicle,target=target,tire=tire,
        companion=companion,companionItem=companionItem,otherWheel=otherWheel,otherWheelItem=otherWheelItem,
        old=old,spare=spare,spare2=spare2,tireItem=tireItem,
        lookalikeTire=lookalikeTire,root=root,
        queue=function() return getQueue(player).queue end,context=context,mechanics=mechanics,
        checks=checks,parts=parts,items=items,queueApi=queueApi,
        moveSpareOutsideRoot=function()
            for i=#root.contents,1,-1 do
                if root.contents[i]==spare2 then table.remove(root.contents,i); break end
            end
            outsideBag.contents[#outsideBag.contents+1]=spare2
            spare2.container=outsideBag
        end,
        outsideBag=outsideBag,
        bindSharedActorQueue=function(actor,queues)
            player=actor
            queueApi.queues=queues
        end,
        setNativeAllowed=function(value) nativeAllowed=value end}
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

for _, kind in ipairs({"Brake","Suspension"}) do
    for _, corner in ipairs({"FrontLeft","FrontRight","RearLeft","RearRight"}) do
        local wheel=wheelFixture(kind,corner,false)
        local candidates=wheel.replacement.getCandidates(wheel.player,wheel.vehicle,wheel.target)
        expect(#candidates==2 and candidates[1]==wheel.spare and candidates[2]==wheel.spare2,
            "wheel relation admits exact native spares for "..kind..corner
            .." count="..#candidates.." predicates="..tostring(wheel.checks.predicates))
        expect(wheel.target.item==wheel.old and wheel.tire.item==wheel.tireItem
            and wheel.checks.predicates>=3,
            "wheel eligibility projects native checks without mutating live items for "..kind..corner)
    end
end

local trailer=wheelFixture("Suspension","FrontLeft",true)
local trailerCandidates=trailer.replacement.getCandidates(trailer.player,trailer.vehicle,trailer.target)
expect(#trailerCandidates==2 and trailer.parts.BrakeFrontLeft==nil,
    "suspension-only trailer corner admits candidates only with brake slot absent")

local function runWheelQueue(wheel)
    local queue=wheel.queue()
    local tail={Type="unrelated-tail",character=wheel.player}
    wheel.queueApi.add(tail)
    for _=1,40 do
        local action=queue[1]
        if not action or action==tail then break end
        if action.Type=="ISPathFindAction" then
            action:perform()
        elseif action.Type=="ISUninstallVehiclePart" or action.Type=="ISInstallVehiclePart" then
            action:perform()
            action:complete()
        else
            action:perform()
        end
    end
    return queue,tail
end

local completeChain=wheelFixture("Brake","RearRight",false)
expect(completeChain.replacement.enqueue(completeChain.player,completeChain.vehicle,
    completeChain.target,completeChain.old,completeChain.spare),
    "public enqueue accepts an explicitly selected wheel-chain spare")
local completeRequest=completeChain.queue()[1].modelusVehiclePartReplacement
local chainQueue,chainTail=runWheelQueue(completeChain)
expect(#completeChain.checks.handlers==4
    and completeChain.checks.handlers[1][2]==completeChain.tire
    and completeChain.checks.handlers[2][2]==completeChain.target
    and completeChain.checks.handlers[3][2]==completeChain.target
    and completeChain.checks.handlers[3][3]==completeChain.spare
    and completeChain.checks.handlers[4][2]==completeChain.tire
    and completeChain.checks.handlers[4][3]==completeChain.tireItem,
    "wheel chain calls four native handlers in tire/target/target/tire order count="
    ..#completeChain.checks.handlers.." warnings="..completeChain.checks.warnings
    .." callbacks="..completeChain.checks.pathCallbacks.." completed="
    ..table.concat(completeChain.checks.completed,",").." queue="..#chainQueue
    .." success="..tostring(completeRequest.success).." failed="..tostring(completeRequest.failed)
    .." successIndex="..tostring(completeRequest.successIndex)
    .." diagnostics="..tostring(completeChain.checks.diagnostics[1]
        and completeChain.checks.diagnostics[1][2]))
local nativeEventPattern={"transfer","path","equip","work-perform","work-complete","cleanup"}
local orderedNativeEvents=#completeChain.checks.queueEvents==24
for phase=0,3 do
    for offset,event in ipairs(nativeEventPattern) do
        if completeChain.checks.queueEvents[phase*#nativeEventPattern+offset]~=event then
            orderedNativeEvents=false
        end
    end
end
expect(completeChain.checks.pathCallbacks==4 and completeChain.checks.nativeMutations==4
    and completeChain.checks.capacityChecks>0 and orderedNativeEvents,
    "native path callbacks and transfer/path/equip/work/cleanup order occur exactly once per step")
expect(completeChain.target.item==completeChain.spare
    and completeChain.tire.item==completeChain.tireItem
    and completeChain.lookalikeTire:getContainer()==completeChain.root
    and completeChain.lookalikeTire.condition==61
    and completeChain.otherWheel.item==completeChain.otherWheelItem
    and completeChain.tireItem.condition==77 and completeChain.spare.condition==80
    and completeChain.companion.item==completeChain.companionItem
    and completeChain.checks.warnings==0
    and chainQueue[#chainQueue]==chainTail,
    "successful native chain preserves exact spare, original tire, lookalike tire, companion, and queue tail")

for _, scenario in ipairs({
    {kind="Suspension",corner="FrontRight",trailer=false},
    {kind="Suspension",corner="RearLeft",trailer=true},
}) do
    local wheel=wheelFixture(scenario.kind,scenario.corner,scenario.trailer)
    expect(wheel.replacement.enqueue(wheel.player,wheel.vehicle,wheel.target,wheel.old,wheel.spare),
        "public enqueue admits complete "..(scenario.trailer and "trailer" or "car")
            .." suspension chain "..scenario.corner)
    local queue,tail=runWheelQueue(wheel)
    expect(#wheel.checks.handlers==4 and wheel.target.item==wheel.spare
        and wheel.tire.item==wheel.tireItem and queue[#queue]==tail,
        "native "..(scenario.trailer and "trailer" or "car")
            .." suspension chain completes all four steps at "..scenario.corner)
end

for failedStep=1,4 do
    local failed=wheelFixture("Brake","FrontLeft",false)
    failed.checks.failNativeAt=failedStep
    expect(failed.replacement.enqueue(failed.player,failed.vehicle,failed.target,
        failed.old,failed.spare), "native-failure fixture enqueues step "..failedStep)
    local failedQueue,failedTail=runWheelQueue(failed)
    expect(#failed.checks.handlers==failedStep and failedQueue[#failedQueue]==failedTail
        and failed.checks.warnings==1,
        "native true-without-transition at phase "..failedStep.." stops chain, preserves tail, warns once")
end

local partialChain=wheelFixture("Brake","FrontLeft",false)
partialChain.checks.partialAt=1
expect(partialChain.replacement.enqueue(partialChain.player,partialChain.vehicle,
    partialChain.target,partialChain.old,partialChain.spare),"partial handler fixture enqueues")
local partialTail={Type="unrelated-tail",character=partialChain.player}
partialChain.queueApi.add(partialTail)
partialChain.queue()[1]:perform()
expect(#partialChain.queue()==1 and partialChain.queue()[1]==partialTail
    and partialChain.checks.nativeMutations==0
    and partialChain.target.item==partialChain.old and partialChain.tire.item==partialChain.tireItem,
    "partial native handler staging removes only its own actions and preserves unrelated tail")

local missingContinuation=wheelFixture("Suspension","FrontLeft",true)
missingContinuation.checks.dropContinuationAt=2
expect(missingContinuation.replacement.enqueue(missingContinuation.player,
    missingContinuation.vehicle,missingContinuation.target,missingContinuation.old,
    missingContinuation.spare),"missing continuation fixture enqueues")
local missingContinuationTail={Type="unrelated-tail",character=missingContinuation.player}
missingContinuation.queueApi.add(missingContinuationTail)
missingContinuation.queue()[1]:perform()
expect(#missingContinuation.queue()==1 and missingContinuation.queue()[1]==missingContinuationTail
    and missingContinuation.checks.nativeMutations==0
    and missingContinuation.tire.item==missingContinuation.tireItem,
    "missing continuation gate removes staged actions but retains unrelated queue work")

local function completeFirstWheelOperation(wheel)
    local queue=wheel.queue()
    queue[1]:perform()
    while queue[1] and queue[1].Type~="ISUninstallVehiclePart" do
        queue[1]:perform()
    end
    local native=queue[1]
    if native then native:perform(); native:complete() end
    while queue[1] and queue[1].phase~="chain-2" do queue[1]:perform() end
    return queue
end

local missingTool=wheelFixture("Brake","FrontLeft",false)
expect(missingTool.replacement.enqueue(missingTool.player,missingTool.vehicle,
    missingTool.target,missingTool.old,missingTool.spare),"mid-chain native requirement fixture enqueues")
local missingToolQueue=completeFirstWheelOperation(missingTool)
missingTool.setNativeAllowed(false)
missingToolQueue[1]:perform()
expect(#missingTool.checks.handlers==1 and missingTool.target.item==missingTool.old
    and missingTool.tire.item==nil and missingTool.checks.warnings==1,
    "native tool/recipe denial after dismount stops without attempting target removal handlers="
    ..#missingTool.checks.handlers.." target="..tostring(missingTool.target.item==missingTool.old)
    .." tire="..tostring(missingTool.tire.item==nil).." warning="..missingTool.checks.warnings)

local floorDrop=wheelFixture("Suspension","FrontLeft",true)
floorDrop.checks.dropOriginalTire=true
expect(floorDrop.replacement.enqueue(floorDrop.player,floorDrop.vehicle,
    floorDrop.target,floorDrop.old,floorDrop.spare),"floor-drop fixture enqueues")
local floorQueue=completeFirstWheelOperation(floorDrop)
floorQueue[1]:perform()
expect(floorDrop.checks.tireDroppedToFloor and #floorDrop.checks.handlers==1
    and floorDrop.target.item==floorDrop.old and floorDrop.tire.item==nil
    and floorDrop.checks.warnings==1,
    "unexpected native tire floor drop stops without target removal or an inventory assumption")

local staleAfterDismount=wheelFixture("Brake","RearLeft",false)
expect(staleAfterDismount.replacement.enqueue(staleAfterDismount.player,staleAfterDismount.vehicle,
    staleAfterDismount.target,staleAfterDismount.old,staleAfterDismount.spare),
    "stale tire fixture enqueues")
local staleAfterQueue=completeFirstWheelOperation(staleAfterDismount)
local replacementWheel={item=nil}
function replacementWheel:getVehicle() return staleAfterDismount.vehicle end
function replacementWheel:getId() return "TireRearLeft" end
staleAfterDismount.parts.TireRearLeft=replacementWheel
staleAfterQueue[1]:perform()
expect(#staleAfterDismount.checks.handlers==1 and staleAfterDismount.target.item==staleAfterDismount.old
    and staleAfterDismount.tire.item==nil and staleAfterDismount.checks.warnings==1,
    "replaced tire slot after dismount prevents remaining chain operations")

local staleSpareAfterDismount=wheelFixture("Brake","FrontRight",false)
expect(staleSpareAfterDismount.replacement.enqueue(staleSpareAfterDismount.player,
    staleSpareAfterDismount.vehicle,staleSpareAfterDismount.target,staleSpareAfterDismount.old,
    staleSpareAfterDismount.spare),"stale spare mid-chain fixture enqueues")
local staleSpareQueue=completeFirstWheelOperation(staleSpareAfterDismount)
staleSpareAfterDismount.items["Base.spare"]={}
staleSpareQueue[1]:perform()
expect(#staleSpareAfterDismount.checks.handlers==1
    and staleSpareAfterDismount.target.item==staleSpareAfterDismount.old
    and staleSpareAfterDismount.tire.item==nil,
    "stale selected spare after dismount prevents target removal")

local wrongInstalledIdentity=wheelFixture("Suspension","FrontRight",true)
wrongInstalledIdentity.checks.wrongInstallAt=3
wrongInstalledIdentity.checks.wrongInstalledItem={condition=45}
expect(wrongInstalledIdentity.replacement.enqueue(wrongInstalledIdentity.player,
    wrongInstalledIdentity.vehicle,wrongInstalledIdentity.target,wrongInstalledIdentity.old,
    wrongInstalledIdentity.spare),"wrong native install identity fixture enqueues")
local wrongIdentityQueue,wrongIdentityTail=runWheelQueue(wrongInstalledIdentity)
expect(#wrongInstalledIdentity.checks.handlers==3
    and wrongInstalledIdentity.target.item==wrongInstalledIdentity.checks.wrongInstalledItem
    and wrongInstalledIdentity.tire.item==nil and wrongIdentityQueue[#wrongIdentityQueue]==wrongIdentityTail
    and wrongInstalledIdentity.checks.warnings==1,
    "unexpected installed identity is observed and prevents tire reinstall")

local changedNativeItem=wheelFixture("Brake","RearRight",false)
changedNativeItem.checks.changeNativeItemAt=3
changedNativeItem.checks.replacementNativeItem={condition=32}
expect(changedNativeItem.replacement.enqueue(changedNativeItem.player,changedNativeItem.vehicle,
    changedNativeItem.target,changedNativeItem.old,changedNativeItem.spare),
    "native action item-replacement fixture enqueues")
local changedItemQueue,changedItemTail=runWheelQueue(changedNativeItem)
expect(#changedNativeItem.checks.handlers==3 and changedNativeItem.target.item==nil
    and changedNativeItem.tire.item==nil and changedItemQueue[#changedItemQueue]==changedItemTail
    and changedNativeItem.checks.warnings==1,
    "native install instance changed after start is rejected before committing or reinstalling tire")

local cancelBefore=wheelFixture("Brake","FrontLeft",false)
expect(cancelBefore.replacement.enqueue(cancelBefore.player,cancelBefore.vehicle,
    cancelBefore.target,cancelBefore.old,cancelBefore.spare),"pre-start cancellation fixture enqueues")
cancelBefore.queue()[1]=nil
expect(#cancelBefore.checks.handlers==0 and cancelBefore.target.item==cancelBefore.old
    and cancelBefore.tire.item==cancelBefore.tireItem,
    "queue cancellation before the initial gate causes no native operation")

local cancelMidComplete=wheelFixture("Brake","FrontRight",false)
expect(cancelMidComplete.replacement.enqueue(cancelMidComplete.player,cancelMidComplete.vehicle,
    cancelMidComplete.target,cancelMidComplete.old,cancelMidComplete.spare),
    "perform-complete cancellation fixture enqueues")
local midQueue=cancelMidComplete.queue()
midQueue[1]:perform()
while midQueue[1] and midQueue[1].Type~="ISUninstallVehiclePart" do midQueue[1]:perform() end
local canceledNative=midQueue[1]
canceledNative:perform()
midQueue={}
cancelMidComplete.queueApi.queues[cancelMidComplete.player].queue=midQueue
local canceledComplete=canceledNative:complete()
expect(canceledComplete==false and cancelMidComplete.checks.nativeMutations==0
    and cancelMidComplete.tire.item==cancelMidComplete.tireItem
    and cancelMidComplete.target.item==cancelMidComplete.old
    and #cancelMidComplete.checks.handlers==1 and cancelMidComplete.checks.warnings==0,
    "queue reset between native perform and complete blocks mutation without creating continuation")

local cancelAfterRemoval=wheelFixture("Suspension","RearLeft",true)
expect(cancelAfterRemoval.replacement.enqueue(cancelAfterRemoval.player,cancelAfterRemoval.vehicle,
    cancelAfterRemoval.target,cancelAfterRemoval.old,cancelAfterRemoval.spare),
    "post-dismount cancellation fixture enqueues")
local afterRemovalQueue=completeFirstWheelOperation(cancelAfterRemoval)
afterRemovalQueue[1]=nil
expect(#cancelAfterRemoval.checks.handlers==1 and cancelAfterRemoval.tire.item==nil
    and cancelAfterRemoval.target.item==cancelAfterRemoval.old
    and cancelAfterRemoval.tireItem:getContainer()==cancelAfterRemoval.root
    and cancelAfterRemoval.checks.warnings==0,
    "queue cancellation after tire removal leaves native state detached without rollback or continuation")

local skippedPath=wheelFixture("Suspension","RearRight",true)
skippedPath.checks.skipPathAt=1
expect(skippedPath.replacement.enqueue(skippedPath.player,skippedPath.vehicle,
    skippedPath.target,skippedPath.old,skippedPath.spare), "skipped-path fixture enqueues")
local skippedQueue,skippedTail=runWheelQueue(skippedPath)
expect(#skippedPath.checks.handlers==1 and skippedPath.tire.item==skippedPath.tireItem
    and skippedQueue[#skippedQueue]==skippedTail and skippedPath.checks.warnings==1,
    "skipped path completion prevents native tire removal and preserves unrelated tail")

local noTire=wheelFixture("Brake","FrontLeft",false)
noTire.tire.item=nil
expect(#noTire.replacement.getCandidates(noTire.player,noTire.vehicle,noTire.target)==0,
    "wheel-blocked replacement is suppressed when mounted tire is absent")

local zeroWheel=wheelFixture("Brake","FrontLeft",false)
zeroWheel.tireItem.condition=0
expect(#zeroWheel.replacement.getCandidates(zeroWheel.player,zeroWheel.vehicle,zeroWheel.target)==0,
    "wheel-blocked replacement refuses zero-condition original tire")

local noRoom=wheelFixture("Brake","FrontLeft",false)
noRoom.root.hasRoomFor=function() return false end
expect(#noRoom.replacement.getCandidates(noRoom.player,noRoom.vehicle,noRoom.target)==0,
    "wheel-blocked replacement requires root capacity for the original tire")

local wrongCallback=wheelFixture("Brake","RearRight",false)
wrongCallback.tire.install.complete="Other.TireCallback"
expect(#wrongCallback.replacement.getCandidates(wrongCallback.player,wrongCallback.vehicle,
    wrongCallback.target)==0, "wheel-blocked replacement refuses unsupported tire callback")

local wrongCorner=wheelFixture("Brake","FrontLeft",false)
wrongCorner.target.uninstall.requireUninstalled="TireFrontRight"
expect(#wrongCorner.replacement.getCandidates(wrongCorner.player,wrongCorner.vehicle,
    wrongCorner.target)==0, "wheel chain refuses an uninstall blocker from another corner")

local compositeTarget=wheelFixture("Brake","FrontLeft",false)
compositeTarget.target.uninstall.requireUninstalled="TireFrontLeft;DoorFrontLeft"
expect(#compositeTarget.replacement.getCandidates(compositeTarget.player,compositeTarget.vehicle,
    compositeTarget.target)==0, "wheel-blocked replacement refuses composite target blocker declaration")

local requiredEmptyDenied=wheelFixture("Brake","FrontLeft",false)
requiredEmptyDenied.target.install.requireEmpty="SuspensionFrontLeft"
expect(#requiredEmptyDenied.replacement.getCandidates(requiredEmptyDenied.player,
    requiredEmptyDenied.vehicle,requiredEmptyDenied.target)==0,
    "native Default requireEmpty refusal vetoes projected target installation")

local noSpare=wheelFixture("Brake","FrontLeft",false)
noSpare.items["Base.spare"]={}
noSpare.items["Base.spare2"]={}
expect(#noSpare.replacement.getCandidates(noSpare.player,noSpare.vehicle,noSpare.target)==0,
    "wheel chain is suppressed when the native candidate buckets contain no compatible spare")

local missingCompanion=wheelFixture("Brake","FrontRight",false)
missingCompanion.parts.SuspensionFrontRight=nil
expect(#missingCompanion.replacement.getCandidates(missingCompanion.player,missingCompanion.vehicle,
    missingCompanion.target)==0, "brake chain requires its matching installed suspension")

local nativeDenied=wheelFixture("Brake","RearLeft",false)
nativeDenied.setNativeAllowed(false)
expect(#nativeDenied.replacement.getCandidates(nativeDenied.player,nativeDenied.vehicle,
    nativeDenied.target)==0, "native Default tool/recipe/key refusal vetoes future projected operation")

local noInstallCallback=wheelFixture("Brake","FrontLeft",false)
noInstallCallback.tire.uninstall.complete=nil
expect(#noInstallCallback.replacement.getCandidates(noInstallCallback.player,noInstallCallback.vehicle,
    noInstallCallback.target)==0, "chain refuses a tire missing its native uninstall callback")

local incompatibleMountedTire=wheelFixture("Brake","FrontRight",false)
incompatibleMountedTire.tireItem.getFullType=function() return "Base.unrelated" end
expect(#incompatibleMountedTire.replacement.getCandidates(incompatibleMountedTire.player,
    incompatibleMountedTire.vehicle,incompatibleMountedTire.target)==0,
    "chain refuses mounted tire whose exact full type is not accepted by the live tire slot")

local doorDependency=wheelFixture("Suspension","FrontLeft",true)
doorDependency.tire.install.requireInstalled="SuspensionFrontLeft;DoorFrontLeft"
expect(#doorDependency.replacement.getCandidates(doorDependency.player,doorDependency.vehicle,
    doorDependency.target)==0, "chain refuses unsupported door dependency projection")

local rearGlassTarget=wheelFixture("Brake","RearRight",false)
rearGlassTarget.target.id="RearWindow"
rearGlassTarget.parts.RearWindow=rearGlassTarget.target
rearGlassTarget.parts.BrakeRearRight=nil
expect(#rearGlassTarget.replacement.getCandidates(rearGlassTarget.player,rearGlassTarget.vehicle,
    rearGlassTarget.target)==0, "chain refuses rear-glass target instead of projecting arbitrary dependencies")

local trailerWithBrake=wheelFixture("Suspension","RearLeft",true)
trailerWithBrake.parts.BrakeRearLeft=wheelFixture("Brake","RearLeft",false).target
expect(#trailerWithBrake.replacement.getCandidates(trailerWithBrake.player,trailerWithBrake.vehicle,
    trailerWithBrake.target)==0, "suspension-only tire requirement refuses an existing brake slot")

local staleSpare=wheelFixture("Brake","FrontRight",false)
local candidatesBeforeStale=staleSpare.replacement.getCandidates(staleSpare.player,
    staleSpare.vehicle,staleSpare.target)
expect(#candidatesBeforeStale==2, "stale-spare scenario begins eligible")
staleSpare.items["Base.spare"]={}
expect(not staleSpare.replacement.canEnqueue(staleSpare.player,staleSpare.vehicle,
    staleSpare.target,staleSpare.old,staleSpare.spare),
    "public admission revalidates a spare removed from current native candidates")

local staleWheel=wheelFixture("Brake","RearRight",false)
staleWheel.parts.TireRearRight=nil
expect(not staleWheel.replacement.canEnqueue(staleWheel.player,staleWheel.vehicle,
    staleWheel.target,staleWheel.old,staleWheel.spare),
    "public admission refuses a stale or replaced tire slot")

local noSkillGate=wheelFixture("Suspension","FrontLeft",true)
noSkillGate.player.getPerkLevel=function() return 0 end
expect(#noSkillGate.replacement.getCandidates(noSkillGate.player,noSkillGate.vehicle,
    noSkillGate.target)==2,
    "recommended mechanic skill is not converted into a hard minimum when native Default allows work")

local pending=wheelFixture("Brake","FrontLeft",false)
expect(pending.replacement.enqueue(pending.player,pending.vehicle,pending.target,pending.old,pending.spare),
    "public enqueue accepts exactly the selected eligible indirect spare")
expect(not pending.replacement.enqueue(pending.player,pending.vehicle,pending.target,
    pending.old,pending.spare2), "same wheel slot cannot accept an overlapping queued request")

local otherRequest=wheelFixture("Suspension","RearRight",false)
otherRequest.bindSharedActorQueue(pending.player,pending.queueApi.queues)
otherRequest.items["Base.spare"]={pending.spare}
expect(not otherRequest.replacement.canEnqueue(pending.player,otherRequest.vehicle,
    otherRequest.target,otherRequest.old,pending.spare),
    "shared exact spare identity is reserved across requests even on different slots")
otherRequest.items["Base.spare"]={otherRequest.spare}
expect(otherRequest.replacement.enqueue(pending.player,otherRequest.vehicle,
    otherRequest.target,otherRequest.old,otherRequest.spare)
    and #pending.queue()==2,
    "nonoverlapping request remains queueable beside an unrelated marked request")

local menuWheel=wheelFixture("Brake","FrontLeft",false)
menuWheel.replacement.installMenu()
menuWheel.mechanics:doPartContextMenu(menuWheel.target)
local replacementRows
for _, option in ipairs(menuWheel.context.options) do
    if option.submenu then replacementRows=option.submenu.options end
end
expect(menuWheel.context.options[1].notAvailable==true,
    "wheel replacement leaves the native blocked uninstall option disabled")
expect(replacementRows and #replacementRows==2,
    "wheel-blocked menu presents both native-compatible spares as explicit choices")
expect(#menuWheel.queue()==0, "opening replacement menu alone does not enqueue mechanics work")
replacementRows[2].onSelect()
local menuQueue,menuTail=runWheelQueue(menuWheel)
expect(menuWheel.checks.handlers[3] and menuWheel.checks.handlers[3][3]==menuWheel.spare2
    and menuWheel.target.item==menuWheel.spare2 and menuWheel.tire.item==menuWheel.tireItem
    and menuQueue[#menuQueue]==menuTail,
    "selected submenu spare is the exact part installed and the original tire is reinstalled")

local transferredSpare=wheelFixture("Brake","FrontLeft",false)
transferredSpare.moveSpareOutsideRoot()
expect(transferredSpare.replacement.enqueue(transferredSpare.player,transferredSpare.vehicle,
    transferredSpare.target,transferredSpare.old,transferredSpare.spare2),
    "native-compatible spare outside root can be selected")
local transferredQueue,transferredTail=runWheelQueue(transferredSpare)
expect(#transferredSpare.checks.handlers==4
    and transferredSpare.target.item==transferredSpare.spare2
    and transferredSpare.tire.item==transferredSpare.tireItem
    and #transferredSpare.checks.installCommitOwnership==2
    and transferredSpare.checks.installCommitOwnership[1]==true
    and transferredSpare.checks.installCommitOwnership[2]==true
    and transferredSpare.spare2:getContainer()==nil
    and transferredQueue[#transferredQueue]==transferredTail,
    "selected outside-root spare is in root at install commit and leaves root when natively attached"
    .." handlers="..#transferredSpare.checks.handlers
    .." target="..tostring(transferredSpare.target.item==transferredSpare.spare2)
    .." tire="..tostring(transferredSpare.tire.item==transferredSpare.tireItem)
    .." ownedAtCommit="..tostring(transferredSpare.checks.installCommitOwnership[1]))

return checks
