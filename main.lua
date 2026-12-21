require "import"
import "android.content.Intent"
import "android.content.Context"
import "android.net.Uri"
import "android.speech.SpeechRecognizer"
import "android.speech.RecognizerIntent"
import "android.speech.RecognitionListener"
import "android.os.Handler"
import "android.os.Looper"
import "android.app.AlertDialog"
import "android.widget.*"
import "android.text.InputType"
import "android.view.accessibility.AccessibilityNodeInfo"
import "java.lang.Runnable"
import "java.lang.System"
import "java.net.URL"
import "java.net.URLEncoder"
import "java.io.BufferedReader"
import "java.io.InputStreamReader"
import "java.io.FileOutputStream"
import "org.json.JSONArray"

local CURRENT_VERSION = "1.3"
local UPDATE_URL = "https://github.com/yasirzimal41-sys/muhammadyasir/blob/main/main.lua"

local function getCurrentScriptPath()
    local info = debug.getinfo(1, "S")
    if info and info.source and info.source:sub(1, 1) == "@" then
        return info.source:sub(2)
    end
    return "/storage/emulated/0/解说/Plugins/Urdu to English typing/main.lua"
end

local PLUGIN_PATH = getCurrentScriptPath()

if _G.MY_VOICE_REC then pcall(function() _G.MY_VOICE_REC.destroy() end) _G.MY_VOICE_REC = nil end
if _G.MY_ACTIVE_DIALOG then pcall(function() _G.MY_ACTIVE_DIALOG.dismiss() end) _G.MY_ACTIVE_DIALOG = nil end

local context = service.getApplicationContext()
local prefs = context.getSharedPreferences("MyVoiceDataPrefs", Context.MODE_PRIVATE)
local handler = Handler(Looper.getMainLooper())

local function getGeminiApiKey()
    return tostring(prefs.getString("gemini_api_key", "")):match("^%s*(.-)%s*$") or ""
end

local function runDelayed(delayMs, func)
    handler.postDelayed(Runnable { run = function() pcall(func) end }, delayMs)
end

local function showSafeDialog(builder)
    if _G.MY_ACTIVE_DIALOG then pcall(function() _G.MY_ACTIVE_DIALOG.dismiss() end) end
    local dialog = builder.create()
    dialog.getWindow().setType(2032)
    dialog.show()
    _G.MY_ACTIVE_DIALOG = dialog
    return dialog
end

local function normalizePakMobileNumber(numStr)
    if not numStr or numStr == "" then return numStr end
    local s = numStr
    if s:sub(1, 1) ~= "0" then s = "0" .. s end
    if #s == 10 and s:match("^03%d%d%d%d%d%d%d%d$") then
        s = s:sub(1, 4) .. "0" .. s:sub(5)
    end
    return s
end

local function applyNearRangeMicExtras(intent)
    intent.putExtra("android.speech.extra.SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS", 1200)
    intent.putExtra("android.speech.extra.SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS", 1000)
    intent.putExtra("android.speech.extra.SPEECH_INPUT_MINIMUM_LENGTH_MILLIS", 500)
end

local function downloadAndInstallUpdate(newCode)
    local fixedCode = newCode:gsub('^%s*Require%s+"import"', 'require "import"')
    local ok = pcall(function()
        local fos = FileOutputStream(PLUGIN_PATH)
        local bytes = luajava.bindClass("java.lang.String")(fixedCode).getBytes("UTF-8")
        fos.write(bytes)
        fos.flush()
        fos.close()
    end)
    if ok then
        service.asyncSpeak("Update completed successfully. Please run plugin again.")
    else
        service.asyncSpeak("Update failed. Please check storage permission.")
    end
end

local function checkForPluginUpdate()
    local rawUrl = UPDATE_URL:gsub("https://github.com/", "https://raw.githubusercontent.com/"):gsub("/blob/", "/")
    rawUrl = rawUrl .. "?t=" .. tostring(System.currentTimeMillis())
    luajava.newInstance("java.lang.Thread", Runnable {
        run = function()
            pcall(function()
                local conn = URL(rawUrl).openConnection()
                conn.setRequestProperty("User-Agent", "Mozilla/5.0")
                conn.setRequestProperty("Cache-Control", "no-cache")
                conn.setUseCaches(false)
                conn.setConnectTimeout(5000)
                conn.setReadTimeout(5000)
                if conn.getResponseCode() ~= 200 then return end
                local reader = BufferedReader(InputStreamReader(conn.getInputStream(), "UTF-8"))
                local sb = {}
                local line = reader.readLine()
                while line ~= nil do
                    table.insert(sb, tostring(line))
                    line = reader.readLine()
                end
                reader.close()
                local remoteCode = table.concat(sb, "\n")
                if remoteCode:find("<!DOCTYPE html", 1, true) or remoteCode:find("<html", 1, true) then return end
                local remoteVer = remoteCode:match('CURRENT_VERSION%s*=%s*"([^"]+)"')
                if remoteVer and remoteVer ~= CURRENT_VERSION and remoteCode:find("SpeechRecognizer") then
                    handler.post(Runnable {
                        run = function()
                            local builder = AlertDialog.Builder(service)
                            builder.setTitle("New Update Available (v" .. remoteVer .. ")")
                            builder.setMessage("A new version of the plugin is available. Would you like to update now?")
                            builder.setPositiveButton("Update Now", function() downloadAndInstallUpdate(remoteCode) end)
                            builder.setNeutralButton("Later", nil)
                            builder.setNegativeButton("Not Now", nil)
                            showSafeDialog(builder)
                            service.asyncSpeak("New update available")
                        end
                    })
                end
            end)
        end
    }).start()
end

checkForPluginUpdate()

local openApiKeySettingsMenu

local function openSetApiKeyDialog()
    handler.post(Runnable {
        run = function()
            local uiCtx = service or context
            local layout = LinearLayout(uiCtx)
            layout.setOrientation(LinearLayout.VERTICAL)
            layout.setPadding(40, 30, 40, 20)

            local inputField = EditText(uiCtx)
            inputField.setHint("Paste Gemini API Key here")
            inputField.setInputType(InputType.TYPE_CLASS_TEXT)
            local existingKey = getGeminiApiKey()
            if existingKey ~= "" then inputField.setText(existingKey) end
            layout.addView(inputField)

            local builder = AlertDialog.Builder(uiCtx)
            builder.setTitle("Set API Key")
            builder.setView(layout)
            builder.setPositiveButton("Save", function()
                local val = tostring(inputField.getText()):match("^%s*(.-)%s*$") or ""
                if val ~= "" then
                    prefs.edit().putString("gemini_api_key", val).apply()
                    service.asyncSpeak("API Key saved")
                    runDelayed(300, function() openApiKeySettingsMenu() end)
                else
                    service.asyncSpeak("Please paste a valid API Key")
                end
            end)
            builder.setNegativeButton("Back", function()
                runDelayed(200, function() openApiKeySettingsMenu() end)
            end)
            showSafeDialog(builder)
            service.asyncSpeak("Set API Key. Paste your key in the box")
        end
    })
end

local function testSavedApiKey()
    local key = getGeminiApiKey()
    if key == "" then
        service.asyncSpeak("No API Key saved. Please set API Key first")
        runDelayed(300, function() openSetApiKeyDialog() end)
        return
    end
    service.asyncSpeak("Testing API Key, please wait")
    luajava.newInstance("java.lang.Thread", Runnable {
        run = function()
            local ok, codeOrErr = pcall(function()
                local urlStr = "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=" .. key
                local conn = URL(urlStr).openConnection()
                conn.setRequestMethod("POST")
                conn.setRequestProperty("Content-Type", "application/json; charset=UTF-8")
                conn.setConnectTimeout(7000)
                conn.setReadTimeout(7000)
                conn.setDoOutput(true)

                local jsonBody = '{"contents":[{"parts":[{"text":"Reply with OK"}]}]}'
                local out = conn.getOutputStream()
                local bytes = luajava.bindClass("java.lang.String")(jsonBody).getBytes("UTF-8")
                out.write(bytes)
                out.flush()
                out.close()

                local respCode = conn.getResponseCode()
                if respCode == 200 then return "OK" else return "HTTP " .. tostring(respCode) end
            end)
            handler.post(Runnable {
                run = function()
                    local builder = AlertDialog.Builder(service)
                    builder.setTitle("Test API Key Result")
                    if ok and codeOrErr == "OK" then
                        builder.setMessage("API Key is valid and working properly.")
                        service.asyncSpeak("API Key is valid and working properly")
                    else
                        builder.setMessage("API Key test failed. Check your key or internet. (" .. tostring(codeOrErr) .. ")")
                        service.asyncSpeak("API Key is invalid or not working")
                    end
                    builder.setPositiveButton("OK", function()
                        runDelayed(200, function() openApiKeySettingsMenu() end)
                    end)
                    showSafeDialog(builder)
                end
            })
        end
    }).start()
end

local function openCreateApiKeyUrl()
    pcall(function()
        local browserIntent = Intent(Intent.ACTION_VIEW, Uri.parse("https://aistudio.google.com/app/apikey"))
        browserIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(browserIntent)
        service.asyncSpeak("Opening Google AI Studio to create API Key")
    end)
end

openApiKeySettingsMenu = function()
    handler.post(Runnable {
        run = function()
            local currentKey = getGeminiApiKey()
            local statusLabel = (currentKey ~= "") and "API Key Settings (Saved)" or "API Key Settings (Not Set)"
            local menuOptions = { "Set API Key", "Test API Key", "Create API Key" }
            local builder = AlertDialog.Builder(service)
            builder.setTitle(statusLabel)
            builder.setItems(menuOptions, function(dialog, which)
                if which == 0 then openSetApiKeyDialog()
                elseif which == 1 then testSavedApiKey()
                elseif which == 2 then openCreateApiKeyUrl() end
            end)
            builder.setPositiveButton("OK", nil)
            showSafeDialog(builder)
            service.asyncSpeak("API Key Settings")
        end
    })
end

if getGeminiApiKey() == "" then
    openApiKeySettingsMenu()
    return true
end

local editText = service.getEditText()
if not editText then
    service.asyncSpeak("Text box not found")
    return true
end

local function applyPunctuation(text)
    if not text or text == "" then return text end
    local s = text
    s = s:gsub("%s*سوالیہ نشان%s*", "? ")
    s = s:gsub("%s*question mark%s*", "? ")
    s = s:gsub("%s*Question mark%s*", "? ")
    s = s:gsub("%s*فل اسٹاپ%s*", ". ")
    s = s:gsub("%s*ختمہ%s*", ". ")
    s = s:gsub("%s*full stop%s*", ". ")
    s = s:gsub("%s*Full stop%s*", ". ")
    s = s:gsub("%s*کوما%s*", ", ")
    s = s:gsub("%s*comma%s*", ", ")
    s = s:gsub("%s*Comma%s*", ", ")
    s = s:gsub("%s*نئی لائن%s*", "\n")
    s = s:gsub("%s*new line%s*", "\n")
    s = s:gsub("%s*New line%s*", "\n")
    s = s:gsub(" +([%.%,%?])", "%1")
    return s:match("^%s*(.-)%s*$") or s
end

local function getOfflineMoodEmoji(text)
    local s = (text or ""):lower()
    if s:find("مر") or s:find("فوت") or s:find("انتقال") or s:find("وفات") or s:find("موت")
        or s:find("died") or s:find("death") or s:find("passed away") or s:find("mar gaya") or s:find("mar gayi") then
        return " 😭💔"
    elseif s:find("اداس") or s:find("افسوس") or s:find("دکھ") or s:find("بیمار") or s:find("چوٹ")
        or s:find("درد") or s:find("تکلیف") or s:find("رونا") or s:find("رو ") or s:find("ٹوٹ") or s:find("کھو")
        or s:find("sad") or s:find("sorry") or s:find("معذرت") or s:find("pain") or s:find("sick") then
        return " 😢"
    elseif s:find("سالگرہ") or s:find("مبارک") or s:find("mubarak") or s:find("birthday") then
        return " 🎂🎉"
    elseif s:find("شکریہ") or s:find("جزاک") or s:find("shukriya") or s:find("thank") or s:find("دعا") or s:find("dua") then
        return " 🙏🤲"
    elseif s:find("پیار") or s:find("محبت") or s:find("love") or s:find("جان") then
        return " ❤️"
    elseif s:find("ہنسی") or s:find("لطیفہ") or s:find("funny") or s:find("haha") then
        return " 😂"
    elseif s:find("غصہ") or s:find("angry") then
        return " 😡"
    elseif s:find("السلام") or s:find("سلام") or s:find("salam") or s:find("hello") or s:find("hi") then
        return " 👋😊"
    elseif s:find("خوش") or s:find("اچھا") or s:find("اچھی") or s:find("happy") or s:find("good") or s:find("great") then
        return " 😊"
    end
    return ""
end

local function deleteItemFromList(singleKey, listKey, itemToDelete)
    local currentSingle = tostring(prefs.getString(singleKey, ""))
    if currentSingle == itemToDelete then
        prefs.edit().remove(singleKey).apply()
    end
    local raw = tostring(prefs.getString(listKey, ""))
    if raw ~= "" then
        local kept = {}
        for entry in raw:gmatch("[^\n]+") do
            if entry ~= itemToDelete then
                table.insert(kept, entry)
            end
        end
        prefs.edit().putString(listKey, table.concat(kept, "\n")).apply()
    end
end

local function openSavedListDialog(titleText, singleKey, listKey, addLabel, onSelectItem, onAddNew)
    handler.post(Runnable {
        run = function()
            local items = {}
            local seen = {}
            local singleVal = tostring(prefs.getString(singleKey, ""))
            if singleVal ~= "" then
                table.insert(items, singleVal)
                seen[singleVal] = true
            end
            local raw = tostring(prefs.getString(listKey, ""))
            if raw ~= "" then
                for entry in raw:gmatch("[^\n]+") do
                    if entry ~= "" and not seen[entry] then
                        table.insert(items, entry)
                        seen[entry] = true
                    end
                end
            end

            local menuItems = {}
            for _, v in ipairs(items) do
                table.insert(menuItems, v)
            end
            table.insert(menuItems, addLabel)
            if #items > 0 then
                table.insert(menuItems, "Delete an Item")
            end

            local builder = AlertDialog.Builder(service)
            builder.setTitle(titleText)
            builder.setItems(menuItems, function(dialog, which)
                local idx = which + 1
                if idx <= #items then
                    onSelectItem(items[idx])
                elseif menuItems[idx] == addLabel then
                    onAddNew()
                else
                    local delBuilder = AlertDialog.Builder(service)
                    delBuilder.setTitle("Select item to delete")
                    delBuilder.setItems(items, function(d2, w2)
                        local target = items[w2 + 1]
                        deleteItemFromList(singleKey, listKey, target)
                        service.asyncSpeak("Deleted")
                        runDelayed(300, function()
                            openSavedListDialog(titleText, singleKey, listKey, addLabel, onSelectItem, onAddNew)
                        end)
                    end)
                    delBuilder.setNegativeButton("Back", function()
                        runDelayed(200, function()
                            openSavedListDialog(titleText, singleKey, listKey, addLabel, onSelectItem, onAddNew)
                        end)
                    end)
                    showSafeDialog(delBuilder)
                end
            end)
            builder.setNegativeButton("Close", nil)
            showSafeDialog(builder)
            service.asyncSpeak(titleText)
        end
    })
end

local function extractPureDigitsOrUssd(text, keepDashes, normalizePhone)
    local s = " " .. (text or ""):lower() .. " "
    s = s:gsub("double%s+(%w+)", "%1 %1")
    s = s:gsub("triple%s+(%w+)", "%1 %1 %1")
    local numWords = {
        ["صفر"]="0", ["زیرو"]="0", ["zero"]="0", ["oh"]="0", ["o"]="0",
        ["ایک"]="1", ["ون"]="1", ["one"]="1", ["won"]="1",
        ["دو"]="2", ["ٹو"]="2", ["two"]="2", ["to"]="2", ["too"]="2",
        ["تین"]="3", ["تھری"]="3", ["three"]="3", ["tree"]="3", ["free"]="3",
        ["چار"]="4", ["فور"]="4", ["four"]="4", ["for"]="4",
        ["پانچ"]="5", ["فائیو"]="5", ["five"]="5",
        ["چھ"]="6", ["سکس"]="6", ["six"]="6", ["sex"]="6",
        ["سات"]="7", ["سیون"]="7", ["seven"]="7",
        ["آٹھ"]="8", ["ایٹ"]="8", ["eight"]="8", ["ate"]="8",
        ["نو"]="9", ["نائن"]="9", ["nine"]="9",
        ["سٹار"]="*", ["اسٹار"]="*", ["star"]="*",
        ["ہیش"]="#", ["hash"]="#",
        ["ڈیش"]="-", ["dash"]="-"
    }
    for k, v in pairs(numWords) do
        s = s:gsub("%f[%w]" .. k .. "%f[%W]", v)
        s = s:gsub(k, v)
    end
    local pattern = keepDashes and "[^0-9%*#%-]" or "[^0-9%*#]"
    local cleaned = s:gsub(pattern, "")
    if normalizePhone then
        cleaned = normalizePakMobileNumber(cleaned)
    end
    return cleaned
end

local function formatGmailText(spoken)
    local s = spoken:lower()
    s = s:gsub("ایٹ دی ریٹ", "@"):gsub("ایٹ", "@"):gsub("%s+at%s+", "@")
    s = s:gsub("ڈاٹ", "."):gsub("%s+dot%s+", ".")
    s = s:gsub("جی میل", "gmail"):gsub("کوم", "com"):gsub("کام", "com")
    s = s:gsub("%s+", "")
    return s
end

local function openFieldEditorDialog(titleText, singleKey, listKey, modeType)
    handler.post(Runnable {
        run = function()
            local uiCtx = service or context
            local layout = LinearLayout(uiCtx)
            layout.setOrientation(LinearLayout.VERTICAL)
            layout.setPadding(40, 30, 40, 20)

            local inputField = EditText(uiCtx)
            if modeType == "phone" or modeType == "num" or modeType == "cnic" then
                inputField.setInputType(InputType.TYPE_CLASS_PHONE)
            else
                inputField.setInputType(InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS)
            end
            layout.addView(inputField)

            local builder = AlertDialog.Builder(uiCtx)
            builder.setTitle(titleText)
            builder.setView(layout)
            builder.setPositiveButton("Save", function()
                local val = tostring(inputField.getText()):match("^%s*(.-)%s*$") or ""
                if modeType == "phone" then
                    val = normalizePakMobileNumber(val)
                end
                if val ~= "" then
                    prefs.edit().putString(singleKey, val).apply()
                    local raw = tostring(prefs.getString(listKey, ""))
                    local updated = (raw == "") and val or (raw .. "\n" .. val)
                    prefs.edit().putString(listKey, updated).apply()
                    service.asyncSpeak("Saved")
                end
            end)
            builder.setNeutralButton("Voice Input", function()
                if _G.MY_VOICE_REC then pcall(function() _G.MY_VOICE_REC.destroy() end) _G.MY_VOICE_REC = nil end
                local rec = SpeechRecognizer.createSpeechRecognizer(context)
                _G.MY_VOICE_REC = rec
                local intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, "en-US")
                intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, "en-US")
                intent.putExtra(RecognizerIntent.EXTRA_ONLY_RETURN_LANGUAGE_PREFERENCE, true)
                applyNearRangeMicExtras(intent)
                local maxRms = -100
                rec.setRecognitionListener(RecognitionListener {
                    onReadyForSpeech = function()
                        maxRms = -100
                        service.asyncSpeak("Ab bolein")
                    end,
                    onRmsChanged = function(rmsdB)
                        if rmsdB > maxRms then
                            maxRms = rmsdB
                        end
                    end,
                    onResults = function(results)
                        if maxRms < 4.5 then
                            pcall(function() rec.destroy() end)
                            _G.MY_VOICE_REC = nil
                            return
                        end
                        local matches = results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        if matches and matches.size() > 0 then
                            local spoken = tostring(matches.get(0))
                            local formatted = ""
                            if modeType == "phone" then
                                formatted = extractPureDigitsOrUssd(spoken, false, true)
                            elseif modeType == "num" then
                                formatted = extractPureDigitsOrUssd(spoken, false, false)
                            elseif modeType == "cnic" then
                                formatted = extractPureDigitsOrUssd(spoken, true, false)
                            else
                                formatted = formatGmailText(spoken)
                            end
                            if formatted ~= "" then
                                inputField.setText(formatted)
                                prefs.edit().putString(singleKey, formatted).apply()
                                local raw = tostring(prefs.getString(listKey, ""))
                                local updated = (raw == "") and formatted or (raw .. "\n" .. formatted)
                                prefs.edit().putString(listKey, updated).apply()
                                service.asyncSpeak("Saved " .. formatted)
                            else
                                service.asyncSpeak("Sahi samajh nahi aaya")
                            end
                        end
                        pcall(function() rec.destroy() end)
                        _G.MY_VOICE_REC = nil
                    end,
                    onError = function()
                        service.asyncSpeak("Dobara koshish karein")
                        pcall(function() rec.destroy() end)
                        _G.MY_VOICE_REC = nil
                    end
                })
                rec.startListening(intent)
            end)
            builder.setNegativeButton("Cancel", nil)
            showSafeDialog(builder)
            service.asyncSpeak(titleText)
        end
    })
end

local function startDialerVoiceTyping()
    handler.post(Runnable {
        run = function()
            if _G.MY_VOICE_REC then pcall(function() _G.MY_VOICE_REC.destroy() end) _G.MY_VOICE_REC = nil end
            local dialRec = SpeechRecognizer.createSpeechRecognizer(context)
            _G.MY_VOICE_REC = dialRec
            local dialIntent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            dialIntent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            dialIntent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, "en-US")
            dialIntent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, "en-US")
            dialIntent.putExtra(RecognizerIntent.EXTRA_ONLY_RETURN_LANGUAGE_PREFERENCE, true)
            dialIntent.putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
            dialIntent.putExtra("android.speech.extra.SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS", 1800)
            dialIntent.putExtra("android.speech.extra.SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS", 1500)
            dialIntent.putExtra("android.speech.extra.SPEECH_INPUT_MINIMUM_LENGTH_MILLIS", 800)
            local maxRms = -100
            dialRec.setRecognitionListener(RecognitionListener {
                onReadyForSpeech = function()
                    maxRms = -100
                    service.asyncSpeak("Speak number")
                end,
                onRmsChanged = function(rmsdB)
                    if rmsdB > maxRms then
                        maxRms = rmsdB
                    end
                end,
                onResults = function(results)
                    if maxRms < 4.5 then
                        pcall(function() dialRec.destroy() end)
                        _G.MY_VOICE_REC = nil
                        return
                    end
                    local matches = results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    local formatted = ""
                    if matches and matches.size() > 0 then
                        for i = 0, matches.size() - 1 do
                            local candidate = extractPureDigitsOrUssd(tostring(matches.get(i)), false, true)
                            if #candidate == 11 then
                                formatted = candidate
                                break
                            elseif #candidate > #formatted then
                                formatted = candidate
                            end
                        end
                    end
                    if formatted ~= "" then
                        local activeNode = service.getEditText() or editText
                        if activeNode then
                            service.insertText(activeNode, formatted)
                            service.asyncSpeak("Typed, " .. formatted)
                        end
                    else
                        service.asyncSpeak("Number samajh nahi aaya")
                    end
                    pcall(function() dialRec.destroy() end)
                    _G.MY_VOICE_REC = nil
                end,
                onError = function()
                    service.asyncSpeak("Dobara koshish karein")
                    pcall(function() dialRec.destroy() end)
                    _G.MY_VOICE_REC = nil
                end
            })
            dialRec.startListening(dialIntent)
        end
    })
end

local function openDefaultLanguageDialog()
    handler.post(Runnable {
        run = function()
            local currentDef = tostring(prefs.getString("default_lang", "roman"))
            local langKeys = { "roman", "urdu", "english", "arabic" }
            local langLabels = {
                "Roman Urdu" .. (currentDef == "roman" and " (Selected)" or ""),
                "Urdu" .. (currentDef == "urdu" and " (Selected)" or ""),
                "English" .. (currentDef == "english" and " (Selected)" or ""),
                "Arabic" .. (currentDef == "arabic" and " (Selected)" or "")
            }

            local builder = AlertDialog.Builder(service)
            builder.setTitle("Default Language")
            builder.setItems(langLabels, function(dialog, which)
                local chosenKey = langKeys[which + 1]
                prefs.edit().putString("default_lang", chosenKey).apply()
                service.asyncSpeak("Default language set to " .. chosenKey)
            end)
            builder.setNegativeButton("Close", nil)
            showSafeDialog(builder)
            service.asyncSpeak("Default Language")
        end
    })
end

local function openPhoneNumbersMenu()
    openSavedListDialog("Phone Numbers", "saved_phone", "saved_phones_list", "+ Add New Phone Number",
        function(val)
            local activeNode = service.getEditText() or editText
            if activeNode then
                service.insertText(activeNode, val)
                service.asyncSpeak("Typed, " .. val)
            end
        end,
        function()
            openFieldEditorDialog("Enter Phone Number", "saved_phone", "saved_phones_list", "phone")
        end
    )
end

local function openUssdMenu()
    openSavedListDialog("USSD Codes", "saved_ussd", "saved_ussds_list", "+ Add New USSD Code",
        function(val)
            local activeNode = service.getEditText() or editText
            if activeNode then
                service.insertText(activeNode, val)
                service.asyncSpeak("Typed, " .. val)
            end
        end,
        function()
            openFieldEditorDialog("Enter USSD Code", "saved_ussd", "saved_ussds_list", "num")
        end
    )
end

local function openGmailMenu()
    openSavedListDialog("Gmail Addresses", "saved_gmail", "saved_gmails_list", "+ Add New Gmail",
        function(val)
            local activeNode = service.getEditText() or editText
            if activeNode then
                service.insertText(activeNode, val)
                service.asyncSpeak("Typed, " .. val)
            end
        end,
        function()
            openFieldEditorDialog("Enter Gmail Address", "saved_gmail", "saved_gmails_list", "email")
        end
    )
end

local function openCnicMenu()
    openSavedListDialog("CNIC Numbers", "saved_cnic", "saved_cnics_list", "+ Add New CNIC",
        function(val)
            local activeNode = service.getEditText() or editText
            if activeNode then
                service.insertText(activeNode, val)
                service.asyncSpeak("Typed, " .. val)
            end
        end,
        function()
            openFieldEditorDialog("Enter CNIC Number", "saved_cnic", "saved_cnics_list", "cnic")
        end
    )
end

local function openEasyPaisaMenu()
    openSavedListDialog("EasyPaisa PINs", "saved_ep_pin", "saved_ep_pins_list", "+ Add EasyPaisa PIN",
        function(val)
            local activeNode = service.getEditText() or editText
            if activeNode then
                service.insertText(activeNode, val)
                service.asyncSpeak("Typed, " .. val)
            end
        end,
        function()
            openFieldEditorDialog("Enter EasyPaisa PIN", "saved_ep_pin", "saved_ep_pins_list", "num")
        end
    )
end

local function openJazzCashMenu()
    openSavedListDialog("JazzCash PINs", "saved_jc_pin", "saved_jc_pins_list", "+ Add JazzCash PIN",
        function(val)
            local activeNode = service.getEditText() or editText
            if activeNode then
                service.insertText(activeNode, val)
                service.asyncSpeak("Typed, " .. val)
            end
        end,
        function()
            openFieldEditorDialog("Enter JazzCash PIN", "saved_jc_pin", "saved_jc_pins_list", "num")
        end
    )
end

local function openMyDataMenu()
    handler.post(Runnable {
        run = function()
            local options = {
                "Phone Number",
                "USSD Code",
                "Gmail Address",
                "CNIC Number",
                "EasyPaisa PIN",
                "JazzCash PIN",
                "Default Language",
                "API Key Settings"
            }
            local builder = AlertDialog.Builder(service)
            builder.setTitle("My Data")
            builder.setItems(options, function(dialog, which)
                if which == 0 then
                    openPhoneNumbersMenu()
                elseif which == 1 then
                    openUssdMenu()
                elseif which == 2 then
                    openGmailMenu()
                elseif which == 3 then
                    openCnicMenu()
                elseif which == 4 then
                    openEasyPaisaMenu()
                elseif which == 5 then
                    openJazzCashMenu()
                elseif which == 6 then
                    openDefaultLanguageDialog()
                elseif which == 7 then
                    openApiKeySettingsMenu()
                end
            end)
            builder.setNegativeButton("Close", nil)
            showSafeDialog(builder)
            service.asyncSpeak("My Data")
        end
    })
end

local function matchDirectVoiceShortcut(spokenText)
    local clean = (spokenText or ""):gsub("[%p%c]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    local low = clean:lower()

    if low == "api key" or low == "set api key" or low == "api settings" or low == "settings"
        or clean == "اے پی آئی کی" or clean == "سیٹنگ" or clean == "سیٹنگز" then
        openApiKeySettingsMenu()
        return true
    end

    if low == "dialer" or low == "dial" or low == "diler" or low == "dealer" or low == "open dialer"
        or clean == "ڈائلر" or clean == "ڈائل" or clean == "دائلر" or clean == "ڈائلر کھولو" then
        startDialerVoiceTyping()
        return true
    end

    if low == "open" or low == "my data" or low == "mydata" or low == "open data" or low == "open my data"
        or clean == "اوپن" or clean == "مائی ڈیٹا" or clean == "مائ ڈیٹا" or clean == "میرا ڈیٹا" or clean == "ڈیٹا کھولو" or clean == "اوپن ڈیٹا" then
        openMyDataMenu()
        return true
    end

    if low == "numbers" or low == "number" or low == "my numbers" or low == "my number" or low == "phone number" or low == "phone numbers"
        or clean == "نمبرز" or clean == "نمبر" or clean == "مائی نمبرز" or clean == "مائی نمبر" or clean == "میرا نمبر" or clean == "میرے نمبرز" or clean == "فون نمبر" then
        openPhoneNumbersMenu()
        return true
    end

    if low == "gmail" or low == "gmails" or low == "my gmail" or low == "my gmails" or low == "email" or low == "my email" or low == "gmail address" or low == "gmail addresses"
        or clean == "جی میل" or clean == "مائی جی میل" or clean == "میرا جی میل" or clean == "ای میل" then
        openGmailMenu()
        return true
    end

    if low == "easypaisa" or low == "easy paisa" or low == "my easypaisa" or low == "easypaisa pin" or low == "easypaisa pins"
        or clean == "ایزی پیسہ" or clean == "مائی ایزی پیسہ" or clean == "ایزی پیسہ پن" then
        openEasyPaisaMenu()
        return true
    end

    if low == "jazzcash" or low == "jazz cash" or low == "my jazzcash" or low == "jazzcash pin" or low == "jazzcash pins"
        or clean == "جاز کیش" or clean == "مائی جاز کیش" or clean == "جاز کیش پن" then
        openJazzCashMenu()
        return true
    end

    if low == "cnic" or low == "c n i c" or low == "my cnic" or low == "cnic number" or low == "cnic numbers" or low == "id card" or low == "my id card" or low == "nic" or low == "my nic"
        or clean == "شناختی کارڈ" or clean == "سی این آئی سی" or clean == "سی این ائی سی" or clean == "مائی سی این آئی سی" or clean == "مائی سی این ائی سی" or clean == "میرا شناختی کارڈ" or clean == "این آئی سی" or clean == "این ائی سی" or clean == "سینک" then
        openCnicMenu()
        return true
    end

    if low == "ussd" or low == "ussd code" or low == "ussd codes" or low == "my code" or low == "code"
        or clean == "یو ایس ایس ڈی" or clean == "کوڈ" or clean == "کوڈز" or clean == "مائی کوڈ" then
        openUssdMenu()
        return true
    end

    return false
end

local function fetchGeminiAI(promptText)
    local apiKey = getGeminiApiKey()
    if apiKey == "" then return nil end
    local ok, res = pcall(function()
        local urlStr = "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=" .. apiKey
        local conn = URL(urlStr).openConnection()
        conn.setRequestMethod("POST")
        conn.setRequestProperty("Content-Type", "application/json; charset=UTF-8")
        conn.setConnectTimeout(10000)
        conn.setReadTimeout(10000)
        conn.setDoOutput(true)

        local safePrompt = promptText:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", " "):gsub("\r", "")
        local jsonBody = '{"contents":[{"parts":[{"text":"' .. safePrompt .. '"}]}]}'

        local out = conn.getOutputStream()
        local bytes = luajava.bindClass("java.lang.String")(jsonBody).getBytes("UTF-8")
        out.write(bytes)
        out.flush()
        out.close()

        local reader = BufferedReader(InputStreamReader(conn.getInputStream(), "UTF-8"))
        local sb = {}
        local line = reader.readLine()
        while line ~= nil do
            table.insert(sb, tostring(line))
            line = reader.readLine()
        end
        reader.close()

        local orgJson = luajava.bindClass("org.json.JSONObject")
        local root = orgJson(table.concat(sb))
        local candidates = root.getJSONArray("candidates")
        if candidates and candidates.length() > 0 then
            local content = candidates.getJSONObject(0).getJSONObject("content")
            local parts = content.getJSONArray("parts")
            if parts and parts.length() > 0 then
                local reply = tostring(parts.getJSONObject(0).getString("text"))
                reply = reply:match("^%s*(.-)%s*$") or reply
                if reply ~= "" then return reply end
            end
        end
        return nil
    end)
    if ok and res and res ~= "" then return res end
    return nil
end

local function askGeminiQA(questionText, targetLang, addAutoEmoji, isDetailed)
    local emojiNote = addAutoEmoji and " Also add 1 suitable mood emoji at the end of the answer." or " Do NOT add emojis."
    local detailNote = isDetailed
        and "Provide a comprehensive, detailed, and well-explained answer covering all important points clearly in simple paragraphs."
        or "Provide a concise, short, and direct answer (1 to 2 sentences)."
    local prompt = ""
    if targetLang == "ar" then
        prompt = "Translate the user's question into clear Arabic and write the answer in Arabic. " .. detailNote .. " Format strictly starting with: السؤال: [Arabic question] on line 1 and الجواب: [Arabic answer] on line 2." .. emojiNote .. " No markdown, no asterisks, no bullet symbols, no extra commentary. User input: " .. questionText
    elseif targetLang == "en" then
        prompt = "Translate the user's question into clear English and write the answer in English. " .. detailNote .. " Format strictly starting with: Question: [English question] on line 1 and Answer: [English answer] on line 2." .. emojiNote .. " No markdown, no asterisks, no bullet symbols, no extra commentary. User input: " .. questionText
    elseif targetLang == "roman" then
        prompt = "Convert the user's question into clear, natural Pakistani Roman Urdu (written in English alphabet, like 'Pakistan ka darul hukumat kya hai?') and write the answer in clear Pakistani Roman Urdu. " .. detailNote .. " Format strictly starting with: Sawal: [Roman Urdu question] on line 1 and Jawab: [Roman Urdu answer] on line 2." .. emojiNote .. " No Urdu script, no markdown, no asterisks, no bullet symbols, no extra commentary. User input: " .. questionText
    else
        prompt = "Write the user's question in clear Urdu and provide the answer in Urdu. " .. detailNote .. " Format strictly starting with: سوال: [Urdu question] on line 1 and جواب: [Urdu answer] on line 2." .. emojiNote .. " No markdown, no asterisks, no bullet symbols, no extra commentary. User input: " .. questionText
    end
    local aiRes = fetchGeminiAI(prompt)
    if aiRes then return aiRes end
    return "Internet or API Key error. Please check your API Key."
end

local function fetchGoogleTranslate(text, targetLang, addAutoEmoji)
    local langName = (targetLang == "en") and "natural English" or "natural Arabic"
    local emojiInst = addAutoEmoji and " Also append 1 or 2 appropriate mood emojis at the very end based on the sentence tone." or " Do NOT add any extra emojis."
    local aiRes = fetchGeminiAI("Translate the following text into " .. langName .. ", preserving any punctuation marks (.,?)." .. emojiInst .. " Return ONLY the translated text without quotes or explanation: " .. text)
    if aiRes then return aiRes end

    local ok, res = pcall(function()
        local encoded = URLEncoder.encode(text, "UTF-8")
        local urlStr = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=" .. targetLang .. "&dt=t&q=" .. tostring(encoded)
        local conn = URL(urlStr).openConnection()
        conn.setRequestProperty("User-Agent", "Mozilla/5.0")
        conn.setConnectTimeout(3000)
        conn.setReadTimeout(3000)
        local reader = BufferedReader(InputStreamReader(conn.getInputStream(), "UTF-8"))
        local sb = {}
        local line = reader.readLine()
        while line ~= nil do
            table.insert(sb, tostring(line))
            line = reader.readLine()
        end
        reader.close()
        local root = JSONArray(table.concat(sb))
        local sentences = root.getJSONArray(0)
        local parts = {}
        for i = 0, sentences.length() - 1 do
            local seg = sentences.getJSONArray(i)
            if not seg.isNull(0) then
                table.insert(parts, tostring(seg.getString(0)))
            end
        end
        local joined = table.concat(parts, " ")
        if joined ~= "" then return joined end
        return nil
    end)
    if ok and res and res ~= "" then return res end
    return nil
end

local function fetchGoogleRoman(urduText, addAutoEmoji)
    local emojiInst = addAutoEmoji and " Also append 1 or 2 appropriate mood emojis at the very end based on the sentence tone." or " Do NOT add any extra emojis."
    local prompt = "Convert this Urdu text into natural, everyday Pakistani Roman Urdu (like WhatsApp messages, e.g., 'Assalam o Alaikum kya haal hai aap ka'), preserving any punctuation marks (.,?)." .. emojiInst .. " Return ONLY the Roman Urdu text without quotes or explanation: " .. urduText
    local aiRes = fetchGeminiAI(prompt)
    if aiRes then return aiRes end

    local ok, res = pcall(function()
        local encoded = URLEncoder.encode(urduText, "UTF-8")
        local urlStr = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=ur&tl=en&dt=rm&q=" .. tostring(encoded)
        local conn = URL(urlStr).openConnection()
        conn.setRequestProperty("User-Agent", "Mozilla/5.0")
        conn.setConnectTimeout(3000)
        conn.setReadTimeout(3000)
        local reader = BufferedReader(InputStreamReader(conn.getInputStream(), "UTF-8"))
        local sb = {}
        local line = reader.readLine()
        while line ~= nil do
            table.insert(sb, tostring(line))
            line = reader.readLine()
        end
        reader.close()
        local root = JSONArray(table.concat(sb))
        local sentences = root.getJSONArray(0)
        local romanParts = {}
        for i = 0, sentences.length() - 1 do
            local seg = sentences.getJSONArray(i)
            if seg.length() > 3 and not seg.isNull(3) then
                table.insert(romanParts, tostring(seg.getString(3)))
            elseif seg.length() > 2 and not seg.isNull(2) then
                table.insert(romanParts, tostring(seg.getString(2)))
            end
        end
        local joined = table.concat(romanParts, " ")
        if joined ~= "" then return joined end
        return nil
    end)
    if ok and res and res ~= "" then return res end
    return nil
end

local function addAutoEmojiToUrdu(urduText)
    local aiRes = fetchGeminiAI("Append 1 or 2 appropriate mood emojis at the very end of this Urdu text based on its tone, keeping the original Urdu words exact. Return ONLY the Urdu text with the emoji at the end, no explanation: " .. urduText)
    if aiRes then return aiRes end
    return urduText .. getOfflineMoodEmoji(urduText)
end

local function buildSpokenAnnouncement(finalText, hadEmojiCommand)
    local emojiNames = {
        ["😊"] = "Smiling face", ["😂"] = "Laughing face", ["❤️"] = "Red heart",
        ["🙏"] = "Folded hands", ["🤲"] = "Palms up together", ["😢"] = "Crying face",
        ["😞"] = "Sad face", ["😡"] = "Angry face", ["🎂"] = "Birthday cake",
        ["🎉"] = "Party popper", ["👋"] = "Waving hand", ["🌹"] = "Rose",
        ["👍"] = "Thumbs up", ["😍"] = "Heart eyes", ["🥰"] = "Smiling face with hearts",
        ["😭"] = "Loudly crying face", ["💔"] = "Broken heart", ["🔥"] = "Fire",
        ["✨"] = "Sparkles", ["🤖"] = "Robot", ["⚙️"] = "Gear",
        ["🐱"] = "Cat face", ["🐈"] = "Cat"
    }
    local foundNames = {}
    for em, name in pairs(emojiNames) do
        if finalText:find(em, 1, true) then
            table.insert(foundNames, name)
        end
    end
    if #foundNames > 0 then
        return "Typed, emoji " .. table.concat(foundNames, " and ") .. ", " .. finalText
    elseif hadEmojiCommand then
        return "Typed with emoji, " .. finalText
    end
    return "Typed, " .. finalText
end

local romanDict = {
    ["السلام علیکم"]="Assalam o Alaikum", ["وعلیکم السلام"]="Walaikum Assalam",
    ["کیا حال ہے"]="kya haal hai", ["کیسے ہو"]="kaise ho", ["کیسی ہو"]="kaisi ho", ["کیسے ہیں"]="kaise hain",
    ["ٹھیک ہوں"]="theek hoon", ["الحمدللہ"]="Alhamdulillah", ["ماشاءاللہ"]="MashaAllah", ["ان شاء اللہ"]="InshaAllah",
    ["جزاک اللہ"]="JazakAllah", ["اللہ حافظ"]="Allah Hafiz", ["خدا حافظ"]="Khuda Hafiz",
    ["میں"]="main", ["میرا"]="mera", ["میری"]="meri", ["میرے"]="mere",
    ["ہم"]="hum", ["ہمارا"]="hamara", ["ہماری"]="hamari", ["ہمارے"]="hamare",
    ["تم"]="tum", ["تمہارا"]="tumhara", ["تمہاری"]="tumhari", ["تمہارے"]="tumhare",
    ["آپ"]="aap", ["آپ کا"]="aap ka", ["آپ کی"]="aap ki", ["آپ کے"]="aap ke",
    ["وہ"]="woh", ["یہ"]="yeh", ["اس"]="is", ["ان"]="un", ["اپنا"]="apna", ["اپنی"]="apni", ["اپنے"]="apne",
    ["مجھے"]="mujhe", ["مجھ"]="mujh", ["تجھے"]="tujhe", ["اسے"]="usey", ["انہیں"]="unhein", ["ہمیں"]="humein", ["تمہیں"]="tumhein",
    ["ہے"]="hai", ["ہیں"]="hain", ["ہوں"]="hoon", ["ہو"]="ho", ["تھا"]="tha", ["تھی"]="thi", ["تھے"]="the",
    ["نہیں"]="nahi", ["نا"]="na", ["مت"]="mat", ["ہاں"]="haan", ["جی"]="ji",
    ["اور"]="aur", ["لیکن"]="lekin", ["مگر"]="magar", ["بلکہ"]="balkay", ["یا"]="ya",
    ["ابھی"]="abhi", ["اب"]="ab", ["پھر"]="phir", ["بعد"]="baad", ["پہلے"]="pehle",
    ["آج"]="aaj", ["کل"]="kal", ["پرسوں"]="parson", ["صبح"]="subah", ["شام"]="shaam", ["رات"]="raat",
    ["اچھا"]="acha", ["اچھی"]="achi", ["اچھے"]="ache", ["برا"]="bura", ["بری"]="buri",
    ["ٹھیک"]="theek", ["غلط"]="ghalat", ["صحیح"]="sahi", ["بہت"]="bohat", ["بہتر"]="behtar", ["تھوڑا"]="thora", ["زیادہ"]="zyada",
    ["رہے"]="rahe", ["رہی"]="rahi", ["رہا"]="raha", ["جانا"]="jana", ["جا"]="ja", ["آنا"]="aana", ["آ"]="aa",
    ["کرنا"]="karna", ["کر"]="kar", ["کرو"]="karo", ["کرنے"]="karne", ["کرتا"]="karta", ["کرتی"]="karti", ["کرتے"]="karte",
    ["لکھنا"]="likhna", ["لکھنے"]="likhne", ["لکھ"]="likh", ["لکھو"]="likho", ["لکھا"]="likha", ["لکھی"]="likhi",
    ["پڑھنا"]="parhna", ["پڑھنے"]="parhne", ["پڑھ"]="parh", ["پڑھو"]="parho",
    ["بولنا"]="bolna", ["بولنے"]="bolne", ["بول"]="bol", ["بولو"]="bolo", ["بولا"]="bola",
    ["سننا"]="sunna", ["سننے"]="sunne", ["سن"]="sun", ["سنو"]="suno", ["سنا"]="suna",
    ["دیکھنا"]="dekhna", ["دیکھنے"]="dekhne", ["دیکھ"]="dekh", ["دیکھو"]="dekho", ["دیکھا"]="dekha", ["دیکھیں"]="dekhein",
    ["سمجھنا"]="samajhna", ["سمجھ"]="samajh", ["سمجھا"]="samjha", ["سمجھی"]="samajhi",
    ["بتانا"]="batana", ["بتا"]="bata", ["بتاؤ"]="batao", ["بتایا"]="bataya",
    ["بھیجنا"]="bhejna", ["بھیج"]="bhej", ["بھیجو"]="bhejo", ["بھیجا"]="bheja",
    ["ملنا"]="milna", ["مل"]="mil", ["ملو"]="milo", ["ملا"]="mila",
    ["چلنا"]="chalna", ["چل"]="chal", ["چلو"]="chalo", ["چلا"]="chala",
    ["کھانا"]="khana", ["کھا"]="kha", ["کھاؤ"]="khao", ["پینا"]="peena", ["پی"]="pi", ["پیو"]="piyo",
    ["سونا"]="sona", ["سو"]="so", ["سویا"]="soya", ["جاگنا"]="jagna", ["جاگ"]="jaag",
    ["جلدی"]="jaldi", ["دیر"]="der", ["آرام"]="aaram", ["جواب"]="jawab", ["سوال"]="sawal",
    ["اردو"]="urdu", ["انگلش"]="english", ["لفظ"]="lafz", ["ورڈ"]="word", ["پورا"]="poora", ["پوری"]="poori", ["پورے"]="poore",
    ["طریقے"]="tariqe", ["طریقہ"]="tariqa", ["طرح"]="tarah", ["خود"]="khud", ["دو"]="do", ["دے"]="de", ["دیں"]="dein",
    ["کچھ"]="kuch", ["سب"]="sab", ["خاص"]="khaas", ["صاف"]="saaf", ["لگا"]="laga", ["لگ"]="lag",
    ["کا"]="ka", ["کی"]="ki", ["کے"]="ke", ["کو"]="ko", ["سے"]="se", ["پر"]="par", ["تک"]="tak", ["لیے"]="liye", ["ساتھ"]="saath"
}

local function smartTransliterateWord(word)
    if romanDict[word] then return romanDict[word] end
    local charMap = {
        ["آ"]="aa",["ا"]="a",["ب"]="b",["پ"]="p",["ت"]="t",["ٹ"]="t",["ث"]="s",
        ["ج"]="j",["چ"]="ch",["ح"]="h",["خ"]="kh",["د"]="d",["ڈ"]="d",["ذ"]="z",
        ["ر"]="r",["ڑ"]="r",["ز"]="z",["ژ"]="zh",["س"]="s",["ش"]="sh",["ص"]="s",
        ["ض"]="z",["ط"]="t",["ظ"]="z",["ع"]="a",["غ"]="gh",["ف"]="f",["ق"]="q",
        ["ک"]="k",["گ"]="g",["ل"]="l",["م"]="m",["ن"]="n",["ں"]="n",["و"]="o",
        ["ہ"]="h",["ھ"]="h",["ء"]="",["ی"]="i",["ے"]="e",["ئ"]="i",["ؤ"]="o"
    }
    local vowels = { a=true, e=true, i=true, o=true, u=true }
    local chars = {}
    for uchar in word:gmatch("[%z\1-\127\194-\244][\128-\191]*") do table.insert(chars, uchar) end
    local result = {}
    for idx, uchar in ipairs(chars) do
        local mapped = charMap[uchar] or uchar
        if uchar == "و" then mapped = (idx == 1) and "w" or "o"
        elseif uchar == "ی" then mapped = (idx == 1) and "y" or "i" end
        table.insert(result, mapped)
        local nextChar = chars[idx + 1]
        if nextChar and uchar ~= "ھ" and nextChar ~= "ھ" and uchar ~= "ں" and uchar ~= "ء" then
            local currLast = mapped:sub(-1)
            local nextMapped = charMap[nextChar] or nextChar
            local nextFirst = nextMapped:sub(1, 1)
            if currLast ~= "" and nextFirst ~= "" and not vowels[currLast] and not vowels[nextFirst] then
                if nextChar == "ی" or nextChar == "ے" then table.insert(result, "i")
                elseif idx < #chars - 1 or #chars == 2 then table.insert(result, "a") end
            end
        end
    end
    local finalWord = table.concat(result)
    return (finalWord:gsub("aa+", "aa"):gsub("ii+", "i"):gsub("ee+", "ee"):gsub("oo+", "oo"))
end

local function offlineUrduToRoman(text)
    local s = text
    local phrases = {}
    for k in pairs(romanDict) do if k:find(" ") then table.insert(phrases, k) end end
    table.sort(phrases, function(a, b) return #a > #b end)
    for _, p in ipairs(phrases) do s = s:gsub(p, romanDict[p]) end
    local out = {}
    for token in s:gmatch("%S+") do
        if token:match("^[%w%p]+$") then
            table.insert(out, token)
        else
            local lead, core, trail = token:match("^([%p]*)(.-)([%p]*)$")
            if core and core ~= "" then core = smartTransliterateWord(core) end
            table.insert(out, (lead or "") .. (core or "") .. (trail or ""))
        end
    end
    return table.concat(out, " ")
end

local function detectStandaloneDigits(text)
    local s = (text or ""):match("^%s*(.-)%s*$") or ""
    if s == "" then return nil end

    local singleDigitWords = {
        ["صفر"]="0", ["زیرو"]="0", ["zero"]="0",
        ["ایک"]="1", ["ون"]="1", ["one"]="1",
        ["دو"]="2", ["ٹو"]="2", ["two"]="2",
        ["تین"]="3", ["تھری"]="3", ["three"]="3",
        ["چار"]="4", ["فور"]="4", ["four"]="4",
        ["پانچ"]="5", ["فائیو"]="5", ["five"]="5",
        ["چھ"]="6", ["سکس"]="6", ["six"]="6",
        ["سات"]="7", ["سیون"]="7", ["seven"]="7",
        ["آٹھ"]="8", ["ایٹ"]="8", ["eight"]="8",
        ["نو"]="9", ["نائن"]="9", ["nine"]="9",
        ["دس"]="10", ["ٹین"]="10", ["ten"]="10"
    }
    local lowerS = s:lower()
    if singleDigitWords[s] then return singleDigitWords[s] end
    if singleDigitWords[lowerS] then return singleDigitWords[lowerS] end

    local converted = " " .. lowerS .. " "
    local wordToNum = {
        ["صفر"]="0", ["زیرو"]="0", ["zero"]="0",
        ["ایک"]="1", ["ون"]="1", ["one"]="1",
        ["دو"]="2", ["ٹو"]="2", ["two"]="2",
        ["تین"]="3", ["تھری"]="3", ["three"]="3",
        ["چار"]="4", ["فور"]="4", ["four"]="4",
        ["پانچ"]="5", ["فائیو"]="5", ["five"]="5",
        ["چھ"]="6", ["سکس"]="6", ["six"]="6",
        ["سات"]="7", ["سیون"]="7", ["seven"]="7",
        ["آٹھ"]="8", ["ایٹ"]="8", ["eight"]="8",
        ["نو"]="9", ["نائن"]="9", ["nine"]="9",
        ["سٹار"]="*", ["اسٹار"]="*", ["star"]="*",
        ["ہیش"]="#", ["hash"]="#",
        ["ڈیش"]="-", ["dash"]="-"
    }
    for k, v in pairs(wordToNum) do
        converted = converted:gsub("%s+" .. k .. "%s+", " " .. v .. " ")
        converted = converted:gsub(k, v)
    end
    local compact = converted:gsub("%s+", "")
    if compact ~= "" and compact:match("^[0-9%*#%-]+$") then
        return normalizePakMobileNumber(compact)
    end
    return nil
end

local function triggerAutoSendButton()
    local root = service.getRootInActiveWindow()
    if not root then
        service.asyncSpeak("Send button not found")
        return
    end
    local keywords = { "send", "بھیجیں", "بھیجو", "ارسال", "submit", "post" }
    local function findAndClick(node)
        if not node then return false end
        local desc = tostring(node.getContentDescription() or ""):lower()
        local txt = tostring(node.getText() or ""):lower()
        local idName = tostring(node.getViewIdResourceName() or ""):lower()
        for _, kw in ipairs(keywords) do
            if desc:find(kw, 1, true) or txt == kw or idName:find(":id/send", 1, true) then
                if node.isClickable() then
                    node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
                    return true
                else
                    local p = node.getParent()
                    while p do
                        if p.isClickable() then
                            p.performAction(AccessibilityNodeInfo.ACTION_CLICK)
                            return true
                        end
                        p = p.getParent()
                    end
                end
            end
        end
        local count = node.getChildCount()
        for i = 0, count - 1 do
            local child = node.getChild(i)
            if child and findAndClick(child) then
                return true
            end
        end
        return false
    end
    if findAndClick(root) then
        service.asyncSpeak("Sent")
    else
        service.asyncSpeak("Send button not found")
    end
end

local function extractTrailingSend(text)
    local s = text:match("^%s*(.-)%s*$") or ""
    if s == "سینڈ" or s:lower() == "send" then
        return "", true
    end
    if s:find("%s+سینڈ$") then
        local cleaned = s:gsub("%s+سینڈ$", "", 1):match("^%s*(.-)%s*$") or ""
        return cleaned, true
    end
    if s:lower():find("%s+send$") then
        local cleaned = s:sub(1, #s - 5):match("^%s*(.-)%s*$") or ""
        return cleaned, true
    end
    return s, false
end

local function getDefaultQuestionMode(isLong)
    local savedDef = tostring(prefs.getString("default_lang", "roman"))
    if savedDef == "" then savedDef = "roman" end
    local suffix = isLong and "_long" or ""
    if savedDef == "english" then
        return "qa_en" .. suffix
    elseif savedDef == "arabic" then
        return "qa_ar" .. suffix
    elseif savedDef == "urdu" then
        return "qa_ur" .. suffix
    else
        return "qa_roman" .. suffix
    end
end

local function detectCommandAndClean(text)
    local s = text:match("^%s*(.-)%s*$") or ""
    local addAutoEmoji = false

    if s:find("^ایموجی%s+") then
        addAutoEmoji = true
        s = s:gsub("^ایموجی%s+", "", 1):match("^%s*(.-)%s*$") or ""
    elseif s:find("^ای موجی%s+") then
        addAutoEmoji = true
        s = s:gsub("^ای موجی%s+", "", 1):match("^%s*(.-)%s*$") or ""
    elseif s:find("^اے موجی%s+") then
        addAutoEmoji = true
        s = s:gsub("^اے موجی%s+", "", 1):match("^%s*(.-)%s*$") or ""
    elseif s:lower():find("^emoji%s+") then
        addAutoEmoji = true
        s = s:sub(7):match("^%s*(.-)%s*$") or ""
    end

    local lower = s:lower()

    if s:find("^تفصیلی سوال عربی%s+") then
        return "qa_ar_long", (s:gsub("^تفصیلی سوال عربی%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^tafseeli sawal arabi%s+") or lower:find("^detailed question in arabic%s+") then
        local cleaned = s:gsub("^[Tt]afseeli [Ss]awal [Aa]rabi%s+", "", 1):gsub("^[Dd]etailed [Qq]uestion in [Aa]rabic%s+", "", 1)
        return "qa_ar_long", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^تفصیلی سوال انگلش%s+") or s:find("^تفصیلی سوال انگریزی%s+") then
        local cleaned = s:gsub("^تفصیلی سوال انگلش%s+", "", 1):gsub("^تفصیلی سوال انگریزی%s+", "", 1)
        return "qa_en_long", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^tafseeli sawal english%s+") or lower:find("^detailed question in english%s+") then
        local cleaned = s:gsub("^[Tt]afseeli [Ss]awal [Ee]nglish%s+", "", 1):gsub("^[Dd]etailed [Qq]uestion in [Ee]nglish%s+", "", 1)
        return "qa_en_long", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^تفصیلی سوال رومن%s+") then
        return "qa_roman_long", (s:gsub("^تفصیلی سوال رومن%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^tafseeli sawal roman%s+") or lower:find("^detailed question in roman%s+") then
        local cleaned = s:gsub("^[Tt]afseeli [Ss]awal [Rr]oman%s+", "", 1):gsub("^[Dd]etailed [Qq]uestion in [Rr]oman%s+", "", 1)
        return "qa_roman_long", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^تفصیلی سوال اردو%s+") then
        return "qa_ur_long", (s:gsub("^تفصیلی سوال اردو%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^tafseeli sawal urdu%s+") or lower:find("^detailed question in urdu%s+") then
        local cleaned = s:gsub("^[Tt]afseeli [Ss]awal [Uu]rdu%s+", "", 1):gsub("^[Dd]etailed [Qq]uestion in [Uu]rdu%s+", "", 1)
        return "qa_ur_long", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^تفصیلی سوال%s+") then
        return getDefaultQuestionMode(true), (s:gsub("^تفصیلی سوال%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^tafseeli sawal%s+") or lower:find("^detailed question%s+") then
        local cleaned = s:gsub("^[Tt]afseeli [Ss]awal%s+", "", 1):gsub("^[Dd]etailed [Qq]uestion%s+", "", 1)
        return getDefaultQuestionMode(true), (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    end

    if s:find("^مختصر سوال عربی%s+") then
        return "qa_ar", (s:gsub("^مختصر سوال عربی%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^mukhtasar sawal arabi%s+") or lower:find("^short question in arabic%s+") then
        local cleaned = s:gsub("^[Mm]ukhtasar [Ss]awal [Aa]rabi%s+", "", 1):gsub("^[Ss]hort [Qq]uestion in [Aa]rabic%s+", "", 1)
        return "qa_ar", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^مختصر سوال انگلش%s+") or s:find("^مختصر سوال انگریزی%s+") then
        local cleaned = s:gsub("^مختصر سوال انگلش%s+", "", 1):gsub("^مختصر سوال انگریزی%s+", "", 1)
        return "qa_en", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^mukhtasar sawal english%s+") or lower:find("^short question in english%s+") then
        local cleaned = s:gsub("^[Mm]ukhtasar [Ss]awal [Ee]nglish%s+", "", 1):gsub("^[Ss]hort [Qq]uestion in [Ee]nglish%s+", "", 1)
        return "qa_en", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^مختصر سوال رومن%s+") then
        return "qa_roman", (s:gsub("^مختصر سوال رومن%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^mukhtasar sawal roman%s+") or lower:find("^short question in roman%s+") then
        local cleaned = s:gsub("^[Mm]ukhtasar [Ss]awal [Rr]oman%s+", "", 1):gsub("^[Ss]hort [Qq]uestion in [Rr]oman%s+", "", 1)
        return "qa_roman", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^مختصر سوال اردو%s+") then
        return "qa_ur", (s:gsub("^مختصر سوال اردو%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^mukhtasar sawal urdu%s+") or lower:find("^short question in urdu%s+") then
        local cleaned = s:gsub("^[Mm]ukhtasar [Ss]awal [Uu]rdu%s+", "", 1):gsub("^[Ss]hort [Qq]uestion in [Uu]rdu%s+", "", 1)
        return "qa_ur", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^مختصر سوال%s+") then
        return getDefaultQuestionMode(false), (s:gsub("^مختصر سوال%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^mukhtasar sawal%s+") or lower:find("^short question%s+") then
        local cleaned = s:gsub("^[Mm]ukhtasar [Ss]awal%s+", "", 1):gsub("^[Ss]hort [Qq]uestion%s+", "", 1)
        return getDefaultQuestionMode(false), (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    end

    if s:find("^سوال عربی%s+") then
        return "qa_ar", (s:gsub("^سوال عربی%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^sawal arabi%s+") or lower:find("^question in arabic%s+") then
        local cleaned = s:gsub("^[Ss]awal [Aa]rabi%s+", "", 1):gsub("^[Qq]uestion in [Aa]rabic%s+", "", 1)
        return "qa_ar", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^سوال انگلش%s+") or s:find("^سوال انگریزی%s+") then
        local cleaned = s:gsub("^سوال انگلش%s+", "", 1):gsub("^سوال انگریزی%s+", "", 1)
        return "qa_en", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^sawal english%s+") or lower:find("^question in english%s+") then
        local cleaned = s:gsub("^[Ss]awal [Ee]nglish%s+", "", 1):gsub("^[Qq]uestion in [Ee]nglish%s+", "", 1)
        return "qa_en", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^سوال رومن%s+") then
        return "qa_roman", (s:gsub("^سوال رومن%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^sawal roman%s+") or lower:find("^question in roman%s+") then
        local cleaned = s:gsub("^[Ss]awal [Rr]oman%s+", "", 1):gsub("^[Qq]uestion in [Rr]oman%s+", "", 1)
        return "qa_roman", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^سوال اردو%s+") then
        return "qa_ur", (s:gsub("^سوال اردو%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^sawal urdu%s+") or lower:find("^question in urdu%s+") then
        local cleaned = s:gsub("^[Ss]awal [Uu]rdu%s+", "", 1):gsub("^[Qq]uestion in [Uu]rdu%s+", "", 1)
        return "qa_ur", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^سوال%s+") then
        return getDefaultQuestionMode(false), (s:gsub("^سوال%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^sawal%s+") or lower:find("^question%s+") then
        local cleaned = s:gsub("^[Ss]awal%s+", "", 1):gsub("^[Qq]uestion%s+", "", 1)
        return getDefaultQuestionMode(false), (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    end

    if s:find("^اردو%s+") then
        return "urdu", (s:gsub("^اردو%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^urdu%s+") then
        return "urdu", (s:sub(6):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^انگلش%s+") or s:find("^انگریزی%s+") then
        local cleaned = s:gsub("^انگلش%s+", "", 1):gsub("^انگریزی%s+", "", 1)
        return "english", (cleaned:match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^english%s+") then
        return "english", (s:sub(9):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^عربی%s+") then
        return "arabic", (s:gsub("^عربی%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^arabic%s+") then
        return "arabic", (s:sub(8):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif s:find("^رومن%s+") then
        return "roman", (s:gsub("^رومن%s+", "", 1):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    elseif lower:find("^roman%s+") then
        return "roman", (s:sub(7):match("^%s*(.-)%s*$") or ""), addAutoEmoji
    end

    local savedDefault = tostring(prefs.getString("default_lang", "roman"))
    if savedDefault == "" then savedDefault = "roman" end
    return savedDefault, s, addAutoEmoji
end

local function processSpokenText(rawText)
    if not rawText or rawText == "" then return "", false end

    local pureDigits = detectStandaloneDigits(rawText)
    if pureDigits then
        return pureDigits, false
    end

    local mode, cleanInput, addAutoEmoji = detectCommandAndClean(rawText)
    local safeText = applyPunctuation(cleanInput)

    local finalOutput = safeText
    if mode == "qa_ar_long" then
        finalOutput = askGeminiQA(safeText, "ar", addAutoEmoji, true)
    elseif mode == "qa_en_long" then
        finalOutput = askGeminiQA(safeText, "en", addAutoEmoji, true)
    elseif mode == "qa_roman_long" then
        finalOutput = askGeminiQA(safeText, "roman", addAutoEmoji, true)
    elseif mode == "qa_ur_long" then
        finalOutput = askGeminiQA(safeText, "ur", addAutoEmoji, true)
    elseif mode == "qa_ar" then
        finalOutput = askGeminiQA(safeText, "ar", addAutoEmoji, false)
    elseif mode == "qa_en" then
        finalOutput = askGeminiQA(safeText, "en", addAutoEmoji, false)
    elseif mode == "qa_roman" then
        finalOutput = askGeminiQA(safeText, "roman", addAutoEmoji, false)
    elseif mode == "qa_ur" then
        finalOutput = askGeminiQA(safeText, "ur", addAutoEmoji, false)
    elseif mode == "urdu" then
        finalOutput = addAutoEmoji and addAutoEmojiToUrdu(safeText) or safeText
    elseif mode == "english" then
        finalOutput = fetchGoogleTranslate(safeText, "en", addAutoEmoji) or safeText
    elseif mode == "arabic" then
        finalOutput = fetchGoogleTranslate(safeText, "ar", addAutoEmoji) or safeText
    else
        local romanRes = fetchGoogleRoman(safeText, addAutoEmoji)
        if romanRes then
            finalOutput = romanRes
        else
            local offlineRes = offlineUrduToRoman(safeText)
            finalOutput = addAutoEmoji and (offlineRes .. getOfflineMoodEmoji(safeText)) or offlineRes
        end
    end

    finalOutput = finalOutput:gsub(" +", " "):match("^%s*(.-)%s*$") or finalOutput
    return finalOutput, addAutoEmoji
end

local recognizer = SpeechRecognizer.createSpeechRecognizer(context)
_G.MY_VOICE_REC = recognizer

local intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ur-PK")
applyNearRangeMicExtras(intent)

local mainMaxRms = -100

recognizer.setRecognitionListener(RecognitionListener {
    onReadyForSpeech = function()
        mainMaxRms = -100
        service.asyncSpeak("Bolein")
    end,
    onRmsChanged = function(rmsdB)
        if rmsdB > mainMaxRms then
            mainMaxRms = rmsdB
        end
    end,
    onResults = function(results)
        if mainMaxRms < 4.5 then
            pcall(function() recognizer.destroy() end)
            _G.MY_VOICE_REC = nil
            return
        end
        local matches = results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
        if matches and matches.size() > 0 then
            local spoken = tostring(matches.get(0)):match("^%s*(.-)%s*$") or ""
            if not matchDirectVoiceShortcut(spoken) then
                local textWithoutSend, shouldSend = extractTrailingSend(spoken)
                if textWithoutSend == "" and shouldSend then
                    triggerAutoSendButton()
                else
                    luajava.newInstance("java.lang.Thread", Runnable {
                        run = function()
                            local finalOutput, hadEmoji = processSpokenText(textWithoutSend)
                            handler.post(Runnable {
                                run = function()
                                    local activeNode = service.getEditText() or editText
                                    if activeNode then
                                        service.insertText(activeNode, finalOutput)
                                        local announce = buildSpokenAnnouncement(finalOutput, hadEmoji)
                                        service.asyncSpeak(announce)
                                        if shouldSend then
                                            runDelayed(600, function()
                                                triggerAutoSendButton()
                                            end)
                                        end
                                    end
                                end
                            })
                        end
                    }).start()
                end
            end
        end
        pcall(function() recognizer.destroy() end)
        _G.MY_VOICE_REC = nil
    end,
    onError = function()
        service.asyncSpeak("Dobara koshish karein")
        pcall(function() recognizer.destroy() end)
        _G.MY_VOICE_REC = nil
    end
})

recognizer.startListening(intent)
return true