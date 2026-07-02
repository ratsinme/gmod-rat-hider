-- rats gamemode thing
if SERVER then
    AddCSLuaFile()
    util.AddNetworkString("RatsVote")
    util.AddNetworkString("RatsBuy")
    util.AddNetworkString("RatsRadar")
    util.AddNetworkString("RatsPSpawn")
    util.AddNetworkString("RatsEvent")
    util.AddNetworkString("RatsObj")
    util.AddNetworkString("RatsBlind")
    util.AddNetworkString("RatsMsg")
    util.AddNetworkString("RatsCombo")
    util.AddNetworkString("RatsMode")
    util.AddNetworkString("RatsUsePower")
    util.AddNetworkString("RatsShake")
    util.AddNetworkString("RatsVoteTime")
    util.AddNetworkString("RatsCSpawn")
    util.AddNetworkString("RatsCount")
    util.AddNetworkString("RatsVoteEnd")
end

if SERVER then
    -- settings i guess
    local hideTime = 30
    local roundTime = 300
    local powerWait = 55
    local eventWait = 110
    local voteTime = 15
    local countTime = 20

    local thinkDelay = 0
    local nextPower = 0
    local nextEvent = 0
    local nextCheese = 0
    local curEvent = nil
    local eventEnds = 0
    local isVoting = false
    local playerVotes = {}
    local mapList = {}
    local powerProps = {}
    local cheeseProps = {}
    local killCount = {}
    local canAttack = {}
    local hitCombo = {}
    local storedPowers = {}
    local gotCheese = {}
    local topCombo = 0
    local comboTimeout = 0
    local pickedMode = 1
    local theKing = nil
    local roundsPlayed = 0
    local objFinished = false
    local objName = ""
    local objKind = ""
    local objPoints = 0
    local objTimeCut = 0
    local cheeseNeed = 0
    local voteEndsAt = 0
    local gameOn = false
    local countStart = 0
    local counting = false
    local voteTimer = nil
    local whoVoted = {}

    -- gamemodes
    local modes = {
        {name="Hide & Seek",id="hide",desc="Classic hide and seek"},
        {name="Infection",id="infect",desc="Caught rats become hunters"},
        {name="Tag Team",id="tag",desc="Tag to swap roles"},
        {name="King Rat",id="king",desc="Protect the king rat"}
    }

    -- models n stuff
    local ratModel = "models/props/cs_militia/mouse01.mdl"
    local hunterModel = "models/player/combine_super_soldier.mdl"
    local hunterWep = "weapon_357"
    local backupRat = "models/player/charple.mdl"
    local cheeseModel = "models/items/healthkit.mdl"

    -- objectives list
    local objectives = {
        {t="Survive for 2 minutes",rw=20,tr=5,tp="survive"},
        {t="Collect 5 cheese pieces",rw=25,tr=5,tp="cheese",nd=5},
        {t="Collect 3 power-ups",rw=25,tr=5,tp="powers"},
        {t="Collect 3 cheese pieces",rw=20,tr=5,tp="cheese",nd=3}
    }

    -- set up globals
    SetGlobalInt("RatsTimer",roundTime)
    SetGlobalBool("RatsHiding",true)
    SetGlobalString("RatsMode",modes[1].id)
    SetGlobalBool("RatsBlind",true)
    if not GetConVar("rats_rounds") then CreateConVar("rats_rounds","1",FCVAR_SERVER_CAN_EXECUTE) end

    -- little helper things
    local function getPoints(p) return p:GetNWInt("RatsPoints",0) end
    local function setPoints(p,a) p:SetNWInt("RatsPoints",math.max(0,a)) end
    local function getID(p) return p:SteamID64() or tostring(p:EntIndex()) end
    local function enoughPlayers() return #player.GetAll()>=2 end

    local function pickRatModel()
        if util.IsValidModel(ratModel) then return ratModel end
        if util.IsValidModel(backupRat) then return backupRat end
        return "models/player/charple.mdl"
    end

    local function sendMsg(p,m,c)
        net.Start("RatsMsg") net.WriteString(m) net.WriteColor(c or Color(255,255,255))
        if p then net.Send(p) else net.Broadcast() end
    end

    local function cleanUp()
        for _,e in ipairs(powerProps) do if IsValid(e) then e:Remove() end end
        for _,e in ipairs(cheeseProps) do if IsValid(e) then e:Remove() end end
        powerProps={} cheeseProps={}
    end

    local function isGoodSpot(pos)
        if not pos or pos:Length()>14000 then return false end
        local hullCheck = util.TraceHull({
            start=pos,endpos=pos,
            mins=Vector(-14,-14,0),maxs=Vector(14,14,28),
            filter=player.GetAll()
        })
        if hullCheck.Hit then return false end
        local groundCheck = util.TraceLine({
            start=pos+Vector(0,0,60),endpos=pos-Vector(0,0,200),
            filter=player.GetAll()
        })
        return groundCheck.Hit and not groundCheck.HitSky
    end

    local function findNearbySpot(origin,minDist,maxDist)
        for _=1,15 do
            local ang = math.random(0,360)
            local dist = math.random(minDist,maxDist)
            local testPos = origin+Vector(math.cos(math.rad(ang))*dist,math.sin(math.rad(ang))*dist,0)
            local tr = util.TraceLine({
                start=testPos+Vector(0,0,150),endpos=testPos-Vector(0,0,100),
                filter=player.GetAll()
            })
            if tr.Hit and not tr.HitSky then
                local finalSpot = tr.HitPos+Vector(0,0,15)
                if isGoodSpot(finalSpot) then return finalSpot end
            end
        end
    end

    local function spawnCheesePieces()
        for _,e in ipairs(cheeseProps) do if IsValid(e) then e:Remove() end end
        cheeseProps={}
        if not gameOn then return end
        
        local ratPlayers = {}
        for _,p in ipairs(player.GetAll()) do if p:Team()==2 and p:Alive() then table.insert(ratPlayers,p) end end
        if #ratPlayers==0 then return end
        
        local usedSpots = {}
        for _=1,math.random(3,5) do
            local spot = findNearbySpot(ratPlayers[math.random(#ratPlayers)]:GetPos(),200,600)
            if spot then
                local tooClose = false
                for _,s in ipairs(usedSpots) do if spot:Distance(s)<100 then tooClose=true break end end
                if not tooClose then
                    table.insert(usedSpots,spot)
                    local cheese = ents.Create("prop_physics")
                    if IsValid(cheese) then
                        cheese:SetModel(cheeseModel) cheese:SetPos(spot) cheese:Spawn()
                        cheese:SetColor(Color(255,200,50)) cheese:SetNWString("IsCheese","yes")
                        cheese:SetCollisionGroup(COLLISION_GROUP_WEAPON) cheese:SetModelScale(0.6,0)
                        table.insert(cheeseProps,cheese)
                    end
                end
            end
        end
        
        if #cheeseProps>0 then
            net.Start("RatsCSpawn") net.WriteInt(#cheeseProps,8)
            for _,e in ipairs(cheeseProps) do net.WriteVector(e:GetPos()) end
            net.Broadcast()
        end
    end

    local function pickNewObjective()
        local obj = objectives[math.random(#objectives)]
        objName = obj.t objKind = obj.tp or ""
        objPoints = obj.rw objTimeCut = obj.tr
        cheeseNeed = obj.nd or 0 objFinished = false gotCheese = {}
        
        if obj.tp=="cheese" then spawnCheesePieces() nextCheese=CurTime()+25 end
        
        net.Start("RatsObj") net.WriteString(obj.t) net.WriteInt(obj.rw,8)
        net.WriteInt(obj.tr,8) net.WriteString(obj.tp or "") net.WriteInt(cheeseNeed,8) net.WriteBool(false) net.Broadcast()
    end

    local function finishObjective()
        if objFinished or not gameOn then return end
        objFinished = true
        
        local curTimer = GetGlobalInt("RatsTimer",roundTime)
        SetGlobalInt("RatsTimer",math.max(0,curTimer-objTimeCut))
        
        for _,r in ipairs(team.GetPlayers(2)) do
            if r:Alive() then setPoints(r,getPoints(r)+objPoints) end
        end
        
        sendMsg(nil,"Objective done! +"..objPoints.." pts, -"..objTimeCut.."s",Color(50,205,50))
        
        for _,e in ipairs(cheeseProps) do if IsValid(e) then e:Remove() end end
        cheeseProps={}
        
        net.Start("RatsObj") net.WriteString(objName) net.WriteInt(objPoints,8)
        net.WriteInt(objTimeCut,8) net.WriteString("") net.WriteInt(0,8) net.WriteBool(true) net.Broadcast()
        
        timer.Simple(3,function() if gameOn and not isVoting then pickNewObjective() end end)
    end

    -- powerup types
    local powerTypes = {
        {n="Speed Boost",c=Color(0,200,255),m="models/items/healthvial.mdl",e="speed",r=1},
        {n="Invisibility",c=Color(180,180,255),m="models/items/battery.mdl",e="invis",r=1},
        {n="Double Jump",c=Color(255,180,0),m="models/items/combine_ration.mdl",e="jump",r=1},
        {n="Smoke Bomb",c=Color(120,120,120),m="models/items/grenade_smoke.mdl",e="smoke",r=2},
        {n="Decoy Rats",c=Color(255,180,50),m="models/items/healthkit.mdl",e="decoy",r=2},
        {n="Teleport",c=Color(200,100,255),m="models/items/suitcharger.mdl",e="teleport",r=2},
        {n="Freeze Trap",c=Color(150,200,255),m="models/items/suitcase.mdl",e="freeze",r=2},
        {n="Rat Attack",c=Color(255,60,60),m="models/items/ammo_crate.mdl",e="attack",r=3}
    }

    local function spawnRandomPower()
        for _,e in ipairs(powerProps) do if IsValid(e) then e:Remove() end end
        powerProps={}
        if not gameOn then return end
        
        local ratPlayers = {}
        for _,p in ipairs(player.GetAll()) do if p:Team()==2 and p:Alive() then table.insert(ratPlayers,p) end end
        if #ratPlayers==0 then return end
        
        -- weighted random pick
        local totalW = 0
        for _,pt in ipairs(powerTypes) do
            pt.w = pt.r==3 and 1 or pt.r==2 and 5 or 10
            totalW = totalW+pt.w
        end
        local roll = math.random(1,totalW)
        local countW = 0
        local picked = powerTypes[1]
        for _,pt in ipairs(powerTypes) do
            countW = countW+pt.w
            if roll<=countW then picked=pt break end
        end
        
        local spot = findNearbySpot(ratPlayers[math.random(#ratPlayers)]:GetPos(),200,500)
        if not spot then return end
        
        local prop = ents.Create("prop_physics")
        if IsValid(prop) then
            prop:SetModel(picked.m) prop:SetPos(spot) prop:Spawn() prop:SetColor(picked.c)
            prop:SetNWString("PowerType",picked.e) prop:SetNWString("PowerName",picked.n)
            prop:SetNWInt("PowerRarity",picked.r)
            prop:SetRenderMode(RENDERMODE_TRANSALPHA) prop:SetRenderFX(kRenderFxPulseSlowWide)
            prop:SetCollisionGroup(COLLISION_GROUP_WEAPON) prop:SetNWBool("OnlyRats",true)
            table.insert(powerProps,prop)
            
            local rareLabel = picked.r==3 and "legendary" or picked.r==2 and "rare" or "common"
            net.Start("RatsPSpawn") net.WriteVector(spot) net.WriteString(picked.n)
            net.WriteString(rareLabel) net.WriteString(picked.e) net.Broadcast()
        end
    end

    local function activatePower(ply,powerType)
        ply:EmitSound("items/suitchargeok1.wav")
        
        if powerType=="speed" then
            local spd = ply:Team()==1 and 380 or 420
            ply:SetRunSpeed(spd) ply:SetNWBool("RatsSpeedBoost",true)
            timer.Simple(8,function()
                if IsValid(ply) then
                    ply:SetRunSpeed(ply:Team()==1 and 270 or 280)
                    ply:SetNWBool("RatsSpeedBoost",false)
                end
            end)
        elseif powerType=="invis" then
            ply:SetColor(Color(255,255,255,30)) ply:SetRenderMode(RENDERMODE_TRANSALPHA)
            ply:SetNWBool("RatsInvis",true)
            timer.Simple(10,function()
                if IsValid(ply) then
                    ply:SetColor(Color(255,255,255,255)) ply:SetRenderMode(RENDERMODE_NORMAL)
                    ply:SetNWBool("RatsInvis",false)
                end
            end)
        elseif powerType=="jump" then
            ply:SetJumpPower(420) ply:SetNWBool("RatsJump",true)
            timer.Simple(12,function()
                if IsValid(ply) then ply:SetJumpPower(140) ply:SetNWBool("RatsJump",false) end
            end)
        elseif powerType=="smoke" then
            for i=1,2 do
                local smoke = ents.Create("env_smokestack")
                smoke:SetPos(ply:GetPos()+Vector(math.random(-30,30),math.random(-30,30),0))
                smoke:Spawn() smoke:SetKeyValue("Rate","60")
                smoke:Fire("turnon","",0) smoke:Fire("turnoff","",5)
                timer.Simple(5,function() if IsValid(smoke) then smoke:Remove() end end)
            end
        elseif powerType=="decoy" then
            for i=1,3 do
                local bird = ents.Create("npc_pigeon")
                if IsValid(bird) then
                    bird:SetPos(ply:GetPos()+Vector(math.random(-100,100),math.random(-100,100),0))
                    bird:Spawn() bird:SetModelScale(0.5,0)
                    timer.Simple(6,function() if IsValid(bird) then bird:Remove() end end)
                end
            end
        elseif powerType=="teleport" then
            local tpSpot = findNearbySpot(ply:GetPos(),300,800)
            if tpSpot then ply:SetPos(tpSpot) end
        elseif powerType=="freeze" then
            for _,h in ipairs(team.GetPlayers(1)) do
                if h:Alive() and h:GetPos():Distance(ply:GetPos())<500 then
                    h:Freeze(true) h:SetColor(Color(150,200,255)) h:SetNWBool("RatsFrozen",true)
                    timer.Simple(3,function()
                        if IsValid(h) then h:Freeze(false) h:SetColor(Color(255,255,255)) h:SetNWBool("RatsFrozen",false) end
                    end)
                end
            end
        elseif powerType=="attack" then
            canAttack[getID(ply)] = true ply:SetNWBool("RatsAttack",true)
            ply:SetColor(Color(255,80,80))
            sendMsg(ply,"LEGENDARY! You can attack for 15 seconds!",Color(255,50,50))
            timer.Simple(15,function()
                if IsValid(ply) then
                    canAttack[getID(ply)] = nil ply:SetNWBool("RatsAttack",false)
                    ply:SetColor(Color(255,255,255,255))
                end
            end)
        end
    end

    local function startRandomEvent()
        if not gameOn then return end
        local events = {
            {n="DOUBLE POINTS!",c=Color(255,215,0),d=25},
            {n="SUPER SPEED!",c=Color(0,255,255),d=18},
            {n="MOON GRAVITY!",c=Color(200,100,255),d=22}
        }
        curEvent = events[math.random(#events)]
        eventEnds = CurTime()+curEvent.d
        
        net.Start("RatsEvent") net.WriteString(curEvent.n) net.WriteFloat(curEvent.d)
        net.WriteColor(curEvent.c) net.Broadcast()
        
        if curEvent.n=="SUPER SPEED!" then
            for _,p in ipairs(player.GetAll()) do
                if p:Alive() then p:SetRunSpeed(p:GetRunSpeed()*1.3) end
            end
        elseif curEvent.n=="MOON GRAVITY!" then
            for _,p in ipairs(player.GetAll()) do
                if p:Alive() then p:SetGravity(0.5) end
            end
        end
    end

    local function stopEvent()
        if not curEvent then return end
        if curEvent.n=="SUPER SPEED!" then
            for _,p in ipairs(player.GetAll()) do
                if p:Alive() then p:SetRunSpeed(p:Team()==1 and 270 or 280) end
            end
        elseif curEvent.n=="MOON GRAVITY!" then
            for _,p in ipairs(player.GetAll()) do
                if p:Alive() then p:SetGravity(1) end
            end
        end
        curEvent = nil
    end

    local function setBlind(ply,turnOn)
        if not IsValid(ply) or ply:Team()~=1 then return end
        
        if turnOn then
            ply:SetDSP(134,false) ply:ScreenFade(SCREENFADE.OUT,Color(0,0,0,230),0.5,0)
            ply:SetNWBool("RatsIsBlind",true)
            timer.Create("bp_"..ply:SteamID64(),5,0,function()
                if IsValid(ply) and GetGlobalBool("RatsHiding",true) then
                    ply:ScreenFade(SCREENFADE.OUT,Color(0,0,0,200),2,0)
                end
            end)
        else
            ply:SetDSP(0,false) ply:ScreenFade(SCREENFADE.IN,Color(0,0,0,0),1.5,0)
            ply:SetNWBool("RatsIsBlind",false)
            timer.Remove("bp_"..ply:SteamID64())
        end
    end

    local function beginCountdown()
        counting = true countStart = CurTime()
        net.Start("RatsCount") net.WriteBool(true) net.WriteFloat(countTime) net.Broadcast()
        timer.Simple(countTime,function()
            counting = false
            resetGame()
        end)
    end

    local function beginVote(vt)
        if isVoting and voteTimer then timer.Remove(voteTimer) end
        cleanUp() stopEvent()
        isVoting = true playerVotes = {} voteEndsAt = CurTime()+voteTime whoVoted = {}
        
        if vt=="mode" then
            net.Start("RatsVote") net.WriteString("mode") net.WriteTable(modes)
            net.WriteFloat(voteEndsAt) net.Broadcast()
        else
            local maps = {}
            local files,_ = file.Find("maps/*.bsp","GAME")
            for _,f in ipairs(files) do
                local name = string.StripExtension(f)
                if name~=game.GetMap() and not string.find(name,"background") then
                    table.insert(maps,name)
                end
            end
            mapList = {}
            for i=1,3 do
                if #maps==0 then break end
                local idx = math.random(#maps)
                table.insert(mapList,maps[idx])
                table.remove(maps,idx)
            end
            table.insert(mapList,game.GetMap())
            net.Start("RatsVote") net.WriteString("map") net.WriteTable(mapList)
            net.WriteFloat(voteEndsAt) net.Broadcast()
        end
        
        voteTimer = timer.Simple(voteTime,function()
            isVoting = false
            net.Start("RatsVoteEnd") net.WriteTable(whoVoted) net.Broadcast()
            timer.Simple(5,function()
                net.Start("RatsVoteEnd") net.WriteTable({}) net.Broadcast()
                if vt=="mode" then finishModeVote() else finishMapVote() end
            end)
        end)
    end

    local function resetGame()
        cleanUp() stopEvent()
        killCount={} canAttack={} hitCombo={} storedPowers={} gotCheese={}
        topCombo=0 theKing=nil objFinished=false
        
        for _,p in ipairs(player.GetAll()) do timer.Remove("bp_"..p:SteamID64()) end
        
        gameOn = true game.CleanUpMap()
        
        local players = {}
        for _,p in ipairs(player.GetAll()) do if IsValid(p) then table.insert(players,p) end end
        for i=#players,2,-1 do
            local j = math.random(i)
            players[i],players[j] = players[j],players[i]
        end
        
        roundTime = 300
        SetGlobalBool("RatsHiding",true) SetGlobalBool("RatsBlind",true)
        
        for idx,p in ipairs(players) do
            p:SetTeam(idx==1 and 1 or 2) p:Freeze(false) p:Spawn()
            if getPoints(p)<5 then setPoints(p,5) end
        end
        
        if modes[pickedMode].id=="king" then
            local ratTeam = team.GetPlayers(2)
            if #ratTeam>0 then
                theKing = ratTeam[math.random(#ratTeam)]
                theKing:SetNWBool("RatsKing",true) theKing:SetModelScale(0.85,0)
                theKing:SetColor(Color(255,215,0)) theKing:SetHealth(150)
                sendMsg(nil,theKing:Nick().." is the KING RAT!",Color(255,215,0))
            end
        end
        
        SetGlobalInt("RatsTimer",roundTime)
        nextPower = CurTime()+40 nextEvent = CurTime()+80 nextCheese = CurTime()+25
        
        SetGlobalString("RatsMode",modes[pickedMode].id)
        net.Start("RatsMode") net.WriteString(modes[pickedMode].id) net.Broadcast()
        net.Start("RatsBlind") net.WriteBool(true) net.Broadcast()
        pickNewObjective()
    end

    local function finishModeVote()
        local tally = {}
        for _,ch in pairs(playerVotes) do tally[ch]=(tally[ch] or 0)+1 end
        local winner = 1
        for idx,n in pairs(tally) do if n>(tally[winner] or 0) then winner=idx end end
        pickedMode = winner
        sendMsg(nil,"Next mode: "..modes[pickedMode].name,Color(255,165,0))
        
        roundsPlayed = roundsPlayed+1
        if roundsPlayed>=5 then
            beginVote("map")
        else
            RunConsoleCommand("rats_rounds",tostring(roundsPlayed))
            beginCountdown()
        end
    end

    local function finishMapVote()
        local tally = {}
        for _,ch in pairs(playerVotes) do tally[ch]=(tally[ch] or 0)+1 end
        local winner = #mapList
        for idx,n in pairs(tally) do if n>(tally[winner] or 0) then winner=idx end end
        local chosen = mapList[winner] or game.GetMap()
        
        if chosen~=game.GetMap() then
            sendMsg(nil,"Changing map to "..chosen,Color(255,165,0))
            timer.Simple(2,function()
                RunConsoleCommand("rats_rounds","1")
                game.ConsoleCommand("changelevel "..chosen.."\n")
            end)
        else
            sendMsg(nil,"Staying on "..game.GetMap(),Color(255,165,0))
            roundsPlayed = 0
            RunConsoleCommand("rats_rounds","1")
            beginCountdown()
        end
    end

    -- handle network stuff
    net.Receive("RatsBuy",function(l,p)
        if not p:Alive() or isVoting or not gameOn then return end
        local item = net.ReadString()
        local pts = getPoints(p)
        local prices = {h_speed=10,h_radar=15,r_speed=10,r_decoy=15,r_tp=12}
        if not prices[item] or pts<prices[item] then return end
        setPoints(p,pts-prices[item])
        if item=="h_speed" then activatePower(p,"speed")
        elseif item=="h_radar" then net.Start("RatsRadar") net.Broadcast()
        elseif item=="r_speed" then activatePower(p,"speed")
        elseif item=="r_decoy" then activatePower(p,"decoy")
        elseif item=="r_tp" then activatePower(p,"teleport") end
    end)

    net.Receive("RatsVote",function(l,p)
        if not isVoting then return end
        local choice = net.ReadInt(8)
        playerVotes[getID(p)] = choice
        whoVoted[p:Nick()] = choice
    end)

    net.Receive("RatsUsePower",function(l,p)
        if not p:Alive() or not gameOn then return end
        local inv = storedPowers[getID(p)] or {}
        if #inv>0 then
            activatePower(p,table.remove(inv,1))
            p:SetNWInt("RatsStored",#inv)
        end
    end)

    -- touch pickups
    hook.Add("StartTouch","rpick",function(e,p)
        if not IsValid(e) or not p:IsPlayer() or not p:Alive() or not gameOn then return end
        
        -- power pickup
        if e:GetNWString("PowerType",false) and p:Team()==2 then
            local inv = storedPowers[getID(p)] or {}
            if #inv<3 then
                table.insert(inv,e:GetNWString("PowerType",""))
                storedPowers[getID(p)] = inv
                p:SetNWInt("RatsStored",#inv)
                sendMsg(p,e:GetNWString("PowerName","").." picked up (R to use)",Color(0,255,200))
                e:Remove()
            else
                sendMsg(p,"Inventory full - press R to use one",Color(255,100,100))
            end
        end
        
        -- cheese pickup
        if e:GetNWString("IsCheese","")=="yes" and p:Team()==2 then
            local id = getID(p)
            gotCheese[id] = (gotCheese[id] or 0)+1
            setPoints(p,getPoints(p)+3)
            e:Remove()
            if not objFinished and cheeseNeed>0 then
                local total = 0
                for _,c in pairs(gotCheese) do total=total+c end
                if total>=cheeseNeed then finishObjective() end
            end
        end
    end)

    hook.Add("KeyPress","rpower",function(p,k)
        if k==IN_RELOAD and p:Team()==2 and p:Alive() then
            net.Start("RatsUsePower") net.SendToServer()
        end
    end)

    -- rat attack damage
    hook.Add("EntityTakeDamage","rdmg",function(t,d)
        local a = d:GetAttacker()
        if a:IsPlayer() and a:Team()==2 and t:IsPlayer() and t:Team()==1 then
            if canAttack[getID(a)] then
                d:SetDamage(12)
                hitCombo[getID(a)] = (hitCombo[getID(a)] or 0)+1
                if hitCombo[getID(a)]>topCombo then
                    topCombo = hitCombo[getID(a)]
                    comboTimeout = CurTime()+4
                    net.Start("RatsCombo") net.WriteInt(topCombo,8) net.WriteString(a:Nick()) net.Broadcast()
                end
            else
                d:SetDamage(0)
            end
        end
    end)

    -- main game loop
    hook.Add("Think","rthink",function()
        -- reset combo if timed out
        if topCombo>0 and CurTime()>comboTimeout then
            topCombo=0 hitCombo={}
            net.Start("RatsCombo") net.WriteInt(0,8) net.WriteString("") net.Broadcast()
        end
        
        -- auto start when enough players
        if enoughPlayers() and not gameOn and not isVoting and not counting then
            beginCountdown()
        end
        
        if counting or not gameOn or isVoting then return end
        
        -- give weapons
        for _,p in ipairs(player.GetAll()) do
            if IsValid(p) and p:Alive() then
                if p:Team()==2 then
                    if #p:GetWeapons()>0 and not canAttack[getID(p)] then p:StripWeapons() end
                    if canAttack[getID(p)] and not p:HasWeapon("weapon_crowbar") then p:Give("weapon_crowbar") end
                elseif p:Team()==1 then
                    if not p:HasWeapon(hunterWep) then p:Give(hunterWep) p:GiveAmmo(60,"357",true) end
                end
            end
        end
        
        if CurTime()<thinkDelay then return end thinkDelay=CurTime()+1
        
        -- spawn stuff
        if cheeseNeed>0 and not objFinished and CurTime()>=nextCheese then
            spawnCheesePieces() nextCheese=CurTime()+25
        end
        if CurTime()>=nextPower then spawnRandomPower() nextPower=CurTime()+powerWait end
        if CurTime()>=nextEvent and not curEvent then startRandomEvent() nextEvent=CurTime()+eventWait end
        if curEvent and CurTime()>=eventEnds then stopEvent() end
        
        local hunters = team.NumPlayers(1)
        local rats = team.NumPlayers(2)
        
        if hunters==0 or rats==0 then
            gameOn=false cleanUp()
            SetGlobalInt("RatsTimer",roundTime)
            SetGlobalBool("RatsHiding",true) SetGlobalBool("RatsBlind",true)
            return
        end
        
        local timeLeft = GetGlobalInt("RatsTimer",roundTime)-1
        SetGlobalInt("RatsTimer",timeLeft)
        
        -- keep hunters blind during hiding
        if GetGlobalBool("RatsHiding",true) then
            for _,h in ipairs(team.GetPlayers(1)) do
                if h:Alive() and not h:GetNWBool("RatsIsBlind",false) then setBlind(h,true) end
            end
        end
        
        -- survival bonus every 45s
        if timeLeft%45==0 then
            for _,r in ipairs(team.GetPlayers(2)) do
                if r:Alive() then
                    local bonus = (curEvent and curEvent.n=="DOUBLE POINTS!") and 10 or 5
                    setPoints(r,getPoints(r)+bonus)
                end
            end
        end
        
        -- check survive objective
        if not objFinished and objKind=="survive" and (roundTime-timeLeft)>=120 then
            finishObjective()
        end
        
        -- heartbeat sounds
        if not GetGlobalBool("RatsHiding",true) then
            for _,h in ipairs(team.GetPlayers(1)) do
                for _,r in ipairs(team.GetPlayers(2)) do
                    if r:Alive() then
                        local dist = h:GetPos():Distance(r:GetPos())
                        if dist<1000 then
                            local vol = math.Clamp(100-dist/10,25,100)
                            local pitch = math.Clamp(200-dist/5,80,150)
                            h:EmitSound("player/heartbeat1.wav",vol,pitch)
                        end
                    end
                end
            end
        end
        
        -- release hunters
        if GetGlobalBool("RatsHiding",true) and (roundTime-timeLeft)>=hideTime then
            SetGlobalBool("RatsHiding",false) SetGlobalBool("RatsBlind",false)
            for _,h in ipairs(team.GetPlayers(1)) do setBlind(h,false) h:Freeze(false) end
            sendMsg(nil,"HUNT BEGINS!",Color(255,80,50))
            net.Start("RatsBlind") net.WriteBool(false) net.Broadcast()
        end
        
        -- round end
        if timeLeft<=0 then
            local winBonus = modes[pickedMode].id=="king" and 20 or 10
            for _,r in ipairs(team.GetPlayers(2)) do
                if r:Alive() then setPoints(r,getPoints(r)+winBonus) end
            end
            SetGlobalInt("RatsTimer",roundTime)
            beginVote("mode")
        end
    end)

    -- squeak on jump
    hook.Add("KeyPress","rsqueak",function(p,k)
        if k==IN_JUMP and p:Team()==2 and p:Alive() then
            if not p.nxtSq or CurTime()>=p.nxtSq then
                p:EmitSound("ambient/creatures/mouse_squeak"..math.random(1,2)..".wav",70,math.random(130,160))
                p.nxtSq=CurTime()+1.5
            end
        end
    end)

    -- one shot kill with hunter gun
    hook.Add("ScalePlayerDamage","rgun",function(p,h,d)
        local a = d:GetAttacker()
        if a:IsPlayer