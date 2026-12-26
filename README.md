# Command Palette for Omarchy

A drop-in replacement for the built-in Omarchy menu (`omarchy.menu`), redesigned as a fast, keyboard-first Spotlight/Raycast-style command palette while staying live-themed and fully compatible with Omarchy's routes, bar button, `dmenu` prompts, keybindings viewer, guards, and providers.

![Command Palette preview](preview.png)

## Features

- **Unified fuzzy search from root:** Apps load immediately on open so typing in `All` searches installed apps, submenus, actions, and loaded providers together with subsequence fuzzy matching (e.g. `ffx`, `scrsht`) and inline parent paths (`Appearance › Menu Bar`).
- **Category filter chips & breadcrumbs:** Click or cycle (`Tab` / `Shift+Tab`) between `All`, `Apps`, `Appearance`, `Trigger`, `Setup`, `Install`, `Remove`, `Update`, `Learn`, and `System`. Navigating into a deeper submenu swaps the strip for clickable breadcrumbs with a back button.
- **Frecency ranking:** Records opened items locally in `~/.local/state/omarchy/menu-frecency.json` (14-day half-life decay, capped at 200 entries, key-sanitized). Surfaces up to 5 recent non-tab entries on `All`, boosts frequent items in search, and sorts `Apps` by frecency first.
- **Live shortcut badges & quick launch:** Reads real Hyprland bindings from `omarchy-menu-keybindings --records` to render compact keycap badges (e.g. `S+ESC`, `S+⇧+SPACE`). Hold `Ctrl` to show `1`–`9` hints and press `Ctrl+1`–`9` to launch rows directly.
- **Inline quick tools (no `eval`):**
  - **Calculator:** `1 + 2 * 3`, `15% of 200`, `200 - 15%`, `sqrt(144)`, `2^10`, or `=expr` (safe recursive-descent parser with depth guard). Press `Enter` to copy the raw result.
  - **Unit & base converter:** Length, mass, data (SI and IEC), time, temperature, and base literals/conversions (`12 km to mi`, `100 f in c`, `2 gib to mib`, `0xff`, `255 to hex`). Press `Enter` to copy.
  - **Shell mode (`>`):** `> ls -la` opens in a floating terminal (pausing before exit); `Alt+Enter` runs detached in the background.
  - **URLs & web search (`?`):** Explicit `http://` / `https://` URLs, `localhost[:port]`, and common web domains open via `xdg-open`; `? query` offers Google, DuckDuckGo, and Arch Wiki. Filenames like `Menu.qml` or `config.lua` stay normal search queries. Unmatched queries offer Google and Arch Wiki fallbacks.
- **Full Omarchy compatibility:** Preserves `SUPER+SPACE`, bar widget, direct route summoning, `omarchy menu select` / `input` / `keybindings`, `Alt` stand-in variants, `Delete` app uninstall confirmation, translations, and user menu extensions (`~/.config/omarchy/extensions/omarchy-menu.jsonc`).
- **Smooth theme-aware transitions:** Uses Omarchy's live palette tokens and `Style.easeOut` curve (`260ms` open / `200ms` close / `240ms` resize / `220ms` tab & submenu slide), automatically honoring `Style.reduceMotion` (`animations:enabled = false`).

## Installation

```bash
omarchy plugin add https://github.com/2bb6sfxysv-ops/omarchy-command-palette --enable
```

Because `manifest.json` sets `"omarchy": { "clonedFrom": "omarchy.menu" }`, Omarchy automatically routes `SUPER+SPACE`, `omarchy menu`, `omarchy-menu-*`, and the bar button to `io.github.2bb6sfxysv-ops.command-palette` while disabling the stock menu until this plugin is removed or disabled.

## Keyboard Shortcuts

| Key | Action |
| --- | --- |
| `↵` (`Enter`) | Open submenu, run action/app, copy calc/unit result, or open URL |
| `→` | Drill into a selected submenu (does not trigger actions or shell commands) |
| `←` / `Backspace` | Go back (when search input is empty) |
| `Tab` / `Shift+Tab` | Cycle category tabs |
| `Ctrl+1`–`9` | Quick-launch rows 1–9 (hold `Ctrl` to preview numbers) |
| `Alt` | Show and run alternate action variants; `Alt+↵` runs shell commands detached |
| `Ctrl+L` | Clear search input |
| `Delete` | Prompt to uninstall the selected app |
| `Esc` | Clear search input, or close the palette |

## External Dependencies

All dependencies are standard Omarchy / Arch desktop tools:

| Dependency | Used for |
| --- | --- |
| `omarchy-shell` / Quickshell (Qt 6.11+) | Plugin host and live theme tokens |
| `wl-copy` | Copying calculator and unit conversion results |
| `xdg-open` | Opening URLs and web searches |
| `xdg-terminal-exec` | Running `> command` in a floating terminal |
| `omarchy-notification-send` | Showing copy confirmation toast |
| `omarchy-menu-keybindings` | Preloading keybinding viewer and live shortcut badges |
| `omarchy-font-list` / `omarchy-font-current` / `omarchy-font-set` | Fonts submenu provider |
| `powerprofilesctl` / `omarchy-powerprofiles-list` / `omarchy-powerprofiles-set` | Power profiles submenu provider |
| `omarchy-kernel` / `omarchy-snapshot` / `omarchy-language` / `omarchy-boot-backend` | Optional submenu providers |
| `pacman` / `pacman-conf` | Read-only package presence checks (`-Qq` / `-Qi`) inherited from Omarchy's menu guards |

## Removal

To uninstall and restore the built-in Omarchy menu:

```bash
omarchy plugin remove io.github.2bb6sfxysv-ops.command-palette
omarchy plugin enable omarchy.menu
```

Local frecency history (if you want to remove it too) is stored at `~/.local/state/omarchy/menu-frecency.json`.

## Credits & License

Based on the built-in Omarchy menu plugin (`omarchy.menu`), copyright David Heinemeier Hansson, extended and packaged under the [MIT License](LICENSE).

## Security Note

Like all Omarchy shell plugins, this plugin runs as unsandboxed QML/JavaScript inside `omarchy-shell`. Review the source before installing.

- **Automatic checks on open/reload:** Opening the palette (or reloading menu sources) automatically runs the configured menu guard expressions (`when:`, `checked:`, `disabled:`) and requested submenu providers (apps, fonts, power profiles, kernels, snapshots, languages), as well as `omarchy-menu-keybindings --records` to preload shortcuts. Each subprocess runner enforces a timeout (`timeout --kill-after=1s` plus a QML safety timer) and a 512 KiB stdout limit (`head -c` plus UTF-8 byte tracking), terminating its process group on limit overflow and discarding partial output so subsequent requests proceed cleanly.
- **Inline calculator & quick tools:** The calculator uses a pure recursive-descent parser (no `eval()` or `Function()`).
- **Ad-hoc shell commands (`>`):** The `>` prefix applies specifically to commands typed manually into the search bar — those execute only when you press `Enter` (floating terminal) or `Alt+Enter` (detached background).
