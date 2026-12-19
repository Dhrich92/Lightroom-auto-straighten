# Lightroom Bots

macOS automations for Lightroom Classic, run from one Terminal command: `bots`.

| Bot | What it does |
|---|---|
| `bots lightroom straighten` | Runs the Crop tool's **Auto** straighten on a run of photos, each getting its own angle |
| `bots lightroom hdr` | Groups 5-star bracketed photos into sets and HDR-merges every set |

## Setup (once)

```bash
./install.sh          # adds the `bots` command to ~/.zshrc; open a new Terminal after
```

- Allow **Terminal** and **Adobe Lightroom Classic** under System Settings → Privacy & Security → **Accessibility** and **Automation** (System Events).
- The straighten bot needs Xcode command line tools: `xcode-select --install`.

## Usage

```bash
bots                              # menu: pick a bot with the arrow keys
bots lightroom straighten 25      # straighten 25 photos from the selected one
bots lightroom hdr                # install/open the HDR merge plugin
```

Don't use the mouse or keyboard in Lightroom while a bot runs.

## Straighten

Lightroom can't batch the Crop tool's Auto button: syncing a crop copies one fixed angle to every photo. This bot presses Auto on each photo instead.

1. Develop module, select the first photo.
2. `bots lightroom straighten [COUNT] [WAIT_SECONDS]` (defaults 10 and 2.5; raise the wait if photos stay at 0°).

For each photo it checks through macOS accessibility whether the Crop tool is open, presses **R** only if it's closed, presses the Crop panel's **Auto**, then **Return** and the right arrow. Undo any crop with Cmd+Z.

## HDR merge

A Lightroom plugin (`lightroom/AutoHDR.lrplugin`) that merges bracketed sets without you selecting each one.

1. Do one HDR merge by hand (Photo → Photo Merge → HDR) with the settings you want. The bot reuses the last settings.
2. Run `bots lightroom hdr` once to install the plugin, then restart Lightroom.
3. Open the folder with your brackets in the Library module, deselect (Cmd+D), and run `bots lightroom hdr` or **Library → Plug-in Extras → Auto HDR Merge 5-star sets**.

How it works:
- Takes the 5-star photos, sorts them by capture time and groups them in 5s. A group counts as a set only if it has at least 3 different exposures, fits within 15 seconds, and no neighbouring photo is closer in time than the shots inside it. Photos that don't fit are listed and put in a **Skipped** collection.
- Leaves alone anything already merged: photos already in a stack, and sets that have a `-HDR.dng` next to them.
- Makes one collection per set under **Auto HDR**, then merges one set at a time: it confirms exactly that set is selected, sends Lightroom's merge shortcut (Ctrl+Shift+H), presses Merge if the preview window opens, waits until the HDR is written and in the catalog, and adds it to the set's collection.
- Retries any set without an HDR at the end and lists any that still failed. Running it again picks up where it left off.

Lightroom's plugin SDK can't start Photo Merge, so the plugin sends the shortcut through macOS System Events.

## Adding a bot

Each app gets a lowercase folder (`lightroom/`, `premiere/`, …). Put a `.sh` script in it with `# bot: what it does` near the top, plus one `# option: Question? | default` line per setting. It then shows up in the `bots` menu.

## License

MIT
