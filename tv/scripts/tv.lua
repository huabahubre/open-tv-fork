-- Zapping TV: channel up/down, last channel, volume, an overview of what is on, and automatic reconnect.
-- Keys are in input.conf, channels in channels.m3u.

local mp = require "mp"
local assdraw = require "mp.assdraw"
local utils = require "mp.utils"

-- Override in script-opts/tv.conf, e.g. name=Oma
local opts = {
    name = "",
    channels = "~~/channels.m3u",
    state = "~~/last-channel.txt",
    logos = "~~/logos",
    -- Programme of one day (%s). Public APIs of the broadcasters, no key needed.
    ard = "https://programm-api.ard.de/program/api/program?day=%s",
    zdf = "https://zdf-prod-futura.zdf.de/mediathekV2/live-tv/%s",
}
require("mp.options").read_options(opts, "tv")

local BANNER_SECONDS = 6  -- how long the banner stays after the picture appears
local LIST_SECONDS = 60   -- an untouched overview closes by itself
local LIST_ROWS = 6
local VOLUME_SECONDS = 2  -- how long the volume bar stays
local VOLUME_STEP = 5
local QUIETEST_START = 30 -- an evening that ended silent must not look like a broken TV the next day
local GUIDE_MINUTES = 30  -- how often the programme is fetched again
local PATIENCE = 20       -- seconds without a moving picture before reconnecting
local RETRY = 3           -- seconds until a retry after the stream reported an error

-- Colours are BGR, as ASS wants them
local DARK, BROWN, CREAM, AMBER, WHITE = "121B2B", "2E4260", "E0F4FF", "47B3FF", "FFFFFF"
local LOGO_W, LOGO_H = 320, 180 -- size of the files setup.ps1 writes

local function path(p) return mp.command_native({"expand-path", p}) end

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

local current, previous
local list_open, selected = false, 1
local banner_visible, volume_visible, started, failed = false, false, false, false
local last_pos, stalled = nil, 0

-- Programme ----------------------------------------------------------------------------------

-- Where the programme uses another id than channels.m3u
local GUIDE_ID = {ardalpha = "alpha", zdfneo = "neo", zdfinfo = "info"}

local guide = {}     -- source -> channel id -> programmes {start, stop, title, text}
local guide_due = 0

-- ponytail: times are compared as German wall clock text ("2026-12-24T20:15"), so the PC must run on German time.
local function clock(offset) return os.date("%Y-%m-%dT%H:%M", os.time() + (offset or 0)) end

-- One line of text. The broadcasters separate topics with line breaks and "*".
local function clean(str)
    return (str or ""):gsub("^[%s*]+", ""):gsub("%s+$", ""):gsub("%s*\n[%s*]*", " · "):gsub("%s+", " ") .. ""
end

local function read_ard(data)
    local result = {}
    for _, channel in ipairs(data.channels) do
        local list = {}
        for _, slot in ipairs(channel.timeSlots) do
            for _, p in ipairs(slot) do
                list[#list + 1] = {start = p.broadcastedOn:sub(1, 16), stop = p.broadcastEnd:sub(1, 16),
                    title = clean(p.title), text = clean(p.synopsis or p.coreSubline)}
            end
        end
        result[channel.id] = list
    end
    return result
end

-- ZDF is missing in ARD's programme, KiKA has gaps there.
local function read_zdf(data)
    local function time(str) return (str:gsub("(%d+)%.(%d+)%.(%d+) (%d+:%d+)", "%3-%2-%1T%4")) end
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

-- What is on now and what comes next. Either can be nil.
local function on_air(channel)
    local id, time, now, next = GUIDE_ID[channel.id] or channel.id, clock(), nil, nil
    for _, source in pairs(guide) do
        for _, p in ipairs(source[id] or {}) do
            if p.start <= time and time < p.stop then
                if not now or now.text == "" then now = p end
            elseif p.start > time and (not next or p.start < next.start) then
                next = p
            end
        end
    end
    return now, next
end

-- Drawing ------------------------------------------------------------------------------------

local overlay = mp.create_osd_overlay("ass-events")
local logos_shown = 0

local function box(ass, x, y, w, h, color, alpha, radius)
    ass:new_event()
    ass:pos(0, 0)
    ass:append(("{\\an7\\bord0\\shad0\\1c&H%s&\\1a&H%s&}"):format(color, alpha or "00"))
    ass:draw_start()
    ass:round_rect_cw(x, y, x + w, y + h, radius or 0)
    ass:draw_stop()
end

-- align is an ASS numpad position: 4 = left, 5 = centre, 6 = right, all vertically centred on y
local function text(ass, x, y, align, size, color, str)
    ass:new_event()
    ass:pos(x, y)
    ass:append(("{\\an%d\\bord0\\shad0\\fnSegoe UI\\b1\\fs%d\\1c&H%s&}"):format(align, size, color))
    ass:append(mp.command_native({"escape-ass", str}))
end

-- White card with the logo on it. Draws nothing if the logo is missing.
local function logo(ass, channel, x, y, h, scale)
    local file = channel.id and path(opts.logos .. "/" .. channel.id .. ".bgra")
    local f = file and io.open(file, "rb")
    if not f then return end
    f:close()
    local w, pad = h * LOGO_W / LOGO_H, h * 0.08
    box(ass, x, y, w, h, WHITE, "00", 12)
    local function px(v) return math.floor(v * scale + 0.5) end
    mp.command_native({
        name = "overlay-add", id = logos_shown, x = px(x + pad), y = px(y + pad),
        file = file, offset = 0, fmt = "bgra", w = LOGO_W, h = LOGO_H, stride = LOGO_W * 4,
        dw = px(w - 2 * pad), dh = px(h - 2 * pad),
    })
    logos_shown = logos_shown + 1
end

local widths = {}

local function width_of(str, size)
    local key = size .. str
    if not widths[key] then
        local ass = assdraw.ass_new()
        text(ass, 0, 540, 4, size, WHITE, str)
        local bounds = mp.command_native({name = "osd-overlay", id = 63, format = "ass-events", data = ass.text,
            res_x = 1920, res_y = 1080, hidden = true, compute_bounds = true})
        widths[key] = bounds and bounds.x1 and bounds.x1 - bounds.x0 or 0
    end
    return widths[key]
end

-- Writes str into the given width, at most max_lines lines, cut off with "…".
local function paragraph(ass, x, y, w, max_lines, size, color, str)
    local lines = {""}
    for word in str:gmatch("%S+") do
        local line = lines[#lines]
        local longer = line == "" and word or line .. " " .. word
        if line == "" or width_of(longer, size) <= w then
            lines[#lines] = longer
        elseif #lines < max_lines then
            lines[#lines + 1] = word
        else
            lines[#lines] = line:gsub("[%s,.;:-]+$", "") .. " …"
            break
        end
    end
    for i, line in ipairs(lines) do text(ass, x, y + (i - 1) * size * 1.15, 4, size, color, line) end
end

local function from_to(p) return p.start:sub(12) .. " bis " .. p.stop:sub(12) .. " Uhr" end

local function draw_banner(ass, scale)
    local channel = channels[current]
    local now = on_air(channel)
    local status = failed and "Kein Empfang. Einen Moment bitte …" or nil
    local x, y, w, h = 570, 730, 1250, 310
    box(ass, 60, y, 1800, h, DARK, "18", 28)
    text(ass, 170, y + h / 2, 5, 120, AMBER, tostring(current))
    logo(ass, channel, 280, y + 85, 140, scale)
    if status or not now then
        text(ass, x, y + (status and 110 or h / 2), 4, 92, CREAM, channel.name)
        if status then text(ass, x, y + 210, 4, 48, AMBER, status) end
        return
    end
    text(ass, x, y + 50, 4, 44, AMBER, channel.name .. "  ·  " .. from_to(now))
    paragraph(ass, x, y + 120, w, 1, 76, CREAM, now.title)
    paragraph(ass, x, y + 195, w, 2, 46, CREAM, now.text)
end

-- All channels with what is on now and next. Below: more about the selected programme.
local function draw_list(ass, scale)
    local rows = math.min(LIST_ROWS, #channels)
    local first = math.max(1, math.min(selected - math.floor(rows / 2), #channels - rows + 1))
    local row_h, now_x, next_x = 108, 380, 1190
    box(ass, 40, 25, 1840, 1030, DARK, "0C", 28)
    text(ass, now_x, 62, 4, 42, AMBER, "Jetzt")
    text(ass, next_x, 62, 4, 42, AMBER, "Danach")
    text(ass, 1840, 62, 6, 42, AMBER, os.date("%H:%M") .. " Uhr")

    local y = 95
    for i = first, first + rows - 1 do
        local channel, color, small = channels[i], CREAM, AMBER
        local now, next = on_air(channel)
        if i == selected then
            box(ass, 55, y + 3, 1810, row_h - 6, AMBER, "00", 18)
            color, small = DARK, DARK
        end
        text(ass, 155, y + row_h / 2, 6, 60, color, tostring(i))
        logo(ass, channel, 180, y + 11, row_h - 22, scale)
        if now then
            paragraph(ass, now_x, y + 36, next_x - now_x - 40, 1, 52, color, now.title)
            text(ass, now_x, y + 79, 4, 36, small, channel.name .. "  ·  bis " .. now.stop:sub(12))
        else
            text(ass, now_x, y + row_h / 2, 4, 52, color, channel.name)
        end
        if next then
            paragraph(ass, next_x, y + 36, 640, 1, 44, color, next.title)
            text(ass, next_x, y + 79, 4, 36, small, "ab " .. next.start:sub(12))
        end
        y = y + row_h
    end

    local now = on_air(channels[selected])
    box(ass, 80, y + 10, 1760, 3, BROWN)
    if now then
        paragraph(ass, 90, y + 52, 1740, 1, 56, AMBER, now.title)
        paragraph(ass, 90, y + 112, 1740, 4, 46, CREAM, now.text ~= "" and now.text or from_to(now))
    else
        text(ass, 90, y + 52, 4, 46, CREAM, "Keine Programminfo.")
    end
end

local function draw_volume(ass)
    local volume = mp.get_property_number("volume")
    box(ass, 1160, 60, 700, 130, DARK, "18", 28)
    text(ass, 1200, 98, 4, 46, CREAM, "Lautstärke")
    box(ass, 1200, 140, 620, 22, BROWN, "00", 11)
    if volume > 0 then box(ass, 1200, 140, math.max(22, 620 * volume / 100), 22, AMBER, "00", 11) end
end

local function draw()
    local win_w, win_h = mp.get_osd_size()
    for id = 0, logos_shown - 1 do mp.command_native({name = "overlay-remove", id = id}) end
    logos_shown = 0

    local ass = assdraw.ass_new()
    local scale = (win_h or 0) / 1080
    if scale > 0 then
        local width = win_w / scale
        if not started then
            box(ass, 0, 0, width, 1080, DARK)
            text(ass, width / 2, 430, 5, 170, CREAM, opts.name ~= "" and "Hallo " .. opts.name .. "!" or "Hallo!")
        end
        if list_open then
            draw_list(ass, scale)
        elseif banner_visible then
            draw_banner(ass, scale)
        end
        if volume_visible then draw_volume(ass) end
        overlay.res_x, overlay.res_y = width, 1080
    end
    overlay.data = ass.text
    overlay:update()

    -- Read by test/zap.lua
    local now, next = on_air(channels[current])
    mp.set_property_native("user-data/tv", {
        channel = current, list = list_open, selected = selected, banner = banner_visible, failed = failed,
        volume = mp.get_property_number("volume"), now = now and now.title or "", next = next and next.title or "",
    })
end

-- Behaviour ----------------------------------------------------------------------------------

local banner_timer = mp.add_timeout(BANNER_SECONDS, function()
    banner_visible = false
    draw()
end, true)

local list_timer = mp.add_timeout(LIST_SECONDS, function()
    list_open = false
    draw()
end, true)

local volume_timer = mp.add_timeout(VOLUME_SECONDS, function()
    volume_visible = false
    draw()
end, true)

-- curl is part of Windows. Without an answer the TV simply shows no programme and asks again a minute later.
local function fetch(slot, url, day, read)
    mp.command_native_async({
        name = "subprocess", playback_only = false, capture_stdout = true, capture_stderr = true,
        args = {"curl", "-sfL", "-m", "30", (url:gsub("%%s", day))},
    }, function(_, result)
        local data = result and result.status == 0 and utils.parse_json(result.stdout)
        local ok, programmes = pcall(read, data)
        if ok then
            guide[slot] = programmes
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
    local old, new = clock(-6 * 3600):sub(1, 10), clock(2 * 3600):sub(1, 10)
    fetch("ard", opts.ard, old, read_ard)
    fetch("zdf", opts.zdf, old, read_zdf)
    if new ~= old then
        fetch("ard new", opts.ard, new, read_ard)
        fetch("zdf new", opts.zdf, new, read_zdf)
    end
end

local function save_state()
    local f = io.open(path(opts.state), "w")
    if f then
        f:write(channels[current].name, "\n", mp.get_property("volume"), "\n")
        f:close()
    end
end

local function load_stream()
    last_pos, stalled = nil, 0
    banner_visible = true
    banner_timer:kill()
    draw()
    mp.commandv("loadfile", channels[current].url)
end

local function play(index)
    if index == current then return end
    previous, current, failed = current, index, false
    save_state()
    load_stream()
end

local function set_list(open)
    list_open = open
    list_timer:kill()
    if open then list_timer:resume() end
    draw()
end

local function step(delta)
    local function wrap(i) return (i - 1 + delta) % #channels + 1 end
    if list_open then
        selected = wrap(selected)
        set_list(true)
    else
        play(wrap(current))
    end
end

local function change_volume(delta)
    mp.set_property_number("volume", math.max(0, math.min(100, mp.get_property_number("volume") + delta)))
    save_state()
    volume_visible = true
    volume_timer:kill()
    volume_timer:resume()
    draw()
end

local function open_list()
    selected = current
    set_list(true)
end

mp.add_key_binding(nil, "louder", function()
    if list_open then step(-1) else change_volume(VOLUME_STEP) end
end, {repeatable = true})
mp.add_key_binding(nil, "quieter", function()
    if list_open then step(1) else change_volume(-VOLUME_STEP) end
end, {repeatable = true})

-- Not repeatable on purpose: holding a button must not race through the channels.
mp.add_key_binding(nil, "next", function() step(1) end)
mp.add_key_binding(nil, "prev", function() step(-1) end)
mp.add_key_binding(nil, "menu", function()
    if list_open then set_list(false) else open_list() end
end)
mp.add_key_binding(nil, "last", function()
    set_list(false)
    if previous then play(previous) end
end)
mp.add_key_binding(nil, "ok", function()
    if list_open then
        set_list(false)
        play(selected)
    else
        open_list()
    end
end)

-- The picture is there: let the banner run out.
mp.register_event("playback-restart", function()
    started, failed = true, false
    banner_timer:kill()
    banner_timer:resume()
    draw()
end)

-- Live TV never ends, so any end that we did not cause is a fault. The watchdog below reconnects.
mp.register_event("end-file", function(event)
    if event.reason == "error" or event.reason == "eof" then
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
refresh_guide()
mp.add_periodic_timer(10, refresh_guide)
