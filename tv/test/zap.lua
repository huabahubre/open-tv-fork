-- Presses the remote's keys inside mpv and checks what the TV does. Started by run.ps1.
local mp = require "mp"
local failures = 0

local function expect(what, want)
    local tv = mp.get_property_native("user-data/tv")
    for key, value in pairs(want) do
        local ok = tv[key] == value
        if not ok then failures = failures + 1 end
        print(("%s  %s: %s = %s%s"):format(ok and "ok  " or "FAIL", what, key, tostring(tv[key]),
            ok and "" or ", expected " .. tostring(value)))
    end
end

local steps = coroutine.wrap(function(resume)
    local function wait(seconds) mp.add_timeout(seconds, resume); coroutine.yield() end
    local function press(...)
        for _, key in ipairs({...}) do mp.commandv("keypress", key); wait(0.1) end
    end
    local function check(what, ok)
        if not ok then failures = failures + 1 end
        print((ok and "ok    " or "FAIL  ") .. what)
    end
    local function read(name)
        local f = io.open(mp.get_opt("dir") .. "/" .. name)
        local content = f and f:read("*a") or ""
        if f then f:close() end
        return content
    end

    local function fixes() return select(2, read("audiofix.txt"):gsub("x", "")) end

    while not mp.get_property_native("user-data/tv") do wait(0.2) end
    wait(1);                     expect("resumes the saved channel", {channel = 2, screen = "tv"})
    check("the audio fix runs at the start", fixes() == 1)
    press("RIGHT");              expect("right = next", {channel = 3, banner = true})
    press("LEFT");               expect("left = previous", {channel = 2})
    press("PGUP");               expect("page up = next", {channel = 3})
    press("PGDWN");              expect("page down = previous", {channel = 2})
    expect("ZDF programme", {now = "Reihe: ZDF jetzt", next = "ZDF danach"})
    press("F9");                 expect("Play/Pause does not change the channel", {channel = 2, screen = "tv"})
    press("ENTER", "F9");        expect("Play/Pause closes the overview", {channel = 2, screen = "tv"})
    press("LEFT", "LEFT");       expect("wraps from first to last", {channel = 7})
    press("RIGHT");              expect("wraps from last to first", {channel = 1})
    expect("ARD programme", {now = "ARD jetzt", next = "ARD danach"})

    press("BS");                 expect("Menu opens the settings", {screen = "settings"})
    press("BS");                 expect("Menu again closes them", {channel = 1, screen = "tv"})
    mp.commandv("keydown", "BS"); wait(0.8); expect("nothing shows while Menu is held", {screen = "tv"}); mp.commandv("keyup", "BS"); wait(1.5)
    expect("a slightly longer press on Menu does not close the TV", {screen = "settings", closing = false})
    press("BS")
    press("ENTER");              expect("center opens it too", {screen = "list", selected = 1, chosen = "ARD jetzt"})
    check("the picture moves into the corner", mp.get_property_number("video-margin-ratio-right") > 0.5)
    press("RIGHT");              expect("right = later programme", {channel = 1, selected = 1, chosen = "ARD danach"})
    press("RIGHT", "RIGHT", "RIGHT"); expect("stops at the last programme", {chosen = "ARD spaeter"})
    press("LEFT");               expect("left = earlier programme", {chosen = "ARD danach"})
    press("LEFT", "LEFT");       expect("never earlier than now", {chosen = "ARD jetzt"})
    press("RIGHT", "DOWN");      expect("down = next channel, same time", {selected = 2, chosen = "ZDF danach"})
    press("DOWN", "DOWN");       expect("moving does not zap", {channel = 1, selected = 4, volume = 100, chosen = ""})
    press("UP", "UP");           expect("up = previous channel", {channel = 1, selected = 2, volume = 100})
    press("BS");                 expect("Menu goes from the overview to the settings", {screen = "settings"})
    press("BS");                 expect("closing without choosing keeps the channel", {channel = 1, screen = "tv"})
    check("the picture fills the screen again", mp.get_property_number("video-margin-ratio-right") == 0)
    press("ENTER", "DOWN", "ENTER"); expect("center selects", {channel = 2, screen = "tv"})
    press("ENTER", "ENTER");     expect("selecting the current channel keeps it", {channel = 2, screen = "tv"})
    press("q", "SPACE", "f", "m"); expect("other keys do nothing", {channel = 2, screen = "tv"})

    press("DOWN", "DOWN");       expect("down = quieter", {channel = 2, volume = 90})
    press("UP", "UP");           expect("up = louder", {channel = 2, volume = 100})
    press("UP", "UP");           expect("two more presses only warn", {volume = 100, windows = 40, over = false})
    press("UP");                 expect("the third raises the Windows volume", {volume = 100, windows = 45, over = true})
    wait(2.5);                   check("the audio fix runs once after several presses", fixes() == 2)
    press("UP");                 expect("later it goes on directly", {volume = 100, windows = 50, over = true})
    press("DOWN");               expect("quieter takes that back first", {volume = 100, windows = 45, over = true})
    press("DOWN");               expect("until it is as before", {volume = 100, windows = 40, over = false})
    press("DOWN");               expect("then the own volume", {volume = 95, windows = 40, over = false})
    press("UP"); mp.commandv("keydown", "UP"); wait(1.5); mp.commandv("keyup", "UP")
    expect("holding the button does not go over the maximum", {volume = 100, windows = 40, over = false})
    wait(2.5);                   check("and once after holding the button", fixes() == 3)

    press("ENTER", "UP", "UP"); expect("the settings are the last line", {screen = "list", selected = 8})
    press("ENTER");              expect("center opens them", {screen = "settings", size = 100, palette = "Nacht"})
    press("RIGHT");              expect("right = next colours", {palette = "Koralle"})
    check("colours are saved", read("settings.json"):find('"palette":2', 1, true))
    press("DOWN")
    press("RIGHT");              expect("right = more", {channel = 2, size = 110})
    press("RIGHT", "RIGHT", "RIGHT"); expect("stops at the largest size", {size = 130})
    press("LEFT");               expect("left = less", {size = 120})
    check("settings are saved", read("settings.json"):find('"size":120', 1, true))
    press("UP", "UP", "ENTER");  expect("reset", {screen = "settings", size = 100, palette = "Nacht"})
    press("BS");                 expect("Menu closes the settings", {channel = 2, screen = "tv"})

    check("the best quality and the main sound are prepared", read("zapping-tv-7.m3u8") == table.concat({
        "#EXTM3U",
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="b",DEFAULT=YES,URI="' .. mp.get_opt("url"):gsub("///", "//") .. '/main.m3u8"',
        '#EXT-X-STREAM-INF:BANDWIDTH=900,AVERAGE-BANDWIDTH=1,AUDIO="b"',
        "https://example.invalid/high.m3u8", ""}, "\n"))
    wait(7);                     expect("banner disappears", {banner = false, failed = false})
    press("LEFT", "LEFT");       wait(1)
    expect("broken channel says so", {channel = 7, failed = true, banner = true})

    local retries = 0
    mp.register_event("start-file", function() retries = retries + 1 end)
    wait(9)
    check("broken channel is retried: " .. retries, retries >= 2)
    press("RIGHT"); wait(1);     expect("zapping away from a broken channel works", {channel = 1, failed = false})

    -- Pausing freezes the picture like a dead connection does.
    retries = 0
    mp.set_property_bool("pause", true)
    wait(15)
    check("no reconnect during a short hiccup", retries == 0)
    wait(8)
    check("frozen picture reconnects", retries == 1)
    mp.set_property_bool("pause", false)
    wait(1);                     expect("picture is back", {channel = 1, failed = false})

    press("ENTER", "DOWN", "DOWN", "DOWN", "ENTER"); wait(1)
    expect("photo channel", {channel = 4, failed = false})
    check("pictures of the folder and its subfolder, nothing else", mp.get_property_number("playlist-count") == 3)
    local photo = mp.get_property("path")
    wait(2);                     check("the next photo comes by itself", mp.get_property("path") ~= photo)
    photo, retries = mp.get_property("path"), 0
    press("F9");                 check("Play/Pause holds the photo", mp.get_property_bool("pause"))
    wait(22);                    check("a held photo is not a dead connection", retries == 0 and mp.get_property("path") == photo)
    press("F9");                 check("Play/Pause goes on", not mp.get_property_bool("pause"))

    press("RIGHT"); wait(1.5);   expect("radio has sound and no picture", {channel = 5, sound = true, failed = false})
    press("F9"); wait(1);        expect("Play/Pause on the radio changes nothing", {channel = 5, sound = true})
    press("RIGHT"); wait(3)
    expect("podcast", {channel = 6, sound = true, failed = false})
    check("the episodes of the feed", mp.get_property_number("playlist-count") == 2)
    check("the newest first: " .. mp.get_property("media-title"), mp.get_property("media-title") == "Folge 2 & mehr")
    mp.commandv("seek", 25, "absolute"); wait(1)
    press("RIGHT", "LEFT"); wait(3)
    local pos = mp.get_property_number("time-pos") or 0
    check("a podcast continues where she stopped: " .. pos, pos >= 25 and pos < 32)
    mp.commandv("playlist-next"); wait(1.5)
    press("RIGHT", "LEFT"); wait(3)
    check("also in an older episode", mp.get_property("media-title") == "Folge 1")

    mp.commandv("keydown", "BS"); wait(2)
    expect("keeping Menu pressed says goodbye", {closing = true, screen = "tv"})
    print(failures .. " failed")
    if failures > 0 then mp.commandv("quit", 1) end
    mp.commandv("keyup", "BS"); wait(2) -- this closes the TV and ends the test with 0
    print("FAIL  releasing Menu closes the TV")
    mp.commandv("quit", 1)
end)
steps(function() steps() end)
mp.add_timeout(240, function() print("FAIL  test is stuck"); mp.commandv("quit", 1) end)
