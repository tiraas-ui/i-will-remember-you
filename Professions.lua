local _, A = ...
local D, S, M, C, P = A.Data, A.Shared, A.RecipeMasks, A.RecipeCooldowns, {}
A.Professions = P

local PAGE_SIZE, MAX_RECIPES, MAX_PAGES = 24, 16384, 683
local MAX_REVISION = 2147483647
local gathering = { [182] = true, [393] = true, [356] = true }
local worker = CreateFrame("Frame")
local job, delay, retries, signature, signatureAt, scope
local scanAgain
local viewDirty, refreshQueued = true, false
local viewsMemo, viewsStore
local publicationQueue, publications, published = {}, {}, {}
local emptyRecipes = {}
local recipeHashes = setmetatable({}, {__mode="k"})
local checkedRecipes, checkedPages = setmetatable({}, {__mode="k"}), setmetatable({}, {__mode="k"})
local checkedCatalogs = setmetatable({}, {__mode="k"})
local catalogsMemo = {}
local profilesMemo = setmetatable({}, {__mode="k"})
local itemNames, itemRequests = {}, {}
local function read(v) if not (issecretvalue and issecretvalue(v)) then return v end return nil end
local function integer(v, lo, hi) return type(read(v)) == "number" and v >= lo and v <= hi and v == math.floor(v) end
local function label(v)
    return type(read(v)) == "string" and v ~= "" and #v <= 240 and not v:find("[%c|]") and v or nil
end
local function now() return (GetServerTime and GetServerTime()) or time() end
local function safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok then return read(value) end
end
local function array(t, max)
    if type(read(t)) ~= "table" or #t > max then return false end
    local count = 0
    for k in pairs(t) do
        if not integer(k, 1, max) then return false end
        count = count + 1
    end
    return count == #t
end
local function hash(h) return type(h) == "string" and #h == 24 and h:match("^[0-9a-f]+$") ~= nil end
local function bookKey(author, id) return "b:" .. S.Hash({ author = author:lower(), professionID = id }) end
local function localBook(b)
    return type(b) == "table" and integer(b.id, 1, 2147483647) and label(b.name)
        and integer(b.rank, 0, 100000) and integer(b.maxRank, b.rank, 100000)
        and type(b.recipes) == "table" and type(b.scanned) == "boolean" and type(b.removed) == "boolean"
        and (b.revision == nil or integer(b.revision, 0, MAX_REVISION))
end
local function own(create)
    local t = D.LocalStore("localProfessions", create)
    if type(t) ~= "table" or (t.version ~= nil and t.version ~= 1) then return end
    if create then
        t.version = 1
        if t.books == nil then t.books = {} end
    end
    if type(t.books) == "table" then return t.books end
end
local function changed()
    viewDirty = true
    if refreshQueued then return end
    refreshQueued = true
    local function refresh()
        refreshQueued = false
        if A.UI and A.UI.Refresh then A.UI.Refresh() end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, refresh) else refresh() end
end

function P.ValidRecipe(key, r)
    if type(r) ~= "table" or r.version ~= 1 or r.kind ~= "recipe" or not integer(r.id, 1, 2147483647)
        or not integer(r.professionID, 1, 2147483647) or not label(r.name)
        or not label(r.locale) or not label(r.build) or not array(r.reagents, 64)
        or not integer(r.quantityMin, 0, 100000) or not integer(r.quantityMax, r.quantityMin, 100000) then return false end
    if r.outputID ~= nil and not integer(r.outputID, 1, 2147483647) then return false end
    if r.outputName ~= nil and not label(r.outputName) then return false end
    if r.outputKind ~= "item" and r.outputKind ~= "spell" then return false end
    for _, reagent in ipairs(r.reagents) do
        if type(reagent) ~= "table" or not integer(reagent.quantity, 1, 100000) or not array(reagent.options, 16)
            or #reagent.options == 0 then return false end
        for _, option in ipairs(reagent.options) do
            if type(option) ~= "table" or not integer(option.id, 1, 2147483647) or not label(option.name)
                or (option.kind ~= "item" and option.kind ~= "currency") then return false end
        end
    end
    local h = S.Hash(r)
    return h ~= nil and key == "r:" .. h
end
function P.ValidBook(key, b)
    if type(b) ~= "table" or (b.version ~= 1 and b.version ~= 2) then return false end
    if (b.kind == "page" and b.version == 1) or (b.kind == "catalogPage" and b.version == 2) then
        if not array(b.recipes, PAGE_SIZE) then return false end
        local last, seen = 0, {}
        for _, ref in ipairs(b.recipes) do
            if type(ref) ~= "table" or not integer(ref.id, b.version==1 and last+1 or 1, 2147483647)
                or seen[ref.id] or not hash(ref.hash) then return false end
            seen[ref.id]=true
            last = ref.id
        end
        local h = S.Hash(b)
        return h ~= nil and key == "p:" .. h
    end
    if b.kind=="catalog" and b.version==2 then
        if not integer(b.professionID,1,2147483647) or not integer(b.count,0,MAX_RECIPES)
            or not hash(b.catalogHash) or not array(b.pages,MAX_PAGES) or #b.pages~=math.ceil(b.count/PAGE_SIZE) then return false end
        for _,h in ipairs(b.pages) do if not hash(h) then return false end end
        local h=S.Hash(b)
        return h~=nil and key=="c:"..h
    end
    if b.kind ~= "book" or type(b.author) ~= "string" or D.FullName(b.author) ~= b.author or not integer(b.professionID, 1, 2147483647)
        or not label(b.name) or not integer(b.rank, 0, 100000) or not integer(b.maxRank, b.rank, 100000)
        or not integer(b.revision, 1, MAX_REVISION) or not integer(b.at, 1, 4102444800)
        or type(b.scanned) ~= "boolean" or type(b.removed) ~= "boolean"
        or not integer(b.recipeCount, 0, MAX_RECIPES) then return false end
    if b.version==2 then
        if b.scanned and not b.removed then
            if b.rank<300 or not hash(b.catalogRef) or not M.ValidateMask(b.mask) or b.recipeCount>b.mask.count then return false end
        elseif b.recipeCount~=0 or b.catalogRef~=nil or b.mask~=nil then return false end
        if b.cooldowns~=nil and (not b.scanned or b.removed or not C or not C.Validate(b.cooldowns,b.mask)
            or b.cooldowns.at>b.at) then return false end
        return key==bookKey(b.author,b.professionID)
    end
    if not array(b.pages,MAX_PAGES) then return false end
    if (b.removed or not b.scanned) and (b.recipeCount ~= 0 or #b.pages ~= 0) then return false end
    if #b.pages ~= math.ceil(b.recipeCount / PAGE_SIZE) then return false end
    for _, h in ipairs(b.pages) do if not hash(h) then return false end end
    return key == bookKey(b.author, b.professionID)
end
local function newer(old, incoming)
    if not old then return incoming end
    if incoming.kind ~= "book" then return old end
    if incoming.revision ~= old.revision then return incoming.revision > old.revision and incoming or old end
    if incoming.at ~= old.at then return incoming.at > old.at and incoming or old end
    return S.Hash(incoming) > S.Hash(old) and incoming or old
end
S.Register("recipes", { Validate = P.ValidRecipe, Merge = function(old, incoming) return old or incoming end,
    Changed = function(key,value) checkedRecipes[value]=key; changed() end })
S.Register("professions", { Validate = P.ValidBook, Merge = newer,
    Changed = function(key,value)
        if value.kind=="page" or value.kind=="catalogPage" then checkedPages[value]=key
        elseif value.kind=="catalog" then checkedCatalogs[value]=key end
        changed()
    end })
local function checkedRecipe(key,value)
    if type(value)~="table" then return false end
    if checkedRecipes[value]==key then return true end
    if P.ValidRecipe(key,value) then checkedRecipes[value]=key;return true end
    return false
end
local function checkedPage(key,value)
    if type(value)~="table" then return false end
    if checkedPages[value]==key then return true end
    if P.ValidBook(key,value) then checkedPages[value]=key;return true end
    return false
end

local function assembleCatalog(ref)
    local books,recipes=S.Get("professions"),S.Get("recipes")
    local manifest=books["c:"..tostring(ref)]
    local memo=catalogsMemo[ref]
    if memo and memo.manifest==manifest then return memo end
    if not P.ValidBook("c:"..tostring(ref),manifest) or manifest.kind~="catalog" then return end
    local refs,ids,seen={},{},{}
    for index,h in ipairs(manifest.pages) do
        local page=books["p:"..h]
        if not checkedPage("p:"..h,page) or page.kind~="catalogPage"
            or (index<#manifest.pages and #page.recipes~=PAGE_SIZE) then return end
        for _,entry in ipairs(page.recipes) do
            local r=recipes["r:"..entry.hash]
            if seen[entry.id] or not checkedRecipe("r:"..entry.hash,r) or r.id~=entry.id or r.professionID~=manifest.professionID then return end
            seen[entry.id],ids[#ids+1],refs[#refs+1]=true,entry.id,entry
        end
    end
    if #ids~=manifest.count then return end
    local catalog={version=1,professionID=manifest.professionID,ids=ids}
    if not M.ValidateCatalog(catalog) or M.Hash(catalog)~=manifest.catalogHash then return end
    local result={manifest=manifest,catalog=catalog,refs=refs,ref=ref}
    catalogsMemo[ref]=result
    return result
end
function P.Catalogs(professionID)
    local result={}
    for key,value in pairs(S.Get("professions")) do
        if type(value)=="table" and value.kind=="catalog" and (not professionID or value.professionID==professionID) then
            local complete=assembleCatalog(key:sub(3))
            if complete then result[#result+1]=complete end
        end
    end
    table.sort(result,function(a,b) if #a.catalog.ids~=#b.catalog.ids then return #a.catalog.ids>#b.catalog.ids end return a.ref<b.ref end)
    return result
end
local function assemble(manifest)
    if profilesMemo[manifest] then return profilesMemo[manifest] end
    if manifest.version==2 then
        if not manifest.scanned or manifest.removed then
            local result={manifest=manifest,refs={},states={}}
            profilesMemo[manifest]=result
            return result
        end
        local complete=assembleCatalog(manifest.catalogRef)
        if not complete or complete.catalog.professionID~=manifest.professionID then return end
        local states=M.Decode(manifest.mask,complete.catalog)
        if not states then return end
        local refs={}
        for _,ref in ipairs(complete.refs) do if states[ref.id]==true then refs[#refs+1]=ref end end
        if #refs~=manifest.recipeCount then return end
        local cooldownStates=C and C.Decode(manifest.cooldowns,complete.catalog) or {}
        if not cooldownStates then return end
        local result={manifest=manifest,refs=refs,states=states,catalog=complete.catalog,catalogRefs=complete.refs,
            cooldownStates=cooldownStates}
        profilesMemo[manifest]=result
        return result
    end
    local books, recipes, refs = S.Get("professions"), S.Get("recipes"), {}
    local last = 0
    for index, h in ipairs(manifest.pages) do
        local page = books["p:" .. h]
        if not checkedPage("p:" .. h, page) or (index < #manifest.pages and #page.recipes ~= PAGE_SIZE) then return end
        for _, ref in ipairs(page.recipes) do
            local r = recipes["r:" .. ref.hash]
            if ref.id <= last or not checkedRecipe("r:" .. ref.hash, r)
                or r.id ~= ref.id or r.professionID ~= manifest.professionID then return end
            refs[#refs + 1], last = ref, ref.id
        end
    end
    if #refs == manifest.recipeCount then
        local states={}
        for _,ref in ipairs(refs) do states[ref.id]=true end
        local result={ manifest = manifest, refs = refs, states=states }
        profilesMemo[manifest]=result
        return result
    end
end
function P.Views()
    local saved = D.Domain("profession_views", D.StorageWritable())
    if type(saved) ~= "table" then return {} end
    if not viewDirty and viewsStore == saved and viewsMemo then return viewsMemo end
    if viewDirty and D.StorageWritable() then
        for key, value in pairs(S.Get("professions")) do
            if type(value)=="table" and value.kind == "book" and P.ValidBook(key, value) then
                local complete = assemble(value)
                local prior = type(saved[key]) == "table" and saved[key].manifest
                if complete and (not prior or (P.ValidBook(key, prior) and newer(prior, value) == value)) then saved[key] = complete end
            end
        end
    end
    local result = {}
    for key, value in pairs(saved) do
        if type(value) == "table" and P.ValidBook(key, value.manifest) then
            local complete = assemble(value.manifest)
            if complete then result[key] = complete end
        end
    end
    viewsMemo, viewsStore, viewDirty = result, saved, false
    return result
end

local function publicationScope()
    return (D.GuildKey() or "").."\031"..(D.Channel() or "").."\031"..(D.CharacterKey() or "")
end
local function sameInput(a,b)
    return a and a.recipes==b.recipes and a.name==b.name and a.rank==b.rank and a.maxRank==b.maxRank
        and a.scanned==b.scanned and a.removed==b.removed and a.scope==b.scope and a.catalog==b.catalog and a.states==b.states
        and a.cooldowns==b.cooldowns
end
local function publish(book)
    local author = D.Player()
    if not D.StorageWritable() or not D.Channel() or not author or not localBook(book) then return end
    local scanned=book.rank>=300 and book.scanned==true and not book.removed and type(book.catalog)=="table"
        and type(book.catalogRecipes)=="table" and type(book.states)=="table"
    local pending = {book=book,id=book.id,author=author,name=book.name,rank=book.rank,maxRank=book.maxRank,
        scanned=scanned,removed=book.removed,at=book.at or now(),recipes=scanned and book.catalogRecipes or emptyRecipes,scope=publicationScope(),
        catalog=scanned and book.catalog or nil,states=scanned and book.states or nil,
        cooldowns=scanned and book.cooldowns or nil,
        phase="collect",ids={},refs={},pages={},index=1,knownCount=0,idSeen={}}
    if sameInput(publications[book.id],pending) or sameInput(published[book.id],pending) then return true end
    if not publications[book.id] then publicationQueue[#publicationQueue+1]=book.id end
    publications[book.id]=pending
    return true
end
local function putImmutable(domain,key,value,verified)
    local existing=S.Get(domain)[key]
    if existing and verified[existing]==key then return true end
    local ok=S.Put(domain,key,value)
    if ok then
        existing=S.Get(domain)[key]
        if existing then verified[existing]=key end
    end
    return ok
end
local function finishPublication(p)
    local key = bookKey(p.author, p.id)
    local prior = S.Get("professions")[key]
    if prior and not P.ValidBook(key,prior) then return end
    local manifest = { version = 2, kind = "book", author = p.author, professionID = p.id, name = p.name,
        rank = p.rank, maxRank = p.maxRank, scanned = p.scanned, removed = p.removed,
        recipeCount = p.knownCount, at = p.at, revision = 1 }
    if p.scanned then
        manifest.mask=M.Build(p.catalog,p.states)
        if not manifest.mask then return end
        manifest.catalogRef=p.catalogRef
        manifest.cooldowns=p.cooldowns
    end
    local function content(b)
        return { version=b.version,name=b.name, rank=b.rank, maxRank=b.maxRank, scanned=b.scanned, removed=b.removed,
            catalogRef=b.catalogRef,mask=b.mask,recipeCount=b.recipeCount,cooldowns=b.cooldowns }
    end
    if prior and P.ValidBook(key, prior) and S.Hash(content(prior)) == S.Hash(content(manifest)) then return true end
    manifest.revision = math.max(p.book.revision or 0, prior and prior.revision or 0) + 1
    if manifest.revision > MAX_REVISION then return end
    local ok = S.Put("professions", key, manifest)
    if ok then p.book.revision = manifest.revision end
    return ok
end
-- Each step handles at most one descriptor/page or one cheap ID collection.
-- The manifest is queued last, so cancellation never exposes a partial book.
function P.StepPublish(limit)
    for _=1,math.max(1,math.min(limit or 10,100)) do
        local id=publicationQueue[1]
        if not id then return true end
        local p=publications[id]
        local done,failed=false,false
        if not p or not D.StorageWritable() or not D.Channel() or p.scope~=publicationScope() then done=true
        elseif p.phase=="collect" then
            local nextID=p.catalog and p.catalog.ids[#p.ids+1]
            local value=nextID and p.recipes[nextID]
            if nextID==nil then p.phase="recipes"
            elseif not integer(nextID,1,2147483647) or p.idSeen[nextID] or type(value)~="table" or value.id~=nextID
                or value.professionID~=p.id or #p.ids>=MAX_RECIPES then failed=true
            else p.ids[#p.ids+1]=nextID;p.idSeen[nextID]=true end
        elseif p.phase=="recipes" then
            local recipeID=p.ids[p.index]
            if not recipeID then p.phase,p.index="pages",1
            else
                local r=p.recipes[recipeID]
                local h=recipeHashes[r] or S.Hash(r)
                if not h or not putImmutable("recipes","r:"..h,r,checkedRecipes) then failed=true
                else
                    recipeHashes[r]=h;p.refs[#p.refs+1]={id=recipeID,hash=h};p.index=p.index+1
                    if p.states[recipeID]==true then p.knownCount=p.knownCount+1 end
                end
            end
        elseif p.phase=="pages" then
            if p.index>#p.refs then p.phase=p.scanned and "catalog" or "manifest"
            else
                local page={version=2,kind="catalogPage",recipes={}}
                for i=p.index,math.min(p.index+PAGE_SIZE-1,#p.refs) do page.recipes[#page.recipes+1]=p.refs[i] end
                local h=S.Hash(page)
                if not h or not putImmutable("professions","p:"..h,page,checkedPages) then failed=true
                else p.pages[#p.pages+1]=h;p.index=p.index+PAGE_SIZE end
            end
        elseif p.phase=="catalog" then
            local catalogHash=M.Hash(p.catalog)
            local catalog={version=2,kind="catalog",professionID=p.id,count=#p.ids,catalogHash=catalogHash,pages=p.pages}
            local ref=catalogHash and S.Hash(catalog)
            if not ref or not putImmutable("professions","c:"..ref,catalog,checkedCatalogs) then failed=true
            else p.catalogRef,p.phase=ref,"manifest" end
        else
            if finishPublication(p) then published[id]=p else failed=true end
            done=true
        end
        if failed then done=true end
        if done then publications[id]=nil;table.remove(publicationQueue,1) end
    end
    return #publicationQueue==0
end
local function itemName(id)
    if itemNames[id] then return itemNames[id] end
    -- GetItemInfo can request missing data. Repeating it on every rescan can
    -- create a failed-item event -> rescan -> item request feedback loop.
    if itemRequests[id] then return "Item " .. id end
    itemRequests[id] = { successReads = 0 }
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name = label(safe(get, id))
    if name then itemNames[id], itemRequests[id] = name, nil end
    return name or ("Item " .. id)
end
local function itemReceived(id, success)
    if not integer(id, 1, 2147483647) or read(success) ~= true then return false end
    local request = itemRequests[id]
    if not request or request.successReads >= 2 then return false end
    -- Only relevant successful notifications may retry the lookup. Some
    -- clients signal success before all fields are readable; bound that retry
    -- too, while still accepting a genuinely late success after a failure.
    request.successReads = request.successReads + 1
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name = label(safe(get, id))
    if not name then return false end
    itemNames[id], itemRequests[id] = name, nil
    return true
end
local function sameRecipe(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~="table" then return a==b end
    for k,v in pairs(a) do if not sameRecipe(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local function recipe(id, professionID)
    local api = C_TradeSkillUI
    local info = safe(api.GetRecipeInfo, id)
    if type(info) ~= "table" or type(read(info.learned)) ~= "boolean" then return end
    local schematic = safe(api.GetRecipeSchematic, id, false)
    if type(schematic) ~= "table" or not label(info.name) or not array(schematic.reagentSlotSchematics, 64) then return end
    local min, max = read(schematic.quantityMin), read(schematic.quantityMax)
    if not integer(min, 0, 100000) or not integer(max, min, 100000) then return end
    local r = { version=1, kind="recipe", id=id, professionID=professionID, name=info.name,
        locale=label(safe(GetLocale)) or "enUS", build=tostring(select(2, GetBuildInfo()) or "16001"),
        quantityMin=min, quantityMax=max, outputKind="spell", reagents={} }
    local link = safe(api.GetRecipeItemLink, id)
    local output = type(link) == "string" and tonumber(link:match("item:(%d+)")) or read(schematic.outputItemID)
    if integer(output, 1, 2147483647) then r.outputID, r.outputName, r.outputKind = output, itemName(output), "item" end
    for _, slot in ipairs(schematic.reagentSlotSchematics) do
        if type(read(slot)) ~= "table" then return end
        local quantity = read(slot.quantityRequired)
        if not integer(quantity, 0, 100000) then return end
        if quantity > 0 then
            if not array(slot.reagents, 16) or #slot.reagents == 0 then return end
            local reagent = { quantity=quantity, options={} }
            for _, option in ipairs(slot.reagents) do
                if type(read(option)) ~= "table" then return end
                local item, currency = read(option.itemID), read(option.currencyID)
                if integer(item, 1, 2147483647) then
                    reagent.options[#reagent.options + 1] = { id=item, kind="item", name=itemName(item) }
                elseif integer(currency, 1, 2147483647) then
                    local c = C_CurrencyInfo and safe(C_CurrencyInfo.GetCurrencyInfo, currency)
                    reagent.options[#reagent.options + 1] = { id=currency, kind="currency", name=(type(c)=="table" and label(c.name)) or ("Currency "..currency) }
                else return end
            end
            r.reagents[#r.reagents + 1] = reagent
        end
    end
    local books=own(false)
    local book=books and books[professionID]
    local previous=book and ((book.catalogRecipes and book.catalogRecipes[id]) or book.recipes[id])
    if previous and sameRecipe(r,previous) then return previous,info.learned end
    local h = S.Hash(r)
    if h and P.ValidRecipe("r:" .. h, r) then recipeHashes[r]=h;return r,info.learned end
end

function P.RefreshOwn()
    if not D.StorageWritable() or type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return end
    local books = own(true)
    if not books then return end
    local ok, a,b,c,d,e,f = pcall(GetProfessions)
    if not ok then return end
    local slots, seen, ids = {a,b,c,d,e,f}, {}, {}
    for i = 1, 6 do
        local index = read(slots[i])
        if index ~= nil then
            if not integer(index, 1, 100000) then return end
            local good, name, _, rank, maximum, _, _, id = pcall(GetProfessionInfo, index)
            if not good or not label(name) or not integer(id, 1, 2147483647)
                or not integer(rank, 0, 100000) or not integer(maximum, rank, 100000) then return end
            seen[id], ids[#ids+1] = {id=id,name=name,rank=rank,maxRank=maximum}, id
        end
    end
    table.sort(ids)
    local currentSignature = table.concat(ids, ",")
    local stable = signature == currentSignature and signatureAt and now() - signatureAt >= 2
    if signature ~= currentSignature then signature, signatureAt = currentSignature, now() end
    for id, info in pairs(seen) do
        local book = books[id]
        if book == nil then
            book = {id=id,name=info.name,rank=info.rank,maxRank=info.maxRank,recipes={},scanned=false,removed=false}
            books[id] = book
        end
        if localBook(book) then
            book.name, book.rank, book.maxRank,book.removed = info.name, info.rank, info.maxRank,false
            if book.rank<300 and book.scanned then book.scanned,book.recipes,book.states=false,{},nil end
            book.at = book.at or now()
            publish(book)
        end
    end
    if stable then
        for id, book in pairs(books) do
            if localBook(book) and not seen[id] and not book.removed then
                book.removed, book.scanned, book.recipes, book.states, book.at = true, false, {}, nil, now()
                publish(book)
            elseif localBook(book) and book.removed then publish(book) end
        end
    end
    return true
end
local function openProfession()
    local api = C_TradeSkillUI
    if not api or safe(api.IsTradeSkillReady) ~= true or safe(api.IsTradeSkillLinked) == true
        or safe(api.IsTradeSkillGuild) == true then return end
    local info = safe(api.GetBaseProfessionInfo)
    if type(info) ~= "table" then return end
    local id = read(info.parentProfessionID)
    if not integer(id, 1, 2147483647) then id = read(info.professionID) end
    if integer(id, 1, 2147483647) then return id end
end
function P.ScanOpen()
    if not D.StorageWritable() then job=nil return end
    P.RefreshOwn()
    local id = openProfession()
    local books = own(false)
    if not id or not books or not localBook(books[id]) or books[id].removed or books[id].rank<300 then job=nil return end
    if job and job.id==id and job.character==D.CharacterKey() and job.scope==D.Channel() and job.guild==D.GuildKey() then return true end
    job = nil
    local ids = safe(C_TradeSkillUI.GetAllRecipeIDs)
    if not array(ids, MAX_RECIPES) then return end
    -- An empty transient list is not proof that a formerly populated book was erased.
    if #ids == 0 then return end
    local seen, clean = {}, {}
    for _, recipeID in ipairs(ids) do
        if not integer(read(recipeID), 1, 2147483647) then return end
        if not seen[recipeID] then clean[#clean+1], seen[recipeID] = recipeID, true end
    end
    table.sort(clean)
    local priorCatalog=books[id].catalog
    local priorRecipes=books[id].catalogRecipes or {}
    if not priorCatalog then
        local candidates=P.Catalogs(id)
        local candidate=candidates[1]
        if candidate then
            priorCatalog=candidate.catalog
            priorRecipes={}
            for _,ref in ipairs(candidate.refs) do priorRecipes[ref.id]=S.Get("recipes")["r:"..ref.hash] end
        end
    end
    local catalog=M.Extend(priorCatalog,id,clean)
    if not catalog then return end
    job = { id=id, ids=clean, pos=1, recipes={}, catalogRecipes={},states={},catalog=catalog,priorRecipes=priorRecipes,
        cooldowns=C and C.Begin() or nil,
        carry=1,character=D.CharacterKey(), scope=D.Channel(), guild=D.GuildKey() }
    return true
end
function P.StepScan(limit)
    if not job then return end
    local current = job
    if not D.StorageWritable() or current.character ~= D.CharacterKey() or current.scope ~= D.Channel()
        or current.guild ~= D.GuildKey() or current.id ~= openProfession() then job=nil return end
    for _ = 1, math.min(limit or 20, MAX_RECIPES) do
        local id = current.ids[current.pos]
        if not id then
            -- Preserve descriptions for old catalog positions that the game no
            -- longer exposes; their missing/known state remains unknown.
            local oldID=current.catalog.ids[current.carry]
            if oldID then
                current.carry=current.carry+1
                if not current.catalogRecipes[oldID] then
                    local prior=current.priorRecipes[oldID]
                    if not prior then job=nil return end
                    current.catalogRecipes[oldID]=prior
                end
            else
            local books = own(true)
            local book = books and books[current.id]
            job = nil
            if not localBook(book) or book.removed then return end
            book.recipes, book.scanned, book.at = current.recipes, true, now()
            book.catalog,book.catalogRecipes,book.states=current.catalog,current.catalogRecipes,current.states
            book.cooldowns=C and C.Build(current.catalog,current.cooldowns) or nil
            publish(book)
            if scanAgain then scanAgain,delay,retries=nil,0.3,0 end
            changed()
            return true
            end
        else
            local r,learned = recipe(id, current.id)
            if r == nil then job=nil return end
            current.catalogRecipes[id],current.states[id]=r,learned
            if C then C.Capture(current.cooldowns,id,learned) end
            if learned then current.recipes[id]=r end
            current.pos = current.pos + 1
        end
    end
    return false
end

function P.Members()
    local members, views = {}, P.Views()
    for _, member in ipairs((A.Availability and A.Availability.Roster()) or {}) do
        local row = { name=member.name, online=member.online == true, classToken=member.classToken, books={} }
        for _, view in pairs(views) do
            local b = view.manifest
            if not b.removed and D.SameName(b.author, row.name) then row.books[#row.books+1] = view end
        end
        table.sort(row.books, function(x,y) return x.manifest.name < y.manifest.name end)
        members[#members+1] = row
    end
    return members
end
function P.Choices()
    local list, seen = { {id=0,name="All professions"} }, {}
    for _, member in ipairs(P.Members()) do
        for _, view in ipairs(member.books) do
            local b = view.manifest
            if not seen[b.professionID] then list[#list+1], seen[b.professionID] = {id=b.professionID,name=b.name}, true end
        end
    end
    table.sort(list, function(a,b) if a.id == 0 or b.id == 0 then return a.id == 0 end return a.name < b.name end)
    return list
end
function P.Search(query, professionID, onlineOnly, mode, selectedMember, readyOnly)
    local term = tostring(query or ""):lower():match("^%s*(.-)%s*$")
    local grouped, result, catalog, members = {}, {}, S.Get("recipes"), P.Members()
    local target=selectedMember or D.Player()
    local function include(ref,b)
        local key=b.professionID..":"..ref.id
        local row=grouped[key]
        if not row then
            row={key=key,recipe=catalog["r:"..ref.hash],profession=b.name,crafters={},missingFor=mode=="missing" and target or nil}
            grouped[key]=row
        end
        return row
    end
    if mode=="missing" then
        for _,member in ipairs(members) do
            if D.SameName(member.name,target) then
                for _,view in ipairs(member.books) do
                    local b=view.manifest
                    if b.rank>=300 and b.scanned and (not professionID or professionID==0 or b.professionID==professionID) then
                        for _,ref in ipairs(view.catalogRefs or {}) do if view.states[ref.id]==false then include(ref,b) end end
                    end
                end
            end
        end
    else
        for _,member in ipairs(members) do
            if (not selectedMember or D.SameName(selectedMember,member.name)) and (not onlineOnly or member.online) then
                for _,view in ipairs(member.books) do
                    local b=view.manifest
                    if b.rank>=300 and b.scanned and (not professionID or professionID==0 or b.professionID==professionID) then
                        for _,ref in ipairs(view.refs) do include(ref,b) end
                    end
                end
            end
        end
    end
    for _,member in ipairs(members) do
        if not onlineOnly or member.online then
            for _,view in ipairs(member.books) do
                local b=view.manifest
                if b.rank>=300 and b.scanned and (not professionID or professionID==0 or b.professionID==professionID) then
                    for _,ref in ipairs(view.refs) do
                        local key=b.professionID..":"..ref.id
                        local row=grouped[key]
                        local cooldown=C and C.State(view,ref.id) or {state="unknown"}
                        if row and (not readyOnly or cooldown.state=="ready")
                            and (mode=="missing" or not selectedMember or D.SameName(selectedMember,member.name)) then
                            row.crafters[#row.crafters+1]={name=member.name,online=member.online,rank=b.rank,maxRank=b.maxRank,at=b.at,cooldown=cooldown}
                        end
                    end
                end
            end
        end
    end
    for _,row in pairs(grouped) do
        local r=row.recipe
        local hay=row.profession.." "..r.name.." "..(r.outputName or "").." "..(row.missingFor or "")
        for _,crafter in ipairs(row.crafters) do hay=hay.." "..crafter.name end
        for _,reagent in ipairs(r.reagents) do for _,option in ipairs(reagent.options) do hay=hay.." "..option.name end end
        if (not onlineOnly or #row.crafters>0) and (not readyOnly or #row.crafters>0)
            and (term=="" or hay:lower():find(term,1,true)) then result[#result+1]=row end
    end
    table.sort(result,function(a,b) if a.recipe.name == b.recipe.name then return a.key < b.key end return a.recipe.name:lower() < b.recipe.name:lower() end)
    return result
end
function P.Coverage(name,professionID)
    local counts={known=0,missing=0,unknown=0,scanned=0,below=0,unscanned=0}
    local targets={}
    for _,member in ipairs(P.Members()) do
        if D.SameName(member.name,name or D.Player()) then
            for _,view in ipairs(member.books) do
                local b=view.manifest
                if not professionID or professionID==0 or b.professionID==professionID then
                    targets[b.professionID]=view
                    if b.rank<300 then counts.below=counts.below+1
                    elseif not b.scanned then counts.unscanned=counts.unscanned+1
                    else counts.scanned=counts.scanned+1 end
                end
            end
        end
    end
    local seen={}
    for _,entry in ipairs(P.Catalogs(professionID and professionID~=0 and professionID or nil)) do
        local id=entry.catalog.professionID
        if targets[id] then
            seen[id]=seen[id] or {}
            local view=targets[id]
            for _,recipeID in ipairs(entry.catalog.ids) do
                if not seen[id][recipeID] then
                    seen[id][recipeID]=true
                    local state=view.manifest.rank>=300 and view.manifest.scanned and view.states[recipeID]
                    if state==true then counts.known=counts.known+1
                    elseif state==false and view.manifest.rank>=300 and view.manifest.scanned then counts.missing=counts.missing+1
                    else counts.unknown=counts.unknown+1 end
                end
            end
        end
    end
    return counts
end
function P.IsGathering(id) return gathering[id] == true end
function P.ScopeChanged()
    job, signature, signatureAt, scope = nil, nil, nil, D.CharacterKey()
    scanAgain=nil
    publicationQueue,publications,published={},{},{}
    catalogsMemo={}
    itemNames, itemRequests = {}, {}
    viewDirty, delay, retries = true, 0.3, 3
end
function P.Status()
    if not D.Channel() then return "Join a guild channel to share professions." end
    if job then return "Reading your open profession…" end
    if #publicationQueue>0 then return "Preparing your recipes for guild sharing…" end
    return "Open a profession at skill 300+ to share its recipe mask."
end
worker:SetScript("OnUpdate", function(_, elapsed)
    if A.Sync and A.Sync.WorldReady and not A.Sync:WorldReady() then return end
    if job then P.StepScan(20) end
    if #publicationQueue>0 then P.StepPublish(10) end
    if delay then
        delay = delay - elapsed
        if delay <= 0 then
            delay = nil
            if scope ~= D.CharacterKey() then signature, signatureAt, scope = nil,nil,D.CharacterKey() end
            P.RefreshOwn()
            P.ScanOpen()
            if retries and retries > 0 then retries,delay = retries-1,2 end
        end
    end
end)
worker:SetScript("OnEvent", function(_, event, id, success)
    if event == "TRADE_SKILL_CLOSE" then
        job, delay, retries, scanAgain = nil, nil, nil, nil
        itemRequests = {}
        return
    end
    if event == "GET_ITEM_INFO_RECEIVED" then
        if not itemReceived(id, success) then return end
        if job then scanAgain=true end
        delay, retries = 0.3, 0
        return
    end
    if event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then itemRequests={} end
    if job then scanAgain=true end
    delay, retries = 0.3, 2
end)
for _, event in ipairs({"PLAYER_LOGIN","SKILL_LINES_CHANGED","TRADE_SKILL_SHOW","TRADE_SKILL_UPDATE",
    "TRADE_SKILL_LIST_UPDATE","TRADE_SKILL_DATA_SOURCE_CHANGED","TRADE_SKILL_CLOSE","NEW_RECIPE_LEARNED",
    "GET_ITEM_INFO_RECEIVED"}) do pcall(worker.RegisterEvent,worker,event) end
