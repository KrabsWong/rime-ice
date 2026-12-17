local core = require("rime_english_core")

return function(input, env)
  return core.filter(input, env)
end
