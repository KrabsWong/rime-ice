local core = require("rime_english_core")

local M = {}

function M.init(env)
  core.init(env)
end

function M.func(key, env)
  return core.processor(key, env)
end

return M
