-- Rex config that mirrors tmux/.tmux.conf: same prefix, same keys, same
-- "new things open in the current pane's directory" behaviour.
--
-- Symlinked to ~/.config/rex/init.lua by install_folder.sh. The Rex server
-- reads it, so after an edit run `rex config reload` (or press prefix+r).
--
-- Rex has no prefix key as such: a prefix is just the first key of a key
-- sequence, so every tmux `bind-key X` becomes `rex.bind("ctrl+a>X", ...)`.
-- Keys are written unshifted, so tmux's `+` is `shift+=`, `_` is `shift+-`,
-- `H` is `shift+h`, and so on.
--
-- Things in .tmux.conf with no counterpart here, because the Rex app owns
-- them rather than this file: the status bar and its Dracula/Espresso colours,
-- history-limit, escape-time, default-terminal and the OSC 52 copy pipeline
-- (Rex talks to the client's clipboard directly).

local PREFIX = "ctrl+a"

local TERMINAL = "com.superlogical.terminal"
local SHELL = "com.superlogical.terminal.shell"

-- What prefix+y runs in its floating pane
local CLAUDE_COMMAND = { "claude" }
local CLAUDE_LABEL = "claude"
-- x, y, width, height as fractions of the window: the plugin's 90% popup
local CLAUDE_BOUNDS = { 0.05, 0.05, 0.9, 0.9 }

local function prefix(key, action, args)
  rex.bind(PREFIX .. ">" .. key, action, args)
end

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- tmux's #{pane_current_path}: the directory of whatever is running in the
-- pane right now, falling back to the shell that started it.
local function current_path(block_id)
  if block_id == nil then return nil end
  local p = rex.block.call(TERMINAL, "process", { block_id = block_id })
  if p == nil then return nil end
  if p.foreground ~= nil and p.foreground.cwd ~= nil then
    return p.foreground.cwd
  end
  if p.child ~= nil then return p.child.cwd end
  return nil
end

local function shell_in(cwd)
  if cwd == nil then return rex.layout.block{ flavor = SHELL } end
  return rex.layout.block{ flavor = SHELL, options = { cwd = cwd } }
end

-- The window and layer holding a block, or the active window when the block
-- is unknown.
local function locate(view, block_id)
  local active
  for _, w in ipairs(view.windows or {}) do
    if w.window_id == view.active_window_id then active = w end
    for _, layer in ipairs(w.layers or {}) do
      for _, b in ipairs(layer.blocks or {}) do
        if b.block_id == block_id then return w, layer end
      end
    end
  end
  return active, nil
end

local function check(result, err)
  if err ~= nil then error(err, 0) end
  return result
end

-- ---------------------------------------------------------------------------
-- Prefix
-- ---------------------------------------------------------------------------

-- bind-key C-a send-prefix: press it twice to send one to the terminal. This
-- is also how to reach a tmux running inside a Rex pane.
prefix("ctrl+a", "pane.send_key", { key = "ctrl+a" })

-- bind r source-file ~/.tmux.conf
prefix("r", "client.config.reload")

-- ---------------------------------------------------------------------------
-- Panes
-- ---------------------------------------------------------------------------

-- bind -r h/j/k/l select-pane
prefix("h", "pane.focus", { direction = "left" })
prefix("j", "pane.focus", { direction = "down" })
prefix("k", "pane.focus", { direction = "up" })
prefix("l", "pane.focus", { direction = "right" })

-- bind -r H/J/K/L resize-pane 5
prefix("shift+h", "pane.resize", { direction = "left", amount = 5 })
prefix("shift+j", "pane.resize", { direction = "down", amount = 5 })
prefix("shift+k", "pane.resize", { direction = "up", amount = 5 })
prefix("shift+l", "pane.resize", { direction = "right", amount = 5 })

-- split-window [-f] -c '#{pane_current_path}'. `full` is tmux's -f: split
-- the whole window rather than the focused pane.
rex.action{
  name  = "split_here",
  title = "Split in Current Directory",
  args  = { direction = "string", full = "boolean?" },
  run   = function(ctx, args)
    local anchor = ctx.block_id
    if args.full then
      local view = check(rex.session.view{})
      local window = locate(view, ctx.block_id)
      for _, layer in ipairs(window and window.layers or {}) do
        if layer.kind == "tiled" and layer.layout ~= nil then
          -- The root is either one block or a split holding the rest
          local root = layer.layout
          anchor = root.split ~= nil and root.split.split_id or root.block_id
        end
      end
    end
    check(rex.session.new_split{
      anchor_id = anchor,
      direction = args.direction == "down" and "vertical" or "horizontal",
      side      = "after",
      focus     = true,
      layout    = shell_in(current_path(ctx.block_id)),
    })
  end,
}

prefix("=", "split_here", { direction = "right" })
prefix("-", "split_here", { direction = "down" })
prefix("shift+=", "split_here", { direction = "right", full = true }) -- +
prefix("shift+-", "split_here", { direction = "down", full = true })  -- _

-- tmux defaults that .tmux.conf leaves alone
prefix("z", "pane.zoom")
prefix("x", "pane.close")
prefix("o", "pane.focus_next")
prefix("shift+1", "pane.move_to_new_tab") -- ! break-pane
prefix("]", "pane.paste")
prefix("left", "pane.focus", { direction = "left" })
prefix("down", "pane.focus", { direction = "down" })
prefix("up", "pane.focus", { direction = "up" })
prefix("right", "pane.focus", { direction = "right" })

-- ---------------------------------------------------------------------------
-- Windows (tabs in Rex)
-- ---------------------------------------------------------------------------

-- bind-key c new-window -c "#{pane_current_path}"
rex.action{
  name  = "new_tab_here",
  title = "New Tab in Current Directory",
  run   = function(ctx, args)
    check(rex.session.new_window{
      layout = shell_in(current_path(ctx.block_id)),
    })
  end,
}

prefix("c", "new_tab_here")

-- bind-key C-n / C-p, plus tmux's own n / p
prefix("ctrl+n", "client.tab.next")
prefix("ctrl+p", "client.tab.previous")
prefix("n", "client.tab.next")
prefix("p", "client.tab.previous")

-- bind-key W kill-window, plus tmux's own &
prefix("shift+w", "client.tab.close")
prefix("shift+7", "client.tab.close")

-- set -g base-index 1: prefix+1 is the first tab
for i = 1, 9 do
  prefix(tostring(i), "client.tab.goto", { index = i })
end

prefix(",", "client.tab.rename")

-- ---------------------------------------------------------------------------
-- Sessions
-- ---------------------------------------------------------------------------

-- bind-key C: a new session named session_<n>, then switch to it
rex.action{
  name  = "new_numbered_session",
  title = "New Numbered Session",
  run   = function(ctx, args)
    local listed = check(rex.call("session.list"))
    local taken, count = {}, 0
    for _, s in ipairs(listed.sessions or {}) do
      taken[s.label or ""] = true
      count = count + 1
    end
    local n = count
    while taken["session_" .. n] do n = n + 1 end

    local created = check(rex.call("session.create", {
      label = "session_" .. n,
      initial_windows = { { layout = shell_in(nil) } },
    }))
    -- No client to switch when run from the CLI; the session still exists
    pcall(rex.client.queue, "session.select", {
      session_id = created.session_id,
    })
    return { session_id = created.session_id, label = "session_" .. n }
  end,
}

prefix("shift+c", "new_numbered_session")

-- bind-key X kill-session (the app moves on to another session by itself)
prefix("shift+x", "session.close")

-- tmux defaults that .tmux.conf leaves alone
prefix("s", "session.switch")
prefix("w", "pane.go_to")
prefix("shift+9", "session.previous") -- (
prefix("shift+0", "session.next")     -- )
prefix("shift+4", "session.rename")   -- $
prefix("shift+;", "client.palette.toggle") -- : command prompt

-- ---------------------------------------------------------------------------
-- Copy mode
-- ---------------------------------------------------------------------------

-- Rex scrolls and selects natively, so there is no real copy mode. This mode
-- stands in for it: prefix+Escape makes the copy-mode-vi paging keys scroll
-- the scrollback until q, Escape or a yank leaves it. Selecting text is done
-- with the mouse; y / Enter then copy it, as in tmux.
rex.mode("copy", { exclusive = true })

-- bind Escape copy-mode. Rex also uses Escape to abandon a half-typed
-- sequence, so [ (tmux's own key) is kept as a second way in.
prefix("escape", "client.mode.enter", { name = "copy" })
prefix("[", "client.mode.enter", { name = "copy" })

rex.bind("copy/ctrl+u", "client.scroll.page_up")
rex.bind("copy/ctrl+b", "client.scroll.page_up")
rex.bind("copy/pageup", "client.scroll.page_up")
rex.bind("copy/ctrl+d", "client.scroll.page_down")
rex.bind("copy/ctrl+f", "client.scroll.page_down")
rex.bind("copy/pagedown", "client.scroll.page_down")

-- { and } step between shell prompts, the nearest thing to vi paragraphs
rex.bind("copy/shift+[", "client.prompt.previous")
rex.bind("copy/shift+]", "client.prompt.next")

rex.action{
  name  = "copy_mode_yank",
  title = "Copy Selection and Leave Copy Mode",
  run   = function(ctx, args)
    rex.client.queue("pane.copy")
    rex.client.queue("client.mode.exit")
  end,
}

rex.bind("copy/y", "copy_mode_yank")
rex.bind("copy/enter", "copy_mode_yank")

-- / leaves the mode first, so the search field gets the typing
rex.action{
  name  = "copy_mode_search",
  title = "Search Scrollback from Copy Mode",
  run   = function(ctx, args)
    rex.client.queue("client.mode.exit")
    rex.client.queue("client.find.open")
  end,
}

rex.bind("copy/[Slash]", "copy_mode_search")
rex.bind("copy/n", "client.find.next")
rex.bind("copy/shift+n", "client.find.previous")
rex.bind("copy/q", "client.mode.exit")

-- ---------------------------------------------------------------------------
-- Claude
-- ---------------------------------------------------------------------------

-- prefix+y in tmux toggles a popup holding a Claude session for the pane's
-- directory (bin/claude-popup-toggle). Here the popup is a floating pane:
-- the first press starts Claude in the focused pane's directory, later ones
-- hide and show it, and Claude keeps running while hidden. It is one Claude
-- per tab rather than one per directory.
rex.action{
  name  = "claude_popup",
  title = "Toggle Claude Popup",
  run   = function(ctx, args)
    local view = check(rex.session.view{})
    local window, focused_layer = locate(view, ctx.block_id)
    if window == nil then error("no window to open Claude in", 0) end

    local popup
    for _, layer in ipairs(window.layers or {}) do
      if layer.kind ~= "tiled" then
        for _, b in ipairs(layer.blocks or {}) do
          if b.label == CLAUDE_LABEL then popup = layer end
        end
      end
    end

    if popup == nil then
      local made = check(rex.session.new_layer{
        window_id = window.window_id,
        bounds    = CLAUDE_BOUNDS,
        focus     = true,
        layout    = rex.layout.block{
          flavor  = SHELL,
          options = {
            command = CLAUDE_COMMAND,
            cwd     = current_path(ctx.block_id),
          },
        },
      })
      check(rex.session.set_block_label{
        block_id = made.block_ids[1],
        label    = CLAUDE_LABEL,
      })
    elseif popup.state ~= "minimized" and popup == focused_layer then
      check(rex.session.set_layer_state{
        layer_id = popup.layer_id,
        state    = "minimized",
      })
    else
      check(rex.session.set_layer_state{
        layer_id = popup.layer_id,
        state    = "normal",
        focus    = true,
      })
    end
  end,
}

prefix("y", "claude_popup")

-- prefix+u is the plugin's agent picker; Rex's activity view is its own
prefix("u", "pane.view_activity")

-- TEMP diagnostic (remove): single-chord test for the iPad app
rex.bind("ctrl+shift+z", "pane.zoom")
