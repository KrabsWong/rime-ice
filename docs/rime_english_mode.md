# rime-ice 英文模式扩展（借鉴 rime-english）技术方案

## 1. 背景

### 1.1 现状

本地输入法环境为 macOS Squirrel（鼠须管），Rime 用户目录软链到本仓库：

```text
~/Library/Rime -> /Users/krabswang/Personal/rime-ice
```

当前 rime-ice 的中文模式已经具备中英文混输能力（`melt_eng` 等），但英文输入只是作为中文方案下的次级翻译器存在，没有独立的英文查词体验。

参考项目 `rime-english` 提供了一个完整的纯英文方案：

- 使用 ECDICT 词典，约 5.8 万词条
- 候选中显示音标和中文释义，多行释义可拆分成多个候选
- 支持通配符查词、大小写匹配
- 左 Ctrl 切换数字选词，右 Alt / Option（或右 Ctrl）切换释义展开/叠起
- 有独立的英文键盘交互逻辑（空格/符号直接带上候选上屏等）

### 1.2 目标

在不破坏 rime-ice 原有中文模式（中英混输、拼音、纠错、Emoji、中英混合词等）的前提下：

1. **切到中文模式（中）**：保持 rime-ice 现有行为不变
2. **新增英文模式快捷键（Ctrl+Shift+E）**：进入纯英文 ECDICT 模式；原 Shift 切换保持 rime-ice 原有 ascii_mode 逻辑
   - 显示单词 + 音标 + 中文释义
   - 多行释义拆分显示，续行候选文字为空
   - 支持通配符查词
   - 支持左 Ctrl 数字选词、右 Alt / 右 Ctrl 释义展开的切换
3. **英文模式 UI**：
   - 垂直候选列表（stacked）
   - 配色、圆角、字体沿用当前 rime-ice 的 `mac_light` / `mac_dark`
4. **性能**：解决打开候选面板、英文输入、半角标点输入时的严重卡顿
5. **可维护性**：尽量不改动 rime-ice 上游追踪文件，方便 fork 在多个系统之间同步和后续同步 upstream

### 1.3 约束与取舍

- rime-ice 的 `.gitignore` 忽略了 `*.custom.yaml`，但本配置需要在多个系统之间同步，因此 `rime_ice.custom.yaml` 需要被 fork 强制追踪（`git add -f`）。
- 尽量避免修改 `rime_ice.schema.yaml`、`default.yaml`、`melt_eng.*`、`en_dicts/*` 等上游追踪文件。
- rime-ice 中反引号 `` ` `` 已被 `search.lua` 用于辅码搜索，不能直接沿用 rime-english 的 `` ` `` / `~` 通配符。
- Squirrel 的全局 `squirrel.custom.yaml` 中设置了 `candidate_list_layout: linear`，但 Squirrel 支持 schema 级别的 `style` 覆盖，可用于英文模式垂直布局。

---

## 2. 方案演进

### 2.1 第一版：内嵌到 `rime_ice` 方案

最初实现通过 `rime_ice.custom.yaml` 把 rime-english 的 processor / segmentor / filter 和 ECDICT 词典直接嵌入到 `rime_ice.schema.yaml` 的 engine 中：

- 新增 `rime_english.dict.yaml`（ECDICT 转换）
- 新增 `lua/rime_english_core.lua`、`rime_english_processor.lua`、`rime_english_segmentor.lua`、`rime_english_filter.lua`
- 在 `rime_ice.custom.yaml` 中 patch 进入 `engine/processors`、`engine/segmentors`、`engine/translators`、`engine/filters`

该方案能工作，但测试后发现两个问题：

1. **样式无法按模式切换**：Squirrel 的 schema `style` 只能对整个 `rime_ice` 生效，无法做到中文模式横向、英文模式纵向。
2. **性能严重卡顿**：
   - `table_translator` 对 ECDICT 词典是惰性查询，但 `rime_english_filter` 为了排序会遍历所有候选，触发字典不断扩容；输入单字母 `c` 时会取出数千甚至更多词条
   - 这些候选同时还要经过 rime-ice 原有的大量 filters（corrector、autocap、pin_cand、long_word、reduce_english、emoji、traditionalize、search、uniquifier 等）
   - 输入半角标点时，processor 还会遍历 `cands` 判断单词是否包含该标点，进一步放大耗时
   - 中文模式下也挂载了 ECDICT 翻译器，虽然 filter 会过滤掉，但仍有额外开销

### 2.2 第二版：独立英文 schema + 自动切换

把英文模式改为独立的 `rime_english` schema，并由 `rime_english_switcher` 监听 `ascii_mode` 自动切换：
切到英文时进入 `rime_english`，切回中文时回到 `rime_ice`。

该方案解决了样式和性能问题，但后来发现用户希望在保留 rime-ice 原有 Shift 行为的同时新增一个独立的英文查词模式，因此调整为第三版。

### 2.3 第三版：独立英文 schema + 专用快捷键切换（当前方案）

- 默认仍然是中文方案 `rime_ice`
- **Shift / CapsLock 保持 rime-ice 原有逻辑**：只切换 `rime_ice` 自带的 `ascii_mode`，不再自动进入 `rime_english`
- 使用 **Ctrl+Shift+E** 在两个方案之间直接切换：
  - `rime_ice` 下按 Ctrl+Shift+E → 进入 `rime_english` 英文查词模式
  - `rime_english` 下再按 Ctrl+Shift+E → 回到 `rime_ice`，并同时退出 `ascii_mode`
- `rime_english` 内 Shift / CapsLock 不再负责退出，避免和 Shift 输入大写英文冲突
- `rime_english` schema 拥有自己的：
  - 垂直候选样式
  - 轻量 engine（只包含英文相关组件，不经过 rime-ice 复杂 filters）
  - 独立的 ECDICT 词库翻译器
  - 自己的 processor / segmentor / filter

这样既保留了 rime-ice 原有中英切换习惯，又提供了独立的纯英文 ECDICT 模式，同时中文模式完全不受英文词典影响。

---

## 3. 文件结构与改动

### 3.1 新增文件

| 文件 | 说明 |
| --- | --- |
| `rime_english.schema.yaml` | 独立英文方案，包含垂直样式、engine、翻译器配置、通配符、提示等 |
| `rime_english.dict.yaml` | 由 `rime-english/english.dict.yaml` 转换的 ECDICT 词典（58249 条） |
| `lua/rime_english_switcher.lua` | 监听 Ctrl+Shift+E 快捷键，在 `rime_ice` 与 `rime_english` 之间切换方案 |
| `lua/rime_english_core.lua` | 英文模式核心：processor / segmentor / filter 逻辑，适配 rime-ice |
| `lua/rime_english_processor.lua` | processor 模块入口 |
| `lua/rime_english_segmentor.lua` | segmentor 模块入口 |
| `lua/rime_english_filter.lua` | filter 模块入口 |

### 3.2 修改文件

| 文件 | 改动 |
| --- | --- |
| `rime_ice.custom.yaml` | 保留原有 `custom_phrase` 配置；新增 `schema/dependencies/+: rime_english` 和 `engine/processors/@before 0: lua_processor@*rime_english_switcher` |

没有修改 rime-ice 上游追踪的核心文件。

### 3.3 词典转换细节

从 `rime-english/english.dict.yaml` 生成 `rime_english.dict.yaml` 时：

- 保持原词典的 `columns: [code, text]` 结构（其中 `text` 实际存释义）
- 每条释义前面添加哨兵字符 `U+E000`（Lua 中为 `"\238\128\128"`），用于：
  - 在英文模式下识别「这是 rime_english 词典的候选」，避免混入 punct 等其他候选
  - 在中文模式下直接过滤掉该词典候选，避免污染中文模式
- 词典 `name` 改为 `rime_english`
- 词库由 `rime_english.schema.yaml` 的 `speller/algebra: xform/\w/\L$0/` 负责小写化匹配

> 说明：原 rime-english 使用 `english` 作为名称，这里改为 `rime_english` 避免与其他词典重名。

---

## 4. 核心实现机制

### 4.1 快捷键切换英文模式

文件：`lua/rime_english_switcher.lua`

实现要点：

```lua
if key:ctrl() and key:shift() and not key:alt() and not key:super() then
  if not HOTKEY_CODES[key.keycode] then return 2 end
  local sid = env.engine.schema.schema_id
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
```

- 快捷键为 **Ctrl+Shift+E**（`HOTKEY_CODES` 中匹配 `E` / `e`）
- 仅拦截该组合键，其它按键返回 `2`（kNoop），不干扰正常输入
- 进入 `rime_english`：`rime_english` 的 `ascii_mode` 重置为 `1`
- 返回 `rime_ice`：先把 `ascii_mode` 设为 `false`，再切回中文，避免 rime_ice 停留在 ascii 模式
- `rime_english` 中通过 `ascii_composer/switch_key` 把 Shift / CapsLock 设为 `noop`，避免误退出英文模式
- rime-ice 和 rime-english 两个 schema 都加载该 processor

### 4.2 英文输入交互

文件：`lua/rime_english_core.lua`

沿用 rime-english 的实现思路：

- **processor**：
  - 仅在 `ascii_mode=1` 时接管输入
  - 字母按键进入 composition（`context:push_input`）
  - 空格 / 回车 / Tab / 数字 / 标点 / 方向键等按 rime-english 规则处理
  - 左 Ctrl 切换 `num_selection`（数字选词）
  - 右 Alt / Option（兼容没有右 Ctrl 的 HHKB 键盘）或右 Ctrl 切换 `fold_comments`（释义展开/叠起）
  - 空格、标点等会直接带上当前选中候选上屏
  - 未匹配候选时退化为原始输入上屏
- **segmentor**：
  - 记录用户原始输入的大小写 `preedit.t`、小写 `preedit.l` 和每段大小写变换信息
  - 将 `segmentation.input` 设为小写，交给 `table_translator` 匹配
- **filter**：
  - 基于 `preedit.t` 还原候选大小写（如输入 `Computer` → `Computer` / `Computerisation`）
  - 根据 `\n` 拆分多行释义为多个候选，续行候选文字为空、只保留释义
  - 首页每个单词第一行显示单词，翻页后每页第一行重新显示单词（沿用 rime-english 对齐逻辑）
  - 限制候选数量上限 `MAX_CANDIDATES = 80`
  - 仅处理带哨兵 `U+E000` 的候选

### 4.3 样式方案

`rime_english.schema.yaml` 中增加了 schema 级 `style`：

```yaml
style:
  candidate_list_layout: stacked  # 英文模式垂直排列
  inline_preedit: false           # 在候选窗内显示输入与提示
```

Squirrel 加载 schema 时会检查该 schema 是否包含 `style` 节（见 Squirrel 源码 `loadSettings(for schemaID)`）：

- 英文模式：使用 `rime_english.schema.yaml` 的 `style` 覆盖全局配置，实现垂直候选
- 中文模式：`rime_ice` 没有 `style` 节，继续使用 `squirrel.custom.yaml` 全局的 `candidate_list_layout: linear`，保持原有横向样式
- 颜色、圆角、字体等不单独设置，自动继承全局 `squirrel.custom.yaml` 的 `mac_light` / `mac_dark` 皮肤

### 4.4 性能优化

第二版与第一版相比的性能关键优化：

1. **中文模式不再加载英文组件**
   - 中文模式只有原来的 rime-ice components + 一个极轻量的 switcher processor
   - ECDICT 词典与英文 filter 不再参与中文输入

2. **英文模式脱离 rime-ice 重型 filters**
   - 独立 `rime_english` schema 中只保留 `uniquifier` + `rime_english_filter`
   - 不再经过 corrector、search、emoji、traditionalize 等 rime-ice 中文 filters

3. **候选数量上限**
   - filter 遍历 `input:iter()` 时，收集到 `MAX_CANDIDATES = 80` 个哨兵候选后立即 `break`
   - 避免 `table_translator` 惰性查询被完全耗尽（单字母输入不再展开数千词条）
   - 同时避免 processor 在标点按键时遍历超大候选集

4. **标点输入优化**
   - 由于候选集已限制在 80 条以内，processor 判断 `used_punct` 是否在单词中出现的循环耗时大幅下降
   - 未命中直接选择候选并携带标点上屏

5. **额外的小优化点**
   - 不启用 `rime_english` 中不必要的 `simplifier` 等组件
   - 中文模式与英文模式各自只运行所需组件

---

## 5. 通配符与快捷键

### 5.1 通配符

原 rime-english 使用 `` ` `` 和 `~` 作为通配符，但 rime-ice 的 `search.lua` 已经把 `` ` `` 用于辅码搜索，会冲突。

因此英文模式改用：

- `*`：匹配 0 到多个字符
- `?`：匹配 0 或 1 个字符

示例：

- `Comp*ter` → 可匹配 `Completer`、`Composter`、`Computer` 等

### 5.2 快捷键

| 按键 | 作用 |
| --- | --- |
| Ctrl+Shift+E | 在 `rime_ice` 中文模式与 `rime_english` 英文查词模式之间切换 |
| Shift / CapsLock | 保持 rime-ice 原有的 `ascii_mode` 中英切换逻辑（不会进入 ECDICT 英文模式） |
| 左 Ctrl | 切换数字选词开关 |
| 右 Alt / Option（也支持右 Ctrl） | 切换释义展开 / 叠起 |
| 空格 / 标点 | 将当前候选连同空格 / 标点一起上屏 |
| 回车 | 当前候选上屏（无候选时为原始输入） |
| 上下 / 翻页 | 候选导航 |

英文模式中 `show_prompt: true`，候选窗内 preedit 后会显示提示行：

```text
通配符 *? · 左 Ctrl 数字选词：关 · 右 Alt 释义：展开
```

---

## 6. 使用与验证

### 6.1 部署

在 Squirrel 中重新部署（通过菜单「重新部署」或重启鼠须管），每次 rime-ice 配置更新后都需要重新部署。

本地验证曾经使用 `rime_deployer` 并在隔离目录跑通部署，未出现 schema 构建失败。

### 6.2 测试场景

1. **中文模式**
   - 输入 `ceshi` 得到「测试 / 侧视 / 侧室 / 策士 / 测」
   - 输入英文 `computer` 仍走 rime-ice 原有中英混输候选，不出现 ECDICT 释义候选
   - 中文样式保持原横向候选

2. **切到英文模式**
   - 在中文模式下按 Ctrl+Shift+E 切到 `rime_english` schema；再按一次回到中文
   - Shift / CapsLock 仍然只触发 rime-ice 原有的 ascii_mode 切换，不进入 `rime_english`
   - 输入 `Computer` 显示垂直 8 个候选，首项 `Computer [音标] 释义`，多行释义拆成续行候选
   - 输入 `COMPUTER` 大小写匹配显示大写候选
   - 输入 `Comp*ter` 通配符查词
   - 左 Ctrl 后按数字键可选择对应候选；右 Alt（或右 Ctrl）可把多行释义合并为一行

3. **性能**
   - 输入单字母 `c` 不再展开全量词条
   - 输入 `Computer.` 标点直接和候选上屏，不再卡顿
   - 切回中文后不再有英文模式负载

### 6.3 已知注意事项

- `~/Library/Rime` 是 rime-ice 仓库的软链接，配置文件与构建产物都在该仓库内
- 修改配置或 lua 后需要重新部署 Squirrel 才会生效
- `rime_ice.custom.yaml` 被 `.gitignore` 忽略，跨系统同步时需要 `git add -f rime_ice.custom.yaml`
- 新增的 `rime_english.*`、`lua/rime_english_*.lua` 为未追踪文件，需要加入 fork 仓库
- Squirrel 的 schema 级 `style` 仅在 schema 切换时加载；本方案通过 Ctrl+Shift+E 主动切换 schema 保证英文/中文样式分别加载
- 如果某些 App 在 `squirrel.custom.yaml` 的 `app_options` 中强制 `ascii_mode: true`（例如终端），它们仍按 rime-ice 原有逻辑进入 ascii_mode，不会自动进入 ECDICT 英文模式
- 通配符使用 `*` / `?`，不是原 rime-english 的 `` ` `` / `~`
- 单次最多保留 80 个候选用作排序/翻页；继续输入更长的前缀会自然缩小范围

---

## 7. 后续可优化方向

- 对 ECDICT 词典按词频/常用度排序或裁剪，提高单字母/短前缀候选质量
- 将 `MAX_CANDIDATES` 做成 schema 配置项（如 `rime_english/max_candidates`）
- 进一步优化 Lua filter 的正则匹配（例如缓存 pattern 结果）
- 如希望中文模式也支持英文释义，可在 `rime_ice` 中单独增加一个可选 filter，但需要权衡中文模式性能和候选污染
- 可把快捷键做成配置项（如 `rime_english/hotkey`），方便按个人键盘布局调整
