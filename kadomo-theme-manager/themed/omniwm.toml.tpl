# {{ theme_name }}: OmniWM's focus border, the text on its workspace bar in
# the theme's bar_text (its cyan unless it names another), and the bar's
# background in its bar_background (black for a dark theme, white for a light
# one, unless it names another).
# kadomo-omniwm puts the border tables in ~/.config/omniwm/settings.toml and
# the text color in the default profile of ~/.config/omniwm/shell/shell.toml,
# in place of the colors there; theme-set runs it. Border width and glow stay
# as you set them in OmniWM. [shell.theme] becomes the shell theme
# ~/.config/omniwm/shell/themes/kadomo.toml, which that profile uses and
# fills the bar with; OmniWM's light or dark appearance follows its mode.
{{ omniwm_borders hyprland_active_border accent }}

{{ omniwm_color workspaceBar.textColor bar_text }}

[shell.theme]
mode = "{{ mode }}"
background = "{{ bar_background }}"
surface = "{{ mix bar_background foreground 8% }}"
elevatedSurface = "{{ mix bar_background foreground 14% }}"
foreground = "{{ readable foreground bar_background 7 }}"
secondaryForeground = "{{ readable dark_foreground bar_background 4.5 }}"
mutedForeground = "{{ readable muted bar_background 3 }}"
border = "{{ mix bar_background foreground 20% }}"
accent = "{{ readable accent bar_background 3 }}"
accentForeground = "{{ readable bar_background accent 4.5 }}"
success = "{{ readable success bar_background 3 }}"
warning = "{{ readable warning bar_background 3 }}"
error = "{{ readable error bar_background 3 }}"
