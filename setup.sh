#!/usr/bin/env bash
# Sets up a Riplo engineer's Mac. Safe to run again: whatever is done is skipped.
#
#   setup.sh             check access, choose what to install, install it
#   setup.sh --check     say what is ready and what is not, change nothing
#   setup.sh --yes       install everything ticked, without the list
#
# It stops at the first access that is missing and says who to ask, before any
# long install. Written for the bash 3.2 that macOS ships.
#
# This repository is public: no passwords, keys, names of people or anything
# internal may go in it.
set -o pipefail

ORG=RiploData
REPO=riplo-os
REPO_DIR="$HOME/Documents/Projects/$REPO"
SELF_DIR="$HOME/.riplo/onboarding"
AGAIN="bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/$ORG/onboarding/main/setup.sh)\""

CHECK=0 YES=0
for arg in "$@"; do
  case $arg in
    --check) CHECK=1 ;;
    --yes | -y) YES=1 ;;
    -h | --help) printf 'Usage: setup.sh [--check | --yes]\n'; exit 0 ;;
    *) printf 'Unknown option: %s\n' "$arg" >&2; exit 2 ;;
  esac
done

if [[ -t 1 ]]; then
  B=$'\033[1m' D=$'\033[2m' R=$'\033[0m' G=$'\033[32m' RED=$'\033[31m' C=$'\033[36m'
else B='' D='' R='' G='' RED='' C=''; fi
have() { command -v "$1" >/dev/null 2>&1; }
header() { printf '\n%s%s%s\n' "$B" "$*" "$R"; }
good() { printf ' %s✔%s %s\n' "$G" "$R" "$*"; }
note() { printf ' %s–%s %s\n' "$D" "$R" "$*"; }
bad() { printf ' %s✘%s %s\n' "$RED" "$R" "$*"; }

# Says what is missing and ends here. With --check it goes on, to show the rest.
MISSING=0
stop() {
  bad "$1"; shift
  printf '   %s\n' "$@"
  MISSING=1
  ((CHECK)) && return 0
  printf '\nThen run this again:\n   %s\n' "$AGAIN"
  exit 1
}

SUDO_PID=''
cleanup() { [[ -t 1 ]] && printf '\033[?25h'; [[ -n $SUDO_PID ]] && kill "$SUDO_PID" 2>/dev/null; }
trap cleanup EXIT
trap 'cleanup; echo; exit 130' INT TERM

[[ $(uname -s) == Darwin ]] || { bad "This is for Macs only."; exit 1; }
((CHECK || YES)) || [[ -t 0 && -t 1 ]] || { bad "Run this in Terminal, or pass --check or --yes."; exit 1; }
load_brew() { local b; for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do [[ -x $b ]] && eval "$("$b" shellenv)" && return; done; have brew; }
load_node() { export NVM_DIR="$HOME/.nvm"; [[ -s $NVM_DIR/nvm.sh ]] && . "$NVM_DIR/nvm.sh" --no-use; }
load_brew
export PATH="$HOME/.local/bin:$HOME/.cubic/bin:$PATH" HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ENV_HINTS=1

# ── 1. The laptop ────────────────────────────────────────────────────────────
header "1. This Mac"
if [[ $(profiles status -type enrollment 2>/dev/null) == *"MDM enrollment: Yes"* ]]; then good "Managed by Riplo"
else stop "This Mac is not in Rippling yet." "Ask a lead at Riplo to add it, then follow Rippling's steps on this Mac."; fi
if [[ $(fdesetup status 2>/dev/null) == *"FileVault is On"* ]]; then good "Disk encrypted"
else stop "The disk is not encrypted." "Turn on FileVault: System Settings > Privacy & Security > FileVault."; fi

# ── 2. Just enough tools to check the rest ───────────────────────────────────
header "2. First tools"
first_formula() { # <command> <formula>
  if have "$1"; then good "$2"; return; fi
  ((CHECK)) && { note "$2 will be installed"; return; }
  printf ' %s…%s installing %s\n' "$C" "$R" "$2"
  if brew install --formula --quiet "$2" >/dev/null 2>&1; then good "$2"; else stop "$2 did not install." "To see why: brew install $2"; fi
}

if have brew; then good "Homebrew"
elif ((CHECK)); then note "Homebrew will be installed"
else
  # Its installer brings Apple's command line tools too, with nothing to click.
  echo "   It asks for your Mac password. Skip the \"Next steps\" it prints at the end: they are done for you."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  load_brew || stop "Homebrew did not install." "It needs an administrator account on this Mac. The lines above say why."
  good "Homebrew"
fi
if xcode-select -p >/dev/null 2>&1; then good "Apple's command line tools"
elif ((CHECK)); then note "Apple's command line tools will be installed"
else
  xcode-select --install >/dev/null 2>&1
  printf ' %s…%s Click Install in the window that opened. This goes on by itself when it is done.\n' "$C" "$R"
  until xcode-select -p >/dev/null 2>&1; do sleep 5; done
  good "Apple's command line tools"
fi
first_formula gh gh
first_formula just just
first_formula aws awscli

# This repo's own files. Run from the one-line command, there are none beside this script yet.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]:-/nowhere/x}")" 2>/dev/null && pwd)
if [[ ! -d $HERE/config ]]; then
  HERE=$SELF_DIR
  if ((!CHECK)); then
    mkdir -p "$HERE"
    curl -fsSL "https://codeload.github.com/$ORG/onboarding/tar.gz/refs/heads/main" | tar -xz --strip-components 1 -C "$HERE" ||
      stop "Could not download the settings files." "Check the internet connection."
  fi
fi

# ── 3. GitHub ────────────────────────────────────────────────────────────────
header "3. GitHub"
can_write() { [[ $(gh api "repos/$ORG/$REPO" --jq .permissions.push 2>/dev/null) == true ]]; }
if have gh && ! gh auth status --hostname github.com >/dev/null 2>&1 && ((!CHECK)); then
  echo "   Sign in with the account you use for Riplo."
  gh auth login --hostname github.com --git-protocol https --web
fi
if have gh && can_write; then
  good "$(gh api user --jq .login) can write to $REPO"
elif ! have gh || ! gh auth status --hostname github.com >/dev/null 2>&1; then
  stop "Not signed in to GitHub." "Run: gh auth login"
else
  stop "$(gh api user --jq .login) has no access to Riplo's code." \
    "Already invited? Accept it: https://github.com/orgs/$ORG/invitation" \
    "If not, send a lead at Riplo your GitHub username. Wrong account? gh auth switch, or gh auth login."
fi

if [[ -d $REPO_DIR/.git ]]; then good "$REPO is in ~/Documents/Projects"
elif ((CHECK)); then note "$REPO will be copied to ~/Documents/Projects"
else
  mkdir -p "$(dirname "$REPO_DIR")"
  gh repo clone "$ORG/$REPO" "$REPO_DIR" -- --branch dev || stop "Could not copy $REPO." "The lines above say why."
  good "$REPO is in ~/Documents/Projects"
fi

# ── 4. AWS ───────────────────────────────────────────────────────────────────
header "4. AWS"
node_ready() { load_node && [[ -f $REPO_DIR/.nvmrc ]] && nvm use "$(<"$REPO_DIR/.nvmrc")" >/dev/null 2>&1; }
if node_ready; then good "Node $(node --version)"
elif ((CHECK)); then note "Node will be installed"
else
  # PROFILE=/dev/null: our own zprofile loads nvm, so its installer must not edit shell files.
  [[ -s $HOME/.nvm/nvm.sh ]] || curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.4/install.sh | PROFILE=/dev/null bash >/dev/null 2>&1
  load_node && nvm install "$(<"$REPO_DIR/.nvmrc")" >/dev/null 2>&1
  node_ready || stop "Node did not install." "Check the internet connection."
  good "Node $(node --version)"
fi

aws_ready() { have just && have aws && have node && (cd "$REPO_DIR" 2>/dev/null && just aws-setup --check) >/dev/null 2>&1; }
if aws_ready; then good "Signed in to AWS"
elif ((CHECK)); then stop "Not signed in to AWS." "Run this without --check to sign in."
else
  lead=()
  if ((!YES)); then
    printf '   Are you a lead engineer? [y/N] '; read -r answer
    [[ $answer == [Yy]* ]] && lead=(--lead)
  fi
  echo "   Your browser opens: sign in with the AWS user name you were given."
  if (cd "$REPO_DIR" && just aws-setup ${lead[@]+"${lead[@]}"}); then good "Signed in to AWS"
  else stop "AWS did not let you in." "The lines above say what is missing. If you have no AWS user yet, ask a lead at Riplo."; fi
fi

# ── 5. What to install ───────────────────────────────────────────────────────
# One row per item, in the order it runs: group, name, kind, argument, ticked.
GROUP=() NAME=() KIND=() ARG=() READY=() SEL=()
add() { GROUP+=("$1"); NAME+=("$2"); KIND+=("$3"); ARG+=("$4"); SEL+=("${5:-1}"); }
OMZ="$HOME/.oh-my-zsh"

# Always installed, so not in the list to untick.
add Repo "$REPO packages" npm "" 2
add Repo "$REPO git hooks" hooks "" 2
add Repo "$REPO settings for running it here" env "" 2

for f in git fzf; do add Tools "$f" formula "$f"; done
add Tools "Terraform" formula hashicorp/tap/terraform
add Tools "AWS session manager" cask session-manager-plugin
add Tools "Claude Code" agent "claude|curl -fsSL https://claude.ai/install.sh | bash"
# Cubic's installer would add git-ai, which records every edit an agent makes. We don't use it.
add Tools "Cubic" agent "cubic|curl -fsSL https://cubic.dev/install | CUBIC_DISABLE_GIT_AI=1 CUBIC_DISABLE_INSTALL_WIZARD=true bash"
add Tools "Cursor's agent" agent "cursor-agent|curl -fsS https://cursor.com/install | bash"

for c in "Ghostty|ghostty" "OrbStack|orbstack" "Cursor (now called Grok Build)|grok-build-app" "VS Code|visual-studio-code" "Tailscale|tailscale-app" \
  "DBeaver|dbeaver-community" "Postman|postman" "Firefox|firefox" "Sublime Text|sublime-text" "Spotify|spotify"; do
  add Apps "${c%%|*}" cask "${c#*|}"
done
add Apps "Flycut (clipboard history)" cask flycut 0

# Our .zshrc goes in before Oh My Zsh, which would otherwise write its own.
add Terminal "Shell settings (.zshrc)" file "zshrc|$HOME/.zshrc"
add Terminal "Shell settings (.zprofile)" file "zprofile|$HOME/.zprofile"
add Terminal "Prompt settings" file "p10k.zsh|$HOME/.p10k.zsh"
add Terminal "Oh My Zsh" omz ""
add Terminal "Powerlevel10k prompt" clone "https://github.com/romkatv/powerlevel10k.git|$OMZ/custom/themes/powerlevel10k"
add Terminal "Suggestions as you type" clone "https://github.com/zsh-users/zsh-autosuggestions|$OMZ/custom/plugins/zsh-autosuggestions"
add Terminal "Colours as you type" clone "https://github.com/zsh-users/zsh-syntax-highlighting|$OMZ/custom/plugins/zsh-syntax-highlighting"
add Terminal "Terminal font" font ""
add Terminal "Ghostty's look" file "ghostty/config|$HOME/.config/ghostty/config"
add Terminal "Ghostty's colours" file "ghostty/themes/cyberdream|$HOME/.config/ghostty/themes/cyberdream"

add Agents "Claude settings (auto mode)" file "claude-settings.json|$HOME/.claude/settings.json"
add Agents "Orion settings" orion-config "$HOME/Library/Application Support/dev.orion.orion/config.json" 2
add Agents "Orion" agent "orion|curl -fsSL https://raw.githubusercontent.com/oliverkidd/orion/main/install.sh | sh -s -- --no-launch" 2

add Remove "GarageBand and its sounds" remove "/Applications/GarageBand.app;/Library/Application Support/GarageBand;/Library/Audio/Apple Loops"
for a in iMovie Keynote Numbers Pages; do add Remove "$a" remove "/Applications/$a.app"; done

FORMULAE='' CASKS=''
load_installed() {
  have brew || return 0
  FORMULAE=" $(brew list --formula -1 2>/dev/null | tr '\n' ' ') "
  CASKS=" $(brew list --cask -1 2>/dev/null | tr '\n' ' ') "
}
# Installed by hand or by Rippling, an app is there without Homebrew knowing, and brew would refuse to replace it.
cask_app() {
  case $1 in
    visual-studio-code) echo "Visual Studio Code" ;; tailscale-app) echo Tailscale ;; dbeaver-community) echo DBeaver ;;
    sublime-text) echo "Sublime Text" ;; orbstack) echo OrbStack ;; grok-build-app) echo "Grok Build" ;; *) echo "$1" ;;
  esac
}
font_file() { printf '%s/Library/Fonts/MesloLGS NF %s.ttf' "$HOME" "$1"; }

is_done() { # <kind> <arg>
  local p s
  case $1 in
    npm) [[ -f $REPO_DIR/node_modules/.package-lock.json ]] ;;
    hooks) [[ $(git -C "$REPO_DIR" config core.hooksPath 2>/dev/null) == *.githooks ]] ;;
    env) [[ -f $REPO_DIR/.env.local ]] ;;
    formula) [[ $FORMULAE == *" ${2##*/} "* ]] ;;
    cask) [[ $CASKS == *" $2 "* || -d "/Applications/$(cask_app "$2").app" ]] || [[ $2 == grok-build-app && -d /Applications/Cursor.app ]] ;;
    agent) have "${2%%|*}" ;;
    omz) [[ -d $OMZ ]] ;;
    clone) [[ -d ${2#*|} ]] ;;
    font) for s in Regular Bold Italic "Bold Italic"; do [[ -f $(font_file "$s") ]] || return 1; done ;;
    file) [[ -e ${2#*|} ]] ;; # theirs from then on, so never replaced
    orion-config) [[ -e $2 ]] ;;
    remove) IFS=';' read -ra list <<<"$2"; for p in "${list[@]}"; do [[ -e $p ]] && return 1; done; return 0 ;;
  esac
}

install_one() { # <kind> <arg>
  local p s
  case $1 in
    npm) cd "$REPO_DIR" && npm ci ;;
    hooks) cd "$REPO_DIR" && just install-hooks ;;
    # Written beside the real name first: a half-made .env.local would look finished next time.
    env) cd "$REPO_DIR" && cp .env.example .env.local && { just env-pull || { rm -f .env.local; return 1; }; } ;;
    formula)
      if [[ $2 == */*/* ]]; then
        p=${2%/*}
        brew tap "$p" && { ! brew help trust >/dev/null 2>&1 || brew trust "$p"; } || return 1
      fi
      brew install --formula "$2" ;;
    cask) brew install --cask "$2" ;;
    agent) bash -o pipefail -c "${2#*|}" ;;
    omz) RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" ;;
    clone) git clone --depth=1 "${2%%|*}" "${2#*|}" ;;
    font)
      for s in Regular Bold Italic "Bold Italic"; do
        [[ -f $(font_file "$s") ]] || curl -fsSL --create-dirs -o "$(font_file "$s")" "https://github.com/romkatv/powerlevel10k-media/raw/master/MesloLGS%20NF%20${s// /%20}.ttf" || return 1
      done ;;
    file) mkdir -p "$(dirname "${2#*|}")" && cp "$HERE/config/${2%%|*}" "${2#*|}" ;;
    orion-config) mkdir -p "$(dirname "$2")" && sed "s|__REPO__|$REPO_DIR|" "$HERE/config/orion.json" >"$2" ;;
    remove) IFS=';' read -ra list <<<"$2"; for p in "${list[@]}"; do [[ ! -e $p ]] || sudo -n rm -rf "$p" || return 1; done ;;
  esac
}

load_installed
for i in "${!KIND[@]}"; do if is_done "${KIND[i]}" "${ARG[i]}"; then READY[i]=1; else READY[i]=0; fi; done

if ((CHECK)); then
  header "5. Tools, apps and settings"
  for i in "${!KIND[@]}"; do
    if ((READY[i])); then good "${NAME[i]}$([[ ${GROUP[i]} == Remove ]] && echo ' removed')"
    elif ((SEL[i])); then note "${NAME[i]}$([[ ${GROUP[i]} == Remove ]] && echo ' to remove' || echo ' to install')"; MISSING=1; fi
  done
  echo
  if ((MISSING)); then echo "Not finished. Nothing was changed."; else echo "All ready."; fi
  exit "$MISSING"
fi

# A list of what is left, ticked: arrows or j/k move, space ticks, enter goes on.
choose() {
  local rows=() i cur=0 top=0 height key rest r j mark drawn=0 ticked=0
  for i in "${!KIND[@]}"; do ((READY[i] == 0 && SEL[i] != 2)) && rows+=("$i"); done
  local n=${#rows[@]}
  for j in ${rows[@]+"${rows[@]}"}; do ((SEL[j])) && ((ticked++)); done
  ((ticked)) || return 0 # all that is left is what comes unticked
  height=$(($(tput lines 2>/dev/null || echo 24) - 4)); ((height < 5)) && height=5; ((height > n)) && height=$n
  printf '\033[?25l'
  while :; do
    ((cur < top)) && top=$cur; ((cur >= top + height)) && top=$((cur - height + 1))
    ((drawn)) && printf '\033[%dA' $((height + 1))
    printf '\r\033[K%s↑↓ move · space tick · a all · n none · enter go on · q quit%s\n' "$D" "$R"
    for ((r = top; r < top + height; r++)); do
      j=${rows[r]}
      if ((SEL[j])); then mark="${G}[x]${R}"; else mark="${D}[ ]${R}"; fi
      printf '\r\033[K%s %s %s%-9s%s %s\n' "$( ((r == cur)) && printf '%s❯%s' "$C" "$R" || printf ' ')" "$mark" "$D" "${GROUP[j]}" "$R" "${NAME[j]}"
    done
    drawn=1
    IFS= read -rsn1 key
    if [[ $key == $'\033' ]]; then read -rsn2 rest; key+=$rest; fi
    case $key in
      $'\033[A' | k) ((cur > 0)) && ((cur--)) ;;
      $'\033[B' | j) ((cur < n - 1)) && ((cur++)) ;;
      ' ') j=${rows[cur]}; SEL[j]=$((1 - SEL[j])) ;;
      a) for j in "${rows[@]}"; do SEL[j]=1; done ;;
      n) for j in "${rows[@]}"; do SEL[j]=0; done ;;
      '') break ;;
      q) printf '\033[?25h\nStopped. Nothing more was installed.\n'; exit 0 ;;
    esac
  done
  printf '\033[?25h'
}
header "5. Tools, apps and settings"
((YES)) || choose

todo=()
for i in "${!KIND[@]}"; do ((READY[i] == 0 && SEL[i])) && todo+=("$i"); done

# Asked for once here, as a password prompt behind a progress line would never be seen.
for i in ${todo[@]+"${todo[@]}"}; do
  if [[ ${KIND[i]} == cask || ${KIND[i]} == remove ]]; then
    echo "   Your Mac password, for the apps that need it:"
    sudo -v || stop "That needs an administrator account on this Mac." "Ask a lead at Riplo."
    while sudo -n true 2>/dev/null; do sleep 50; done & SUDO_PID=$!
    break
  fi
done

LOGS="$HOME/.riplo/logs/$(date +%Y%m%d-%H%M%S)"; mkdir -p "$LOGS"
failed=0 step=0
why() { local line; line=$(grep -iE 'error|fatal' "$1" | sed -n 1p); printf '%s' "${line:-$(sed '/^[[:space:]]*$/d' "$1" | tail -1)}"; }
for i in ${todo[@]+"${todo[@]}"}; do
  ((step++))
  label="$(printf '%d/%d' "$step" "${#todo[@]}")  $([[ ${GROUP[i]} == Remove ]] && echo 'Remove ')${NAME[i]}"
  log="$LOGS/$step-${KIND[i]}.log"
  [[ -t 1 ]] && printf ' %s…%s %s' "$C" "$R" "$label"
  if (install_one "${KIND[i]}" "${ARG[i]}") >"$log" 2>&1 </dev/null; then
    [[ -t 1 ]] && printf '\r\033[K'; good "$label"
  else
    [[ -t 1 ]] && printf '\r\033[K'; bad "$label"; failed=1
    printf '   %s\n   %s%s%s\n' "$(why "$log")" "$D" "$log" "$R"
  fi
done
((${#todo[@]})) || good "Everything is already here"

for file in zshrc zprofile; do
  [[ -e $HOME/.$file ]] && ! cmp -s "$HOME/.$file" "$HERE/config/$file" && note "Kept your own ~/.$file. Ours, to copy from: $HERE/config/$file"
done

# ── 6. Finish ────────────────────────────────────────────────────────────────
if [[ -z $(git config --global user.email) ]] && ((!YES)); then
  header "6. Your name on commits"
  printf '   Full name: '; read -r name; printf '   Email: '; read -r email
  [[ -n $name && -n $email ]] && git config --global user.name "$name" && git config --global user.email "$email"
fi
if ((failed)); then
  header "Some of it failed"
  printf 'The lines above say why. Run this again to retry only those:\n   %s\n' "$AGAIN"
  exit 1
fi
have orion && orion add "$REPO_DIR" >/dev/null 2>&1
header "Ready"
cat <<TEXT
 1. Open OrbStack once, and Tailscale if you use it, and follow their steps.
 2. Open a new Ghostty window and sign in: claude, then cubic auth login
 3. See the editor running: cd ~/Documents/Projects/$REPO && just slide-editor start
 4. Make the Orion app, where the agents run, and open it: orion app
TEXT
