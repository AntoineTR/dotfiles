#!/usr/bin/env bash

# Make Homebrew available in this script even if it's only wired into a shell
# rc file (or this script gets invoked with `sh` instead of `bash`/`./`)
if [ -x /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
elif [ -x /usr/local/bin/brew ]; then
    eval "$(/usr/local/bin/brew shellenv)"
fi

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

# Package install helpers: brew on macOS, apt elsewhere. apt lists are often
# empty on a fresh machine (WSL images especially), so refresh them once before
# the first install.
apt_updated=0
pkg_install() {
    if command -v brew &>/dev/null; then
        brew install "$@"
    elif command -v apt-get &>/dev/null; then
        if [ "$apt_updated" -eq 0 ]; then
            sudo apt-get update
            apt_updated=1
        fi
        sudo apt-get install -y "$@"
    else
        echo "warning: no brew or apt; install manually: $*" >&2
        return 1
    fi
}
# Install a package only if its command is missing
ensure() { # <command> [package...]
    local cmd="$1"; shift
    command -v "$cmd" &>/dev/null || pkg_install "${@:-$cmd}"
}

# ---------------------------------------------------------------------------
# What to install
#
#   ./install_folder.sh              pick from a menu (everything preselected)
#   ./install_folder.sh rex nvim     install only the named components
#   ./install_folder.sh --all        install everything, no questions
#   ./install_folder.sh --list       show the component names
#
# With no arguments and no terminal (piped, CI) it installs everything, as it
# always did. To add a component: add its name and description below and write
# an install_<name> function (dashes in the name become underscores).
# ---------------------------------------------------------------------------
COMPONENTS=(bash tmux bin skills kitty rex mosh nvim sqlit)
DESCRIPTIONS=(
    "source the dotfiles .bashrc from ~/.bashrc and ~/.bash_profile"
    "tmux, .tmux.conf, tpm and its plugins"
    "helper scripts in ~/.local/bin (claude-usage, tmux-sessions, ...)"
    "Claude Code skills linked into ~/.claude/skills"
    "kitty config"
    "rex config (init.lua)"
    "mosh"
    "Neovim, its config and what it needs (node, gcc, ripgrep, lazygit)"
    "sqlit, a TUI for SQL databases (via pipx)"
)

install_bash() {
    # source dotfiles bashrc from the live ~/.bashrc
    if ! grep -q 'dotfiles/bash/.bashrc' ~/.bashrc 2>/dev/null; then
        echo '[ -f ~/dotfiles/bash/.bashrc ] && source ~/dotfiles/bash/.bashrc' >> ~/.bashrc
    fi

    # ~/.bashrc is only read by non-login shells. Terminal.app, kitty (`bash -l`)
    # and WSL launch login shells, which read ~/.bash_profile instead - and once
    # that file exists bash ignores ~/.profile entirely. Ubuntu's ~/.profile is
    # what puts ~/.local/bin on PATH and sources ~/.bashrc, so prefer it when
    # present and fall back to ~/.bashrc directly (macOS has no ~/.profile).
    if ! grep -q '\.bashrc' ~/.bash_profile 2>/dev/null; then
        echo 'if [ -f ~/.profile ]; then source ~/.profile; elif [ -f ~/.bashrc ]; then source ~/.bashrc; fi' >> ~/.bash_profile
    fi
}

install_tmux() {
    ensure tmux

    # add symlink .tmux
    rm -rf ~/.tmux.conf
    ln -s ~/dotfiles/tmux/.tmux.conf ~/.tmux.conf

    # Plugin manager for Tmux
    mkdir -p ~/.tmux/plugins
    rm -rf ~/.tmux/plugins/tpm
    ensure git
    git clone https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm

    # Install the plugins listed in .tmux.conf (dracula, claude-session-manager)
    # now instead of waiting for prefix+I. tpm's installer starts its own
    # throwaway server, so this works with no tmux running.
    ~/.tmux/plugins/tpm/bin/install_plugins

    # Reload the config into a running server, if there is one
    if tmux list-sessions &>/dev/null; then
        tmux source-file ~/.tmux.conf
    fi
}

install_bin() {
    # add symlinks for bin scripts
    mkdir -p ~/.local/bin
    local script
    for script in claude-usage tmux-sessions osc52-copy claude-popup-toggle; do
        ln -sf ~/dotfiles/bin/"$script" ~/.local/bin/"$script"
        chmod +x ~/dotfiles/bin/"$script"
    done
}

install_skills() {
    # add symlinks for every Claude Code skill in ~/dotfiles/skills into the
    # personal skills folder. Anything else in ~/.claude/skills (e.g. the
    # claude.ai-managed `synced` folder) is left alone. Notable ones:
    #   hunk-review - forked from the hunkdiff npm package's bundled skill, with
    #                 tmux-popup-aware launch behavior added
    #   pr-review   - opens a GitHub PR in Hunk and annotates it; depends on
    #                 hunk-review for resolve_host_session.sh
    mkdir -p ~/.claude/skills
    local skill name
    for skill in ~/dotfiles/skills/*/; do
        name="$(basename "$skill")"
        rm -rf ~/.claude/skills/"$name"
        ln -s ~/dotfiles/skills/"$name" ~/.claude/skills/"$name"
    done
    chmod +x ~/dotfiles/skills/pr-review/scripts/open_pr_review.sh
}

install_kitty() {
    # add symlink kitty config
    mkdir -p ~/.config/kitty
    rm -rf ~/.config/kitty/kitty.conf
    ln -s ~/dotfiles/kitty/kitty.conf ~/.config/kitty/kitty.conf
}

install_rex() {
    # add symlink rex config (tmux-like keys; see rex/init.lua). Only the file is
    # linked, so anything else rex keeps in ~/.config/rex stays out of the repo.
    mkdir -p ~/.config/rex
    rm -rf ~/.config/rex/init.lua
    ln -s ~/dotfiles/rex/init.lua ~/.config/rex/init.lua
}

install_mosh() {
    # mosh - use instead of ssh for roaming/high-latency connections
    ensure mosh
}

install_nvim() {
    # Neovim + what the config needs at runtime:
    #   git, curl, unzip  - lazy.nvim and mason.nvim download plugins/servers
    #   gcc               - nvim-treesitter compiles parsers (prisma)
    #   node/npm          - vtsls (via mason) and copilot.lua
    #   ripgrep           - telescope live_grep
    #   lazygit           - lazygit.nvim
    ensure nvim neovim
    ensure git
    ensure curl
    ensure unzip
    if command -v brew &>/dev/null; then
        ensure gcc
        ensure node
    else
        ensure gcc build-essential
        ensure node nodejs npm
    fi
    ensure rg ripgrep
    ensure lazygit

    # add symlink nvim (the whole directory; lazy.nvim expects init.lua + lua/ as
    # one tree). Keep a copy of any pre-existing real config rather than deleting it.
    mkdir -p ~/.config
    if [ -e ~/.config/nvim ] && [ ! -L ~/.config/nvim ]; then
        mv ~/.config/nvim ~/.config/nvim.bak.$(date +%Y%m%d%H%M%S)
    fi
    rm -f ~/.config/nvim
    ln -s ~/dotfiles/nvim ~/.config/nvim
}

install_sqlit() {
    # sqlit - TUI for SQL databases (https://github.com/Maxteabag/sqlit)
    if ! command -v pipx &>/dev/null; then
        if command -v brew &>/dev/null; then
            brew install pipx
            pipx ensurepath
        elif command -v apt-get &>/dev/null; then
            pkg_install pipx
        else
            python3 -m pip install --user pipx
            python3 -m pipx ensurepath
            export PATH="$PATH:$HOME/.local/bin"
        fi
    fi
    pipx install sqlit-tui || echo "warning: sqlit-tui install failed (already installed, or no wheel for this Python); continuing" >&2
}

# --- selection -------------------------------------------------------------
# SELECTED[i] is 1 when COMPONENTS[i] is to be installed. Plain indexed arrays
# only: macOS ships bash 3.2, which has no associative arrays.
SELECTED=()
set_all() { local i; for i in "${!COMPONENTS[@]}"; do SELECTED[$i]=$1; done; }

list_components() {
    local i
    for i in "${!COMPONENTS[@]}"; do
        printf '  %-8s %s\n' "${COMPONENTS[$i]}" "${DESCRIPTIONS[$i]}"
    done
}

usage() {
    echo "usage: $(basename "$0") [--all | --list | COMPONENT...]"
    echo "With no arguments, pick from a menu. Components:"
    list_components
}

# Mark one component, given by name or by its menu number. $2 is 1, 0 or
# "toggle". Returns 1 if there is no such component.
mark() {
    local i
    for i in "${!COMPONENTS[@]}"; do
        if [ "$1" = "${COMPONENTS[$i]}" ] || [ "$1" = "$((i + 1))" ]; then
            case "$2" in
                toggle) SELECTED[$i]=$((1 - ${SELECTED[$i]})) ;;
                *) SELECTED[$i]=$2 ;;
            esac
            return 0
        fi
    done
    return 1
}

menu() {
    local i box answer word
    while true; do
        echo
        echo "What to install:"
        for i in "${!COMPONENTS[@]}"; do
            box=" "; [ "${SELECTED[$i]}" -eq 1 ] && box="x"
            printf ' %2d) [%s] %-8s %s\n' "$((i + 1))" "$box" "${COMPONENTS[$i]}" "${DESCRIPTIONS[$i]}"
        done
        echo
        echo "Numbers or names toggle (e.g. 2 5 rex), a = all, n = none,"
        echo "Enter = install the checked ones, q = quit."
        if ! read -r -p "> " answer; then
            echo; exit 1
        fi
        [ -z "$answer" ] && return 0
        for word in $answer; do
            case "$word" in
                a|all) set_all 1 ;;
                n|none) set_all 0 ;;
                q|quit) echo "Nothing installed."; exit 0 ;;
                *) mark "$word" toggle || echo "no such component: $word" >&2 ;;
            esac
        done
    done
}

if [ $# -eq 0 ]; then
    set_all 1
    if [ -t 0 ] && [ -t 1 ]; then
        menu
    fi
else
    set_all 0
    for arg in "$@"; do
        case "$arg" in
            -h|--help) usage; exit 0 ;;
            -l|--list) list_components; exit 0 ;;
            -a|--all) set_all 1 ;;
            *)
                if ! mark "$arg" 1; then
                    echo "unknown component: $arg" >&2
                    usage >&2
                    exit 2
                fi
                ;;
        esac
    done
fi

# --- run -------------------------------------------------------------------
# Everything refers to ~/dotfiles. The repo may live elsewhere (e.g.
# ~/source/repos/dotfiles), so point ~/dotfiles at wherever this script is.
if [ ! -e ~/dotfiles ]; then
    ln -s "$DOTFILES" ~/dotfiles
elif [ "$(cd ~/dotfiles && pwd -P)" != "$DOTFILES" ]; then
    echo "warning: ~/dotfiles points at $(cd ~/dotfiles && pwd -P), not $DOTFILES" >&2
fi

installed=()
for i in "${!COMPONENTS[@]}"; do
    [ "${SELECTED[$i]}" -eq 1 ] || continue
    echo "==> ${COMPONENTS[$i]}"
    "install_${COMPONENTS[$i]//-/_}"
    installed+=("${COMPONENTS[$i]}")
done

if [ ${#installed[@]} -eq 0 ]; then
    echo "Nothing selected."
else
    echo "Done: ${installed[*]}"
fi
