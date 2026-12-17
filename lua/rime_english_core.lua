-- 英文模式核心逻辑（借鉴 rime-english，适配 rime-ice）
-- 仅在 ascii_mode=1（Ａ）时接管英文输入，中文模式完全透传。
-- 由 lua_processor@*rime_english_processor、lua_segmentor@*rime_english_segmentor、
-- lua_filter@*rime_english_filter 共同 require 本模块，共享同一份状态。

local SENTINEL = "\238\128\128" -- U+E000，在 rime_english.dict.yaml 的释义列前添加，用于识别本词典的候选
local MAX_CANDIDATES = 80 -- 限制一次取出的候选数量，避免单字母输入时遍历数万词条导致卡顿

local state = {
  preedit = {},
  cands = {},
  changing = false,
  configured = false,
}

local function ensure_config(env)
  if state.configured then return end
  local schema = env.engine.schema
  local config = schema.config
  state.configured = true

  state.page_size = schema.page_size or 8

  local function get_en_config(key)
    local value = config:get_string("rime_english/" .. key)
    if not value or value == "" then
      value = config:get_string("translator/" .. key)
    end
    return value
  end

  local wildcard = get_en_config("wildcard")
  if not wildcard or wildcard == "" then wildcard = "*?" end
  local used_punct = get_en_config("used_punct")
  if not used_punct or used_punct == "" then used_punct = "-.'" end

  wildcard = wildcard:gsub("[^%p]", ""):sub(1, 2)
  state.wildcard = {
    t = wildcard,
    m = (wildcard .. " "):sub(1, 1),
    o = wildcard:sub(2, 2),
    p = "([" .. (wildcard == "" and "%s" or wildcard:gsub("(%p)", "%%%1")) .. "])",
  }
  state.used_punct = used_punct:gsub("[^%p]", ""):gsub(state.wildcard.p, "") or ""

  state.show_prompt = config:get_bool("rime_english/show_prompt") or config:get_bool("translator/show_prompt") or false
end

local M = {}

function M.init(env)
  ensure_config(env)
  env.kRejected, env.kAccepted, env.kNoop = 0, 1, 2
  env.kPair = {
    ["Release+Shift_L"] = "Shift+Shift_L",
    ["Release+Shift_R"] = "Shift+Shift_R",
    ["Lock+Release+Control_L"] = "Lock+Control+Control_L",
    ["Lock+Release+Control_R"] = "Lock+Control+Control_R",
    ["Lock+Release+Shift_L"] = "Shift+Lock+Shift_L",
    ["Lock+Release+Shift_R"] = "Shift+Lock+Shift_R",
    ["Release+Control_L"] = "Control+Control_L",
    ["Release+Control_R"] = "Control+Control_R",
  }
end

function M.processor(key, env)
  local engine = env.engine
  local context = engine.context
  local composition = context.composition
  local segment = composition:back()

  local input = context.input
  local caret_pos = context.caret_pos
  local has_menu = context:has_menu()
  local is_composing = context:is_composing()

  local keycode = key.keycode
  local keychar = string.format("%c", keycode) -- 不能使用 string.char(keycode)
  local keyrepr = key:repr()

  if context:get_option("ascii_mode") then
    local candidate_count, candidate, index
    local wildcard = state.wildcard
    local preedit = state.preedit
    local cands = state.cands

    local num_selection = context:get_option("num_selection")
    local fold_comments = context:get_option("fold_comments")

    if env.kPair[keyrepr] then
      return env.kPair[keyrepr] == env.keyrepr and env.kNoop or env.kAccepted
    else
      env.keyrepr = keyrepr
    end

    if key:release() or key:super() then return env.kNoop end

    if key:alt() then
      -- 右 Alt / Option 切换释义展开/叠起（兼容 HHKB 等没有右 Ctrl 的键盘）
      if has_menu and not key:ctrl() and keyrepr:match("Alt_R$") then
        context:set_option("fold_comments", not fold_comments)
        return env.kAccepted
      end
      return env.kNoop
    end

    if key:ctrl() then
      if (keyrepr == "Control+Control_L" or keyrepr == "Lock+Control+Control_L") and has_menu then
        context:set_option("num_selection", not num_selection)
        return env.kAccepted
      elseif (keyrepr == "Control+Control_R" or keyrepr == "Lock+Control+Control_R") and has_menu then
        context:set_option("fold_comments", not fold_comments)
        return env.kAccepted
      end
      return env.kNoop
    end

    if (keycode >= 0x41 and keycode <= 0x5a) or (keycode >= 0x61 and keycode <= 0x7a) then
      context:push_input(keychar)
      return env.kAccepted
    end

    if not is_composing then return env.kNoop end

    if keycode >= 0x30 and keycode <= 0x39 or keyrepr:match("^KP_%d$") ~= nil or keyrepr:match("^Lock%+KP_%d$") ~= nil then
      keychar = keyrepr:sub(-1)
    elseif (keycode >= 0x21 and keycode <= 0x2f) or (keycode >= 0x3a and keycode <= 0x40) or (keycode >= 0x5b and keycode <= 0x60) or (keycode >= 0x7b and keycode <= 0x7e) then
    elseif keycode == 0x20 then
    elseif keyrepr == "Return" or keyrepr == "Lock+Return" then
      keychar = ""
    elseif keyrepr == "Tab" or keyrepr == "Shift+Tab" or keyrepr == "Lock+Tab" or keyrepr == "Shift+Lock+Tab" then
      keychar = "\t"
    elseif keyrepr == "Down" or keyrepr == "Next" or keyrepr == "Lock+Down" or keyrepr == "Lock+Next" then
      if has_menu then
        index = segment.selected_index + ((keyrepr == "Down" or keyrepr == "Lock+Down") and 1 or state.page_size)
        candidate_count = segment.menu:candidate_count()
        if index >= candidate_count and candidate_count % state.page_size == 0 then
          candidate_count = segment.menu:prepare(candidate_count + state.page_size)
        end
        segment.selected_index = math.min(index, candidate_count - 1)
      end
      return env.kAccepted
    elseif keyrepr == "Up" or keyrepr == "Page_Up" or keyrepr == "Lock+Up" or keyrepr == "Lock+Page_Up" then
      if has_menu then
        segment.selected_index = math.max(segment.selected_index - ((keyrepr == "Up" or keyrepr == "Lock+Up") and 1 or state.page_size), 0)
      end
      return env.kAccepted
    elseif keyrepr == "Lock+End" then
      if has_menu then context.caret_pos = input:len() end
      return env.kAccepted
    elseif keyrepr == "Lock+Home" then
      if has_menu and segment.selected_index ~= 0 then segment.selected_index = 0 else context.caret_pos = 0 end
      return env.kAccepted
    elseif keyrepr == "Lock+BackSpace" then
      context:pop_input(1)
      return env.kAccepted
    elseif keyrepr == "Lock+Delete" then
      context:delete_input(1)
      return env.kAccepted
    elseif keyrepr == "Lock+Escape" then
      context:clear()
      return env.kAccepted
    elseif keyrepr == "Lock+Left" then
      context.caret_pos = caret_pos - 1
      return env.kAccepted
    elseif keyrepr == "Lock+Right" then
      context.caret_pos = caret_pos == input:len() and 0 or caret_pos + 1
      return env.kAccepted
    else
      return env.kNoop
    end

    if has_menu then
      index = tonumber(keychar)
      if index and num_selection then
        index = math.floor(segment.selected_index / state.page_size) * state.page_size + (index + 9) % 10
        if index >= segment.menu:candidate_count() then return env.kAccepted else keychar = "" end
        candidate = segment:get_candidate_at(index)
      else
        if segment.selected_index == 0 and keychar ~= "" then
          if wildcard.t:find(keychar, 1, 1) then
            context:push_input(keychar)
            return env.kAccepted
          elseif state.used_punct:find(keychar, 1, 1) then
            local pattern = preedit.p:sub(1, -6) .. "%" .. keychar .. preedit.p:sub(-5)
            for _, cand in ipairs(cands) do
              if cand.text:lower():match(pattern) then
                context:push_input(keychar)
                return env.kAccepted
              end
            end
          end
        end
        candidate = segment:get_selected_candidate()
      end
      engine:commit_text(candidate.type .. keychar)
    else
      engine:commit_text(input:sub(1, caret_pos) .. keychar)
    end
    context.input = input:sub(caret_pos + 1, -1)
    return env.kAccepted
  end
  return env.kNoop
end

function M.segmentor(segmentation, env)
  ensure_config(env)
  local context = env.engine.context
  if context:get_option("ascii_mode") and not state.changing then
    local preedit = state.preedit
    local wildcard = state.wildcard
    preedit.t = segmentation.input
    preedit.l = preedit.t:lower()
    preedit.s = preedit.t:len()
    preedit.a = {{"", string.lower}}
    preedit.p = "^" .. (preedit.t .. wildcard.m):gsub("(.-(%a?)[^%a]-)" .. wildcard.p,
      function(a, b, c)
        if b ~= "" then
          preedit.a[#preedit.a][2] = b:lower() == b and string.lower or string.upper
        elseif #preedit.a == 1 then
          preedit.a[1][1] = preedit.a[1][1] .. a .. c
          return (a .. c):gsub("(%p)", "%%%1")
        end
        preedit.a[#preedit.a][1] = preedit.a[#preedit.a][1] .. a
        table.insert(preedit.a, {"", preedit.a[#preedit.a][2]})
        return a:gsub("(%p)", "%%%1") .. (c == wildcard.m and "(.-)" or "(.?)")
      end):lower() .. "$"
    preedit.w = #preedit.a > 2
    segmentation.input = preedit.l
  end
  return true
end

function M.filter(input, env)
  ensure_config(env)
  local context = env.engine.context
  local schema = env.engine.schema
  local composition = context.composition
  local segment = composition:back()
  local ascii = context:get_option("ascii_mode")

  if state.changing then
    state.changing = false
    if ascii then return end
  end

  if not ascii then
    -- 中文模式下过滤掉 rime_english 词典的候选，完全不改变 rime-ice 原有候选
    for cand in input:iter() do
      if type(cand.text) ~= "string" or cand.text:sub(1, #SENTINEL) ~= SENTINEL then
        yield(cand)
      end
    end
    return
  end

  local preedit = state.preedit
  local wildcard = state.wildcard
  local page_size = state.page_size
  local num_selection = context:get_option("num_selection")
  local fold_comments = context:get_option("fold_comments")
  local separator = fold_comments and "  " or "|"
  local prevcand = {text = preedit.t or "", comment = " "}
  local selected = context:get_preedit()
  local newcand = {start = selected.sel_start, _end = selected.sel_end}
  local candcount = 0

  if preedit.w then
    prevcand.comment = (preedit.t or ""):sub(-1):find(wildcard.p) and " " or ""
  else
    state.cands = {}
    local cands = state.cands
    for cand in input:iter() do
      local raw = cand.text
      if type(raw) == "string" and raw:sub(1, #SENTINEL) == SENTINEL then
        table.insert(cands, {
          text = (preedit.t or "") .. ((cand.comment or ""):sub(2)),
          comment = raw:sub(#SENTINEL + 1),
          index = #cands,
        })
        if #cands >= MAX_CANDIDATES then break end
      end
    end
    if #cands ~= 0 then
      table.sort(cands, function(a, b)
        return a.text:lower() == b.text:lower() and a.index < b.index or a.text:lower() < b.text:lower()
      end)
      table.insert(cands, {text = ""})
      prevcand.comment = cands[1].text:lower() ~= preedit.l and " " or ""
    end
  end

  if state.show_prompt and context.caret_pos == context.input:len() then
    local prompt = (wildcard.t == "" and "" or "通配符 " .. wildcard.t .. " · ")
      .. "左 Ctrl 数字选词：" .. (num_selection and "开" or "关")
      .. " · 右 Alt 释义：" .. (fold_comments and "叠起" or "展开")
    segment.prompt = "                " .. prompt
  else
    segment.prompt = ""
  end

  for _, cand in pairs(state.cands) do
    local text = ""
    cand.text:lower():gsub(preedit.p, function(...)
      for a, b in ipairs({...}) do
        text = text .. preedit.a[a][1] .. preedit.a[a][2](b)
      end
      return text
    end)
    if text ~= "" or cand.text == "" then
      for comment in prevcand.comment:gsub("\\n", separator):gmatch("[^|]+") do
        candcount = candcount + 1
        newcand = Candidate(
          prevcand.text,
          newcand.start,
          newcand._end,
          (newcand.type == prevcand.text and candcount % page_size ~= 1) and "" or prevcand.text,
          " " .. comment
        )
        newcand.preedit = preedit.t
        yield(newcand)
      end
      prevcand = {text = text, comment = cand.comment or ""}
    end
  end

  if candcount == 0 then
    state.changing = true -- 避免进入死循环
    context:refresh_non_confirmed_composition() -- 无匹配单词，将 segmentation.input 还原为 preedit
  end
end

return M
