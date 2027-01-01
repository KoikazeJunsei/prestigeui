--[[
    PrestigeUI: a compact, non-interactive Prestige page for FFXI (Ashita v4, also runs on VanaCore).

    This is only a GUI for Prestige by redhairss (https://github.com/redhairss/xi-prestige): it speaks the
    mod's own hidden chat protocol ("!prestige mg" / "mgfull" -> "[MG:P]" lines), keeps those lines out of
    chat, and draws the page in the glass style of Mistglass (https://github.com/redhairss/mistglass).

    - Opens by itself when you talk to Emeritus (the Prestige NPC), and closes again after 20 seconds.
    - Compact card, not a full-screen panel.
    - Shows every job's level, rank and bonus, the job-group steps (Prestige 0.9.0), your stars, Battle
      Marks, your record and what the next rank needs.
    - Banners for a new rank, a finished run and a new group step.

    Commands: /pui (or /prestigeui) toggle the page; /pui refresh asks the server again; /pui close.
]]

addon.name    = 'prestigeui'
addon.author  = 'KoikazeJunsei'
addon.version = '1.0.0'
addon.desc    = 'Compact Prestige page (Prestige mod by redhairss), auto-shown when talking to Emeritus.'

local imgui = require('imgui')
if imgui == nil then
    print('PrestigeUI needs the imgui library.')
    return
end
local ESC_KEY = rawget(_G, 'ImGuiKey_Escape') or 14

local U = require('ui')

local function clock() return os.clock() end

local S

local function close_page()
    S.visible, S.manual, S.auto_until = false, false, nil
end

local function mouse_pos()
    local ok, pos = pcall(imgui.GetMousePos)
    if not ok then return nil, nil end
    if type(pos) == 'table' then return pos[1] or pos.x, pos[2] or pos.y end
    local ok2, x, y = pcall(imgui.GetMousePos)
    if ok2 then return x, y end
    return nil, nil
end

local function left_clicked()
    if not imgui.IsMouseClicked then return false end
    local ok, c = pcall(imgui.IsMouseClicked, 0)
    return ok and c == true
end

-------------------------------------------------------------------------------
-- State and the server's "[MG:P]" answers
-------------------------------------------------------------------------------

S = { data = nil, jobs = {}, groups = {}, waiting = nil, visible = false, manual = false,
            auto_until = nil, want_open = false, asked_zone = nil, asked_at = -99, flash = nil,
            fresh = nil, zone = nil, zoned = 0, fonts_done = false }

S.JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG',
    'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' }
S.NAMES = { 'Warrior', 'Monk', 'White Mage', 'Black Mage', 'Red Mage', 'Thief', 'Paladin', 'Dark Knight', 'Beastmaster',
    'Bard', 'Ranger', 'Samurai', 'Ninja', 'Dragoon', 'Summoner', 'Blue Mage', 'Corsair', 'Puppetmaster', 'Dancer',
    'Scholar', 'Geomancer', 'Rune Fencer' }
S.JOBS[24], S.NAMES[24] = 'TIM', 'Time Mage'

local LAST = 24
local INDEX = {}
for i = 1, LAST do if S.JOBS[i] then INDEX[S.JOBS[i]] = i end end

local function half(list) return math.ceil(#list / 2) end

local function each_line(s)
    local out, i, n, start = {}, 1, #s, 1
    while i <= n do
        local c = s:byte(i)
        if c == 0 or c == 1 or c == 7 or c == 10 or c == 13 then
            if i > start then out[#out + 1] = s:sub(start, i - 1) end
            start = i + 1
        end
        i = i + 1
    end
    if start <= n then out[#out + 1] = s:sub(start) end
    return out
end

local function trim_tail(s)
    local b = #s
    while b >= 1 do
        local c = s:byte(b)
        if c < 32 or c == 127 then b = b - 1 else break end
    end
    return s:sub(1, b)
end

local function nums(s)
    local t = {}
    for v in (s or ''):gmatch('[^,]+') do t[#t + 1] = tonumber(v) or 0 end
    return t
end

local function job(name)
    local j = S.jobs[name]
    if not j then j = { bonuses = {} }; S.jobs[name] = j end
    return j
end

local function u16(data, offset)
    local a, b = data:byte(offset + 1, offset + 2)
    if a == nil or b == nil then return nil end
    return a + b * 0x100
end

function S.shown(d)
    d = d or S.data
    local t = {}
    for i = 1, LAST do
        if S.JOBS[i] and (i <= 18 or (d and d.levels[i] and d.levels[i] >= 0)) then t[#t + 1] = i end
    end
    return t
end

function S.summary(d)
    d = d or S.data
    if not d then return nil end
    local jobs, ranks, ready = 0, 0, 0
    for i = 1, LAST do
        local r, lv = d.ranks[i] or 0, d.levels[i] or 0
        if r > 0 then jobs = jobs + 1 end
        if r > 0 or lv >= d.at then ready = ready + 1 end
        ranks = ranks + r
    end
    local stars, next_star = 0, nil
    for i, need in ipairs(d.stars) do
        if jobs >= need then stars = i elseif not next_star then next_star = need end
    end
    return { jobs = jobs, ranks = ranks, ready = ready, stars = stars, next_star = next_star, max_stars = #d.stars }
end

local function client_main_job()
    local ok, job_id = pcall(function ()
        return AshitaCore:GetMemoryManager():GetPlayer():GetMainJob()
    end)
    if ok and type(job_id) == 'number' and job_id > 0 then return job_id end
    return 0
end

-- one line from the server; true: it was ours (and is kept from the log)
function S.read(line)
    line = trim_tail(line)
    local body = line:match('%[MG:P%](.*)$')
    if not body then return false end
    body = trim_tail(body)
    local f = {}
    for part in (body .. '|'):gmatch('(.-)|') do f[#f + 1] = part end
    local tag = f[1]
    if tag == 'R' then
        local ranks, levels = nums(f[3]), nums(f[4])
        local need, at, stars = nums(f[5]), tonumber(f[6]), nums(f[7])
        local main, marks = tonumber(f[8]), tonumber(f[9])
        local rates, server = nums(f[10]), tonumber(f[11])
        -- FFXI's chat line is 129 bytes: with 22+ jobs the status line is cut after the level list.
        -- A server with the split (R2 line; see README) sends the rest separately; otherwise fill what we can.
        if not main or #need == 0 or not at or #stars == 0 or #rates == 0 or not server or not marks then
            need, at, stars = { 1, 3, 5, 8, 12 }, 75, { 1, 3, 6, 10, 18 }
            if not main or main == 0 then main = client_main_job() end
            if not marks then marks = -1 end
            rates, server = {}, nil
        end
        S.data = { ranks = ranks, levels = levels, need = need, at = at or 75, stars = stars,
            main = main or 0, marks = marks or -1, rates = rates, server = server, when = clock() }
    elseif tag == 'R2' then
        if not S.data then S.data = { ranks = {}, levels = {}, need = { 1, 3, 5, 8, 12 }, at = 75,
            stars = { 1, 3, 6, 10, 18 }, main = 0, marks = -1, rates = {}, when = clock() } end
        local need, stars, rates = nums(f[2]), nums(f[4]), nums(f[7])
        if #need > 0 then S.data.need = need end
        S.data.at = tonumber(f[3]) or S.data.at or 75
        if #stars > 0 then S.data.stars = stars end
        S.data.main = tonumber(f[5]) or S.data.main or 0
        S.data.marks = tonumber(f[6]) or -1
        S.data.rates = rates
        S.data.server = tonumber(f[8])
        S.data.when = clock()
    elseif tag == 'J' and INDEX[f[2]] then
        if S.fresh then S.jobs, S.groups, S.fresh = {}, {}, nil end
        table.insert(job(f[2]).bonuses, { fmt = f[3] or '', values = nums(f[4]) })
    elseif tag == 'C' and INDEX[f[2]] then
        if S.fresh then S.jobs, S.groups, S.fresh = {}, {}, nil end
        job(f[2]).cap = f[3]
    elseif tag == 'G' and tonumber(f[2]) and tonumber(f[3]) then
        local at, of, names = tonumber(f[2]), tonumber(f[3]), {}
        for name in (f[13] or ''):gmatch('[^,]+') do names[name] = true end
        S.groups[at] = { name = f[4], step = tonumber(f[5]) or 0, steps = tonumber(f[6]) or 0,
            ranks = tonumber(f[7]) or 0, jobs = tonumber(f[8]) or 0, need = tonumber(f[9]) or 0,
            need_jobs = tonumber(f[10]) or 0, now = f[11] or '', next = f[12] or '', has = names }
        for i = #S.groups, of + 1, -1 do S.groups[i] = nil end
    elseif tag == 'GROUP' and f[2] then
        S.waiting = S.waiting or {}
        S.waiting[#S.waiting + 1] = { group = f[2], step = tonumber(f[3]) or 0, steps = tonumber(f[4]) or 0 }
    elseif tag == 'OPEN' then
        S.show()
    elseif tag == 'NEW' and INDEX[f[2]] then
        S.flash = { job = f[2], rank = tonumber(f[3]) or 0, stars = tonumber(f[4]) or 0, at = clock() }
    elseif tag == 'H' and INDEX[f[2]] then
        local run = tonumber(f[6]) or -1
        job(f[2]).hist = { on = nums(f[3]), took = nums(f[4]), best = tonumber(f[5]) or 0,
            run = run >= 0 and run or nil, when = clock() }
    elseif tag == 'DONE' and INDEX[f[2]] then
        local took = tonumber(f[4]) or -1
        S.flash = { job = f[2], rank = tonumber(f[3]) or 0, done = true, took = took >= 0 and took or nil,
            best = took >= 0 and took == tonumber(f[5]), at = clock() }
    end
    return true
end

local function text_in(e)
    if e.blocked or not e.message then return false end
    if not e.message:find('[MG:P]', 1, true) then return false end
    local ours = false
    for _, line in ipairs(each_line(e.message)) do
        if S.read(line) then ours = true end
    end
    if ours then e.blocked = true end
    return ours
end

-- the line of a chat packet (incoming 0x017: kind at 0x04, sender at 0x08, line from 0x17)
local function packet_line(data)
    if type(data) ~= 'string' or #data < 0x18 then return nil end
    if not data:find('[MG:P]', 1, true) then return nil end
    local raw = data:sub(0x18)
    if not raw:find('[MG:P]', 1, true) then return nil end
    local cut = #raw
    for i = 1, #raw do
        local c = raw:byte(i)
        if c == 0 or c == 1 or c == 7 or c == 10 or c == 13 then cut = i - 1; break end
    end
    return raw:sub(1, cut)
end

local function ask(full, force)
    local t = clock()
    if not force and t - S.asked_at < 1 then return end
    S.asked_at = t
    if full or not next(S.jobs) then S.fresh = true; full = true end
    local line = '/say !prestige ' .. (full and 'mgfull' or 'mg')
    pcall(function () AshitaCore:GetChatManager():QueueCommand(1, line) end)
end

function S.show()
    S.visible = true
    S.auto_until = clock() + 20
    if not S.data then ask(true)
    elseif not next(S.jobs) then ask(true)
    elseif clock() - (S.data.when or 0) > 3 then ask(false) end
end

local function player_info()
    local ok, name = pcall(function ()
        return AshitaCore:GetMemoryManager():GetPlayer():GetName()
    end)
    if not ok or type(name) ~= 'string' or name == '' then return nil, nil end
    local okz, zone = pcall(function ()
        return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0)
    end)
    return name, okz and zone or nil
end

function S.tick()
    local name, zone = player_info()
    if type(name) ~= 'string' or name == '' then return end
    local t = clock()
    if S.zone ~= zone then S.zone, S.zoned = zone, t end
    if not S.first_asked and t - (S.loaded or 0) > 1.5 then
        S.first_asked = true
        S.asked_zone = S.zone
        ask(false)
    end
    if S.zone ~= S.asked_zone and t - S.zoned > 4 then
        S.asked_zone = S.zone
        ask(false)
    end
    if S.visible and t - (S.refreshed or 0) > 5 then
        S.refreshed = t
        ask(false)
    end
end

-------------------------------------------------------------------------------
-- Text helpers
-------------------------------------------------------------------------------

local function gold(a) return U.rgba(1.0, 0.82, 0.34, a or 1) end
local function dim(a) return U.rgba(0.36, 0.42, 0.52, a or 0.7) end
local function navy(a) return U.rgba(0.03, 0.08, 0.20, a or 0.9) end

local function bonus_text(j, rank)
    local out = {}
    for _, b in ipairs(j and j.bonuses or {}) do
        local v = b.values[math.max(1, rank)] or 0
        if v ~= 0 then out[#out + 1] = (b.fmt:gsub('%%d', tostring(v)):gsub('%%%%', '%%')) end
    end
    return table.concat(out, ', ')
end

local function ladder(j)
    local out = {}
    for _, b in ipairs(j and j.bonuses or {}) do
        local t = {}
        for i, v in ipairs(b.values) do t[i] = tostring(v) end
        out[#out + 1] = (b.fmt:gsub('%%d', table.concat(t, '/')):gsub('%%%%', '%%'))
    end
    return table.concat(out, ', ')
end

local function rate(d, rank)
    local r = d.rates and d.rates[math.max(1, math.min(#d.rates, rank))]
    if not r or r <= 0 then return d.server end
    return d.server and math.min(r, d.server) or r
end

function S.speed(d, i)
    local r, lv = d.ranks[i] or 0, d.levels[i] or 0
    if not d.rates or #d.rates == 0 then return nil end
    if r > 0 and lv < d.at then return ('Leveling back up at %sx experience'):format(rate(d, r)) end
    if r < 5 then return ('Prestige %d run: %sx experience'):format(r + 1, rate(d, r + 1)) end
    return nil
end

function S.duration(sec)
    sec = math.max(0, math.floor(sec or 0))
    local h, m = math.floor(sec / 3600), math.floor(sec % 3600 / 60)
    if h > 0 then return ('%dh %02dm'):format(h, m) end
    return m > 0 and ('%dm'):format(m) or 'under a minute'
end

function S.record(i, d)
    local name = S.JOBS[i]
    local j, r = S.jobs[name], d and d.ranks[i] or 0
    local h = j and j.hist
    if not h or r == 0 then return nil end
    local parts = {}
    local on = h.on[r] or 0
    if on > 0 then parts[#parts + 1] = ('Prestige %d on %s'):format(r, os.date('%d %b %Y', on)) end
    if h.best > 0 then parts[#parts + 1] = 'best run ' .. S.duration(h.best) end
    if h.run then parts[#parts + 1] = 'this run ' .. S.duration(h.run + (clock() - (h.when or clock()))) end
    return #parts > 0 and table.concat(parts, '  ·  ') or nil
end

function S.missing(d, i)
    local r, lv = d.ranks[i] or 0, d.levels[i] or 0
    if r >= 5 then return 'All five ranks done' end
    local s = S.summary(d)
    local need = d.need[r + 1] or 18
    local parts = {}
    if lv < d.at then parts[#parts + 1] = ('level %d (now %d)'):format(d.at, lv) end
    if s.ready < need then parts[#parts + 1] = ('%d jobs at %d (you have %d)'):format(need, d.at, s.ready) end
    if #parts == 0 then return nil end
    return ('Prestige %d needs %s'):format(r + 1, table.concat(parts, ' and '))
end

function S.group_missing(g)
    if g.need <= 0 then return nil end
    local parts, r, j = {}, g.need - g.ranks, g.need_jobs - g.jobs
    if r > 0 then parts[1] = ('%d rank%s'):format(r, r == 1 and '' or 's') end
    if j > 0 then parts[#parts + 1] = ('%d new job%s'):format(j, j == 1 and '' or 's') end
    return table.concat(parts, ' and ')
end

-------------------------------------------------------------------------------
-- Drawing (compact, non-interactive)
-------------------------------------------------------------------------------

local function draw_groups(dl, x, y, w, k, chosen)
    local n = #S.groups
    local gap = 8 * k
    local cw, ch = (w - (n - 1) * gap) / n, 66 * k
    for i, g in ipairs(S.groups) do
        local cx, room = x + (i - 1) * (cw + gap), cw - 16 * k
        local mine, done = g.has[chosen], g.need <= 0
        U.image(dl, mine and 'glass/row_pick' or 'glass/row_dark', cx, y, cw, ch, mine and 0.8 or 0.6)
        local pips = g.steps * 11 * k
        U.fit(dl, g.name, cx + 8 * k, y + 4 * k, 13 * k, done and U.GOLD or U.WHITE, room - pips - 6 * k, 0, true)
        for s = 1, g.steps do
            local px, py, r, c = cx + cw - 8 * k - (g.steps - s + 0.5) * 10 * k, y + 11 * k, 3.8 * k,
                s <= g.step and gold() or dim(0.55)
            dl:AddTriangleFilled({ px - r, py }, { px, py - r }, { px + r, py }, c)
            dl:AddTriangleFilled({ px - r, py }, { px + r, py }, { px, py + r }, c)
        end
        local first = g.step > 0 and g.now or 'No bonus yet'
        U.fit(dl, first, cx + 8 * k, y + 22 * k, 10.5 * k, g.step > 0 and U.WHITE or U.GREY, room)
        if done then
            U.fit(dl, 'Every step done', cx + 8 * k, y + 42 * k, 10.5 * k, U.GOLD, room)
        else
            U.fit(dl, 'Next: ' .. (g.next ~= '' and g.next or '-'), cx + 8 * k, y + 37 * k, 10.5 * k, U.SOFT, room)
            U.fit(dl, 'Needs ' .. S.group_missing(g), cx + 8 * k, y + 51 * k, 10.5 * k, U.SOFT, room)
        end
    end
end

function S.draw(dl, sw, sh)
    local now = clock()
    local k = math.max(0.8, math.min(1.6, math.min(sh / 1080, sw / 1920)))

    -- banners (page or not)
    if not S.flash and S.waiting and S.waiting[1] then
        S.flash = table.remove(S.waiting, 1)
        S.flash.at = now
    end
    if S.flash and now - S.flash.at < 7 then
        local f = S.flash
        U.a = math.min(1, (now - f.at) / 0.3, (7 - (now - f.at)) / 0.6)
        local t = f.group and ('%s group  ·  step %d of %d!'):format(f.group, f.step, f.steps)
            or f.done and ('%s back to %d%s'):format(S.NAMES[INDEX[f.job]] or f.job, S.data and S.data.at or 75,
                f.took and ('  ·  run %s%s'):format(S.duration(f.took), f.best and ', a best!' or '') or '!')
            or ('%s  Prestige %d!'):format(S.NAMES[INDEX[f.job]] or f.job, f.rank)
        local bk = k * 0.85
        local bw = math.max(380 * bk, U.width(t, 22 * bk, true) + 110 * bk)
        U.three(dl, 'glass/plaque', (sw - bw) / 2, sh * 0.14, bw, 46 * bk, 0.23, 0.85)
        U.text(dl, t, sw / 2, sh * 0.14 + 11 * bk, 22 * bk, U.GOLD, 0.5, true)
        for s = 1, f.stars or 0 do
            U.star(dl, sw / 2 + (s - (f.stars + 1) / 2) * 22 * bk, sh * 0.14 + 60 * bk, 8 * bk, gold(U.a), navy(U.a))
        end
        U.a = 1
    elseif S.flash then
        S.flash = nil
    end

    if not S.visible then return end

    local d = S.data
    if not d then
        local w, h = 400 * k, 92 * k
        local x, y = (sw - w) / 2, (sh - h) / 2
        U.a = 1
        U.shadow(dl, x, y, w, h, k)
        U.frame(dl, 'glass/frame', x, y, w, h, 0.155, 0.16, 28 * k, 0.078, 0.96)
        local tw = 170 * k
        U.three(dl, 'glass/plaque', x + (w - tw) / 2, y - 26 * k, tw, 34 * k, 0.23, 0.85)
        U.text(dl, 'Prestige', x + w / 2, y - 20 * k, 16 * k, U.WHITE, 0.5, true)
        U.text(dl, 'Asking the server...', x + w / 2, y + h / 2 - 10 * k, 14 * k, U.SOFT, 0.5)
        return
    end

    local s = S.summary(d)
    local all = S.shown(d)
    local rows = math.max(1, half(all))
    local chosen_row = 1
    for n, i in ipairs(all) do if i == d.main then chosen_row = n end end

    local w = 1040 * k
    local header_h = 60 * k
    local rh = 34 * k
    local grid_h = rows * rh
    local grp_extra = (#S.groups > 0) and (88 * k) or (12 * k)
    local detail_h = 78 * k
    local h = header_h + grid_h + grp_extra + detail_h
    local x, y = (sw - w) / 2, math.max(sh * 0.06, (sh - h) / 2 - 10 * k)

    -- close button (top-right) and Escape
    local xr, xb, xs = x + w - 34 * k, y + 14 * k, 22 * k
    local mx, my = mouse_pos()
    local over_x = mx ~= nil and mx >= xr and mx <= xr + xs and my >= xb and my <= xb + xs
    local hit_x = over_x and left_clicked()

    U.a = 1
    U.shadow(dl, x, y, w, h, k)
    U.frame(dl, 'glass/frame', x, y, w, h, 0.155, 0.16, 30 * k, 0.078, 0.96)
    local tw = math.max(220 * k, U.width('Prestige', 20 * k, true) + 90 * k)
    U.three(dl, 'glass/plaque', x + (w - tw) / 2, y - 28 * k, tw, 38 * k, 0.23, 0.85)
    U.text(dl, 'Prestige', x + w / 2, y - 20 * k, 20 * k, U.WHITE, 0.5, true)

    dl:AddRectFilled({ xr, xb }, { xr + xs, xb + xs }, U.rgba(0.05, 0.12, 0.26, over_x and 0.95 or 0.75), 5 * k)
    dl:AddRect({ xr, xb }, { xr + xs, xb + xs }, gold(over_x and 1 or 0.75), 5 * k)
    U.text(dl, 'x', xr + xs / 2, xb + 2 * k, 15 * k, over_x and U.GOLD or U.WHITE, 0.5, true)
    if hit_x then
        close_page()
        return
    end

    -- stars and totals
    local hx, hy = x + 22 * k, y + 16 * k
    for i = 1, s.max_stars do
        U.star(dl, hx + (i - 1) * 20 * k + 8 * k, hy + 8 * k, 8 * k, i <= s.stars and gold() or dim(0.55), navy())
    end
    local sx = hx + s.max_stars * 20 * k + 10 * k
    U.text(dl, ('%d of %d stars'):format(s.stars, s.max_stars), sx, hy, 15 * k, U.GOLD, 0, true)
    U.text(dl, s.next_star and ('next star at %d jobs (%d now)'):format(s.next_star, s.jobs) or 'every star earned',
        sx, hy + 18 * k, 11.5 * k, U.SOFT)
    U.text(dl, ('Jobs  %d / %d'):format(s.jobs, #all), x + w - 22 * k, hy, 14 * k, U.WHITE, 1)
    U.text(dl, ('Ranks  %d / %d'):format(s.ranks, #all * 5) .. (d.marks >= 0 and ('    Battle Marks  %d'):format(d.marks) or ''),
        x + w - 22 * k, hy + 18 * k, 11.5 * k, U.SOFT, 1)
    U.image(dl, 'glass/divider', x + 16 * k, y + 52 * k, w - 32 * k, 6 * k, 0.8)

    -- the jobs in two compact columns
    local top, cw = y + header_h, (w - 40 * k) / 2
    for n, i in ipairs(all) do
        local col, row = n <= rows and 0 or 1, (n - 1) % rows
        local rx, ry = x + 16 * k + col * (cw + 8 * k), top + row * rh
        local name, r, lv = S.JOBS[i], d.ranks[i] or 0, d.levels[i] or 0
        local j = S.jobs[name]
        if n == chosen_row then U.image(dl, 'glass/row_me', rx, ry, cw, rh - 3 * k, 0.5) end
        U.text(dl, name, rx + 8 * k, ry + 5 * k, 14 * k,
            r >= 5 and U.GOLD or (i == d.main and U.WHITE or U.SOFT), 0, true)
        U.text(dl, ('Lv %d'):format(lv), rx + 52 * k, ry + 6 * k, 11.5 * k, lv >= d.at and U.GOLD or U.SOFT)
        local bx, by, bw = rx + 52 * k, ry + 22 * k, 54 * k
        dl:AddRectFilled({ bx, by }, { bx + bw, by + 3 * k }, U.rgba(0.08, 0.14, 0.26, 0.8), 1.5 * k)
        dl:AddRectFilled({ bx, by }, { bx + bw * math.min(1, lv / math.max(1, d.at)), by + 3 * k },
            lv >= d.at and gold(0.95) or U.rgba(0.45, 0.72, 1.0, 0.9), 1.5 * k)
        for rn = 1, 5 do
            U.star(dl, rx + 118 * k + (rn - 1) * 11 * k, ry + 12 * k, 4.6 * k,
                rn <= r and gold() or dim(0.45), rn <= r and navy(0.8) or nil)
        end
        local bt = j and bonus_text(j, r) or ''
        if bt ~= '' then
            U.fit(dl, bt, rx + 180 * k, ry + 6 * k, 11.5 * k, r > 0 and U.WHITE or U.GREY, cw - 188 * k)
        end
    end

    -- groups (Prestige 0.9.0): four small cards, the chosen job's group lit
    local gy = y + header_h + grid_h
    if #S.groups > 0 then
        U.image(dl, 'glass/divider', x + 16 * k, gy + 2 * k, w - 32 * k, 6 * k, 0.8)
        draw_groups(dl, x + 16 * k, gy + 10 * k, w - 32 * k, k, S.JOBS[d.main] or S.JOBS[all[chosen_row]])
        U.image(dl, 'glass/divider', x + 16 * k, gy + 80 * k, w - 32 * k, 6 * k, 0.8)
    end
    local dy = y + header_h + grid_h + grp_extra

    -- the main job in full
    local i = all[chosen_row]
    local j = S.jobs[S.JOBS[i]]
    U.text(dl, ('%s   Prestige %d of 5'):format(S.NAMES[i], d.ranks[i] or 0), x + 22 * k, dy + 4 * k, 17 * k, U.WHITE, 0, true)
    local speed = S.speed(d, i)
    if speed then U.text(dl, speed, x + w - 22 * k, dy + 5 * k, 12.5 * k, U.SOFT, 1) end
    local lad = j and ladder(j) or 'Loading job bonuses...'
    if j and j.cap then lad = lad .. ';  at 5: ' .. j.cap end
    U.fit(dl, lad, x + 22 * k, dy + 26 * k, 12.5 * k, U.SOFT, w - 44 * k)
    local rec = S.record(i, d)
    if rec then U.fit(dl, rec, x + w - 22 * k, dy + 48 * k, 11 * k, U.GOLD, w * 0.45, 1) end
    local miss = S.missing(d, i)
    U.fit(dl, miss or ('Ready! Talk to Emeritus in Jeuno on %s.'):format(S.NAMES[i]),
        x + 22 * k, dy + 48 * k, 12.5 * k, miss and U.GREY or U.GOLD, w * 0.52)
    U.text(dl, '/pui', x + w - 12 * k, y + h - 14 * k, 9.5 * k, U.GREY, 1)
    U.a = 1
end

-------------------------------------------------------------------------------
-- Events (Ashita v4; also runs through VanaCore's Ashita compatibility layer)
-------------------------------------------------------------------------------

local function log(msg)
    if _G.ashita and _G.ashita.misc and _G.ashita.misc.log then pcall(_G.ashita.misc.log, msg) end
end

local function on_packet(e)
    if type(e) ~= 'table' or type(e.data) ~= 'string' then return end
    if e.id == 0x017 and not e.blocked then
        local line = packet_line(e.data)
        if line then
            local ok, err = pcall(S.read, line)
            if ok then e.blocked = true; return true end
            log('prestigeui read error: ' .. tostring(err))
        end
    elseif (e.id == 0x032 and #e.data >= 0x10) or (e.id == 0x034 and #e.data >= 0x30) then
        local index = e.id == 0x032 and u16(e.data, 0x08) or u16(e.data, 0x28)
        if index and index > 0 and index < 0x1000 then
            local ok, name = pcall(function () return AshitaCore:GetMemoryManager():GetEntity():GetName(index) end)
            if ok and type(name) == 'string' then
                local clean = name:gsub('^%s+', ''):gsub('%s+$', '')
                if clean:lower() == 'emeritus' then S.show() end
            end
        end
    end
end

ashita.events.register('load', 'prestigeui_load', function ()
    S.loaded = clock()
end)

ashita.events.register('unload', 'prestigeui_unload', function ()
    U.release()
end)

ashita.events.register('d3d_present', 'prestigeui_present', function ()
    local sw, sh = 0, 0
    pcall(function ()
        local io = imgui.GetIO()
        sw, sh = io.DisplaySize.x, io.DisplaySize.y
    end)
    if sw == 0 or sh == 0 then
        local mm = AshitaCore:GetMemoryManager()
        local res = mm and mm:GetPlayer():GetResolution() or nil
        if type(res) == 'table' then sw, sh = res[1] or res.width or 0, res[2] or res.height or 0 end
    end
    if sw == 0 or sh == 0 then return end
    if not S.fonts_done then
        S.fonts_done = true
        U.fonts()
    end
    pcall(S.tick)
    if S.visible and imgui.IsKeyPressed then
        local ok, pressed = pcall(imgui.IsKeyPressed, ESC_KEY, false)
        if ok and pressed == true then close_page() end
    end
    if S.visible and not S.manual and S.auto_until and clock() > S.auto_until then S.visible = false; S.auto_until = nil end
    local dl
    local ok, fg = pcall(function () return imgui.GetForegroundDrawList and imgui.GetForegroundDrawList() end)
    if ok and fg then dl = fg end
    if not dl then
        local ok2, bg = pcall(function () return imgui.GetBackgroundDrawList() end)
        if ok2 then dl = bg end
    end
    if not dl then return end
    local good, why = pcall(S.draw, dl, sw, sh)
    if not good then U.a = 1; log('prestigeui draw: ' .. tostring(why)) end
end)

ashita.events.register('text_in', 'prestigeui_textin', function (e)
    if text_in(e) then return true end
end)

ashita.events.register('packet_in', 'prestigeui_packetin', function (e)
    return on_packet(e)
end)

ashita.events.register('command', 'prestigeui_command', function (e)
    local first, second = (e.command or ''):match('^(%S+)%s*(%S*)')
    first, second = (first or ''):lower(), (second or ''):lower()
    if first ~= '/pui' and first ~= '/prestigeui' then return false end
    if second == '' then
        if S.visible and S.manual then
            close_page()
        else
            S.show()
            S.manual = true
        end
    elseif second == 'refresh' then
        ask(true, true)
        print('PrestigeUI: asking the server again...')
    elseif second == 'close' then
        close_page()
    else
        print('PrestigeUI: /pui (open or close) | /pui refresh | /pui close. It also opens when you talk to Emeritus.')
    end
    return true
end)

return S
