-- Zapping TV: channel up/down, last channel, a simple channel list, and automatic reconnect.
-- Keys are in input.conf, channels in channels.m3u.

local mp = require "mp"
local assdraw = require "mp.assdraw"

-- Override in script-opts/tv.conf, e.g. name=Oma
local opts = {
    name = "",
    channels = "~~/channels.m3u",
    state = "~~/last-channel.txt",
    logos = "~~/logos",
}
require("mp.options").read_options(opts, "tv")

local BANNER_SECONDS = 3  -- how long the channel name stays after the picture appears
local LIST_SECONDS = 30   -- an untouched list closes by itself
local LIST_ROWS = 9
local PATIENCE = 20       -- seconds without a moving picture before reconnecting
local RETRY = 3           -- seconds until a retry after the stream reported an error

-- Colours are BGR, as ASS wants them
local DARK, CREAM, AMBER, WHITE = "121B2B", "E0F4FF", "47B3FF", "FFFFFF"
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
local banner_visible, started, failed = false, false, false
local last_pos, stalled = nil, 0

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

local function draw_banner(ass, scale)
    local channel = channels[current]
    local status = failed and "Kein Empfang. Einen Moment bitte …" or nil
    local y, h = 820, 200
    box(ass, 60, y, 1800, h, DARK, "18", 28)
    text(ass, 190, y + h / 2, 5, 130, AMBER, tostring(current))
    logo(ass, channel, 320, y + 30, 140, scale)
    text(ass, 610, y + (status and 72 or h / 2), 4, 92, CREAM, channel.name)
    if status then text(ass, 614, y + 150, 4, 48, AMBER, status) end
end

local function draw_list(ass, scale)
    local rows = math.min(LIST_ROWS, #channels)
    local first = math.max(1, math.min(selected - math.floor(rows / 2), #channels - rows + 1))
    local row_h, x, w = 104, 60, 1000
    local y = (1080 - rows * row_h) / 2
    box(ass, x, y - 24, w, rows * row_h + 48, DARK, "18", 28)
    for i = first, first + rows - 1 do
        local mid, color = y + row_h / 2, CREAM
        if i == selected then
            box(ass, x + 20, y + 4, w - 40, row_h - 8, AMBER, "00", 18)
            color = DARK
        end
        text(ass, x + 140, mid, 6, 64, color, tostring(i))
        logo(ass, channels[i], x + 175, y + 12, row_h - 24, scale)
        text(ass, x + 355, mid, 4, 64, color, channels[i].name)
        y = y + row_h
    end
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
        overlay.res_x, overlay.res_y = width, 1080
    end
    overlay.data = ass.text
    overlay:update()

    -- Read by test/zap.lua
    mp.set_property_native("user-data/tv",
        {channel = current, list = list_open, selected = selected, banner = banner_visible, failed = failed})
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
    local f = io.open(path(opts.state), "w")
    if f then
        f:write(channels[current].name)
        f:close()
    end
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

-- Not repeatable on purpose: holding a button must not race through the channels.
mp.add_key_binding(nil, "next", function() step(1) end)
mp.add_key_binding(nil, "prev", function() step(-1) end)
mp.add_key_binding(nil, "back", function() set_list(false) end)
mp.add_key_binding(nil, "last", function()
    set_list(false)
    if previous then play(previous) end
end)
mp.add_key_binding(nil, "ok", function()
    if list_open then
        set_list(false)
        play(selected)
    else
        selected = current
        set_list(true)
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
    local name = f:read("*l")
    f:close()
    for i, channel in ipairs(channels) do
        if channel.name == name then start = i end
    end
end
play(start)
