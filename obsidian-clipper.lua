-- Obsidian Clipper
-- Rich content support with intelligent author detection and async smart filename handling
-- Save as: ~/.hammerspoon/obsidian-clipper.lua

-- Replace values according to your vault location and structure
local obsidianVault = os.getenv("HOME") .. "/Library/Mobile Documents/iCloud~md~obsidian/Documents/Defining"
local clippingsFolder = obsidianVault .. "/Clippings"
local assetsFolder = clippingsFolder .. "/ZZattachments"
local assetsRelative = "ZZattachments"  -- for Obsidian links

local browsers = {"Safari", "Google Chrome", "Arc", "Yandex", "Firefox", "Microsoft Edge", "Dia", "Comet", "Orion", "Brave", "Opera", "Vivaldi"}

local DEBUG = true -- Set to false to reduce console output

-- Utility function for debug logging
local function debugLog(message)
    if DEBUG then
        print("[Obsidian Clipper] " .. message)
    end
end

-- Ensure folders exist
local function ensureFolderExists(path)
    os.execute('mkdir -p "' .. path .. '"')
end

ensureFolderExists(clippingsFolder)
ensureFolderExists(assetsFolder)

-- Clean filename by removing problematic characters
local function cleanFilename(title)
    if not title or title == "" then return nil end
    
    -- Remove/replace problematic characters
    local cleaned = title:gsub('[/\\:*?"<>|]', ' ')
    
    -- Decode common URL entities to readable form
    cleaned = cleaned:gsub("%%20", " ")
    cleaned = cleaned:gsub("%%21", "!")
    cleaned = cleaned:gsub("%%22", '"')
    cleaned = cleaned:gsub("%%23", "#")
    cleaned = cleaned:gsub("%%24", "$")
    cleaned = cleaned:gsub("%%25", "%%")
    cleaned = cleaned:gsub("%%26", "&")
    cleaned = cleaned:gsub("%%27", "'")
    cleaned = cleaned:gsub("%%28", "(")
    cleaned = cleaned:gsub("%%29", ")")
    
    -- Clean up whitespace
    cleaned = cleaned:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    
    -- Truncate if too long (200 chars to leave room for extension and counter)
    if #cleaned > 200 then
        cleaned = cleaned:sub(1, 200)
    end
    
    debugLog("Cleaned filename: '" .. title .. "' -> '" .. cleaned .. "'")
    return cleaned
end

-- Generate unique filename with counter if needed
local function generateUniqueFilename(baseTitle)
    local cleanTitle = cleanFilename(baseTitle)
    if not cleanTitle then
        cleanTitle = "Untitled"
    end
    
    local basePath = clippingsFolder .. "/" .. cleanTitle .. ".md"
    
    -- Check if file exists
    local file = io.open(basePath, "r")
    if not file then
        debugLog("Using filename: " .. cleanTitle .. ".md")
        return cleanTitle .. ".md", cleanTitle
    end
    file:close()
    
    -- File exists, try with counter
    local counter = 2
    while counter <= 100 do -- Reasonable limit
        local numberedTitle = cleanTitle .. " (" .. counter .. ")"
        local numberedPath = clippingsFolder .. "/" .. numberedTitle .. ".md"
        
        file = io.open(numberedPath, "r")
        if not file then
            debugLog("Using filename with counter: " .. numberedTitle .. ".md")
            return numberedTitle .. ".md", numberedTitle
        end
        file:close()
        counter = counter + 1
    end
    
    -- Fallback with timestamp if all numbered versions exist
    local timestampTitle = cleanTitle .. " " .. os.date("%H-%M-%S")
    debugLog("Using timestamp fallback: " .. timestampTitle .. ".md")
    return timestampTitle .. ".md", timestampTitle
end

-- Get current URL from browsers
local function getCurrentURL()
    local frontApp = hs.application.frontmostApplication():name()
    
    local isBrowser = false
    for _, browser in ipairs(browsers) do
        if frontApp == browser then isBrowser = true; break end
    end
    
    if not isBrowser then return nil end
    
    debugLog("Attempting URL extraction for: " .. frontApp)
    
    local script = string.format([[
        tell application "%s"
            try
                return URL of active tab of front window
            on error
                return ""
            end try
        end tell
    ]], frontApp)
    
    local success, result = hs.osascript.applescript(script)
    if success and result and result ~= "" then
        debugLog("Found URL: " .. result)
        return result
    end
    
    debugLog("No URL found for browser: " .. frontApp)
    return nil
end

-- ReadKit-specific URL extraction with polling for reliability
local function getReadKitURL()
    debugLog("Attempting to get ReadKit article URL via menu automation...")
    local originalClipboardContent = hs.pasteboard.getContents()
    
    local script = [[
        tell application "System Events" to tell process "ReadKit"
            try
                tell menu bar 1 to tell menu bar item "Item"
                    click
                    tell menu "Item" to click menu item "Copy Link"
                end tell
                return "SUCCESS"
            on error errMsg
                return "ERROR: " & errMsg
            end try
        end tell
    ]]
    
    local success, result = hs.osascript.applescript(script)
    if not success or result ~= "SUCCESS" then
        debugLog("Menu automation AppleScript failed: " .. tostring(result))
        return nil
    end
    
    local maxAttempts = 20 -- 20 * 50ms = 1 second total wait
    local waitInterval = 50000 -- 50ms in microseconds
    for i = 1, maxAttempts do
        hs.timer.usleep(waitInterval)
        local newClipboardContent = hs.pasteboard.getContents()
        if newClipboardContent and newClipboardContent ~= originalClipboardContent and newClipboardContent:match("^https?://") then
            debugLog("Successfully got URL from ReadKit on attempt " .. i .. ": " .. newClipboardContent)
            return newClipboardContent
        end
    end
    
    debugLog("Polling failed. No valid URL found in clipboard after menu action.")
    return nil
end

-- Telegram desktop-specific URL extraction with right-click automation
local function getTelegramDesktopURL()
    debugLog("Attempting to get Telegram desktop URL via right-click automation...")
    local originalClipboardContent = hs.pasteboard.getContents()
    
    -- Get current mouse position (where user has cursor/selection)
    local originalMousePos = hs.mouse.absolutePosition()
    local mouseX = math.floor(originalMousePos.x)
    local mouseY = math.floor(originalMousePos.y)
    
    debugLog("Mouse position: " .. mouseX .. ", " .. mouseY)
    debugLog("Will click menu item at: " .. (mouseX + 100) .. ", " .. (mouseY + 120))
    
    -- Perform right-click using Hammerspoon
    hs.eventtap.rightClick({x = mouseX, y = mouseY})
    
    -- Wait for menu to appear
    hs.timer.usleep(100000) -- 100ms

    -- Move mouse to menu item position and click
    hs.mouse.absolutePosition({x = mouseX + 100, y = mouseY + 135})
    hs.timer.usleep(50000) -- 50ms to let mouse settle
    
    -- Click at current mouse position (where we just moved)
    hs.eventtap.rightClick(hs.mouse.absolutePosition()) -- Somehow, right-click is more reliable
    
    -- Poll clipboard for URL change
    local maxAttempts = 30
    local waitInterval = 100000
    for i = 1, maxAttempts do
        hs.timer.usleep(waitInterval)
        local newClipboardContent = hs.pasteboard.getContents()
        if newClipboardContent and newClipboardContent ~= originalClipboardContent and newClipboardContent:match("^https?://") then
            debugLog("Successfully got URL from Telegram desktop on attempt " .. i .. ": " .. newClipboardContent)
            return newClipboardContent
        end
    end
    
    debugLog("Polling failed. No valid URL found in clipboard after right-click action.")
    return nil
end

-- Extract author information from HTML
local function extractAuthor(html)
    if not html or html == "" then return nil end
    
    local authors = {}
    
    -- Try different meta tag patterns in order of preference
    local patterns = {
        '<meta[^>]*name="author"[^>]*content="([^"]+)"[^>]*>',
        '<meta[^>]*property="article:author"[^>]*content="([^"]+)"[^>]*>',
        '<meta[^>]*name="creator"[^>]*content="([^"]+)"[^>]*>',
        '<meta[^>]*name="application%-name"[^>]*content="([^"]+)"[^>]*>',
        '<meta[^>]*name="twitter:creator"[^>]*content="@?([^"]+)"[^>]*>'
    }
    
    for _, pattern in ipairs(patterns) do
        for author in html:gmatch(pattern) do
            if author and author ~= "" then
                -- Clean up author name
                author = author:gsub("^%s+", ""):gsub("%s+$", "")
                if author ~= "" and not hs.fnutils.contains(authors, author) then
                    table.insert(authors, author)
                end
            end
        end
    end
    
    if #authors > 0 then
        local authorStr = table.concat(authors, ", ")
        debugLog("Extracted authors: " .. authorStr)
        return authorStr
    end
    
    debugLog("No authors found in HTML")
    return nil
end

-- Extract TelegramWeb title from HTML
local function extractTelegramWebTitle(html)
    if not html or html == "" then return nil end
    
    debugLog("=== TelegramWeb Title Extraction Debug ===")
    debugLog("HTML length: " .. #html)
    
    -- For TelegramWeb, the actual message content is in og:description
    local ogDesc = html:match('<meta[^>]*property="og:description"[^>]*content="([^"]+)"[^>]*>')
    if ogDesc and ogDesc ~= "" then
        debugLog("Found og:description, length: " .. #ogDesc)
        
        -- Get first line/paragraph from description (until first line break)
        local firstLine = ogDesc:match("^([^\n\r]+)")
        if firstLine and firstLine ~= "" then
            -- Clean up HTML entities
            firstLine = firstLine:gsub("&amp;", "&")
            firstLine = firstLine:gsub("&lt;", "<")
            firstLine = firstLine:gsub("&gt;", ">")
            firstLine = firstLine:gsub("&quot;", '"')
            firstLine = firstLine:gsub("&#39;", "'")
            firstLine = firstLine:gsub("&nbsp;", " ")
            firstLine = firstLine:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
            
            if #firstLine > 3 then -- Minimum length check
                debugLog("Successfully extracted first line as TelegramWeb title: " .. firstLine)
                debugLog("=== End TelegramWeb Debug ===")
                return firstLine
            else
                debugLog("First line too short: '" .. firstLine .. "'")
            end
        else
            debugLog("No first line found in og:description")
        end
    else
        debugLog("No og:description found")
    end
    
    debugLog("No TelegramWeb title found")
    debugLog("=== End TelegramWeb Debug ===")
    return nil
end

-- Extract og:title for TelegramWeb only
local function extractTelegramWebAuthor(html, url)
    if not html or html == "" or not url then return nil end
    
    -- Only use og:title for TelegramWeb domains
    if not url:match("t%.me") then return nil end
    
    local ogTitle = html:match('<meta[^>]*property="og:title"[^>]*content="([^"]+)"[^>]*>')
    if ogTitle then
        ogTitle = ogTitle:gsub("^%s+", ""):gsub("%s+$", "")
        if ogTitle ~= "" then
            debugLog("Extracted TelegramWeb og:title as author: " .. ogTitle)
            return ogTitle
        end
    end
    
    return nil
end

-- Get clean page title for browsers, document name for others (fallback only)
local function getCleanTitle()
    local frontApp = hs.application.frontmostApplication():name()
    
    local isBrowser = false
    for _, browser in ipairs(browsers) do
        if frontApp == browser then isBrowser = true; break end
    end
    
    if isBrowser then
        -- For browsers, try to get clean page title via AppleScript
        debugLog("Attempting to get browser page title for fallback: " .. frontApp)
        local script = string.format([[
            tell application "%s"
                try
                    return title of active tab of front window
                on error
                    try
                        return name of active tab of front window
                    on error
                        return ""
                    end try
                end try
            end tell
        ]], frontApp)
        
        local success, result = hs.osascript.applescript(script)
        if success and result and result ~= "" then
            debugLog("Found clean page title for fallback: " .. result)
            return result
        end
        
        -- Fallback to window title for browsers
        local frontWindow = hs.application.frontmostApplication():focusedWindow()
        if frontWindow then
            local windowTitle = frontWindow:title()
            if windowTitle then
                debugLog("Using window title for fallback: " .. windowTitle)
                return windowTitle
            end
        end
    else
        -- For non-browsers, try to get actual document name first
        debugLog("Attempting to get document name for fallback: " .. frontApp)
        local docScript = string.format([[
            tell application "%s"
                try
                    if (count of documents) > 0 then
                        return name of front document
                    else
                        return ""
                    end if
                on error
                    return ""
                end try
            end tell
        ]], frontApp)
        
        local docSuccess, docResult = hs.osascript.applescript(docScript)
        if docSuccess and docResult and docResult ~= "" then
            debugLog("Found document name for fallback: " .. docResult)
            return docResult
        end
        
        -- Fallback to window title if no document
        local frontWindow = hs.application.frontmostApplication():focusedWindow()
        if frontWindow then
            local title = frontWindow:title()
            if title then
                debugLog("Found window title for fallback: " .. title)
                return title
            end
        end
    end
    
    debugLog("No fallback title found")
    return nil
end

-- Extract image extension from URL
local function getImageExtension(imageUrl)
    local cleanUrl = imageUrl:gsub("%?.*$", "")
    local filename = cleanUrl:match("/([^/]+)$") or ""
    local extension = filename:match("%.([^%.]+)$")
    
    if extension then
        extension = extension:lower()
        local imageExts = {
            jpg = true, jpeg = true, png = true, gif = true, 
            webp = true, svg = true, bmp = true, tiff = true, 
            tif = true, avif = true, ico = true
        }
        
        if imageExts[extension] then
            if extension == "jpeg" then extension = "jpg" end
            if extension == "tiff" then extension = "tif" end
            debugLog("Extracted extension: " .. extension .. " from filename: " .. filename)
            return extension
        end
    end
    
    debugLog("No valid image extension found in: " .. imageUrl .. ", using jpg")
    return "jpg"
end

-- Download image from URL and save locally
local function downloadImage(imageUrl, baseFilename)
    if not imageUrl or imageUrl == "" then return nil end
    
    if imageUrl:match("^data:") or not imageUrl:match("^https?://") then
        debugLog("Skipping invalid image URL: " .. imageUrl:sub(1, 100))
        return nil
    end
    
    debugLog("Downloading image: " .. imageUrl)
    
    local extension = getImageExtension(imageUrl)
    -- Extract actual filename before extension
    local cleanUrl = imageUrl:gsub("%?.*$", "") -- Remove query params first
    local originalName = cleanUrl:match("/([^/]+)%.%w+$") -- Get filename before extension
    if originalName then
        originalName = originalName:gsub("[^%w%-_]", "") -- Clean filename
    end
    
    local filename
    
    if originalName and originalName ~= "" and baseFilename and baseFilename ~= "" then
        if #originalName > 50 then originalName = originalName:sub(1, 50) end
        filename = baseFilename .. "_" .. originalName .. "." .. extension
        debugLog("Using baseFilename + originalName: " .. filename)
    else
        local timestamp = os.date("%Y%m%d_%H%M%S")
        filename = timestamp .. "_image." .. extension
        debugLog("Using timestamp fallback: " .. filename)
    end
    
    local localPath = assetsFolder .. "/" .. filename
    local obsidianPath = assetsRelative .. "/" .. filename
    
    local originalUrl = imageUrl
    
    local downloadAttempts = {
        {
            name = "original URL with headers",
            command = string.format(
                'curl -L -s --max-time 15 --max-filesize 10485760 --user-agent "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36" --referer "%s" -H "Accept: image/*" -o "%s" "%s" 2>/dev/null',
                originalUrl:match("^(https?://[^/]+)") or "https://example.com",
                localPath,
                originalUrl
            )
        },
        {
            name = "simple curl approach",
            command = string.format(
                'curl -L -s --max-time 8 --max-filesize 10485760 -o "%s" "%s" 2>/dev/null',
                localPath,
                originalUrl
            )
        }
    }
    
    for i, attempt in ipairs(downloadAttempts) do
        debugLog("Download attempt " .. i .. " (" .. attempt.name .. ")")
        local output, success = hs.execute(attempt.command)
        
        if success then
            local file = io.open(localPath, "r")
            if file then
                local size = file:seek("end")
                file:close()
                if size > 100 then
                    debugLog("Successfully downloaded image: " .. filename .. " (" .. size .. " bytes)")
                    return obsidianPath
                else
                    os.remove(localPath)
                    debugLog("Downloaded file too small, trying next method...")
                end
            end
        end
    end
    
    debugLog("All download attempts failed for: " .. imageUrl)
    return nil
end

-- Convert HTML to Markdown with image handling
local function htmlToMarkdown(html, baseFilename)
    if not html or html == "" then return "" end
    
    debugLog("Converting HTML to Markdown, length: " .. #html)
    
    local markdown = html
    local imageCounter = 1
    local downloadedImages = {}
    
    -- Extract and download images first
    markdown = markdown:gsub('<img[^>]*src="([^"]+)"[^>]*>', function(imageUrl)
        if downloadedImages[imageUrl] then
            return "![[" .. downloadedImages[imageUrl] .. "]]"
        end
        
        local localPath = downloadImage(imageUrl, baseFilename or ("img" .. imageCounter))
        imageCounter = imageCounter + 1
        
        if localPath then
            downloadedImages[imageUrl] = localPath
            return "![[" .. localPath .. "]]"
        else
            return "![Image](" .. imageUrl .. ")"
        end
    end)
    
    -- Remove CSS style blocks and rules (from Telegram desktop app)
    markdown = markdown:gsub('<style[^>]*>.-</style>', '')
    markdown = markdown:gsub('p%.p%d+ %{[^}]*%}', '')
    markdown = markdown:gsub('[%w%.#%-_]+%s*%{[^}]*%}', '')
    
    -- Handle TelegramWeb emoji tags first - extract just the emoji character
    markdown = markdown:gsub('<tg%-emoji[^>]*>.-<b[^>]*>([^<]+)</b>.-</tg%-emoji>', '%1')
    
    -- Remove all span tags but keep content
    markdown = markdown:gsub('<span[^>]*>(.-)</span>', '%1')
    
    -- Convert structure - handle all <br> patterns
    markdown = markdown:gsub('<br[^>]*>%s*<br[^>]*>', '\n\n') -- Double <br> becomes paragraph break
    markdown = markdown:gsub('<br[^>]*>', '\n') -- Single <br> becomes line break
    
    -- Handle formatting
    markdown = markdown:gsub('<b[^>]*>(.-)</b>', '**%1**')
    markdown = markdown:gsub('<strong[^>]*>(.-)</strong>', '**%1**')
    markdown = markdown:gsub('<i[^>]*>(.-)</i>', '*%1*')
    markdown = markdown:gsub('<em[^>]*>(.-)</em>', '*%1*')
    markdown = markdown:gsub('<a[^>]*href="([^"]*)"[^>]*>(.-)</a>', '[%2](%1)')
    
    -- Convert headers
    markdown = markdown:gsub('<h([1-6])[^>]*>(.-)</h[1-6]>', function(level, content)
        return string.rep('#', tonumber(level)) .. ' ' .. content .. '\n\n'
    end)
    
    -- Convert remaining structure
    markdown = markdown:gsub('<p[^>]*>(.-)</p>', '%1\n\n')
    markdown = markdown:gsub('<li[^>]*>(.-)</li>', '- %1\n')
    markdown = markdown:gsub('<ul[^>]*>(.-)</ul>', '%1\n')
    markdown = markdown:gsub('<ol[^>]*>(.-)</ol>', '%1\n')
    
    -- Convert blockquotes
    markdown = markdown:gsub('<blockquote[^>]*>(.-)</blockquote>', function(content)
        local lines = {}
        for line in content:gmatch('[^\r\n]+') do
            table.insert(lines, '> ' .. line)
        end
        return table.concat(lines, '\n') .. '\n\n'
    end)
    
    -- Convert code
    markdown = markdown:gsub('<pre[^>]*><code[^>]*>(.-)</code></pre>', function(content)
        return '```\n' .. content .. '\n```\n\n'
    end)
    markdown = markdown:gsub('<code[^>]*>(.-)</code>', '`%1`')
    
    -- Remove remaining HTML tags
    markdown = markdown:gsub('<[^>]*>', '')
    
    -- Clean up whitespace while preserving paragraph structure
    markdown = markdown:gsub('\n\n\n+', '\n\n') -- Collapse triple+ newlines
    markdown = markdown:gsub('^%s+', '') -- Remove leading whitespace
    markdown = markdown:gsub('%s+$', '') -- Remove trailing whitespace
    
    debugLog("Converted markdown length: " .. #markdown)
    if next(downloadedImages) then
        debugLog("Downloaded " .. imageCounter-1 .. " images")
    end
    
    return markdown
end

-- Clipboard analysis
local function analyzeClipboard()
    debugLog("=== Clipboard Analysis ===")
    
    local contentTypes = hs.pasteboard.contentTypes()
    debugLog("Content types: " .. hs.inspect(contentTypes))
    
    local typesAvailable = hs.pasteboard.typesAvailable()
    debugLog("Types available: " .. hs.inspect(typesAvailable))
    
    debugLog("=== End Analysis ===")
end

-- Get HTML from clipboard with fallbacks
local function getHTMLFromClipboard()
    debugLog("Attempting to get HTML directly from pasteboard...")
    
    -- Try direct UTI access first
    local htmlData = hs.pasteboard.readDataForUTI("public.html")
    if htmlData and #htmlData > 0 then
        debugLog("Direct HTML UTI access successful, length: " .. #htmlData)
--        debugLog("Raw HTML preview: " .. htmlData)
        return htmlData
    end
    
    -- Try file-based AppleScript fallback
    debugLog("Trying file-based AppleScript approach...")
    local tempFile = "/tmp/hammerspoon_html_" .. os.time() .. "_" .. math.random(1000)
    
    local script = string.format([[
        try
            set htmlData to the clipboard as «class HTML»
            set fileRef to open for access POSIX file "%s" with write permission
            write htmlData to fileRef
            close access fileRef
            return "SUCCESS"
        on error errMsg
            try
                close access fileRef
            end try
            return "ERROR: " & errMsg
        end try
    ]], tempFile)
    
    local success, result = hs.osascript.applescript(script)
    
    if success and result == "SUCCESS" then
        local file = io.open(tempFile, "r")
        if file then
            local content = file:read("*all")
            file:close()
            os.remove(tempFile)
            if content and #content > 0 then
                debugLog("File-based HTML conversion successful, length: " .. #content)
                return content
            end
        else
            os.remove(tempFile)
        end
    else
        debugLog("File-based AppleScript failed: " .. tostring(result))
        os.remove(tempFile)
    end
    
    return nil
end

-- Get RTF from clipboard with fallbacks
local function getRTFFromClipboard()
    debugLog("Attempting to get RTF from pasteboard...")
    
    -- Try direct UTI access first
    local rtfData = hs.pasteboard.readDataForUTI("public.rtf")
    if rtfData and #rtfData > 0 then
        debugLog("Direct RTF UTI access successful, length: " .. #rtfData)
        
        local tempFile = "/tmp/hammerspoon_rtf_" .. os.time() .. "_" .. math.random(1000)
        local file = io.open(tempFile, "w")
        if file then
            file:write(rtfData)
            file:close()
            
            local htmlFromRtf = hs.execute("textutil -convert html -stdout '" .. tempFile .. "'")
            os.remove(tempFile)
            
            if htmlFromRtf and #htmlFromRtf > 0 then
                debugLog("RTF to HTML conversion successful, length: " .. #htmlFromRtf)
                return htmlFromRtf
            end
        end
    end
    
    -- Try file-based AppleScript fallback
    debugLog("Trying file-based RTF AppleScript...")
    local tempFile = "/tmp/hammerspoon_rtf_as_" .. os.time() .. "_" .. math.random(1000)
    
    local script = string.format([[
        try
            set rtfData to the clipboard as «class RTF »
            set fileRef to open for access POSIX file "%s" with write permission
            write rtfData to fileRef
            close access fileRef
            return "SUCCESS"
        on error errMsg
            try
                close access fileRef
            end try
            return "ERROR: " & errMsg
        end try
    ]], tempFile)
    
    local success, result = hs.osascript.applescript(script)
    
    if success and result == "SUCCESS" then
        local htmlFromRtf = hs.execute("textutil -convert html -stdout '" .. tempFile .. "'")
        os.remove(tempFile)
        
        if htmlFromRtf and #htmlFromRtf > 0 then
            debugLog("File-based RTF conversion successful, length: " .. #htmlFromRtf)
            return htmlFromRtf
        end
    else
        debugLog("File-based RTF AppleScript failed: " .. tostring(result))
        os.remove(tempFile)
    end
    
    return nil
end

-- Clipboard content handler
local function saveClipboardContent()
    debugLog("=== Clipboard content processing ===")
    
    if DEBUG then
        analyzeClipboard()
    end
    
    local savedImagePath = nil
    local rawHtmlContent = nil
    
    -- Try to get image first
    local image = hs.pasteboard.readImage()
    if image then
        debugLog("Direct image found, saving...")
        local timestamp = os.date("%Y%m%d_%H%M%S")
        local filename = timestamp .. "_image.png"
        local imagePath = assetsFolder .. "/" .. filename
        
        if image:saveToFile(imagePath) then
            debugLog("Image saved to: " .. imagePath)
            savedImagePath = assetsRelative .. "/" .. filename
        end
    end
    
    -- Text content retrieval - get raw HTML first
    local contentTypes = hs.pasteboard.contentTypes()
    if hs.fnutils.contains(contentTypes, "public.html") then
        debugLog("HTML detected on clipboard, attempting direct access...")
        rawHtmlContent = getHTMLFromClipboard()
        if rawHtmlContent and rawHtmlContent ~= "" then
            debugLog("SUCCESS: Got raw HTML content, length: " .. #rawHtmlContent)
        end
    end
    
    if not rawHtmlContent and hs.fnutils.contains(contentTypes, "public.rtf") then
        debugLog("RTF detected on clipboard, attempting access...")
        rawHtmlContent = getRTFFromClipboard()
        if rawHtmlContent and rawHtmlContent ~= "" then
            debugLog("SUCCESS: Got HTML from RTF content, length: " .. #rawHtmlContent)
        end
    end
    
    if not rawHtmlContent then
        debugLog("Trying readAllData approach for HTML...")
        local allData = hs.pasteboard.readAllData()
        if allData and allData["public.html"] then
            rawHtmlContent = allData["public.html"]
            debugLog("SUCCESS: Got HTML via readAllData, length: " .. #rawHtmlContent)
        end
    end
    
    -- If no HTML, try styled text
    local textContent = nil
    local contentSource = "PlainText"
    
    if rawHtmlContent then
        contentSource = "HTML"
    else
        local types = hs.pasteboard.typesAvailable()
        if types.styledText then
            debugLog("Getting styled text...")
            local styledText = hs.pasteboard.readStyledText()
            if styledText then
                local styledString = styledText:getString()
                if styledString and styledString ~= "" then
                    textContent = styledString
                    contentSource = "StyledText"
                    debugLog("Using styled text, length: " .. #textContent)
                end
            end
        end
    end
    
    -- Fallback to plain text if nothing else worked
    if not rawHtmlContent and not textContent then
        textContent = hs.pasteboard.getContents()
        debugLog("Using plain text fallback, length: " .. (textContent and #textContent or 0))
    end
    
    debugLog("Final content source: " .. contentSource)
    debugLog("Raw HTML length: " .. (rawHtmlContent and #rawHtmlContent or 0))
    debugLog("Text content length: " .. (textContent and #textContent or 0))
    debugLog("Image path: " .. (savedImagePath or "none"))
    
    return savedImagePath, rawHtmlContent, textContent, contentSource
end

-- Create note file with final content
local function createNoteFile(finalTitle, fallbackTitle, url, author, imagePath, textContent, baseFilename)
    -- Use final title if available, otherwise fallback
    local titleForFilename = finalTitle or fallbackTitle or "Untitled"
    local filename, cleanBaseFilename = generateUniqueFilename(titleForFilename)
    local fullPath = clippingsFolder .. "/" .. filename
    
    local noteContent = {}
    
    -- Simple YAML frontmatter with just tags
    table.insert(noteContent, "---")
    table.insert(noteContent, "tags:")
    table.insert(noteContent, "---")
--    table.insert(noteContent, "")
    
    -- Content first
    if imagePath then
        table.insert(noteContent, "![[" .. imagePath .. "]]")
        table.insert(noteContent, "")
    end
    
    if textContent and textContent ~= "" then
        if string.match(textContent, "^https?://") then
            table.insert(noteContent, "[" .. textContent .. "](" .. textContent .. ")")
        else
            table.insert(noteContent, textContent)
        end
    end
    
    -- Add source line if we have a URL
    if url then
        table.insert(noteContent, "")
        if author then
            table.insert(noteContent, "[" .. author .. "](" .. url .. ")")
        else
            table.insert(noteContent, url)
        end
    end
    
    local file = io.open(fullPath, "w")
    if file then
        file:write(table.concat(noteContent, "\n"))
        file:close()
        
        debugLog("✅ Created note: " .. filename)
        return filename, cleanBaseFilename
    else
        debugLog("❌ Failed to create note: " .. filename)
        return nil, nil
    end
end

-- Async title and author fetcher with file creation
local function fetchTitleAuthorAndCreateFile(url, fallbackTitle, imagePath, rawHtmlContent, textContent, contentSource)
    debugLog("Starting async fetch and file creation for URL: " .. url)
    
    hs.http.asyncGet(url, {
        ["User-Agent"] = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36"
    }, function(status, body, headers)
        local finalTitle = nil
        local author = nil
        
        if status == 200 and body then
            -- Extract title
            finalTitle = body:match("<title[^>]*>%s*(.-)%s*</title>")
            
            -- For TelegramWeb, try to extract a better title from message content
                if url:match("t%.me") then
                    debugLog("TelegramWeb URL detected, attempting title extraction from fetched HTML...")
                    local telegramWebTitle = extractTelegramWebTitle(body)
                    if telegramWebTitle then
                        debugLog("Successfully extracted Telegram title: " .. telegramWebTitle)
                        finalTitle = telegramWebTitle
                    else
                        debugLog("Failed to extract TelegramWeb title, using page title")
                    end
                end
            
            if finalTitle then
                -- Decode common HTML entities
                finalTitle = finalTitle:gsub("&amp;", "&")
                finalTitle = finalTitle:gsub("&lt;", "<")
                finalTitle = finalTitle:gsub("&gt;", ">")
                finalTitle = finalTitle:gsub("&quot;", '"')
                finalTitle = finalTitle:gsub("&#39;", "'")
                finalTitle = finalTitle:gsub("&nbsp;", " ")
                finalTitle = finalTitle:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
            end
            
            -- Extract author
            author = extractAuthor(body)
            
            -- For TelegramWeb, also try og:title as author
            if not author then
                author = extractTelegramWebAuthor(body, url)
            end
            
            debugLog("Async fetch completed - Title: " .. (finalTitle or "none") .. ", Author: " .. (author or "none"))
        else
            debugLog("HTTP request failed with status: " .. tostring(status))
        end
        
        -- Convert raw HTML content to markdown if we have it
        local processedTextContent = textContent
        if rawHtmlContent then
            local baseFilename = nil
            if finalTitle then
                baseFilename = cleanFilename(finalTitle)
            elseif fallbackTitle then
                baseFilename = cleanFilename(fallbackTitle)
            end
            processedTextContent = htmlToMarkdown(rawHtmlContent, baseFilename)
        end
        
        -- Create the final note file
        local createdFilename, cleanBaseFilename = createNoteFile(
            finalTitle, 
            fallbackTitle, 
            url, 
            author, 
            imagePath, 
            processedTextContent,
            baseFilename
        )
        
        if createdFilename then
            -- Success feedback - gentle whoosh effect
            local currentPos = hs.mouse.absolutePosition()
            hs.mouse.absolutePosition({x = currentPos.x + 5, y = currentPos.y})
            hs.timer.doAfter(0.08, function()
                hs.mouse.absolutePosition({x = currentPos.x - 5, y = currentPos.y})
                hs.timer.doAfter(0.08, function()
                    hs.mouse.absolutePosition(currentPos)
                end)
            end)
            
            local successMsg = "✅ Clip saved: " .. createdFilename .. " (" .. contentSource .. ")"
            if author then
                successMsg = successMsg .. " [Author: " .. author .. "]"
            end
            if rawHtmlContent and processedTextContent:match("!%[%[" .. assetsRelative .. "/") then
                local imageCount = 0
                for _ in processedTextContent:gmatch("!%[%[" .. assetsRelative .. "/") do
                    imageCount = imageCount + 1
                end
                successMsg = successMsg .. " + " .. imageCount .. " image" .. (imageCount == 1 and "" or "s")
            end
            print(successMsg)
        else
            print("❌ Failed to create clip")
        end
    end)
end

-- Create the clipping note with async-first approach
local function createClipping()
    hs.timer.doAfter(0.2, function()
        local frontApp = hs.application.frontmostApplication():name()
        
        local url, fallbackTitle
        local imagePath, rawHtmlContent, textContent, contentSource

        if frontApp == "ReadKit" then
            debugLog("ReadKit detected, using special capture logic.")
            imagePath, rawHtmlContent, textContent, contentSource = saveClipboardContent()
            url = getReadKitURL()
            local fw = hs.application.frontmostApplication():focusedWindow()
            if fw then fallbackTitle = fw:title() end
        elseif frontApp == "Telegram" then
            debugLog("Telegram desktop detected, using special capture logic.")
            imagePath, rawHtmlContent, textContent, contentSource = saveClipboardContent()
            url = getTelegramDesktopURL()
            local fw = hs.application.frontmostApplication():focusedWindow()
            if fw then fallbackTitle = fw:title() end
        else
            debugLog("Standard capture logic for app: " .. frontApp)
            url = getCurrentURL()
            fallbackTitle = getCleanTitle()
            imagePath, rawHtmlContent, textContent, contentSource = saveClipboardContent()
        end
        
        if not imagePath and not rawHtmlContent and (not textContent or textContent == "") then
            -- Whoosh effect for "nothing to capture"
            local currentPos = hs.mouse.absolutePosition()
            hs.mouse.absolutePosition({x = currentPos.x + 10, y = currentPos.y})
            hs.timer.doAfter(0.1, function()
                hs.mouse.absolutePosition({x = currentPos.x - 10, y = currentPos.y})
                hs.timer.doAfter(0.1, function()
                    hs.mouse.absolutePosition(currentPos)
                end)
            end)
            debugLog("Nothing to capture")
            return
        end
        
        if url then
            -- Start async fetch and file creation
            fetchTitleAuthorAndCreateFile(url, fallbackTitle, imagePath, rawHtmlContent, textContent, contentSource)
        else
            -- No URL, create file immediately with fallback title
            debugLog("No URL found, creating file immediately")
            
            local processedTextContent = textContent
            if rawHtmlContent then
                local baseFilename = cleanFilename(fallbackTitle)
                processedTextContent = htmlToMarkdown(rawHtmlContent, baseFilename)
            end
            
            local createdFilename = createNoteFile(
                nil, -- no final title
                fallbackTitle or frontApp,
                nil, -- no URL
                nil, -- no author
                imagePath,
                processedTextContent,
                cleanFilename(fallbackTitle or frontApp)
            )
            
            if createdFilename then
                -- Success feedback
                local currentPos = hs.mouse.absolutePosition()
                hs.mouse.absolutePosition({x = currentPos.x + 5, y = currentPos.y})
                hs.timer.doAfter(0.08, function()
                    hs.mouse.absolutePosition({x = currentPos.x - 5, y = currentPos.y})
                    hs.timer.doAfter(0.08, function()
                        hs.mouse.absolutePosition(currentPos)
                    end)
                end)
                
                print("✅ Clip saved: " .. createdFilename .. " (" .. contentSource .. ")")
            else
                print("❌ Failed to create clip")
            end
        end
    end)
end

-- Eventtap management with restart mechanism
local cmdCInterval = 0.5
local cmdCTimer = nil
local eventtap = nil

local function createEventtap()
    return hs.eventtap.new({hs.eventtap.event.types.keyDown}, function(event)
        local keyCode = event:getKeyCode()
        local flags = event:getFlags()
        
        if keyCode == 8 and flags.cmd and not flags.shift and not flags.alt and not flags.ctrl then
            if cmdCTimer then
                -- Cmd+C+C detected
                cmdCTimer:stop()
                cmdCTimer = nil
                createClipping()
                -- Restart eventtap after clipping to prevent corruption
                hs.timer.doAfter(0.5, function()
                    if eventtap then
                        eventtap:stop()
                        eventtap = createEventtap()
                        if eventtap then
                            eventtap:start()
                            debugLog("Eventtap restarted after successful clip")
                        end
                    end
                end)
            else
                -- First Cmd+C detected
                cmdCTimer = hs.timer.doAfter(cmdCInterval, function()
                    cmdCTimer = nil
                end)
            end
        end
        
        return false
    end)
end

-- Manual testing functions
function testClip()
    debugLog("=== Manual test clip ===")
    createClipping()
end

function analyzeCurrentClipboard()
    analyzeClipboard()
end

-- Initialize
eventtap = createEventtap()
if eventtap then
    eventtap:start()
    print("✅ Obsidian Clipper ready!")
    debugLog("🧪 Test functions: testClip(), analyzeCurrentClipboard()")
else
    print("❌ ERROR: Could not create eventtap. Check Hammerspoon's Accessibility permissions.")
end