--[[ Auto HDR Merge (v1)
Groups the 5-star photos in the current view into bracket sets (by capture
time) and runs Lightroom's headless HDR merge (Ctrl+Shift+H) on each set.
Lightroom's SDK can't call Photo Merge itself, so the plugin selects each set
and sends the shortcut through macOS System Events.
Headless merge reuses the LAST settings you chose in the HDR Merge dialog.
Sets that already have a "-HDR.dng" next to them are skipped, so a stopped run
can simply be started again. ]]

local LrApplication     = import 'LrApplication'
local LrApplicationView = import 'LrApplicationView'
local LrTasks           = import 'LrTasks'
local LrDialogs         = import 'LrDialogs'
local LrFileUtils       = import 'LrFileUtils'
local LrPathUtils       = import 'LrPathUtils'
local LrFunctionContext = import 'LrFunctionContext'
local LrProgressScope   = import 'LrProgressScope'
local LrDate            = import 'LrDate'
local LrView            = import 'LrView'
local LrBinding         = import 'LrBinding'

local BUNDLE = 'com.adobe.LightroomClassicCC7'
-- Headless HDR merge shortcut: Control+Shift+H on Mac
local KEYSTROKE = [[osascript -e 'tell application id "]] .. BUNDLE ..
  [[" to activate' -e 'delay 0.5' -e 'tell application "System Events" to keystroke "h" using {control down, shift down}']]

local function base(path) return LrPathUtils.removeExtension(LrPathUtils.leafName(path)) end

local function existingHdr(item)
  local dir, b = LrPathUtils.parent(item.path), base(item.path)
  for _, suf in ipairs({ '-HDR.dng', '-HDR-2.dng', '-HDR-3.dng' }) do
    local p = LrPathUtils.child(dir, b .. suf)
    if LrFileUtils.exists(p) then return p end
  end
end

local function setHdr(set)
  for _, it in ipairs(set) do
    local p = existingHdr(it)
    if p then return p end
  end
end

-- A chunk is a real bracket set if it fits in maxSpan seconds, has at least 3
-- different exposures, and its neighbours aren't closer than its own shots.
local function validSet(list, i, size, maxSpan)
  local first, last = list[i], list[i + size - 1]
  local seen, n, maxGap = {}, 0, 0
  for k = i, i + size - 1 do
    local it = list[k]
    local key = tostring(it.ev) .. '/' .. tostring(it.ss)
    if not seen[key] then seen[key] = true; n = n + 1 end
    if k > i and it.t and list[k - 1].t then maxGap = math.max(maxGap, it.t - list[k - 1].t) end
  end
  if n < 3 then return false end
  if first.t and last.t then
    if last.t - first.t > maxSpan then return false end
    local before, after = list[i - 1], list[i + size]
    if after and after.t and (after.t - last.t) < maxGap then return false end
    if before and before.t and (first.t - before.t) < maxGap then return false end
  end
  return true
end


-- Talks to the HDR Merge Preview window (if Lightroom opened it instead of a
-- headless merge). mode "check" -> "open"/"none"; mode "press" -> presses Merge.
local function previewWindow(mode)
  local tmp = LrPathUtils.child(LrPathUtils.getStandardFilePath('temp'), 'autohdr-press.txt')
  LrTasks.execute('osascript "' .. LrPathUtils.child(_PLUGIN.path, 'press-merge.applescript') .. '" ' .. mode .. ' > "' .. tmp .. '" 2>&1')
  local r = LrFileUtils.readFile(tmp) or ''
  if string.find(r, 'pressed', 1, true) then return 'pressed' end
  if string.find(r, 'open', 1, true) then return 'open' end
  if string.find(r, 'waiting', 1, true) then return 'waiting' end
  return 'none'
end

-- True once the file exists, is in the catalog and its size has stopped changing.
local function mergeFinished(catalog, path, lastSize)
  if not catalog:findPhotoByPath(path) then return false, nil end
  local attr = LrFileUtils.fileAttributes(path)
  local size = attr and attr.fileSize
  return (size ~= nil and size == lastSize), size
end

local function photosOf(set)
  local out = {}
  for _, it in ipairs(set) do out[#out + 1] = it.photo end
  return out
end

local function run(context)
  local catalog = LrApplication.activeCatalog()
  local props = LrBinding.makePropertyTable(context)
  props.size, props.maxSpan, props.timeout = 5, 15, 300
  props.settle, props.pause = 4, 3

  local f = LrView.osFactory()
  local ui = f:column {
    bind_to_object = props, spacing = f:control_spacing(),
    f:static_text { title = 'Uses the 5-star photos in the current folder/collection\n(or only the selected ones, if you selected 2 or more).' },
    f:row { f:static_text { title = 'Photos per HDR set:', width = 200 },
            f:edit_field { value = LrView.bind 'size', min = 2, max = 9, precision = 0, width_in_digits = 3 } },
    f:row { f:static_text { title = 'Max seconds from first to last shot:', width = 200 },
            f:edit_field { value = LrView.bind 'maxSpan', min = 1, max = 600, precision = 0, width_in_digits = 4 } },
    f:row { f:static_text { title = 'Max seconds to wait per merge:', width = 200 },
            f:edit_field { value = LrView.bind 'timeout', min = 30, max = 3600, precision = 0, width_in_digits = 4 } },
    f:row { f:static_text { title = 'Seconds before pressing Merge:', width = 200 },
            f:edit_field { value = LrView.bind 'settle', min = 0, max = 120, precision = 0, width_in_digits = 4 } },
    f:row { f:static_text { title = 'Pause between sets (seconds):', width = 200 },
            f:edit_field { value = LrView.bind 'pause', min = 0, max = 120, precision = 0, width_in_digits = 4 } },
  }
  if LrDialogs.presentModalDialog { title = 'Auto HDR Merge', contents = ui, actionVerb = 'Find sets' } ~= 'ok' then return end
  local size, maxSpan, timeout = props.size, props.maxSpan, props.timeout
  local settle, pause = props.settle, props.pause

  local target = catalog:getMultipleSelectedOrAllPhotos()
  local raw = catalog:batchGetRawMetadata(target,
    { 'rating', 'path', 'dateTimeOriginal', 'dateTime', 'exposureBias', 'shutterSpeed', 'isVirtualCopy', 'isInStackInFolder' })

  local list, stacked = {}, 0
  for _, p in ipairs(target) do
    local m = raw[p]
    -- Photos already in a stack are left alone: Lightroom stacks each HDR
    -- with its sources, so a stacked photo has already been merged.
    if m and m.rating == 5 and m.isInStackInFolder then stacked = stacked + 1 end
    if m and m.rating == 5 and not m.isVirtualCopy and not m.isInStackInFolder
       and not string.find(m.path, '%-HDR[%-%d]*%.dng$') then
      list[#list + 1] = { photo = p, path = m.path, t = m.dateTimeOriginal or m.dateTime,
                          ev = m.exposureBias, ss = m.shutterSpeed }
    end
  end
  table.sort(list, function(a, b)
    if a.t and b.t and a.t ~= b.t then return a.t < b.t end
    return a.path < b.path
  end)
  if #list == 0 then
    LrDialogs.message('Auto HDR Merge', stacked > 0 and 'All 5-star photos here are already stacked (merged).' or 'No 5-star photos in the current view.', 'info'); return
  end

  local sets, skipped, done = {}, {}, 0
  local i = 1
  while i <= #list do
    if i + size - 1 <= #list and validSet(list, i, size, maxSpan) then
      local set = {}
      for k = i, i + size - 1 do set[#set + 1] = list[k] end
      if setHdr(set) then done = done + 1 else sets[#sets + 1] = set end
      i = i + size
    else
      skipped[#skipped + 1] = list[i]; i = i + 1
    end
  end

  local msg = string.format('%d five-star photos (plus %d already in stacks, left alone).\n%d sets to merge, %d already merged, %d photos skipped.',
    #list, stacked, #sets, done, #skipped)
  if #skipped > 0 then
    local names = {}
    for k = 1, math.min(#skipped, 12) do names[#names + 1] = LrPathUtils.leafName(skipped[k].path) end
    msg = msg .. '\n\nSkipped (didn\'t fit a clean set):\n' .. table.concat(names, ', ') .. (#skipped > 12 and ', ...' or '')
  end
  msg = msg .. '\n\n"Review first" makes an "Auto HDR" collection for each set so you can check the grouping.'

  local choice = LrDialogs.confirm('Auto HDR Merge', msg, 'Merge ' .. #sets .. ' sets', 'Cancel', 'Review first')
  if choice == 'cancel' or #sets == 0 then return end

  -- 1) PLAN: one collection per set, so every set is known up front.
  local cols = {}
  catalog:withWriteAccessDo('Auto HDR plan', function()
    local cs = catalog:createCollectionSet('Auto HDR', nil, true)
    for n, set in ipairs(sets) do
      local c = catalog:createCollection(string.format('Set %03d - %s', n, base(set[1].path)), cs, true)
      pcall(function() c:removeAllPhotos() end)
      c:addPhotos(photosOf(set))
      cols[n] = c
    end
    if #skipped > 0 then
      local c = catalog:createCollection('Skipped', cs, true)
      pcall(function() c:removeAllPhotos() end)
      c:addPhotos(photosOf(skipped))
    end
  end)
  if choice == 'other' then
    LrDialogs.message('Auto HDR Merge', 'Each set is now a collection under "Auto HDR".\nGo back to the original folder and run this again to merge.', 'info')
    return
  end

  -- True only when Lightroom's selection is exactly this set's photos.
  local function selectionIs(set)
    local t = catalog:getTargetPhotos()
    if #t ~= #set then return false end
    local want = {}
    for _, it in ipairs(set) do want[it.photo.localIdentifier] = true end
    for _, p in ipairs(t) do
      if not want[p.localIdentifier] then return false end
    end
    return true
  end

  local function selectSet(set)
    local photos = photosOf(set)
    for _ = 1, 3 do
      pcall(function() LrApplicationView.showView('grid') end)
      catalog:setSelectedPhotos(photos[1], photos)
      for _ = 1, 10 do
        LrTasks.sleep(0.5)
        if selectionIs(set) then return true end
      end
    end
    return false
  end

  local progress = LrProgressScope { title = 'Auto HDR Merge', functionContext = context }
  local merged, stopMsg = 0, nil

  -- 2) MERGE one set at a time: confirm the selection, merge, wait until the
  -- HDR is fully written and in the catalog, then file it in the set's collection.
  local function mergeOne(item)
    local set = item.set
    if setHdr(set) then return true end
    if not selectSet(set) then return false, 'its photos could not be selected' end
    LrTasks.sleep(1)
    if not selectionIs(set) then return false, 'the selection changed before merging' end
    if LrTasks.execute(KEYSTROKE) ~= 0 then
      stopMsg = 'macOS blocked the keyboard shortcut.\nAllow Lightroom Classic in System Settings > Privacy & Security > Accessibility (and Automation > System Events), then run again.'
      return false, 'blocked'
    end
    local start, out, done, size = LrDate.currentTime(), nil, false, nil
    local seenAt, pressedAt = nil, nil
    repeat
      LrTasks.sleep(1)
      local now = LrDate.currentTime()
      out = out or setHdr(set)
      if out then
        done, size = mergeFinished(catalog, out, size)
      elseif not pressedAt or (now - pressedAt) > 15 then
        if previewWindow('check') == 'open' then
          seenAt = seenAt or now
          if (now - seenAt) >= settle and previewWindow('press') == 'pressed' then pressedAt = now; seenAt = nil end
        else
          seenAt = nil
        end
      end
    until done or progress:isCanceled() or (LrDate.currentTime() - start) > timeout
    if not done then return false, 'no HDR appeared in time' end
    local hdr = catalog:findPhotoByPath(out)
    if hdr then
      catalog:withWriteAccessDo('Auto HDR file result', function() cols[item.n]:addPhotos({ hdr }) end)
    end
    return true
  end

  local function pass(list, label)
    local fails = {}
    for i, item in ipairs(list) do
      if progress:isCanceled() or stopMsg then break end
      progress:setCaption(string.format('%s: set %d of %d (%s)', label, i, #list, base(item.set[1].path)))
      progress:setPortionComplete(i - 1, #list)
      local ok, why = mergeOne(item)
      if ok then
        merged = merged + 1
        LrTasks.sleep(pause)
      else
        item.why = why
        fails[#fails + 1] = item
      end
    end
    return fails
  end

  LrApplicationView.switchToModule('library')
  local list = {}
  for n, set in ipairs(sets) do list[#list + 1] = { set = set, n = n } end
  local fails = pass(list, 'Merging')
  -- 3) CLEAN-UP: retry anything that didn't get an HDR.
  if #fails > 0 and not progress:isCanceled() and not stopMsg then
    fails = pass(fails, 'Retrying')
  end
  progress:done()

  if stopMsg then LrDialogs.message('Auto HDR Merge stopped', stopMsg, 'warning') end
  local summary = string.format('Merged %d of %d sets.', merged, #sets)
  if #fails > 0 then
    local names = {}
    for _, f in ipairs(fails) do
      names[#names + 1] = string.format('Set %03d (%s): %s', f.n, base(f.set[1].path), f.why or 'not merged')
    end
    summary = summary .. '\n\nNot merged (run again to retry):\n' .. table.concat(names, '\n')
  end
  LrDialogs.message('Auto HDR Merge', summary, 'info')
end

LrFunctionContext.postAsyncTaskWithContext('AutoHDR', function(context)
  LrDialogs.attachErrorDialogToFunctionContext(context)
  run(context)
end)
