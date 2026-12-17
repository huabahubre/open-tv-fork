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

    wait(1);                     expect("resumes the saved channel", {channel = 2, list = false})
    press("RIGHT");              expect("right = next", {channel = 3, banner = true})
    press("LEFT");               expect("left = previous", {channel = 2})
    press("PGUP");               expect("page up = next", {channel = 3})
    press("PGDWN");              expect("page down = previous", {channel = 2})
    press("F9");                 expect("last channel", {channel = 3})
    press("F9");                 expect("last channel again = back", {channel = 2})
    press("LEFT", "LEFT");       expect("wraps from first to last", {channel = 4})
    press("RIGHT");              expect("wraps from last to first", {channel = 1})
    press("BS");                 expect("Menu while watching does nothing", {channel = 1, list = false})
    press("ENTER");              expect("center opens the list on the current channel", {list = true, selected = 1})
    press("RIGHT", "RIGHT");     expect("moving in the list does not zap", {channel = 1, selected = 3})
    press("BS");                 expect("Menu closes the list", {channel = 1, list = false})
    press("ENTER", "RIGHT", "ENTER"); expect("center selects", {channel = 2, list = false})
    press("ENTER", "ENTER");     expect("selecting the current channel keeps it", {channel = 2, list = false})
    press("q", "SPACE", "f", "m"); expect("other keys do nothing", {channel = 2, list = false})
    wait(4);                     expect("banner disappears", {banner = false, failed = false})
    press("LEFT", "LEFT");       wait(1)
    expect("broken channel says so", {channel = 4, failed = true, banner = true})

    local retries = 0
    mp.register_event("start-file", function() retries = retries + 1 end)
    wait(9)
    print(("%s  broken channel is retried: %d times"):format(retries >= 2 and "ok  " or "FAIL", retries))
    if retries < 2 then failures = failures + 1 end
    press("RIGHT"); wait(1);     expect("zapping away from a broken channel works", {channel = 1, failed = false})

    -- Pausing freezes the picture like a dead connection does.
    retries = 0
    mp.set_property_bool("pause", true)
    wait(15)
    print(("%s  no reconnect during a short hiccup"):format(retries == 0 and "ok  " or "FAIL"))
    if retries ~= 0 then failures = failures + 1 end
    wait(8)
    print(("%s  frozen picture reconnects"):format(retries == 1 and "ok  " or "FAIL"))
    if retries ~= 1 then failures = failures + 1 end
    mp.set_property_bool("pause", false)
    wait(1);                     expect("picture is back", {channel = 1, failed = false})

    print(failures .. " failed")
    mp.commandv("quit", failures == 0 and 0 or 1)
end)
steps(function() steps() end)
