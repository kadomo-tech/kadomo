-- Kadomo: Rainbow Blinds
local button = require("@self/kadomo-image-button")
local ICON = omniwm.asset("@self/kadomo-rainbow-blinds.png")

function render(ctx: Context)
    return button.render(ctx, ICON)
end
