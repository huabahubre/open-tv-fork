-- The Windows master volume in percent: get(), and set(percent) which also unmutes.
-- Both return nil if Windows has no sound device. Talks to the Core Audio API, so it works without extra programs.

local ffi = require "ffi"

ffi.cdef[[
typedef struct { uint32_t a; uint16_t b, c; uint8_t d[8]; } tv_guid;
typedef struct { void **methods; } tv_object;
int32_t CoInitializeEx(void *reserved, uint32_t mode);
int32_t CoCreateInstance(const tv_guid *class, void *outer, uint32_t context, const tv_guid *interface, tv_object **out);
]]
local ole32 = ffi.load("ole32")
ole32.CoInitializeEx(nil, 0)

local IN_PROCESS = 1
local DEVICE_ENUMERATOR = ffi.new("tv_guid", 0xBCDE0395, 0xE52F, 0x467C, {0x8E, 0x3D, 0xC4, 0x57, 0x92, 0x91, 0x69, 0x2E})
local IDEVICE_ENUMERATOR = ffi.new("tv_guid", 0xA95664D2, 0x9614, 0x4F35, {0xA7, 0x46, 0xDE, 0x8D, 0xB6, 0x36, 0x17, 0xE6})
local IENDPOINT_VOLUME = ffi.new("tv_guid", 0x5CDF2C82, 0x841E, 0x4546, {0x97, 0x22, 0x0C, 0xF7, 0x40, 0x78, 0x22, 0x9A})

-- Calls the method at the given place in the interface's method table.
local function call(object, index, signature, ...)
    return ffi.cast("int32_t (__stdcall *)(tv_object *" .. signature .. ")", object.methods[index])(object, ...)
end

-- Opened anew each time, because the sound device changes when the television is switched on or off.
local function with_volume(action)
    local enumerator, device, volume = ffi.new("tv_object *[1]"), ffi.new("tv_object *[1]"), ffi.new("tv_object *[1]")
    local result
    if ole32.CoCreateInstance(DEVICE_ENUMERATOR, nil, IN_PROCESS, IDEVICE_ENUMERATOR, enumerator) == 0
        and call(enumerator[0], 4, ", int, int, tv_object **", 0, 1, device) == 0 -- GetDefaultAudioEndpoint
        and call(device[0], 3, ", const tv_guid *, uint32_t, void *, tv_object **",
            IENDPOINT_VOLUME, IN_PROCESS, nil, volume) == 0 then                  -- Activate
        result = action(volume[0])
    end
    for _, object in ipairs({volume, device, enumerator}) do
        if object[0] ~= nil then call(object[0], 2, "") end                       -- Release
    end
    return result
end

return {
    get = function()
        return with_volume(function(volume)
            local level = ffi.new("float[1]")
            if call(volume, 9, ", float *", level) == 0 then return math.floor(level[0] * 100 + 0.5) end
        end)
    end,
    set = function(percent)
        return with_volume(function(volume)
            call(volume, 14, ", int32_t, const void *", 0, nil)                   -- SetMute
            if call(volume, 7, ", float, const void *", percent / 100, nil) == 0 then return percent end
        end)
    end,
}
