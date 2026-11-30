-- Kadomo: White Blinds
local button = require("@self/kadomo-image-button")
local ICON = omniwm.asset("@self/kadomo-white-blinds.png")

function render(ctx: Context)
    return button.render(ctx, ICON)
end
