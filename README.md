# Obsidian Clipper

macOS [Hammerspoon](https://www.hammerspoon.org) script for quickly capturing rich content to Obsidian notes with **Cmd+C+C**.

## Features

- **Multi-app support**: Works in all apps, with special support for browsers, Telegram (desktop + web), and ReadKit
- **Rich formatting**: Preserves geaders, bold, italic, links, lists
- **Image downloads**: Saves images locally in your vault
- **Async fetch**: Retrieves page title and author in the background, even if no URL is on the clipboard
- **Smart naming**: Files are named after the page title, with fallbacks to document or window title
- **Source capturing**: Adds the source URL
- **Visual feedback**: Subtle cursor movement confirms successful clips
- **YAML frontmatter**: Adds basic tags section for Obsidian organization
- **Debug logging**: Optional detailed logging for troubleshooting (set `DEBUG = true`)

## Installation

1. Save as `~/.hammerspoon/obsidian-clipper.lua`
2. Add `require("obsidian-clipper")` to `~/.hammerspoon/init.lua`  
3. Grant Hammerspoon Accessibility permissions (System Preferences → Security & Privacy)
4. Reload the Hammerspoon config from the menu bar icon

## Configuration

Edit the top of the script to match your Obsidian vault:

```lua
-- Path to your Obsidian vault
local obsidianVault = os.getenv("HOME") .. "/path/to/your/obsidian/vault"

-- Where notes and images will be saved
local clippingsFolder = obsidianVault .. "/Clippings"
local assetsFolder    = clippingsFolder .. "/ZZattachments"
local assetsRelative = "ZZattachments"
```

## Usage

1. Select content in any app
2. Press **Cmd+C+C**
3. Watch for subtle cursor movement indicating success
4. Content saved to your configured clippings folder

## Output Format

**Web content (with source URL and author if found):**

File name: *Page Title*

```yaml
---
tags:
---

Content with **formatting** preserved.

[Author Name](https://example.com/article)
```

**Non-web content:**

File name: *Document Title* or *Window Title*

```yaml
---
tags:
---

Content with **formatting** preserved.
```

**Images** are saved under the defined path (default: `Clippings/ZZattachments/`) and linked with Obsidian’s `![[...]]` syntax.

## Tips

* If you're not getting the page title, author, and source URL from your browser, add its name to `local browsers` at the top of the script
* Special handling for capturing article/message link and extracting its metadata in:
  * **Telegram Desktop** with right-click automation
  * **ReadKit** with menu automation
* To debug issues, set:

  ```lua
  local DEBUG = true
  ```

  and watch Hammerspoon’s console.