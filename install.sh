#!/bin/bash

set -eu

# Color variables
BOLD="\e[1m"
RED="\e[31m"
GREEN="\e[32m"
YELLOW="\e[33m"
BLUE="\e[34m"
MAGENTA="\e[35m"
CYAN="\e[36m"
RESET="\e[0m"

# Centered header box
center_box() {
  local msg1="$1"
  local msg2="$2"
  local msg3="$3"
  echo -e "${RED}${BOLD}#############################################"
  printf "#%*s%*s#\n" $(( (43 + ${#msg1}) / 2 )) "$msg1" $(( (43 - ${#msg1}) / 2 )) ""
  printf "#%*s%*s#\n" $(( (43 + ${#msg2}) / 2 )) "$msg2" $(( (43 - ${#msg2}) / 2 )) ""
  printf "#%*s%*s#\n" $(( (43 + ${#msg3}) / 2 )) "$msg3" $(( (43 - ${#msg3}) / 2 )) ""
  echo -e "#############################################${RESET}\n"
}

# Centered section title
header() {
  local title="$1"
  local len=${#title}
  local border=$(printf '=%.0s' $(seq 1 $(( (45 - len) / 2 ))))
  echo -e "\n${CYAN}${BOLD}${border} $title ${border}${RESET}\n"
}

# Detect distribution / package manager
detect_distro() {
  if command -v pacman >/dev/null 2>&1; then
    DISTRO="arch"
  elif command -v dnf >/dev/null 2>&1 && \
       { grep -q '^ID=fedora$' /etc/os-release || grep -q '^ID_LIKE=.*fedora' /etc/os-release; }; then
    DISTRO="fedora"
  else
    echo -e "${RED}Unsupported distro: need pacman (Arch) or dnf (Fedora).${RESET}"
    exit 1
  fi
  echo "Detected package manager for: $DISTRO"
}

# Confirm execution
clear
center_box "Be Careful" "This will override your Rice!!" "Proceed at your own risk!"

read -p "Are you sure you want to continue? (y/n): " confirm
if [[ ! $confirm =~ ^[Yy]$ ]]; then
  echo "Operation cancelled."
  exit 1
fi

detect_distro

#############################################
# Arch Linux package setup
#############################################

# Function to add XeroLinux repo
add_xerolinux_repo() {
  if grep -Pq '^\[xerolinux\]' /etc/pacman.conf; then
    echo "XeroLinux repo already present."
  else
    echo "Adding XeroLinux repository..."
    echo -e "\n[xerolinux]\nSigLevel = Optional TrustAll\nServer = https://repos.xerolinux.xyz/\$repo/\$arch" | sudo tee -a /etc/pacman.conf >/dev/null
  fi
}

# Function to add the Chaotic-AUR repository
add_chaotic_aur() {
  if ! grep -q "\[chaotic-aur\]" /etc/pacman.conf; then
    header "Adding The Chaotic-AUR Repository"
    sudo pacman-key --recv-key 3056513887B78AEB --keyserver keyserver.ubuntu.com
    sudo pacman-key --lsign-key 3056513887B78AEB
    sudo pacman -U --noconfirm 'https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-keyring.pkg.tar.zst'
    sudo pacman -U --noconfirm 'https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-mirrorlist.pkg.tar.zst'
    echo -e '\n[chaotic-aur]\nInclude = /etc/pacman.d/chaotic-mirrorlist' | sudo tee -a /etc/pacman.conf
    echo "Chaotic-AUR Repository added!"
  else
    echo "Chaotic-AUR Repository already added."
  fi
}

# Detect or install AUR helper
setup_aur_helper() {
  if command -v paru >/dev/null 2>&1; then
    AUR_HELPER="paru"
  elif command -v yay >/dev/null 2>&1; then
    AUR_HELPER="yay"
  else
    header "AUR Helper Setup"
    echo "Choose AUR helper to install:"
    select choice in "paru" "yay"; do
      case "$choice" in
        paru|yay)
          sudo pacman -Syy "$choice"
          AUR_HELPER="$choice"
          break
          ;;
        *)
          echo "Invalid choice."
          ;;
      esac
    done
  fi
  echo "Using AUR helper: $AUR_HELPER"
}

install_arch_packages() {
  header "Adding Repositories"
  add_xerolinux_repo
  add_chaotic_aur

  header "Installing Native Packages"
  # kwin-zones = KDE-automotive ext-zones plugin, from the XeroLinux repo added above.
  sudo pacman -Sy --noconfirm --needed \
    cava kwin-zones btop imagemagick kvantum unzip jq xmlstarlet fastfetch \
    ttf-hack-nerd ttf-fira-code kdeconnect ttf-terminus-nerd python-websockets \
    noto-fonts-emoji ttf-meslo-nerd qt6-websockets adw-gtk-theme

  setup_aur_helper

  header "Installing AUR Packages"
  # Tela-circle is installed from source (shared step below).
  $AUR_HELPER -S --noconfirm --needed \
    ttf-meslo-nerd-font-powerlevel10k oh-my-posh-bin pacseek
}

#############################################
# Fedora package setup
#############################################

install_nerd_fonts() {
  header "Installing Nerd Fonts"
  local version="v3.2.1"
  local font_dir="$HOME/.local/share/fonts"
  local fonts=(Hack FiraCode Terminus Meslo)
  mkdir -p "$font_dir"

  for font in "${fonts[@]}"; do
    if find "$font_dir" -iname "*${font}*Nerd*" -print -quit 2>/dev/null | grep -q .; then
      echo "$font Nerd Font already present."
      continue
    fi
    echo "Downloading $font Nerd Font..."
    if curl -fL "https://github.com/ryanoasis/nerd-fonts/releases/download/${version}/${font}.zip" \
        -o "/tmp/${font}.zip"; then
      mkdir -p "$font_dir/${font}-NF"
      unzip -oq "/tmp/${font}.zip" -d "$font_dir/${font}-NF"
      rm -f "/tmp/${font}.zip"
    else
      echo "Warning: failed to download $font, skipping."
    fi
  done
  fc-cache -f >/dev/null 2>&1 || true
}

install_dnfseek() {
  header "Installing dnfseek (pacseek replacement)"
  if command -v dnfseek >/dev/null 2>&1; then
    echo "dnfseek already present."
    return
  fi
  local work_dir
  work_dir=$(mktemp -d)
  if git clone --depth=1 https://github.com/OmarHesham2356/dnfseek.git "$work_dir/dnfseek"; then
    sudo install -m755 "$work_dir/dnfseek/dnfseek.sh" /usr/local/bin/dnfseek
  else
    echo "Warning: failed to clone dnfseek, skipping."
  fi
  rm -rf "$work_dir"
}

install_kurve_cava_plugin() {
  header "Building Kurve CAVA Visualizer Plugin"
  local work_dir
  work_dir=$(mktemp -d)
  if git clone --depth=1 --branch v3.5.1 https://github.com/luisbocanegra/kurve.git "$work_dir/kurve"; then
    ( cd "$work_dir/kurve" && ./install.sh ) \
      || echo "Warning: Kurve plugin build failed; the widget will use its QtWebSockets fallback."
  else
    rm -rf "$work_dir/kurve"
    if git clone --depth=1 https://github.com/luisbocanegra/kurve.git "$work_dir/kurve"; then
      ( cd "$work_dir/kurve" && ./install.sh ) \
        || echo "Warning: Kurve plugin build failed; the widget will use its QtWebSockets fallback."
    else
      echo "Warning: failed to clone Kurve; the widget will use its QtWebSockets fallback."
    fi
  fi
  rm -rf "$work_dir"
}

install_oh_my_posh() {
  if command -v oh-my-posh >/dev/null 2>&1; then
    echo "oh-my-posh already present."
    return
  fi
  header "Installing Oh-My-Posh"
  local installer
  installer=$(mktemp)
  if ! curl -fsSL https://ohmyposh.dev/install.sh -o "$installer"; then
    rm -f "$installer"
    echo "Failed to download the Oh-My-Posh installer."
    return 1
  fi
  if sudo bash "$installer" -d /usr/local/bin; then
    rm -f "$installer"
  else
    rm -f "$installer"
    return 1
  fi
}

install_fedora_packages() {
  header "Installing Fedora Packages"
  # RPM Fusion should be enabled for Fedora systems that need multimedia codecs.
  sudo dnf install -y \
    git curl unzip fzf jq xmlstarlet ImageMagick fastfetch btop cava python3 \
    kvantum kde-connect python3-websockets qt6-qtwebsockets-devel \
    fira-code-fonts google-noto-emoji-fonts adw-gtk3-theme fontconfig \
    gcc-c++ cmake extra-cmake-modules libplasma-devel

  install_kurve_cava_plugin
  install_nerd_fonts
  install_oh_my_posh
  install_dnfseek
}

#############################################
# Shared steps
#############################################

# Tela-circle purple icon theme installed from source
# (https://github.com/vinceliuice/Tela-circle-icon-theme).
install_tela_icons() {
  header "Installing Tela-circle Icon Theme"
  if [ -d "$HOME/.local/share/icons/Tela-circle-purple-dark" ] \
     || [ -d /usr/share/icons/Tela-circle-purple-dark ]; then
    echo "Tela-circle already present."
    return
  fi
  rm -rf /tmp/Tela-circle
  if git clone --depth=1 https://github.com/vinceliuice/Tela-circle-icon-theme.git /tmp/Tela-circle; then
    ( cd /tmp/Tela-circle && ./install.sh -c purple ) || echo "Warning: Tela-circle install failed."
    rm -rf /tmp/Tela-circle
  else
    echo "Warning: failed to clone Tela-circle, skipping."
  fi
}

# XeroLinux KDE wallpaper set (kde-wallpapers pkg from the XeroLinux Arch repo).
# Installed from source: the repo mirrors the system tree under usr/, matching
# the PKGBUILD which copies the repo root to / (minus docs).
install_xero_wallpapers() {
  header "Installing XeroLinux KDE Wallpapers"
  rm -rf /tmp/kde-wallpapers
  if git clone --depth=1 https://github.com/xerolinux/kde-wallpapers.git /tmp/kde-wallpapers; then
    sudo cp -rf /tmp/kde-wallpapers/usr/. /usr/
    rm -rf /tmp/kde-wallpapers
  else
    echo "Warning: failed to clone kde-wallpapers, skipping."
  fi
}

# Remove Arch-only applets and package-manager config on Fedora.
strip_arch_plasmoids() {
  local home="$1"
  rm -rf "$home/.local/share/plasma/plasmoids/com.github.exequtic.apdatifier" \
         "$home/.config/apdatifier" \
         "$home/.config/pacseek"
}

adapt_fastfetch_for_fedora() {
  local config="$1/.config/fastfetch/config.jsonc"
  [ -f "$config" ] || return 0
  sed -i \
    -e 's#"source": "~/.config/fastfetch/ArchP.png",#"source": "fedora",#' \
    -e 's#"type": "kitty",#"type": "builtin",#' \
    -e 's#"width": 30,#"width": 13,#' \
    -e 's#"top": 8,#"top": 6,#' \
    "$config"
  python3 - "$config" <<'PY'
import re
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as file:
    config = file.read()
pattern = re.compile(r'"type": "kernel",(\s*\n\s*"key": "[^"]*",\s*\n\s*"keyColor": "yellow")')
replacement = (
    '"type": "command",\\1,\\n'
    '            "text": "echo Linux $(uname -r | sed \'s/\\\\.fc[0-9]*\\\\..*//\')"'
)
config = pattern.sub(replacement, config, count=1)
with open(path, "w", encoding="utf-8") as file:
    file.write(config)
PY
}

adapt_configs_for_fedora() {
  local home="$1"
  strip_arch_plasmoids "$home"
  adapt_fastfetch_for_fedora "$home"
  local applet_config="$home/.config/plasma-org.kde.plasma.desktop-appletsrc"
  [ ! -f "$applet_config" ] || \
    sed -i 's/^customButtonImage=distributor-logo-archlinux/customButtonImage=goa-account-fedora/' "$applet_config"
  local konsole_profile="$home/.local/share/konsole/XeroLinux.profile"
  [ ! -f "$konsole_profile" ] || \
    sed -i 's/^TerminalColumns=105$/TerminalColumns=120/' "$konsole_profile"
}

#############################################
# Run package setup for detected distro
#############################################
if [ "$DISTRO" = "arch" ]; then
  install_arch_packages
else
  install_fedora_packages
fi

install_tela_icons
install_xero_wallpapers

header "Backing Up & Applying Rice"
backup_dir="$HOME/.config-backup-$(date +%Y.%m.%d-%H.%M.%S)"
echo "Backing up current config to $backup_dir"
cp -Rf ~/.config "$backup_dir"
cp -Rf Configs/Home/. ~
sudo cp -Rf Configs/System/. /
sudo cp -Rf Configs/Home/. /root/

if [ "$DISTRO" = "fedora" ]; then
  header "Adapting Configs For Fedora"
  adapt_configs_for_fedora "$HOME"
  sudo bash -c "$(declare -f adapt_configs_for_fedora strip_arch_plasmoids adapt_fastfetch_for_fedora); adapt_configs_for_fedora /root"
fi

header "Setting up Fastfetch"
read -p "Enable fastfetch on terminal launch? (y/n): " response
if [[ $response =~ ^[Yy]$ ]]; then
  shell_rc="$HOME/.${SHELL##*/}rc"
  if ! grep -Fxq 'fastfetch' "$shell_rc"; then
    echo -e "\nfastfetch" >> "$shell_rc"
    echo "fastfetch added to $shell_rc"
  else
    echo "fastfetch already present in $shell_rc"
  fi
else
  echo "Skipped fastfetch setup."
fi

header "Injecting Oh-My-Posh into Bash"
bashrc_file="$HOME/.bashrc"
grep -qxF '# Oh-My-Posh Config' "$bashrc_file" || echo -e '\n# Oh-My-Posh Config' >> "$bashrc_file"
grep -qxF 'eval "$(oh-my-posh init bash --config $HOME/.config/ohmyposh/xero.omp.json)"' "$bashrc_file" || \
  echo 'eval "$(oh-my-posh init bash --config $HOME/.config/ohmyposh/xero.omp.json)"' >> "$bashrc_file"
echo "Oh-My-Posh injection complete."

# Set or append a KEY=VALUE option in /etc/default/grub.
set_grub_option() {
  local key="$1" val="$2"
  if grep -q "^${key}=" /etc/default/grub; then
    sudo sed -i "s/^${key}=.*/${key}=${val}/" /etc/default/grub
  else
    echo "${key}=${val}" | sudo tee -a /etc/default/grub >/dev/null
  fi
}

header "Installing GRUB Theme"
if [ -d "/boot/grub" ] || [ -d "/boot/grub2" ]; then
  # Apply /etc/default/grub tweaks BEFORE Grub.sh regenerates grub.cfg.
  set_grub_option GRUB_GFXMODE 1920x1080x32
  if [ "$DISTRO" = "fedora" ]; then
    set_grub_option GRUB_TIMEOUT 5
    set_grub_option GRUB_TIMEOUT_STYLE menu
  fi
  sudo ./Grub.sh
else
  echo "GRUB not detected, skipping theme."
fi

header "Installing Layan KDE Theme"
if git clone https://github.com/vinceliuice/Layan-kde.git; then
  cd Layan-kde && sh install.sh && cd .. && rm -rf Layan-kde
else
  echo "Failed to install Layan-kde"
fi

center_box "All Done" "Setup Complete!" "Please reboot to apply settings."
