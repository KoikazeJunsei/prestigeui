-- Drawing kit for PrestigeUI (Ashita v4): glass panels, textured bars, outlined text and stars.
-- Modelled on Mistglass's drawing helpers; the glass pictures and lettering are Mistglass's
-- (GPL-3.0 / SIL OFL 1.1, see CREDITS.md) so the page looks like Mistglass's Prestige page.

local ffi = require('ffi')
local imgui = require('imgui')
local d3d = require('d3d8')

local U = { tex = {}, a = 1, outline = 1,
            edge = { 0.02, 0.09, 0.23 }, glow = { 0.05, 0.26, 0.52 } }

local root = tostring((rawget(_G, 'addon') and addon.path) or ''):gsub('[\\/]+$', '')
U.root = root

U.WHITE = { 0.95, 0.98, 1.0 }
U.SOFT  = { 0.74, 0.87, 0.97 }
U.GOLD  = { 1.0, 0.86, 0.45 }
U.GREY  = { 0.55, 0.60, 0.66 }

local function byte(v) return math.floor(math.max(0, math.min(1, v)) * 255 + 0.5) end
function U.rgba(r, g, b, a)
    return byte((a or 1) * U.a) * 0x1000000 + byte(b) * 0x10000 + byte(g) * 0x100 + byte(r)
end

-------------------------------------------------------------------------------
-- Textures (loaded once from art\<name>.png with the game's own texture loader)
-------------------------------------------------------------------------------

function U.load(path)
    local ptr = ffi.new('IDirect3DTexture8*[1]')
    local ok, hr = pcall(function ()
        return ffi.C.D3DXCreateTextureFromFileA(d3d.get_device(), path, ptr)
    end)
    if ok and hr == 0 and ptr[0] ~= nil then
        local keep = d3d.gc_safe_release(ffi.cast('IDirect3DTexture8*', ptr[0]))
        return { keep = keep, ptr = tonumber(ffi.cast('uint32_t', keep)) }
    end
    return nil
end

function U.get(name)
    local t = U.tex[name]
    if t == nil then
        local path = root .. '\\art\\' .. name:gsub('/', '\\') .. '.png'
        local ok, r = pcall(U.load, path)
        t = (ok and r) or false
        U.tex[name] = t
    end
    return t or nil
end

function U.release()
    for name, t in pairs(U.tex) do
        if type(t) == 'table' and t.keep ~= nil then pcall(d3d.gc_safe_release, t.keep) end
        U.tex[name] = nil
    end
end

-------------------------------------------------------------------------------
-- Lettering
-------------------------------------------------------------------------------

local fonts, tried = {}, {}
local function load_font(key, file)
    if not tried[key] then
        tried[key] = true
        local ok, f = pcall(imgui.AddFontFromFileTTF, root .. '\\fonts\\' .. file, 24)
        if ok and f ~= nil then fonts[key] = f end
    end
    return fonts[key]
end

-- Add fonts during a drawn frame; they are usable from the next frame on. Returns a status line for the log.
function U.fonts()
    load_font('medium', 'MistglassSans-Medium.ttf')
    load_font('bold', 'MistglassSans-Bold.ttf')
    U.fonts_frame = (imgui.GetFrameCount and imgui.GetFrameCount()) or nil
    return ('medium=%s bold=%s'):format(tostring(fonts.medium ~= nil), tostring(fonts.bold ~= nil))
end

local function face(bold)
    if U.fonts_frame and imgui.GetFrameCount then
        local ok, frame = pcall(imgui.GetFrameCount)
        if ok and type(frame) == 'number' and frame <= U.fonts_frame then return nil end
    end
    if bold then return fonts.bold or fonts.medium end
    return fonts.medium or fonts.bold
end

function U.width(s, size, bold)
    s, size = tostring(s), tonumber(size) or 16
    local f = face(bold)
    local pushed = f and pcall(imgui.PushFont, f, size)
    local w = imgui.CalcTextSize(s)
    if pushed then imgui.PopFont() end
    return w or 0
end

-- letters with a navy edge and a soft blue glow; align 0 left, 0.5 middle, 1 right; light = fewer passes
local EDGE = { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 }, { 0, -1.3 }, { 0, 1.3 }, { -1.3, 0 }, { 1.3, 0 } }
local GLOW = { { -2.3, 0 }, { 2.3, 0 }, { 0, -2.3 }, { 0, 2.6 } }

function U.text(dl, s, x, y, size, col, align, bold, a, light)
    s = tostring(s)
    size = tonumber(size) or 16
    local f = face(bold)
    local pushed = f and pcall(imgui.PushFont, f, size)
    local w = imgui.CalcTextSize(s) or 0
    x = math.floor(x - w * (align or 0) + 0.5)
    y = math.floor(y + 0.5)
    if U.outline > 0 then
        local o, k = math.max(1, size / 22), U.outline * (a or 1)
        if not light then
            local glow = U.rgba(U.glow[1], U.glow[2], U.glow[3], 0.34 * k)
            for _, d in ipairs(GLOW) do dl:AddText({ x + d[1] * o, y + d[2] * o }, glow, s) end
        end
        local edge = U.rgba(U.edge[1], U.edge[2], U.edge[3], (light and 0.8 or 0.72) * k)
        for i = 1, light and 4 or 8 do
            dl:AddText({ x + EDGE[i][1] * o, y + EDGE[i][2] * o }, edge, s)
        end
    end
    dl:AddText({ x, y }, U.rgba(col[1], col[2], col[3], a), s)
    if pushed then imgui.PopFont() end
    return w
end

-- text shrunk to fit a width
function U.fit(dl, s, x, y, size, col, room, align, bold, a)
    local w = U.width(s, size, bold)
    local s2 = (w > room and room > 0) and math.max(size * 0.45, size * room / w) or size
    return U.text(dl, s, x, y, s2, col, align, bold, a)
end

-------------------------------------------------------------------------------
-- Pictures
-------------------------------------------------------------------------------

function U.image(dl, name, x, y, w, h, a, r, g, b)
    local t = U.get(name)
    if t then
        dl:AddImage(t.ptr, { x, y }, { x + w, y + h }, { 0, 0 }, { 1, 1 }, U.rgba(r or 1, g or 1, b or 1, a))
    end
end

-- a framed panel: metal corners kept (u, v of the picture; c pixels here) and, with gem, the jewel in the middle
function U.frame(dl, name, x, y, w, h, u, v, c, gem, a)
    local t = U.get(name)
    if not t then
        local k = math.max(1, c / 46)
        dl:AddRectFilled({ x, y }, { x + w, y + h }, U.rgba(0.30, 0.46, 0.78, 0.75 * (a or 1)), 12 * k)
        dl:AddRectFilled({ x + 2 * k, y + 2 * k }, { x + w - 2 * k, y + h - 2 * k }, U.rgba(0.03, 0.08, 0.20, 0.93 * (a or 1)), 11 * k)
        return
    end
    c = math.min(c, w / 3, h / 2.2)
    local X, Us = { x, x + c, x + w - c, x + w }, { 0, u, 1 - u, 1 }
    if gem then
        local g = c * gem / u
        X, Us = { x, x + c, x + w / 2 - g, x + w / 2 + g, x + w - c, x + w }, { 0, u, 0.5 - gem, 0.5 + gem, 1 - u, 1 }
    end
    local Y, V = { y, y + c, y + h - c, y + h }, { 0, v, 1 - v, 1 }
    local col = U.rgba(1, 1, 1, a)
    for i = 1, #X - 1 do
        for j = 1, 3 do
            if X[i + 1] > X[i] and Y[j + 1] > Y[j] then
                dl:AddImage(t.ptr, { X[i], Y[j] }, { X[i + 1], Y[j + 1] }, { Us[i], V[j] }, { Us[i + 1], V[j + 1] }, col)
            end
        end
    end
end

-- a bar with ends that keep their shape: u = how much of the picture an end is, ratio = its width for this height
function U.three(dl, name, x, y, w, h, u, ratio, a)
    local t = U.get(name)
    if not t then return end
    local c, col = math.min(h * ratio, w / 2), U.rgba(1, 1, 1, a)
    dl:AddImage(t.ptr, { x, y }, { x + c, y + h }, { 0, 0 }, { u, 1 }, col)
    if w > c * 2 then dl:AddImage(t.ptr, { x + c, y }, { x + w - c, y + h }, { u, 0 }, { 1 - u, 1 }, col) end
    dl:AddImage(t.ptr, { x + w - c, y }, { x + w, y + h }, { 1 - u, 0 }, { 1, 1 }, col)
end

function U.shadow(dl, x, y, w, h, k)
    for i = 1, 5 do
        local g = i * 3 * k
        dl:AddRectFilled({ x - g + 3 * k, y - g + 6 * k }, { x + w + g + 3 * k, y + h + g + 6 * k },
            U.rgba(0, 0.02, 0.06, 0.09), 10 * k + g)
    end
end

-- a five-pointed star
function U.star(dl, cx, cy, r, fill, edge)
    local pts = {}
    for i = 0, 9 do
        local a = -math.pi / 2 + i * math.pi / 5
        local rr = i % 2 == 0 and r or r * 0.45
        pts[i] = { cx + math.cos(a) * rr, cy + math.sin(a) * rr }
    end
    if edge then
        local o = math.max(1, r * 0.16)
        for i = 0, 4 do
            local a, b, c = pts[(2 * i + 9) % 10], pts[2 * i], pts[2 * i + 1]
            dl:AddTriangleFilled({ cx, cy }, { a[1] + (a[1] - cx) / r * o, a[2] + (a[2] - cy) / r * o },
                { b[1] + (b[1] - cx) / r * o, b[2] + (b[2] - cy) / r * o }, edge)
            dl:AddTriangleFilled({ cx, cy }, { b[1] + (b[1] - cx) / r * o, b[2] + (b[2] - cy) / r * o },
                { c[1] + (c[1] - cx) / r * o, c[2] + (c[2] - cy) / r * o }, edge)
        end
    end
    for i = 0, 4 do
        local a, b, c = pts[(2 * i + 9) % 10], pts[2 * i], pts[2 * i + 1]
        dl:AddTriangleFilled({ cx, cy }, a, b, fill)
        dl:AddTriangleFilled({ cx, cy }, b, c, fill)
    end
end

return U
