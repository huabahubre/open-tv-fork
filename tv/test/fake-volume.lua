-- Stands in for windows-volume.lua, so that the test never touches the real volume.
local level = 40
return {get = function() return level end, set = function(percent) level = percent; return level end}
