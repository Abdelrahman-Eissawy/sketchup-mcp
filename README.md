# SketchUp MCP

An MCP server that lets Claude work inside a running SketchUp. Claude writes SketchUp Ruby API code, a small bridge extension runs it in your open model, and the result comes back to the chat. That covers anything the Ruby API can do: build geometry, groups and components, apply materials, organise tags, read areas and volumes, set up scenes and export.

One install covers every SketchUp on your PC, from 2017 to the latest.

## What you need

- Windows 10 or 11
- SketchUp 2017 or newer, the desktop version (Pro, Studio or Make). SketchUp for Web and iPad can't load extensions.
- [Claude Desktop](https://claude.ai/download)

## Install

**Option 1: one command.** Close SketchUp, open PowerShell and paste:

```powershell
powershell -ExecutionPolicy ByPass -c "irm https://raw.githubusercontent.com/Abdelrahman-Eissawy/sketchup-mcp/main/install.ps1 | iex"
```

**Option 2: double-click.** Click **Code > Download ZIP** on this page, unzip it, close SketchUp, and double-click `install.bat`.

Both do the same thing:

1. Install [uv](https://docs.astral.sh/uv/) if you don't have it (it sets up Python for you).
2. Copy the files to `C:\Users\<you>\mcp-servers\sketchup-mcp`.
3. Copy `sketchup_mcp_bridge.rb` into the Plugins folder of every SketchUp version found (`%APPDATA%\SketchUp\SketchUp <year>\SketchUp\Plugins`).
4. Add the server to Claude Desktop's `claude_desktop_config.json`. Your old config is backed up next to it first.

Then:

1. Start SketchUp. Check with the menu **Extensions > Claude MCP Bridge status**: it shows `Listening on 127.0.0.1:<port>`.
2. Quit Claude Desktop fully (right-click its icon near the clock and choose Quit) and open it again.

## Try it

> Check the SketchUp connection. Then model a 6 x 4 m room with 20 cm walls 3 m high, a 90 cm door on the long side and a 1.5 m window opposite. Make the walls one group and put it on a tag called Walls.

> Report the total floor area of every face on the tag "Floors", in square metres. Don't change anything.

## Tools

| Tool | What it does |
|---|---|
| `sketchup_status` | Bridge, SketchUp and Ruby versions, and the open model: entities, selection, tags, components, materials, length unit |
| `sketchup_eval_ruby` | Runs Ruby inside SketchUp and returns the result and anything printed |

Each call is one undo step, so one **Edit > Undo** takes back everything Claude did in that call. If the code fails, its changes are undone automatically.

## How it works

```
Claude Desktop --stdio--> server.py --TCP 127.0.0.1--> sketchup_mcp_bridge.rb (inside SketchUp)
```

SketchUp runs Ruby on its main thread, so the bridge never blocks it: a timer checks the connection ten times a second.

## Safety

- The bridge listens on `127.0.0.1` only, so nothing outside your PC can reach it, and every request needs a token stored in your own user profile (`%APPDATA%\SketchUpMcpBridge`).
- Claude can change your model. Work on a copy first and check the result.

## Uninstall

Delete `sketchup_mcp_bridge.rb` from each Plugins folder, remove the `"sketchup"` entry from `claude_desktop_config.json`, and delete `C:\Users\<you>\mcp-servers\sketchup-mcp`.

## License

MIT
