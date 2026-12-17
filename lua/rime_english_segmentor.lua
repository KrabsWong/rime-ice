local core = require("rime_english_core")

return function(segmentation, env)
  return core.segmentor(segmentation, env)
end
