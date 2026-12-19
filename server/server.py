"""SketchUp MCP server: lets Claude run Ruby inside a running SketchUp through the SketchUp MCP Bridge extension.

Run:  uv run server.py   (Claude Desktop starts it for you once it's in claude_desktop_config.json)

Works with SketchUp 2017 and newer (Pro and Make desktop versions). The running SketchUp writes its port and
token to %APPDATA%\\SketchUpMcpBridge, and this server reads them from there.
"""
import json
import os
import socket

try:  # MCP Python SDK 2.x name
    from mcp.server import MCPServer
except ImportError:  # SDK 1.x name
    from mcp.server.fastmcp import FastMCP as MCPServer

mcp = MCPServer("sketchup", instructions=(
    "Call sketchup_status first. Then use sketchup_eval_ruby to read or change the model with the SketchUp "
    "Ruby API. SketchUp stores every length in inches, so convert with 3.m, 250.mm or 10.feet. Group new "
    "geometry so it doesn't stick to what is already there. Each call is one undo step."))

DIR = os.path.join(os.environ.get("APPDATA", ""), "SketchUpMcpBridge")
NOT_RUNNING = ("Cannot reach SketchUp. Open SketchUp with a model (the bridge starts by itself; check with "
               "Extensions > Claude MCP Bridge status). If that menu item is missing, run the installer again "
               "and restart SketchUp.")


def _call(msg, timeout):
    try:
        with open(os.path.join(DIR, "port.txt")) as f:
            port = int(f.read().strip())
        with open(os.path.join(DIR, "token.txt")) as f:
            token = f.read().strip()
    except (OSError, ValueError):
        return {"error": NOT_RUNNING}
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=min(timeout, 5)) as s:
            s.settimeout(timeout)
            s.sendall((json.dumps(dict(msg, token=token)) + "\n").encode("utf-8"))
            buf = b""
            while not buf.endswith(b"\n"):
                chunk = s.recv(65536)
                if not chunk:
                    break
                buf += chunk
        return json.loads(buf.decode("utf-8"))
    except socket.timeout:
        return {"error": "SketchUp did not answer in time. It may be busy or showing a dialog."}
    except (OSError, ValueError):
        return {"error": NOT_RUNNING}


@mcp.tool()
def sketchup_status() -> dict:
    """Check the connection to SketchUp: bridge, SketchUp and Ruby versions, and the open model (title, path,
    entity count, selection count, tags, components, materials, length unit). Call this first."""
    return _call({"op": "status"}, 10)


@mcp.tool()
def sketchup_eval_ruby(code: str, undo_name: str = "Claude", timeout: float = 120) -> dict:
    """Run Ruby inside the live SketchUp with the full SketchUp Ruby API. The value of the last expression is
    returned; numbers, strings, arrays and hashes come back as they are, a Point3d as [x, y, z] in inches, and
    anything else as its inspect text. Anything printed with puts comes back in `output`.
    Start from Sketchup.active_model: .entities, .selection, .definitions, .materials, .layers (tags), .pages (scenes).
    Lengths are stored in inches: write 3.m, 250.mm or 10.feet, and convert back with value.to_m or value.to_mm.
    The whole call is one undo step named `undo_name`. If the code raises an error, its changes are undone.
    Variables you set stay available in later calls."""
    return _call({"op": "eval", "code": code, "undo_name": undo_name}, timeout)


if __name__ == "__main__":
    mcp.run()
