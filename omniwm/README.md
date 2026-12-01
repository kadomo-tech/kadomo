# OmniWM

[OmniWM](https://github.com/BarutSRB/OmniWM) is Kadomo's window manager. It
does niri-style scrolling columns and dwindle tiling, and it draws its own
border around the focused window. It needs macOS 26 or later on Apple silicon,
and version 0.8 or later, whose own menu bar is why Kadomo no longer installs
SketchyBar. A copy Kadomo installed is upgraded to 0.8 automatically; one you
installed yourself is left for you to upgrade (its own updater, or
`brew upgrade --cask omniwm` if you used Homebrew).

```sh
./install.sh     # or: ./install.sh --dry-run
./install.sh --only omniwm   # OmniWM, Kadomo Menu entries, and workspace keys
./install.sh --only rainbow-blinds-logo  # switch the logo on an existing setup
./install.sh --only white-blinds-logo
./uninstall.sh
```

| What | Where |
| --- | --- |
| OmniWM | `/Applications/OmniWM.app`, from Homebrew (`brew install --cask omniwm`) unless it is already on the Mac |
| `kadomo-omniwm` | `~/.local/bin`: start, stop, status, theme, restore-borders, menu. A command that runs and exits; nothing of Kadomo's runs in the background |
| Workspace keys | Ctrl+Option+Left / Right for previous / next workspace, in `~/.config/omniwm/settings.toml` |
| Kadomo Menu | Services › OmniWM: Start, Stop, Match Theme Colors, Edit Settings, and OmniWM's keys in Keybinds (`~/.config/kadomo/menu/commands/omniwm.toml`) |
| Menu bar logo | Kadomo's custom logos use `~/.config/omniwm/shell/widgets/apple-menu` |
| Volume icon | In OmniWM's menu bar, the speaker icon without the percentage (`~/.config/omniwm/shell/widgets/volume`) |

macOS asks once to allow OmniWM under Privacy & Security › Accessibility and
Input Monitoring. OmniWM also needs "Displays have separate Spaces" on
(System Settings › Desktop & Dock); the installer tells you if it is off.

## Starting at login

OmniWM starts itself at login: turn that on once in OmniWM's settings (its
menu bar icon › Settings). macOS may ask you to allow it under System
Settings › General › Login Items. The installer reminds you. Older Kadomo
installs started it with a login agent
(`~/Library/LaunchAgents/tech.kadomo.omniwm-login.plist`); the installer and
uninstaller remove it.

## Menu bar logo

When you pick Kadomo Core, the installer offers Omarchy, OmniWM's built-in
Apple logo, solid Apple logos in rainbow and black, and Rainbow Blinds,
White Blinds, or Black Blinds. New installs default to Omarchy. With `--yes`
or `--only core`, use `--logo` with the value for your preferred design.
Clicking any of the logos opens the Apple menu.

The solid Apple and blinds designs use 31 × 36 pixel PNGs with
transparent backgrounds and scale to 12–18 points tall. The five gaps in each
blinds design are transparent, so the bar shows through. The black designs
are intended for light bars. The Apple menu button appears when OmniWM's bar
replaces the macOS menu bar.

From this directory, use `./install.sh --only KEY` to switch just the logo.

| Logo | Top-level `--logo` value | OmniWM `--only` key |
| --- | --- | --- |
| Omarchy | `omarchy` | `logo` |
| Built-in Apple | `apple` | `apple-logo` |
| Colorful Apple | `colorful-apple` | `colorful-apple-logo` |
| Rainbow Blinds | `rainbow-blinds` | `rainbow-blinds-logo` |
| White Blinds | `white-blinds` | `white-blinds-logo` |
| Black Apple | `black-apple` | `black-apple-logo` |
| Black Blinds | `black-blinds` | `black-blinds-logo` |

Uninstalling restores the built-in logo. Kadomo uses the `-- Kadomo:` marker
on the widget's first line to identify widgets it can replace or remove.

Because it takes the place of OmniWM's widget, a change OmniWM makes to its own
`apple-menu` in a later release does not show while Kadomo's is there.

## The volume icon

OmniWM's `volume` widget shows a speaker icon and the volume as a percentage.
Kadomo's, `shell/volume/init.luau`, shows the speaker icon alone: its waves
still give a rough idea of how loud it is, and clicking it (the output panel)
and scrolling over it (louder, quieter) work as before. The installer copies it
to `~/.config/omniwm/shell/widgets/volume/`, the same way as the logo. OmniWM
lets only its own widgets `require` its helpers, so the parts of its bar skin
and audio code the widget needs are copied into it (GPL-2.0, like OmniWM), and
it looks like the rest of the bar. A change OmniWM makes to its own `volume`
widget in a later release does not show while Kadomo's is there.

It is on by default. To keep the percentage, turn off Kadomo Core › Volume icon
only under Advanced in the top-level installer, or leave `volume` out of
`./install.sh --only` here. The uninstaller takes it away again, and a `volume`
widget of your own is never replaced or removed.

## Keybinds

Kadomo Menu › Keybinds lists OmniWM's hotkeys. Kadomo leaves the defaults as
they are and adds two that OmniWM leaves unassigned: Ctrl+Option+Left and Right
for the previous and next workspace. OmniWM writes `settings.toml` on its first
start, so `kadomo-omniwm workspace-keys` sets them after that. It sets each one
once, and only if that hotkey is unassigned and no other hotkey uses the key, so
your own choices stay. `~/Library/Application Support/kadomo/omniwm-workspace-keys.txt`
records what it set, and uninstalling takes those off unless you have changed them.

If you change a hotkey in OmniWM's Settings › Hotkeys, edit `KEYBINDS` in
`bin/kadomo-omniwm` to match.

## AeroSpace from an older Kadomo

Kadomo used to ship AeroSpace with Scrolling as a second window manager.
`remove-aerospace.sh` removes what it installed: Kadomo's build of the app,
`kadomo-aerospace` and `kadomo-workspace-layout`, the `~/.local/bin/aerospace`
link, the login agents, the scrolling settings, the menu entries, and the
saved choices. A regular AeroSpace you installed yourself stays, but is quit.
The top-level `install.sh` and `uninstall.sh` and this folder's `install.sh`
run it; `dotfiles/uninstall.sh --retired` removes AeroSpace's config and
JankyBorders.

## SketchyBar from an older Kadomo

Kadomo used to ship SketchyBar as its status bar. OmniWM 0.8 and later draw
their own menu bar, so Kadomo no longer installs SketchyBar, and
`remove-sketchybar.sh` removes what an older Kadomo installed for it: its
config, Kadomo Menu entries, the fonts it registered, and what it installed
from Homebrew; the macOS menu bar and OmniWM's IPC and top gap go back to how
they were. A SketchyBar you installed yourself stays, but is stopped if
Kadomo had been running it. The top-level `install.sh` and `uninstall.sh` and
this folder's `install.sh` run it.

## Border colors from the theme

The theme manager renders `~/.config/kadomo/current/theme/omniwm.toml` from
`themed/omniwm.toml.tpl`. A theme's `hyprland_active_border` gradient (or
its accent) becomes OmniWM's `[borders.color]` (the first color) and, when
there are two colors, a `[borders.gradient]` from top left to bottom right.
On every switch, `theme-set` runs `kadomo-omniwm theme`. That command
replaces only those color tables in `~/.config/omniwm/settings.toml`
(`[borders.color]`, `[borders.darkColor]`, `[borders.gradient...]`) and
writes the file atomically, and OmniWM reloads it. The border width, glow,
and everything else stay as you set them. A fragment holding anything but
border colors is refused.

The colors settings.toml had before Kadomo first changed them are kept in
`~/Library/Application Support/kadomo/omniwm-borders-before.toml`.
Uninstalling OmniWM's part of Kadomo, or the theme manager, puts them back.

## The bar's background from the theme

The same `omniwm.toml` carries a `[shell.theme]` table: the theme's mode and
a palette for OmniWM's shell, whose `background` is the theme's
`bar_background`. That is black for a dark theme and white for a light one,
unless the theme's `colors.toml` names another. `kadomo-omniwm theme` writes
it as the shell theme `~/.config/omniwm/shell/themes/kadomo.toml`, has the
default profile in `shell.toml` use it (`theme = "kadomo"`), and fills the
bar with its background (`barFill = "background"`). The bar's popups take
their colors from the same shell theme. How solid the bar is stays with
OmniWM's Background Opacity.

OmniWM's own appearance (`[appearance] mode` in `settings.toml`) switches to
dark or light with the theme. An appearance set to follow macOS stays as it
is, since `theme-set` switches macOS too.

The theme, bar fill, and appearance from before Kadomo are kept in
`~/Library/Application Support/kadomo/omniwm-shell-before.tsv`, and
uninstalling puts them back and removes `kadomo.toml`.
