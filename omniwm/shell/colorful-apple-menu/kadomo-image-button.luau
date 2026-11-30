local button = {}
local GAP = 6

function button.render(ctx: Context, icon: string)
    local style = ctx.data.bar.style
    if not style.hidesMenuBar then
        return ui.box{ w = 0, h = 0 }
    end
    local size = math.max(16, style.height - 4)
    local logo = math.clamp(size - 8, 12, 18)
    local capsule = style.transparent and style.backgrounds
    return ui.row{ ui.box{ w = GAP, h = size },
        ui.stack{ w = size, h = size, onClick = "menu apple", help = omniwm.l10n("Apple Menu"),
            radius = if capsule then size / 2 else 4, hover = if style.solidBlack then "#FFFFFF1F" else "foreground/0.12",
            ui.image{ image = icon, w = logo * 31 / 36, h = logo } } }
end

return button
