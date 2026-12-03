local _, ns = ...

local Unicode = {}
ns.Unicode = Unicode

local function Decode(char)
    local a, b, c, d = char:byte(1, 4)
    if d then
        return (a % 8) * 262144 + (b % 64) * 4096 + (c % 64) * 64 + (d % 64)
    elseif c then
        return (a % 16) * 4096 + (b % 64) * 64 + (c % 64)
    elseif b then
        return (a % 32) * 64 + b % 64
    end
    return a or 0
end
Unicode.Decode = Decode

function Unicode.IsSpace(char)
    return char == "" or char:match("%s") or (#char > 1 and ns.UnicodeData.IsSpace(Decode(char)))
end

function Unicode.IsPunctuation(char)
    return char:match("%p") or (#char > 1 and ns.UnicodeData.IsPunctuation(Decode(char)))
end

function Unicode.Fold(text)
    return (text:lower():gsub("[\194-\244][\128-\191]+", function(char)
        return ns.UnicodeData.Fold(Decode(char))
    end))
end
