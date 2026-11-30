-- Kadomo: Black Apple logo
local button = require("@self/kadomo-image-button")
local ICON = omniwm.asset("@self/kadomo-black-apple.png")

function render(ctx: Context)
    return button.render(ctx, ICON)
end
