#!/usr/bin/env zsh
emulate -L zsh
setopt err_exit no_unset pipe_fail extended_glob

REPO_DIR=${0:A:h}

info() { print -P "%F{cyan}==>%f %B$*%b" }
warn() { print -P "%F{yellow}==>%f %B$*%b" >&2 }
die()  { print -P "%F{red}==> ERROR:%f %B$*%b" >&2; exit 1 }

link_dotfile() {
  local src=${1:A} dst=$2

  [[ -e $src ]] || die "Missing source path: $src"

  if [[ -L $dst && ${dst:A} == $src ]]; then
    return 0
  fi

  if [[ -e $dst || -L $dst ]]; then
    rm -rf "$dst"
  fi

  mkdir -p "${dst:h}"
  ln -s "$src" "$dst"
  info "Linked $dst -> $src"
}

configure_pacman() {
  info "Configuring pacman"
  sudo sed -i -E \
    's/^#Color$/Color/; s/^#ParallelDownloads[[:space:]]*=[[:space:]]*[0-9]+/ParallelDownloads = 3/' \
    /etc/pacman.conf

  if ! grep -q '^ILoveCandy$' /etc/pacman.conf; then
    sudo sed -i '/^Color$/a ILoveCandy' /etc/pacman.conf
  fi
}

ensure_paru() {
  if (( $+commands[paru] )); then
    return 0
  fi

  info "Bootstrapping paru-bin from AUR"
  sudo pacman -Syu --needed --noconfirm base-devel git

  local tmpdir
  tmpdir=$(mktemp -d)
  {
    git clone --depth=1 https://aur.archlinux.org/paru-bin.git "$tmpdir/paru-bin"
    (cd "$tmpdir/paru-bin" && makepkg -si --noconfirm)
  } always {
    rm -rf "$tmpdir"
  }
}

install_packages() {
  info "Installing packages from $REPO_DIR/packages"
  local -a pkgs
  local line

  while IFS= read -r line || [[ -n $line ]]; do
    line=${line%%\#*}
    pkgs+=(${=line})
  done < "$REPO_DIR/packages"

  if (( ${#pkgs} > 0 )); then
    paru -Syu --needed --noconfirm "${pkgs[@]}"
  fi
}

enable_daemon_services() {
  local svc
  for svc in "$@"; do
    if [[ -d /run/systemd/system ]]; then
      sudo systemctl enable --now "$svc"
    else
      sudo systemctl enable "$svc"
    fi
  done
}

kernel_headers_pkg() {
  case $(uname -r) in
    *-lts*)      print -r -- linux-lts-headers ;;
    *-zen*)      print -r -- linux-zen-headers ;;
    *-hardened*) print -r -- linux-hardened-headers ;;
    *)           print -r -- linux-headers ;;
  esac
}

setup_hyperv_gpup() {
  local kver wsl_branch
  kver=$(uname -r)

  if [[ ! -d /lib/modules/$kver/build ]]; then
    warn "Kernel headers missing for $kver; skipping dxgkrnl build (boot linux-lts and re-run)."
    return 0
  fi

  case $kver in
    6.18.*|7.*) wsl_branch=linux-msft-wsl-6.18.y ;;
    *)
      warn "Unsupported kernel '$kver' for dxgkrnl (use linux-lts 6.18.y); skipping dxgkrnl build."
      return 0
      ;;
  esac

  if ! dkms status -m dxgkrnl -k "$kver" | grep -q 'installed'; then
    info "Building dxgkrnl DKMS module for $kver ($wsl_branch)"
    local tmpdir commit ver srcdir
    tmpdir=$(mktemp -d)
    {
      git clone --filter=blob:none --branch="$wsl_branch" --no-checkout --depth=1 \
        https://github.com/microsoft/WSL2-Linux-Kernel.git "$tmpdir/wsl"
      git -C "$tmpdir/wsl" sparse-checkout set --no-cone \
        /drivers/hv/dxgkrnl /include/uapi/misc/d3dkmthk.h
      git -C "$tmpdir/wsl" checkout -f "$wsl_branch"

      if ! grep -q 'HV_GPUP_DXGK_GLOBAL_GUID' "$tmpdir/wsl/drivers/hv/dxgkrnl/dxgmodule.c"; then
        curl -fsSL https://raw.githubusercontent.com/staralt/dxgkrnl-dkms/main/linux-msft-wsl-5.15.y/0001-Add-a-gpu-pv-support.patch \
          | git -C "$tmpdir/wsl" apply -v
      fi

      commit=$(git -C "$tmpdir/wsl" rev-parse --short HEAD)
      ver="6.18-${commit}"
      srcdir="/usr/src/dxgkrnl-${ver}"

      sudo dkms remove -m dxgkrnl -v "$ver" --all >/dev/null 2>&1 || true
      sudo rm -rf "$srcdir"
      sudo mkdir -p "$srcdir/include"
      sudo cp -rf "$tmpdir/wsl/drivers/hv/dxgkrnl/"* "$srcdir/"
      sudo cp -rf "$tmpdir/wsl/include/"* "$srcdir/include/"

      # Mainline linux/hyperv.h omits the WSL2 GPU-P VMBus GUID macros.
      if ! grep -q 'HV_GPUP_DXGK_GLOBAL_GUID' "$srcdir/dxgkrnl.h"; then
        sudo awk '
          { print }
          /#include <linux\/hyperv\.h>/ {
            print ""
            print "#ifndef HV_GPUP_DXGK_GLOBAL_GUID"
            print "#define HV_GPUP_DXGK_GLOBAL_GUID \\"
            print "\t.guid = GUID_INIT(0xdde9cbc0, 0x5060, 0x4436, 0x94, 0x48, \\"
            print "\t\t\t  0xea, 0x12, 0x54, 0xa5, 0xd1, 0x77)"
            print "#endif"
            print "#ifndef HV_GPUP_DXGK_VGPU_GUID"
            print "#define HV_GPUP_DXGK_VGPU_GUID \\"
            print "\t.guid = GUID_INIT(0x6e382d18, 0x3336, 0x4f4b, 0xac, 0xc4, \\"
            print "\t\t\t  0x2b, 0x77, 0x03, 0xd4, 0xdf, 0x4a)"
            print "#endif"
          }
        ' "$srcdir/dxgkrnl.h" | sudo tee "$srcdir/dxgkrnl.h.tmp" >/dev/null
        sudo mv "$srcdir/dxgkrnl.h.tmp" "$srcdir/dxgkrnl.h"
      fi

      sudo sed -i 's/\$(CONFIG_DXGKRNL)/m/' "$srcdir/Makefile"
      sudo tee -a "$srcdir/Makefile" >/dev/null << 'EOF'
KERNEL_INCLUDE_PATH = /lib/modules/$(if $(kernelver),$(kernelver),$(KERNELRELEASE))/build/include
EXTRA_CFLAGS += -I$(src)/include -D_MAIN_KERNEL_ -I$(KERNEL_INCLUDE_PATH)/linux -include $(KERNEL_INCLUDE_PATH)/linux/vmalloc.h
ccflags-y += $(EXTRA_CFLAGS)
EOF

      sudo tee "$srcdir/dkms.conf" >/dev/null << EOF
PACKAGE_NAME="dxgkrnl"
PACKAGE_VERSION="$ver"
BUILT_MODULE_NAME[0]="dxgkrnl"
DEST_MODULE_LOCATION[0]="/kernel/drivers/hv/dxgkrnl/"
AUTOINSTALL="yes"
EOF

      if sudo dkms add -m dxgkrnl -v "$ver" \
        && sudo dkms build -m dxgkrnl -v "$ver" -k "$kver" \
        && sudo dkms install -m dxgkrnl -v "$ver" -k "$kver"; then
        printf 'dxgkrnl\n' | sudo tee /etc/modules-load.d/dxgkrnl.conf >/dev/null
        sudo modprobe dxgkrnl || warn "Reboot required or GPU-P adapter missing for dxgkrnl."
      else
        warn "dxgkrnl DKMS build failed for $kver (see docs/hyperv-gpu-p.md; linux-lts 6.18.y recommended)."
      fi
    } always {
      rm -rf "$tmpdir"
    }
  fi

  if [[ -d $HOME/wsl ]]; then
    info "Installing host WSL/GPU libraries to /usr/lib/wsl"
    sudo rm -rf /usr/lib/wsl
    sudo mv "$HOME/wsl" /usr/lib/wsl
    [[ -d /usr/lib/wsl/drivers ]] && sudo chmod -R 555 /usr/lib/wsl/drivers
    [[ -d /usr/lib/wsl/lib ]] && sudo chmod -R 755 /usr/lib/wsl/lib
    sudo chown -R root:root /usr/lib/wsl
  fi

  if [[ -d /usr/lib/wsl/lib ]]; then
    [[ -e /usr/lib/wsl/lib/libd3d12core.so ]] && sudo ln -sf libd3d12core.so /usr/lib/wsl/lib/libD3D12Core.so
    [[ -e /usr/lib/wsl/lib/libcuda.so ]] && sudo ln -sf libcuda.so /usr/lib/wsl/lib/libcuda.so.1
    [[ -e /usr/lib/wsl/lib/libnvoptix.so.1 ]] && sudo ln -sf libnvoptix.so.1 /usr/lib/wsl/lib/libnvoptix_loader.so.1
    printf '/usr/lib/wsl/lib\n' | sudo tee /etc/ld.so.conf.d/wsl.conf >/dev/null
    sudo ldconfig
  else
    warn "/usr/lib/wsl/lib not found; copy host GPU/WSL libs (docs/hyperv-gpu-p.md) and re-run install.zsh."
  fi
}

install_vm_guest_utils() {
  local vendor
  vendor=$(systemd-detect-virt 2>/dev/null || true)
  info "Detected virtualization vendor: ${vendor:-none}"

  local -a vm_pkgs vm_services
  case $vendor in
    oracle)
      vm_pkgs=(virtualbox-guest-utils)
      vm_services=(vboxservice.service)
      ;;
    vmware)
      vm_pkgs=(open-vm-tools gtkmm3 libxtst xf86-input-vmmouse mesa)
      vm_services=(vmtoolsd.service vmware-vmblock-fuse.service)
      ;;
    microsoft)
      vm_pkgs=(hyperv mesa vulkan-dzn dkms $(kernel_headers_pkg))
      vm_services=(hv_kvp_daemon.service hv_vss_daemon.service)
      ;;
    none|"")
      info "Bare-metal environment detected; skipping VM guest utils."
      ;;
    *)
      warn "Unsupported virtualization vendor '$vendor'; skipping VM guest utils."
      ;;
  esac

  if (( ${#vm_pkgs} > 0 )); then
    paru -S --needed --noconfirm "${vm_pkgs[@]}"
    enable_daemon_services "${vm_services[@]}"
  fi

  if [[ $vendor == microsoft ]]; then
    info "Configuring Xorg for Hyper-V DRM"
    sudo mkdir -p /etc/X11/xorg.conf.d
    sudo tee /etc/X11/xorg.conf.d/10-hyperv.conf >/dev/null << 'EOF'
Section "OutputClass"
    Identifier "HyperV"
    MatchDriver "hyperv_drm"
    Driver "modesetting"
    Option "PrimaryGPU" "true"
    Option "AccelMethod" "none"
EndSection
EOF
    setup_hyperv_gpup
  fi
}

configure_system() {
  info "Merging /etc/environment"
  local env_src="$REPO_DIR/root/etc/environment"
  if [[ -f $env_src ]]; then
    local line key escaped
    while IFS= read -r line || [[ -n $line ]]; do
      [[ -z $line || $line == '#'* ]] && continue
      key=${line%%=*}
      escaped=${line//\\/\\\\}
      escaped=${escaped//&/\\&}
      escaped=${escaped//|/\\|}
      if [[ -f /etc/environment ]] && grep -q "^${key}=" /etc/environment; then
        sudo sed -i "s|^${key}=.*|${escaped}|" /etc/environment
      else
        printf '%s\n' "$line" | sudo tee -a /etc/environment >/dev/null
      fi
    done < "$env_src"
  fi

  info "Configuring ly display manager"
  sudo systemctl enable ly@tty1.service
  sudo systemctl disable getty@tty1.service
}

link_dotfiles() {
  info "Linking dotfiles into $HOME"
  mkdir -p "$HOME/.config"

  local src
  for src in "$REPO_DIR"/.[^.]*(N); do
    [[ ${src:t} == (.git|.gitignore|.gitmodules|.config) ]] && continue
    link_dotfile "$src" "$HOME/${src:t}"
  done

  for src in "$REPO_DIR"/.config/*(DN); do
    link_dotfile "$src" "$HOME/.config/${src:t}"
  done

  link_dotfile "$REPO_DIR/wallpapers/raiden_shogun_asmoday.png" "$HOME/wallpaper"
}

configure_shell() {
  local zsh_bin=${commands[zsh]:-/usr/bin/zsh}
  local current_shell
  current_shell=$(getent passwd "$USER" | cut -d: -f7)

  if [[ $current_shell != $zsh_bin ]]; then
    info "Setting default shell to $zsh_bin"
    sudo chsh -s "$zsh_bin" "$USER"
  fi

  if [[ -r /usr/share/zsh-antidote/antidote.zsh && -f $HOME/.zsh_plugins.txt ]]; then
    info "Initializing antidote plugins"
    zsh -c 'source /usr/share/zsh-antidote/antidote.zsh && antidote load' || \
      warn "Antidote pre-load failed; plugins will load on next zsh start."
  fi
}

main() {
  (( EUID == 0 )) && die "Run this script as your regular user (with sudo), not as root."
  (( $+commands[sudo] )) || die "sudo is required."
  sudo -v

  configure_pacman
  ensure_paru
  install_packages
  install_vm_guest_utils
  configure_system
  link_dotfiles
  configure_shell

  info "Installation complete! Reboot or log out to start ly on tty1."
}

main "$@"
