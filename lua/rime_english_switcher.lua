-- 英文模式（ECDICT）独立快捷键切换
--
-- 默认中文模式（rime_ice）保持 rime-ice 原有逻辑不变：
--   - Shift / CapsLock 仍然只是切换 rime-ice 自带的 ascii_mode（Ａ）
--   - 不会自动进入 rime_english
--
-- 使用 Ctrl+Shift+E 在 rime_ice 与 rime_english 之间直接切换：
--   - 中文模式按下：进入纯英文 ECDICT 模式（rime_english）
--   - 英文模式按下：回到中文模式（rime_ice），并退出 ascii_mode
--
-- 英文模式下 Shift/CapsLock 不再负责退出，避免和大小写输入冲突。

local HOTKEY_CODES = { [0x45] = true, [0x65] = true } -- E / e

local M = {}

function M.init(env)
end

function M.func(key, env)
  if key:release() then return 2 end
  if key:ctrl() and key:shift() and not key:alt() and not key:super() then
    if not HOTKEY_CODES[key.keycode] then return 2 end
    local engine = env.engine
    local context = engine.context
    local sid = engine.schema.schema_id
    if sid == "rime_ice" then
      engine:apply_schema(Schema("rime_english"))
      return 1
    elseif sid == "rime_english" then
      if context:get_option("ascii_mode") then
        context:set_option("ascii_mode", false)
      end
      engine:apply_schema(Schema("rime_ice"))
      return 1
    end
  end
  return 2 -- kNoop
end

function M.fini(env)
end

return M
