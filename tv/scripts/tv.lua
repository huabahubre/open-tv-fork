-- Zapping TV: channel up/down, last channel, volume, an overview of what is on, settings, automatic reconnect.
-- Keys are in input.conf, channels in channels.m3u.

local mp = require "mp"
local assdraw = require "mp.assdraw"
local utils = require "mp.utils"

-- Override in script-opts/tv.conf, e.g. name=Oma
local opts = {
    name = "",
    channels = "~~/channels.m3u",
    state = "~~/last-channel.txt",
    settings = "~~/settings.json",
    logos = "~~/logos",
    mixer = "~~/windows-volume.lua",
    temp = os.getenv("TEMP") or ".",
    -- Programme of one day (%s). Public APIs of the broadcasters, no key needed.
    ard = "https://programm-api.ard.de/program/api/program?day=%s",
    zdf = "https://zdf-prod-futura.zdf.de/mediathekV2/live-tv/%s",
}
require("mp.options").read_options(opts, "tv")

local SCREEN_SECONDS = 60 -- an untouched overview or settings screen closes by itself
local GRID = 120 * 60     -- seconds of programme next to each other in the overview
local VOLUME_SECONDS = 2  -- how long the volume bar stays
local VOLUME_STEP = 5
local MAX_PRESSES = 3     -- louder at the maximum: this press starts to raise the Windows volume
local QUIETEST_START = 30 -- an evening that ended silent must not look like a broken TV the next day
local GUIDE_MINUTES = 30  -- how often the programme is fetched again
local PATIENCE = 20       -- seconds without a moving picture before reconnecting
local RETRY = 3           -- seconds until a retry after the stream reported an error

-- What the settings screen offers. The values are kept in settings.json.
local SETTINGS = {
    {key = "size", name = "Größe der Anzeige", min = 80, max = 130, step = 10, default = 100, unit = " %"},
    {key = "text", name = "Schriftgröße", min = 80, max = 130, step = 10, default = 100, unit = " %"},
    {key = "edge", name = "Abstand zum Rand", min = 0, max = 6, step = 1, default = 0, unit = " %"},
    {key = "banner", name = "Info beim Umschalten", min = 2, max = 20, step = 2, default = 6, unit = " Sekunden"},
    {name = "Alles zurücksetzen"},
}

-- Colours are BGR, as ASS wants them
local DARK, EARTH, BROWN, CREAM = "121B2B", "1E2C42", "34506F", "E0F4FF"
local AMBER, RED, WHITE = "47B3FF", "3C50F0", "FFFFFF"
local LOGO_W, LOGO_H = 320, 180 -- size of the files setup.ps1 writes

local function path(p) return mp.command_native({"expand-path", p}) end

local function save(file, content)
    local f = io.open(path(file), "w")
    if f then
        f:write(content)
        f:close()
    end
end

local function read_channels(file)
    local list, name, id = {}, nil, nil
    for line in io.lines(file) do
        line = line:gsub("^\239\187\191", ""):gsub("%s+$", "")
        if line:find("^#EXTINF") then
            name, id = line:match(",([^,]*)$"), line:match('tvg%-id="([^"]*)"')
        elseif line ~= "" and line:sub(1, 1) ~= "#" then
            list[#list + 1] = {name = name or line, id = id, url = line}
            name, id = nil, nil
        end
    end
    return list
end

local channels = read_channels(path(opts.channels))
assert(#channels > 0, "no channels in " .. opts.channels)

local settings = {}

local function set_setting(item, value)
    settings[item.key] = math.max(item.min, math.min(item.max, tonumber(value) or item.default))
end

do
    local f = io.open(path(opts.settings))
    local saved = f and utils.parse_json(f:read("*a"))
    if f then f:close() end
    for _, item in ipairs(SETTINGS) do
        if item.key then set_setting(item, type(saved) == "table" and saved[item.key]) end
    end
end

local current, previous
local screen = nil         -- nil = only the TV, "list" = overview, "settings"
local selected = 1         -- line in the overview: a channel, or after the last one the settings
local cursor = nil         -- selected moment in the overview, nil = now
local setting = 1          -- line in the settings
local banner_visible, volume_visible, started, failed = false, false, false, false
local last_pos, stalled = nil, 0
local presses = 0          -- how often louder was pressed at the maximum
local windows_before = nil -- Windows volume before the TV raised it
local windows_level = nil

-- Programme ----------------------------------------------------------------------------------

-- Where the programme uses another id than channels.m3u
local GUIDE_ID = {ardalpha = "alpha", zdfneo = "neo", zdfinfo = "info"}

local guide = {}     -- source -> channel id -> programmes {start, stop, title, text}
local merged = {}    -- channel id -> programmes of all sources, in order
local guide_due = 0

local function day(offset) return os.date("%Y-%m-%d", os.time() + offset) end
local function hm(time) return os.date("%H:%M", time) end

-- ponytail: the sources write German wall clock time, so the PC must run on German time.
local function to_time(year, month, d, hour, min)
    return os.time({year = year, month = month, day = d, hour = hour, min = min})
end

-- One line of text. The broadcasters separate topics with line breaks and "*".
local function clean(str)
    return (str or ""):gsub("^[%s*]+", ""):gsub("%s+$", ""):gsub("%s*\n[%s*]*", " · "):gsub("%s+", " ") .. ""
end

local function read_ard(data)
    local function time(str) return to_time(str:match("(%d+)-(%d+)-(%d+)T(%d+):(%d+)")) end
    local result = {}
    for _, channel in ipairs(data.channels) do
        local list = {}
        for _, slot in ipairs(channel.timeSlots) do
            for _, p in ipairs(slot) do
                list[#list + 1] = {start = time(p.broadcastedOn), stop = time(p.broadcastEnd),
                    title = clean(p.title), text = clean(p.synopsis or p.coreSubline)}
            end
        end
        result[channel.id] = list
    end
    return result
end

-- ZDF is missing in ARD's programme, KiKA has gaps there.
local function read_zdf(data)
    local function time(str)
        local d, month, year, hour, min = str:match("(%d+)%.(%d+)%.(%d+) (%d+):(%d+)")
        return to_time(year, month, d, hour, min)
    end
    local result = {}
    for _, channel in ipairs(data.epgCluster) do
        if channel.name == "ZDF" or channel.name == "KiKA" then
            local list = {}
            for _, p in ipairs(channel.teaser) do
                local series = clean(p.headline)
                list[#list + 1] = {start = time(p.airtime), stop = time(p.airtimeEnd),
                    title = (series ~= "" and series .. ": " or "") .. clean(p.titel), text = clean(p.beschreibung)}
            end
            result[channel.name:lower()] = list
        end
    end
    return result
end

-- All known programmes of a channel in order. Of several for the same time (two sources, regional
-- versions) one with a description wins.
local function programmes(channel)
    local id = GUIDE_ID[channel.id] or channel.id or ""
    if not merged[id] then
        local all, list = {}, {}
        for _, source in pairs(guide) do
            for _, p in ipairs(source[id] or {}) do
                all[#all + 1] = p
                p.order = #all
            end
        end
        table.sort(all, function(a, b)
            if a.start ~= b.start then return a.start < b.start end
            if (a.text == "") ~= (b.text == "") then return b.text == "" end
            return a.order < b.order
        end)
        for _, p in ipairs(all) do
            if #list == 0 or p.start >= list[#list].stop then list[#list + 1] = p end
        end
        merged[id] = list
    end
    return merged[id]
end

-- What is on at that time, what comes after it and what was before it. Each can be nil.
local function on_air(channel, time)
    local list = programmes(channel)
    for i, p in ipairs(list) do
        if p.start > time then return nil, p, list[i - 1] end
        if time < p.stop then return p, list[i + 1], list[i - 1] end
    end
    return nil, nil, list[#list]
end

-- Drawing ------------------------------------------------------------------------------------

local overlay = mp.create_osd_overlay("ass-events")
local logos_shown = 0

-- Everything below is drawn in units of 1/1080 screen height, times the size setting.
-- x, y: corner in pixels. w, h: size in units. text: factor for everything that grows with the font.
local win_w, win_h = 0, 0
local view

local function set_view(size, font)
    local unit, edge = win_h / 1080 * size / 100, settings.edge / 100
    view = {unit = unit, text = font / 100, x = win_w * edge, y = win_h * edge,
        w = win_w * (1 - 2 * edge) / unit, h = win_h * (1 - 2 * edge) / unit}
end

local function px(x) return view.x + x * view.unit end
local function py(y) return view.y + y * view.unit end
local function em(v) return v * view.text end

local function box(ass, x, y, w, h, color, alpha, radius)
    ass:new_event()
    ass:pos(0, 0)
    ass:append(("{\\an7\\bord0\\shad0\\1c&H%s&\\1a&H%s&}"):format(color, alpha or "00"))
    ass:draw_start()
    ass:round_rect_cw(px(x), py(y), px(x + w), py(y + h), (radius or 0) * view.unit)
    ass:draw_stop()
end

-- The whole screen, except for the rectangle that is given
local function backdrop(ass, x, y, w, h)
    ass:new_event()
    ass:pos(0, 0)
    ass:append("{\\an7\\bord0\\shad0\\1c&H" .. DARK .. "&}")
    ass:draw_start()
    ass:rect_cw(0, 0, win_w, win_h)
    if x then ass:rect_ccw(px(x), py(y), px(x + w), py(y + h)) end
    ass:draw_stop()
end

-- A bar that is filled up to part (0 to 1)
local function bar(ass, x, y, w, h, part, color)
    box(ass, x, y - h / 2, w, h, BROWN, "00", h / 2)
    if part > 0 then box(ass, x, y - h / 2, math.max(h, w * math.min(1, part)), h, color, "00", h / 2) end
end

-- align is an ASS numpad position: 4 = left, 5 = centre, 6 = right, all vertically centred on y.
-- Nothing is drawn right of max_x.
local function text(ass, x, y, align, size, color, str, max_x)
    ass:new_event()
    ass:pos(px(x), py(y))
    if max_x then ass:append(("{\\clip(0,0,%d,%d)}"):format(px(max_x), win_h)) end
    ass:append(("{\\an%d\\q2\\bord0\\shad0\\fnSegoe UI\\b1\\fs%.1f\\1c&H%s&}"):format(align, em(size) * view.unit, color))
    ass:append(mp.command_native({"escape-ass", str}))
end

-- White card with the logo on it, or the channel's name if there is no logo.
local function logo(ass, channel, x, y, h)
    local w, pad = h * LOGO_W / LOGO_H, h * 0.08
    local file = channel.id and path(opts.logos .. "/" .. channel.id .. ".bgra")
    local f = file and io.open(file, "rb")
    if not f then return text(ass, x, y + h / 2, 4, 34, CREAM, channel.name, x + w) end
    f:close()
    box(ass, x, y, w, h, WHITE, "00", 12)
    local function round(v) return math.floor(v + 0.5) end
    mp.command_native({
        name = "overlay-add", id = logos_shown, x = round(px(x + pad)), y = round(py(y + pad)),
        file = file, offset = 0, fmt = "bgra", w = LOGO_W, h = LOGO_H, stride = LOGO_W * 4,
        dw = round((w - 2 * pad) * view.unit), dh = round((h - 2 * pad) * view.unit),
    })
    logos_shown = logos_shown + 1
end

local widths = {}

local function width_of(str, size)
    local key = size .. " " .. str
    if not widths[key] then
        local bounds = mp.command_native({name = "osd-overlay", id = 63, format = "ass-events",
            data = ("{\\an4\\q2\\pos(0,540)\\bord0\\shad0\\fnSegoe UI\\b1\\fs%d}"):format(size)
                .. mp.command_native({"escape-ass", str}),
            res_x = 1920, res_y = 1080, hidden = true, compute_bounds = true})
        widths[key] = bounds and bounds.x1 and bounds.x1 - bounds.x0 or 0
    end
    return em(widths[key])
end

-- Width a word takes within a line
local function advance(word, size) return width_of("|" .. word .. "|", size) - width_of("||", size) end

-- Writes str into the given width, at most max_lines lines, cut off with "…".
local function paragraph(ass, x, y, w, max_lines, size, color, str)
    if max_lines < 1 then return end
    local space, dots = advance(" ", size), advance(" …", size)
    local line, used = {}, 0
    local lines = {line}
    for word in str:gmatch("%S+") do
        local length = advance(word, size)
        if #line > 0 and used + space + length > w then
            if #lines == max_lines then
                while #line > 1 and used + dots > w do used = used - space - advance(table.remove(line), size) end
                if used + dots <= w then line[#line] = line[#line]:gsub("[,.;:-]+$", "") .. " …" end
                break
            end
            line, used = {}, 0
            lines[#lines + 1] = line
        end
        used = used + (#line > 0 and space or 0) + length
        line[#line + 1] = word
    end
    for i, line in ipairs(lines) do text(ass, x, y + (i - 1) * em(size) * 1.15, 4, size, color, table.concat(line, " "), x + w) end
end

-- When it started, how far it is, when it ends
local function draw_progress(ass, x, y, w, p)
    local from, minutes = hm(p.start), math.max(1, math.ceil((p.stop - os.time()) / 60))
    local to = ("%s  ·  noch %d Min."):format(hm(p.stop), minutes)
    local left, right = width_of(from, 40) + 24, width_of(to, 40) + 24
    text(ass, x, y, 4, 40, CREAM, from)
    text(ass, x + w, y, 6, 40, CREAM, to)
    bar(ass, x + left, y + 3, w - left - right, 18, (os.time() - p.start) / (p.stop - p.start), AMBER)
end

local function draw_banner(ass)
    local channel = channels[current]
    local now = on_air(channel, os.time())
    local x, w = 530, view.w - 640
    local lines = now and now.text ~= "" and math.min(2, math.floor((view.h * 0.45 - 50 - em(195)) / em(53))) or 0
    local h = math.max(200, 50 + em(195 + 53 * lines))
    local y = view.h - 45 - h
    box(ass, 60, y, view.w - 120, h, DARK, "18", 28)
    text(ass, 150, y + h / 2, 5, 110, AMBER, tostring(current))
    logo(ass, channel, 245, y + h / 2 - 70, 140)
    if failed or not now then
        text(ass, x, y + h * (failed and 0.35 or 0.5), 4, 92, CREAM, channel.name, x + w)
        if failed then text(ass, x, y + h * 0.75, 4, 48, AMBER, "Kein Empfang. Einen Moment bitte …", x + w) end
        return
    end
    text(ass, x, y + 25 + em(24), 4, 44, AMBER, channel.name, x + w)
    paragraph(ass, x, y + 25 + em(88), w, 1, 76, CREAM, now.title)
    draw_progress(ass, x, y + 25 + em(160), w, now)
    paragraph(ass, x, y + 25 + em(220), w, lines, 46, CREAM, now.text)
end

-- The TV picture keeps running in the corner of the overview. Without arguments: on the whole screen.
local picture = ""

local function set_picture(x, y, w, h)
    local margins = {left = 0, top = 0, right = 0, bottom = 0}
    if x then
        margins = {left = px(x) / win_w, top = py(y) / win_h,
            right = 1 - px(x + w) / win_w, bottom = 1 - py(y + h) / win_h}
    end
    local key = ("%.4f %.4f %.4f %.4f"):format(margins.left, margins.top, margins.right, margins.bottom)
    if key == picture then return end
    picture = key
    for side, value in pairs(margins) do mp.set_property_number("video-margin-ratio-" .. side, value) end
end

-- The overview starts at the last full or half hour and moves on when the cursor would leave it.
local function grid_start()
    local function half_hour(time) return time - time % 1800 end
    local now = half_hour(os.time())
    if cursor and cursor >= now + GRID - 1800 then return half_hour(cursor) - 1800 end
    return now
end

-- One channel in the overview: its programmes between from and from + GRID. The words go to a layer of their own.
local function draw_programmes(ass, words, channel, x, y, w, h, from, is_selected, chosen)
    local any = false
    for _, p in ipairs(programmes(channel)) do
        if p.stop > from and p.start < from + GRID then
            any = true
            local left = x + w * math.max(0, (p.start - from) / GRID)
            local right = x + w * math.min(1, (p.stop - from) / GRID)
            local fill, color, small = EARTH, CREAM, AMBER
            if p == chosen then
                fill, color, small = AMBER, DARK, DARK
            elseif p.start <= os.time() then
                fill = BROWN
            end
            box(ass, left + 2, y + 3, right - left - 4, h - 6, fill, "00", math.min(10, (right - left) / 4))
            if right - left > 100 then
                paragraph(words, left + 16, y + h / 2 - em(16), right - left - 24, 1, 42, color, p.title)
                text(words, left + 16, y + h / 2 + em(24), 4, 30, small, hm(p.start), right - 8)
            end
        end
    end
    if not any then
        box(ass, x + 2, y + 3, w - 4, h - 6, is_selected and AMBER or EARTH, "00", 10)
        text(words, x + 16, y + h / 2, 4, 42, is_selected and DARK or CREAM, channel.name)
    end
end

local function draw_list(ass)
    local x, right, now = 50, view.w - 50, os.time()
    local lines, ticks = #channels + 1, em(56)
    -- At least three channels. What does not fit then is left out of the description.
    local low = math.max(80, em(90))
    local rows = math.min(lines, math.max(3, math.floor((view.h - 90 - em(315) - ticks) / low)))
    local info = math.min(em(315), view.h - 90 - ticks - rows * low)
    local row_h = math.min(low * 1.4, (view.h - 90 - ticks - info) / rows)

    local picture_h = math.min(info, view.w * 0.3 * 9 / 16)
    local picture_w = picture_h * 16 / 9
    backdrop(ass, x, 30, picture_w, picture_h)
    set_picture(x, 30, picture_w, picture_h)

    -- The selected programme
    local channel = channels[selected]
    local chosen = channel and on_air(channel, cursor or now)
    local ix, time = x + picture_w + 40, hm(now) .. " Uhr"
    local iw, y = right - ix, 30
    text(ass, right, y + em(24), 6, 42, CREAM, time)
    if channel then
        text(ass, ix, y + em(24), 4, 42, AMBER, selected .. "  ·  " .. channel.name, right - width_of(time, 42) - 30)
    end
    if chosen then
        paragraph(ass, ix, y + em(84), iw, 1, 64, CREAM, chosen.title)
        if chosen.start <= now then
            draw_progress(ass, ix, y + em(146), iw, chosen)
        else
            text(ass, ix, y + em(146), 4, 40, CREAM, hm(chosen.start) .. " bis " .. hm(chosen.stop) .. " Uhr")
        end
        paragraph(ass, ix, y + em(200), iw, math.min(3, math.floor((info - em(177)) / em(46))), 40, CREAM, chosen.text)
    elseif channel then
        text(ass, ix, y + em(84), 4, 64, CREAM, "Keine Programminfo")
    else
        text(ass, ix, y + em(84), 4, 64, CREAM, "Einstellungen")
        text(ass, ix, y + em(146), 4, 40, CREAM, "Größe, Schrift und mehr", right)
    end

    -- The channels
    local from = grid_start()
    local logo_h = math.min(90, row_h - 14)
    local logo_x = x + em(66) + 16
    local grid_x = logo_x + logo_h * LOGO_W / LOGO_H + 20
    y = 60 + info
    text(ass, x, y + ticks / 2, 4, 38, AMBER, os.date("%d", from) == os.date("%d", now) and "Heute" or "Morgen")
    for i = 0, 3 do
        text(ass, grid_x + (right - grid_x) * i / 4 + 16, y + ticks / 2, 4, 38, AMBER, hm(from + i * GRID / 4))
    end
    y = y + ticks
    local top, words = y, assdraw.ass_new()
    local first = math.max(1, math.min(selected - math.floor(rows / 2), lines - rows + 1))
    for i = first, first + rows - 1 do
        local is_selected = i == selected
        if channels[i] then
            if is_selected then box(ass, x - 10, y + 3, grid_x - x + 2, row_h - 6, BROWN, "00", 10) end
            text(ass, x + em(60), y + row_h / 2, 6, 48, is_selected and AMBER or CREAM, tostring(i))
            logo(ass, channels[i], logo_x, y + (row_h - logo_h) / 2, logo_h)
            draw_programmes(ass, words, channels[i], grid_x, y, right - grid_x, row_h, from, is_selected, is_selected and chosen)
        else
            box(ass, x - 10, y + 3, right - x + 10, row_h - 6, is_selected and AMBER or EARTH, "00", 10)
            text(ass, grid_x + 16, y + row_h / 2, 4, 42, is_selected and DARK or CREAM, "Einstellungen")
        end
        y = y + row_h
    end
    -- Where we are now, behind the words
    if now >= from and now < from + GRID then
        local line_x = grid_x + (right - grid_x) * (now - from) / GRID
        box(ass, line_x - 2, top - 8, 4, math.min(rows, #channels - first + 1) * row_h + 8, WHITE)
    end
    ass.text = ass.text .. "\n" .. words.text
end

-- Always drawn in the normal size, so that no setting can make it unusable. The banner below shows the effect.
local function draw_settings(ass)
    local w, row_h = 1240, 80
    local x, y = (view.w - w) / 2, 30
    box(ass, x, y, w, 100 + #SETTINGS * row_h, DARK, "08", 28)
    text(ass, x + 40, y + 46, 4, 56, AMBER, "Einstellungen")
    text(ass, x + w - 40, y + 46, 6, 34, CREAM, "◀ ▶ ändern     Menü: fertig")
    y = y + 84
    for i, item in ipairs(SETTINGS) do
        local color = i == setting and DARK or CREAM
        if i == setting then box(ass, x + 16, y + 3, w - 32, row_h - 6, AMBER, "00", 14) end
        text(ass, x + 40, y + row_h / 2, 4, 46, color, item.name)
        if item.key then
            local value = settings[item.key]
            text(ass, x + w - 250, y + row_h / 2, 5, 46, color, value .. item.unit)
            if value > item.min then text(ass, x + w - 440, y + row_h / 2, 5, 40, color, "◀") end
            if value < item.max then text(ass, x + w - 60, y + row_h / 2, 5, 40, color, "▶") end
        end
        y = y + row_h
    end
end

local function draw_volume(ass)
    local volume, over = mp.get_property_number("volume"), presses > 0 or windows_before ~= nil
    local w = math.max(700, em(700))
    local x, y = view.w - 60 - w, 60
    local title, value, hint = "Lautstärke", ("%d"):format(volume), nil
    if windows_before then
        title, value = "Über Maximum", ("Windows %d %%"):format(windows_level)
        if windows_level >= 100 then hint = "Lauter geht es nicht" end
    elseif over then
        value = "Maximum"
        hint = (windows_level or 100) >= 100 and "Lauter geht es nicht" or "Weiter drücken für noch lauter"
    end
    box(ass, x, y, w, 85 + em(hint and 110 or 50), DARK, "18", 28)
    text(ass, x + 40, y + 20 + em(25), 4, 46, CREAM, title)
    text(ass, x + w - 40, y + 20 + em(25), 6, 46, windows_before and RED or CREAM, value)
    local bar_y, bar_w = y + 45 + em(50), w - 80
    if over then
        bar(ass, x + 40, bar_y, bar_w * 0.65, 22, 1, AMBER)
        bar(ass, x + 40 + bar_w * 0.67, bar_y, bar_w * 0.33, 22, windows_before and windows_level / 100 or 0, RED)
    else
        bar(ass, x + 40, bar_y, bar_w, 22, volume / 100, AMBER)
    end
    if hint then text(ass, x + 40, bar_y + 15 + em(30), 4, 38, CREAM, hint) end
end

local function draw()
    win_w, win_h = mp.get_osd_size()
    win_w, win_h = win_w or 0, win_h or 0
    for id = 0, logos_shown - 1 do mp.command_native({name = "overlay-remove", id = id}) end
    logos_shown = 0

    local ass = assdraw.ass_new()
    if win_h > 0 then
        set_view(settings.size, settings.text)
        if screen == "list" then
            draw_list(ass)
        else
            set_picture()
            if not started then
                backdrop(ass)
                text(ass, view.w / 2, view.h * 0.4, 5, 170, CREAM, opts.name ~= "" and "Hallo " .. opts.name .. "!" or "Hallo!")
            end
            if banner_visible or screen == "settings" then draw_banner(ass) end
        end
        if volume_visible then draw_volume(ass) end
        if screen == "settings" then
            set_view(100, 100)
            draw_settings(ass)
        end
        overlay.res_x, overlay.res_y = win_w, win_h
    end
    overlay.data = ass.text
    overlay:update()

    -- Read by test/zap.lua
    local now, next = on_air(channels[current], os.time())
    local chosen = channels[selected] and on_air(channels[selected], cursor or os.time())
    mp.set_property_native("user-data/tv", {
        channel = current, screen = screen or "tv", selected = selected, banner = banner_visible, failed = failed,
        volume = mp.get_property_number("volume"), windows = windows_level or -1, over = windows_before ~= nil,
        size = settings.size, now = now and now.title or "", next = next and next.title or "",
        chosen = chosen and chosen.title or "",
    })
end

-- Loading: the old picture fades to dark, dots appear if it takes longer, the new picture fades in.
local curtain = mp.create_osd_overlay("ass-events")
curtain.z = -1 -- behind the banner
local loading, loading_since, darkness = false, 0, 0

local curtain_timer
curtain_timer = mp.add_periodic_timer(1 / 30, function()
    darkness = math.max(0, math.min(1, darkness + (loading and 0.25 or -0.12)))
    local data, waited = "", mp.get_time() - loading_since
    if darkness > 0 then
        data = ("{\\an7\\pos(0,0)\\bord0\\shad0\\1c&H%s&\\1a&H%02X&\\p1}m 0 0 l %d 0 %d %d 0 %d"):format(
            DARK, 255 - 245 * darkness, win_w, win_w, win_h, win_h)
    end
    if loading and not failed and waited > 0.6 then
        for i = -1, 1 do
            local glow = 0.5 + 0.5 * math.sin(waited * 5 - i)
            data = data .. ("\n{\\an5\\pos(%d,%d)\\bord0\\shad0\\fs%d\\1c&H%s&\\1a&H%02X&}●"):format(
                win_w / 2 + i * win_h / 14, win_h * 0.4, win_h / 14, AMBER, 220 - 220 * glow)
        end
    end
    curtain.res_x, curtain.res_y, curtain.data = win_w, win_h, data
    curtain:update()
    if darkness == (loading and 1 or 0) and (failed or not loading) then curtain_timer:kill() end
end, true)

local function set_loading(on)
    if on and not loading then loading_since = mp.get_time() end
    loading = on
    curtain_timer:resume()
end

-- Fast zapping -------------------------------------------------------------------------------

-- A stream address is a list of 6 to 12 qualities, and mpv would open all of them before showing a picture.
-- So a playlist with only the best quality and its main sound is prepared for every channel: 0.5 instead of
-- 2.5 seconds. Whenever one fails, the original address is used and a new playlist prepared.

-- nil if the address is not one we want to open
local function absolute(base, uri)
    if uri:find("^%a[%w+.-]*:") then return uri:find("^https?://") and uri or nil end
    if uri:sub(1, 1) == "/" then return base:match("^%a+://[^/]+") .. uri end
    return base:gsub("[?#].*", ""):match("^.*/") .. uri
end

local function best_quality(master, base)
    local best, info, address, pending = -1, nil, nil, nil
    for line in master:gmatch("[^\r\n]+") do
        if line:find("^#EXT%-X%-STREAM%-INF:") then
            pending = line
        elseif pending and line:sub(1, 1) ~= "#" then
            local bandwidth = tonumber(pending:match("[:,]BANDWIDTH=(%d+)")) or 0
            if bandwidth > best then best, info, address = bandwidth, pending, absolute(base, line) end
            pending = nil
        end
    end
    if not address then return end

    local sound
    local group = info:match('[:,]AUDIO="([^"]*)"')
    for line in master:gmatch("[^\r\n]+") do
        if group and line:find("^#EXT%-X%-MEDIA:") and line:find("TYPE=AUDIO", 1, true)
            and line:find('GROUP-ID="' .. group .. '"', 1, true) and line:find('[:,]URI="')
            and (not sound or line:find("DEFAULT=YES", 1, true) and not sound:find("DEFAULT=YES", 1, true)) then
            sound = line
        end
    end
    if sound then
        local uri = absolute(base, sound:match('[:,]URI="([^"]*)"'))
        if not uri then return end
        sound = sound:gsub('([:,]URI=")[^"]*', function(start) return start .. uri end) .. "\n"
    end
    return "#EXTM3U\n" .. (sound or "") .. info:gsub(',SUBTITLES="[^"]*"', "") .. "\n" .. address .. "\n"
end

-- curl is part of Windows. done gets the content and the final address, or nil.
local function download(url, done)
    mp.command_native_async({
        name = "subprocess", playback_only = false, capture_stdout = true, capture_stderr = true,
        args = {"curl", "-sfL", "-m", "30", "-w", "\\n%{url_effective}", url},
    }, function(_, result)
        if result and result.status == 0 then
            done(result.stdout:match("^(.*)\n([^\n]*)$"))
        else
            done(nil)
        end
    end)
end

local function prepare(index, done)
    local channel = channels[index]
    if not channel.url:find("%.m3u8") then return done() end
    download(channel.url, function(master, base)
        local playlist = master and best_quality(master, base)
        local file = ("%s/zapping-tv-%d.m3u8"):format(opts.temp, index)
        local f = playlist and io.open(file, "w")
        if f then
            f:write(playlist)
            f:close()
            channel.fast = file
        end
        done()
    end)
end

-- One after the other, the neighbours of the current channel first.
local function prepare_all()
    local queue = {}
    for i = 1, #channels do queue[i] = i end
    local function distance(i)
        local d = math.abs(i - current)
        return math.min(d, #channels - d)
    end
    table.sort(queue, function(a, b)
        if distance(a) ~= distance(b) then return distance(a) < distance(b) end
        return a < b
    end)
    local function next_one()
        local index = table.remove(queue, 1)
        if index then prepare(index, next_one) end
    end
    next_one()
end

-- Behaviour ----------------------------------------------------------------------------------

local banner_timer = mp.add_timeout(settings.banner, function()
    banner_visible = false
    draw()
end, true)

local screen_timer = mp.add_timeout(SCREEN_SECONDS, function()
    screen = nil
    draw()
end, true)

local volume_timer = mp.add_timeout(VOLUME_SECONDS, function()
    volume_visible, presses = false, 0
    draw()
end, true)

-- Without an answer the TV simply shows no programme and asks again a minute later.
local function fetch(slot, url, date, read)
    download((url:gsub("%%s", date)), function(body)
        local ok, result = pcall(function() return read(utils.parse_json(body)) end)
        if ok then
            guide[slot], merged = result, {}
            draw()
        else
            mp.msg.warn("no programme from " .. url)
            guide_due = os.time() + 60
        end
    end)
end

-- A TV day runs from about 5:30 to 5:30, so early in the morning two days matter.
local function refresh_guide()
    if os.time() < guide_due then return end
    guide_due = os.time() + GUIDE_MINUTES * 60
    local old, new = day(-6 * 3600), day(3 * 3600)
    fetch("ard", opts.ard, old, read_ard)
    fetch("zdf", opts.zdf, old, read_zdf)
    if new ~= old then
        fetch("ard new", opts.ard, new, read_ard)
        fetch("zdf new", opts.zdf, new, read_zdf)
    end
end

local function save_state()
    save(opts.state, channels[current].name .. "\n" .. mp.get_property("volume") .. "\n")
end

local function load_stream()
    last_pos, stalled = nil, 0
    banner_visible = true
    banner_timer:kill()
    set_loading(true)
    draw()
    mp.commandv("loadfile", channels[current].fast or channels[current].url)
end

local function play(index)
    if index == current then return end
    previous, current, failed = current, index, false
    save_state()
    load_stream()
end

local function show(name)
    screen = name
    screen_timer:kill()
    if name then screen_timer:resume() end
    draw()
end

local function wrap(i, count) return (i - 1) % count + 1 end

-- Up and down on a screen
local function move(delta)
    if screen == "list" then
        selected = wrap(selected + delta, #channels + 1)
    else
        setting = wrap(setting + delta, #SETTINGS)
    end
    show(screen)
end

-- Later or earlier programme of the selected channel, never earlier than now
local function move_in_time(delta)
    if channels[selected] then
        local _, after, before = on_air(channels[selected], cursor or os.time())
        if delta > 0 then
            cursor = after and after.start or cursor
        else
            cursor = before and before.start > os.time() and before.start or nil
        end
    end
    show(screen)
end

local function change_setting(delta)
    local item = SETTINGS[setting]
    if not item.key then return end
    set_setting(item, settings[item.key] + delta * item.step)
    save(opts.settings, utils.format_json(settings))
    show(screen)
end

local function reset_settings()
    for _, item in ipairs(SETTINGS) do
        if item.key then set_setting(item) end
    end
    save(opts.settings, utils.format_json(settings))
    show(screen)
end

local has_mixer, mixer = pcall(dofile, path(opts.mixer))
if not has_mixer then mp.msg.warn("no Windows volume: " .. tostring(mixer)) end

-- held: the button is kept pressed. Beyond the maximum only single presses count, so that it cannot get very
-- loud by accident. Quieter first takes back what was added to the Windows volume.
local function change_volume(delta, held)
    local volume = mp.get_property_number("volume")
    local level = has_mixer and mixer.get() or nil
    if windows_before and (not level or level <= windows_before) then windows_before = nil end

    if delta > 0 and volume >= 100 then
        if not held then presses = presses + 1 end
        if level and level < 100 and not held and (windows_before or presses >= MAX_PRESSES) then
            windows_before = windows_before or level
            level = mixer.set(math.min(100, level + delta)) or level
        end
    elseif windows_before then
        presses = 0
        level = mixer.set(math.max(windows_before, level + delta)) or level
        if level <= windows_before then windows_before = nil end
    else
        presses = 0
        mp.set_property_number("volume", math.max(0, math.min(100, volume + delta)))
        save_state()
    end
    windows_level = level
    volume_visible = true
    volume_timer:kill()
    volume_timer:resume()
    draw()
end

-- Holding one of these two repeats it.
local function up_down_key(name, delta)
    mp.add_key_binding(nil, name, function(key)
        if key.event == "up" then return end
        if screen then
            move(-delta)
        else
            change_volume(delta * VOLUME_STEP, key.event == "repeat")
        end
    end, {complex = true})
end
up_down_key("louder", 1)
up_down_key("quieter", -1)

-- Not repeatable on purpose: holding a button must not race through the channels.
local function left_right_key(name, delta)
    mp.add_key_binding(nil, name, function()
        if screen == "list" then
            move_in_time(delta)
        elseif screen == "settings" then
            change_setting(delta)
        else
            play(wrap(current + delta, #channels))
        end
    end)
end
left_right_key("next", 1)
left_right_key("prev", -1)

local function open_list()
    selected, cursor = current, nil
    show("list")
end

mp.add_key_binding(nil, "menu", function()
    if screen then show(nil) else open_list() end
end)
mp.add_key_binding(nil, "last", function()
    show(nil)
    if previous then play(previous) end
end)
mp.add_key_binding(nil, "ok", function()
    if not screen then
        open_list()
    elseif screen == "settings" then
        if SETTINGS[setting].key then show(nil) else reset_settings() end
    elseif channels[selected] then
        show(nil)
        play(selected)
    else
        setting = 1
        show("settings")
    end
end)

-- The picture is there: let the banner run out.
mp.register_event("playback-restart", function()
    started, failed = true, false
    set_loading(false)
    banner_timer:kill()
    banner_timer.timeout = settings.banner
    banner_timer:resume()
    draw()
    if not channels[current].fast then prepare(current, function() end) end
end)

-- Live TV never ends, so any end that we did not cause is a fault. The watchdog below reconnects.
mp.register_event("end-file", function(event)
    if event.reason == "error" or event.reason == "eof" then
        if channels[current].fast then -- outdated, so try the original address right away
            channels[current].fast = nil
            return load_stream()
        end
        stalled = math.max(stalled, PATIENCE - RETRY)
        failed, banner_visible = true, true
        banner_timer:kill()
        draw()
    end
end)

-- Also covers frozen streams: network outage, PC woke up from sleep.
mp.add_periodic_timer(1, function()
    local pos = mp.get_property_number("time-pos")
    if pos and pos ~= last_pos then
        last_pos, stalled = pos, 0
        return
    end
    stalled = stalled + 1
    if stalled >= PATIENCE then
        failed = true
        channels[current].fast = nil
        load_stream()
    end
end)

mp.observe_property("osd-dimensions", "native", draw)

-- Start --------------------------------------------------------------------------------------

-- Pressing the TV button again starts a fresh TV, which replaces a running (or stuck) one.
mp.command_native({
    name = "subprocess", playback_only = false, capture_stdout = true, capture_stderr = true,
    args = {"taskkill", "/F", "/FI", "IMAGENAME eq mpv.exe", "/FI", "WINDOWTITLE eq " .. mp.get_property("title"),
        "/FI", "PID ne " .. mp.get_property("pid")},
})

local start = 1
local f = io.open(path(opts.state))
if f then
    local name, volume = f:read("*l", "*l")
    f:close()
    mp.set_property_number("volume", math.max(QUIETEST_START, tonumber(volume) or 100))
    for i, channel in ipairs(channels) do
        if channel.name == name then start = i end
    end
end
play(start)
prepare_all()
refresh_guide()
mp.add_periodic_timer(10, function()
    refresh_guide()
    if screen == "list" then draw() end -- the clock moves on
end)
