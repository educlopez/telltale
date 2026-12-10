#!/usr/bin/env python3
"""Builds Telltale's tool logos from two open-source icon sets.

Usage: python3 -I scripts/brands.py <simple-icons package dir> <@lobehub/icons-static-svg package dir>

Writes Telltale/Resources/Brands.xcassets (one template vector per tool) and
Telltale/Model/ToolBrand+Catalog.swift (names, brand colours and the commands that identify each tool).
Get the packages with `npm pack simple-icons@<version> @lobehub/icons-static-svg@<version>` and untar them;
nothing is installed and no package script runs.
"""
import json
import pathlib
import re
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

# id, name, source ("si" or "lobe"), file stem, colour (None: the simple-icons colour), tier, commands
AGENT, TOOL, RUNTIME = "agent", "tool", "runtime"
BRANDS = [
    # Coding agents and AI
    ("claude", "Claude", "lobe", "claude", "D97757", AGENT, ["claude"]),
    ("codex", "Codex", "lobe", "codex", "1E1E1E", AGENT, ["codex"]),
    ("openai", "OpenAI", "lobe", "openai", "1E1E1E", AGENT, ["openai", "chatgpt"]),
    # Cursor became Grok Build on 2026-11-30 (SpaceX/xAI); it keeps its `cursor` commands and ~/.cursor.
    ("cursor", "Grok Build", "lobe", "grok", "1E1E1E", AGENT, ["cursor", "cursor-agent"]),
    ("gemini", "Gemini CLI", "lobe", "gemini", "3186FF", AGENT, ["gemini"]),
    # Google's successor to Gemini CLI for consumers (Google I/O 2026).
    ("antigravity", "Antigravity", "lobe", "antigravity", "3186FF", AGENT, ["antigravity"]),
    ("grok", "Grok", "lobe", "grok", "1E1E1E", AGENT, ["grok"]),
    ("opencode", "OpenCode", "lobe", "opencode", "2B2B2B", AGENT, ["opencode"]),
    ("copilot", "GitHub Copilot", "lobe", "githubcopilot", "1E1E1E", AGENT, ["copilot", "github-copilot-cli"]),
    # Windsurf became Devin Desktop (Cognition, June 2026).
    ("windsurf", "Devin Desktop", "lobe", "devin", "3969CA", AGENT, ["windsurf", "devin"]),
    ("kimi", "Kimi", "si", "kimi", None, AGENT, ["kimi"]),
    ("mistral", "Mistral", "lobe", "mistral", "FA520F", AGENT, ["mistral", "vibe"]),
    ("ollama", "Ollama", "si", "ollama", "1E1E1E", AGENT, ["ollama"]),
    ("goose", "Goose", "lobe", "goose", "1E1E1E", AGENT, ["goose"]),
    ("kiro", "Kiro", "lobe", "kiro", "9046FF", AGENT, ["kiro", "kiro-cli"]),
    ("junie", "Junie", "lobe", "junie", "21D789", AGENT, ["junie"]),
    ("amp", "Amp", "lobe", "amp", "F34E3F", AGENT, ["amp"]),
    ("qwen", "Qwen", "si", "qwen", None, AGENT, ["qwen"]),
    ("cline", "Cline", "si", "cline", None, AGENT, ["cline"]),
    ("deepseek", "DeepSeek", "si", "deepseek", None, AGENT, ["deepseek"]),
    ("devin", "Devin", "lobe", "devin", "1E1E1E", AGENT, ["devin"]),
    ("huggingface", "Hugging Face", "si", "huggingface", None, AGENT, ["huggingface-cli", "hf"]),
    # Tools
    ("docker", "Docker", "si", "docker", None, TOOL, ["docker", "docker-compose", "com.docker.backend", "dockerd"]),
    ("podman", "Podman", "si", "podman", None, TOOL, ["podman"]),
    ("homebrew", "Homebrew", "si", "homebrew", None, TOOL, ["brew"]),
    ("git", "Git", "si", "git", None, TOOL, ["git"]),
    ("github", "GitHub", "si", "github", "1E1E1E", TOOL, ["gh"]),
    ("gitlab", "GitLab", "si", "gitlab", None, TOOL, ["glab"]),
    ("vercel", "Vercel", "si", "vercel", "1E1E1E", TOOL, ["vercel", "vc"]),
    ("netlify", "Netlify", "si", "netlify", None, TOOL, ["netlify"]),
    ("cloudflare", "Cloudflare", "si", "cloudflare", None, TOOL, ["wrangler", "cloudflared"]),
    ("railway", "Railway", "si", "railway", "1E1E1E", TOOL, ["railway"]),
    ("supabase", "Supabase", "si", "supabase", None, TOOL, ["supabase"]),
    ("postgresql", "PostgreSQL", "si", "postgresql", None, TOOL, ["postgres", "postmaster", "psql", "pg_dump", "pg_ctl"]),
    ("redis", "Redis", "si", "redis", None, TOOL, ["redis-server", "redis-cli", "redis"]),
    ("sqlite", "SQLite", "si", "sqlite", None, TOOL, ["sqlite3", "sqlite"]),
    ("mysql", "MySQL", "si", "mysql", None, TOOL, ["mysql", "mysqld", "mysqldump"]),
    ("mongodb", "MongoDB", "si", "mongodb", None, TOOL, ["mongod", "mongosh", "mongodump"]),
    ("vite", "Vite", "si", "vite", "9135FF", TOOL, ["vite"]),
    ("nextjs", "Next.js", "si", "nextdotjs", "1E1E1E", TOOL, ["next", "next-server"]),
    ("astro", "Astro", "si", "astro", "FF5D01", TOOL, ["astro"]),
    ("turborepo", "Turborepo", "si", "turborepo", None, TOOL, ["turbo"]),
    ("pnpm", "pnpm", "si", "pnpm", None, TOOL, ["pnpm", "pnpx"]),
    ("npm", "npm", "si", "npm", None, TOOL, ["npm", "npx"]),
    ("yarn", "Yarn", "si", "yarn", None, TOOL, ["yarn"]),
    ("puppeteer", "Puppeteer", "si", "puppeteer", None, TOOL, ["puppeteer"]),
    ("chrome", "Google Chrome", "si", "googlechrome", None, TOOL, ["chrome", "chromium", "google-chrome", "chrome-headless-shell"]),
    ("tailscale", "Tailscale", "si", "tailscale", "1E1E1E", TOOL, ["tailscale", "tailscaled"]),
    ("terraform", "Terraform", "si", "terraform", None, TOOL, ["terraform", "tofu"]),
    ("kubernetes", "Kubernetes", "si", "kubernetes", None, TOOL, ["kubectl", "k9s", "minikube", "kind"]),
    ("neovim", "Neovim", "si", "neovim", None, TOOL, ["nvim"]),
    ("vim", "Vim", "si", "vim", None, TOOL, ["vim"]),
    ("xcode", "Xcode", "si", "xcode", None, TOOL, ["xcodebuild", "xcrun", "xcodegen"]),
    ("obsidian", "Obsidian", "si", "obsidian", None, TOOL, ["obsidian"]),
    ("onepassword", "1Password", "si", "1password", None, TOOL, ["op"]),
    ("dropbox", "Dropbox", "si", "dropbox", None, TOOL, ["dropbox"]),
    ("googledrive", "Google Drive", "si", "googledrive", None, TOOL, ["gdrive"]),
    ("rclone", "rclone", "si", "rclone", None, TOOL, ["rclone"]),
    ("curl", "curl", "si", "curl", None, TOOL, ["curl"]),
    ("ffmpeg", "FFmpeg", "si", "ffmpeg", None, TOOL, ["ffmpeg", "ffprobe"]),
    ("raycast", "Raycast", "si", "raycast", None, TOOL, ["raycast"]),
    ("notion", "Notion", "si", "notion", "1E1E1E", TOOL, ["notion"]),
    ("linear", "Linear", "si", "linear", None, TOOL, ["linear"]),
    ("stripe", "Stripe", "si", "stripe", None, TOOL, ["stripe"]),
    ("shopify", "Shopify", "si", "shopify", None, TOOL, ["shopify"]),
    ("figma", "Figma", "si", "figma", "1E1E1E", TOOL, ["figma"]),
    ("spotify", "Spotify", "si", "spotify", None, TOOL, ["spotify", "spotifyd"]),
    ("apple", "Apple", "si", "apple", "8E8E93", TOOL, ["osascript", "shortcuts", "automator"]),
    # Runtimes, last: `node scripts/claude-digest.js` belongs to Claude, not to Node.
    ("nodejs", "Node.js", "si", "nodedotjs", None, RUNTIME, ["node", "nodejs"]),
    ("bun", "Bun", "si", "bun", "2B2B2B", RUNTIME, ["bun", "bunx"]),
    ("deno", "Deno", "si", "deno", "1E1E1E", RUNTIME, ["deno"]),
    ("python", "Python", "si", "python", None, RUNTIME, ["python", "python3", "pip", "pip3", "pipx"]),
    ("uv", "uv", "si", "uv", None, RUNTIME, ["uv", "uvx"]),
    ("ruby", "Ruby", "si", "ruby", None, RUNTIME, ["ruby", "gem", "bundle", "bundler"]),
    ("rails", "Rails", "si", "rubyonrails", None, RUNTIME, ["rails", "puma"]),
    ("php", "PHP", "si", "php", None, RUNTIME, ["php", "php-fpm", "composer"]),
    ("go", "Go", "si", "go", None, RUNTIME, ["go"]),
    ("rust", "Rust", "si", "rust", "1E1E1E", RUNTIME, ["cargo", "rustc", "rustup"]),
    ("swift", "Swift", "si", "swift", None, RUNTIME, ["swift"]),
    ("java", "Java", "si", "openjdk", None, RUNTIME, ["java"]),
    ("dotnet", ".NET", "si", "dotnet", None, RUNTIME, ["dotnet"]),
    ("kotlin", "Kotlin", "si", "kotlin", None, RUNTIME, ["kotlin", "kotlinc"]),
    ("dart", "Dart", "si", "dart", None, RUNTIME, ["dart"]),
    ("flutter", "Flutter", "si", "flutter", None, RUNTIME, ["flutter"]),
    ("elixir", "Elixir", "si", "elixir", None, RUNTIME, ["elixir", "mix", "iex"]),
    ("zig", "Zig", "si", "zig", None, RUNTIME, ["zig"]),
]


NUMBER = re.compile(r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?")


def expand_arcs(d: str) -> str:
    """Writes every path argument out in full. Minified SVG packs arc flags ("a1 1 0 01-2 0"), which
    Xcode's SVG reader misreads, so the shape comes out empty."""
    out, i, command, count = [], 0, "", 0
    while i < len(d):
        ch = d[i]
        if ch.isalpha():
            command, count = ch, 0
            out.append(ch)
            i += 1
            continue
        if ch in " ,\t\n":
            i += 1
            continue
        if command in "aA" and count % 7 in (3, 4) and ch in "01":
            out.append(ch)
            i += 1
        else:
            match = NUMBER.match(d, i)
            if not match:
                raise ValueError(f"cannot read path at {d[i:i + 20]!r}")
            out.append(match.group())
            i = match.end()
        count += 1
    text = ""
    for token in out:
        text += token if token.isalpha() else f" {token}"
    return text.strip()


def clean_svg(text: str) -> str:
    """Black on transparent, no title, fixed size: what an asset catalog template expects."""
    text = re.sub(r"<title>.*?</title>", "", text, flags=re.S)
    text = re.sub(r'\sd="([^"]*)"', lambda m: f' d="{expand_arcs(m.group(1))}"', text)
    text = text.replace('fill="currentColor"', 'fill="#000000"')
    text = re.sub(r'\s(width|height)="1em"', "", text)
    text = re.sub(r'\sstyle="[^"]*"', "", text)
    if "<svg" in text and 'width="' not in text.split(">", 1)[0]:
        text = text.replace("<svg", '<svg width="24" height="24"', 1)
    return text


def main() -> None:
    simple, lobe = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    colours = {icon["slug"]: icon["hex"] for icon in json.loads((simple / "data/simple-icons.json").read_text())}
    catalog = ROOT / "Telltale/Resources/Brands.xcassets"
    if catalog.exists():
        shutil.rmtree(catalog)
    catalog.mkdir(parents=True)
    (catalog / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")

    rows = []
    for brand_id, name, source, stem, colour, tier, commands in BRANDS:
        path = (simple / "icons" if source == "si" else lobe / "icons") / f"{stem}.svg"
        svg = clean_svg(path.read_text())
        folder = catalog / f"brand-{brand_id}.imageset"
        folder.mkdir()
        (folder / f"{brand_id}.svg").write_text(svg)
        (folder / "Contents.json").write_text(json.dumps({
            "images": [{"filename": f"{brand_id}.svg", "idiom": "universal"}],
            "info": {"author": "xcode", "version": 1},
            "properties": {"preserves-vector-representation": True, "template-rendering-intent": "template"},
        }, indent=2) + "\n")
        hex_colour = (colour or colours[stem]).upper()
        quoted = ", ".join(f'"{c}"' for c in commands)
        rows.append(f'        ToolBrand(id: "{brand_id}", name: "{name}", hex: 0x{hex_colour}, tier: .{tier}, commands: [{quoted}]),')

    swift = (
        "// Generated by scripts/brands.py. Do not edit by hand.\n\n"
        "nonisolated extension ToolBrand {\n"
        "    static let all: [ToolBrand] = [\n" + "\n".join(rows) + "\n    ]\n}\n"
    )
    (ROOT / "Telltale/Model/ToolBrand+Catalog.swift").write_text(swift)
    print(f"{len(BRANDS)} brands written")


if __name__ == "__main__":
    main()
