#!/usr/bin/env bash

set -eu

EN_LOCALE="en_US.UTF-8 UTF-8"
LOCALE=""
BOOT_DIR=""
USERNAME=""
NVIDIA=""
ZONEINFO=""

while [[ "${1-}" ]]; do
	case "${1-}" in
		"--zone-info")
			shift
			ZONEINFO="$1"
			;;
		"--locale")
			shift
			LOCALE="$1"
			;;
		"--with-nvidia")
			NVIDIA="y"
			;;
		"--username")
			shift
			USERNAME="$1"
			;;
		"--boot-dir")
			shift
			BOOT_DIR="$1"
			;;
		*)
			echo "Unknown param $1"
			exit 1
	esac
	shift
done

echo "Configuration:"
echo "BOOT_DIR: $BOOT_DIR"
echo "USERNAME: $USERNAME"
echo "NVIDIA: $NVIDIA"
echo "LOCALE: $LOCALE"
echo "ZONEINFO: $ZONEINFO"
echo

echo -n "Proceed? [y/N] "
read proceed
if [[  "${proceed,,}" != "y" ]]; then
	echo "Aborting"
	exit 1
fi

echo "Ok, doing some safety checks"

if [[ "$(whoami)" != "root" ]]; then
	echo "Run this as root"
	exit 1
fi

echo "Starting"

function is_executable {
    test -x "$(command -v "$1")"
}
function cdmktemp {
	echo "Entering temp directory"
	cd "$(mktemp -d)"
}
cdmktemp

function run_as_user {
	sudo -u "$USERNAME" bash -c "$*"
}

function setup_locale {
	echo "Setting locale"
	local locale="$1"
	sed -i "s/#$locale/$locale/" /etc/locale.gen
}

function setup_locale_conf {
	echo "Setting up locale configuration"
	local en_locale="$(awk '{print $1}' <<<"$EN_LOCALE")"	
	local locale="$(awk '{print $1}' <<<"$LOCALE")"
tee /etc/locale.conf << EOF
LANG=$en_locale
LC_CTYPE=$en_locale
LC_MESSAGES=$en_locale
LC_NUMERIC=$locale
LC_TIME=$locale
LC_COLLATE=$locale
LC_MONETARY=$locale
LC_PAPER=$locale
LC_NAME=$locale
LC_ADDRESS=$locale
LC_TELEPHONE=$locale
LC_MEASUREMENT=$locale
LC_IDENTIFICATION=$locale
EOF
}

function setup_hostname {
	echo "Setting up hostname"
	echo "${USERNAME}arch" >/etc/hostname
}

function setup_root_password {
	echo "Setting up root password"
	passwd
}

function setup_pacman_configs {
	echo "Setting up pacman config"
	sed -i 's/#Color/Color/' /etc/pacman.conf
	sed -i 's/ debug / !debug /' /etc/makepkg.conf
}

function setup_packages {
	echo "Setting up packages"
	packages=(
		"llvm"
		"clang"
		"rustup"
		"rust-analyzer"
		"plasma-meta"
		"plasma-login-manager"
		"which"
		"sudo"
		"vim"
		"networkmanager"
		"lvm2"
		"firefox"
		"docker"
		"git-delta"
		"bat"
		"rate-mirrors"
		"pacman-contrib"
		"neovim"
		"ufw"
		"less"
		"git"
		"man-db"
		"man-pages"
		"ripgrep"
		"fd"
		"fzf"
		"tmux"
		"stow"
		"kitty"
		"zsh"
		"eza"
		"tree-sitter-cli"
		"zoxide"
		"unzip"
		"go"
		"vivid"
		"wl-clipboard"
		"mpv"
		"gwenview"
	)

	if [[ "$NVIDIA" ]]; then
		packages+=("nvidia-open-dkms")
		packages+=("linux-headers")
	fi

	pacman -S "${packages[@]}"
}

function setup_docker {
	echo "Setting up docker"
	systemctl enable docker
}

function setup_paccache {
	echo "Setting up paccache"
	systemctl enable paccache.timer
}

function setup_firewall {
	echo "Setting up firewall"
	ufw enable
	systemctl enable ufw
}

function setup_dotfiles {
	echo "Setting up dotfiles"
	run_as_user git clone 'https://github.com/tronikelis/dotfiles.git' '~/dotfiles'

	run_as_user mkdir -p '~/.config/tmux'
	run_as_user mkdir -p '~/.local/bin'
	run_as_user '~/dotfiles/bin/sync'

	run_as_user bat cache --build
}

function setup_xremap {
	echo "Setting up xremap"
tee /etc/systemd/system/xremap.service << EOF
[Unit]
Description=Xremap

[Service]
Type=simple
ExecStart=/usr/bin/xremap --watch /etc/xremap.yml
Restart=always
IPAddressDeny=any

[Install]
WantedBy=multi-user.target
EOF

tee /etc/xremap.yml << EOF
modmap:
  - name: Global
    remap:
      CapsLock: Ctrl_L
EOF

	systemctl enable xremap
}

function setup_tmux {
	echo "Setting up tmux"
	run_as_user mkdir -p '~/.tmux/plugins'
	run_as_user git clone https://github.com/tmux-plugins/tpm '~/.tmux/plugins/tpm'
}

function setup_fonts {
	echo "Setting up fonts"
	cdmktemp
	run_as_user mkdir -p '~/.local/share/fonts'

	curl -LO 'https://github.com/ryanoasis/nerd-fonts/releases/download/v3.5.1/NerdFontsSymbolsOnly.zip'
	unzip 'NerdFontsSymbolsOnly.zip'
	cp *.ttf "/home/$USERNAME/.local/share/fonts"

	curl -LO 'https://download.jetbrains.com/fonts/JetBrainsMono-2.304.zip'
	unzip "JetBrainsMono-2.304.zip"
	cp fonts/ttf/* "/home/$USERNAME/.local/share/fonts"

	chown -R "$USERNAME":"$USERNAME" "/home/$USERNAME/.local/share/fonts"
	chmod 755 "/home/$USERNAME/.local/share/fonts"
	chmod 644 /home/$USERNAME/.local/share/fonts/*

	run_as_user fc-cache -r
}

function setup_ratemirrors {
	echo "Setting up ratemirrors"
	groupadd mirrorlistchangers
	useradd -g mirrorlistchangers --system --shell /usr/bin/nologin --home-dir / ratemirrors

	chown root:mirrorlistchangers /etc/pacman.d/mirrorlist
	chmod 664 /etc/pacman.d/mirrorlist

tee /etc/systemd/system/ratemirrors.service << EOF
[Unit]
Description=rate-mirrors
After=network-online.target
Wants=network-online.target

[Service]
User=ratemirrors
Type=oneshot
ExecStart=$(which bash) -c 'set -euo pipefail; tmp="\$(rate-mirrors --protocol https arch)"; tee /etc/pacman.d/mirrorlist <<<"\$tmp"'

[Install]
WantedBy=multi-user.target
EOF

	systemctl enable ratemirrors
}

function setup_gitconfig {
	echo "Setting up gitconfig"
	run_as_user mkdir -p '~/.config/git'
run_as_user tee -a '~/.config/git/config' << EOF
[include]
	path = public.config

#[user]
#	email =
#	name =
#	signingkey =
#[gpg "ssh"]
#	program = ~/.config/git/scripts/ssh_program.sh
#	allowedSignersFile = ~/.ssh/git_allowed_signers
#[gpg]
#	format = ssh
EOF
}

function setup_networkmanager {
	echo "Setting up networkmanager"
	systemctl enable NetworkManager
tee /etc/NetworkManager/conf.d/10-privacy.conf << EOF
[connection]
ipv4.dhcp-send-hostname=no
ipv6.dhcp-send-hostname=no
ethernet.cloned-mac-address=random
wifi.cloned-mac-address=random
ipv6.ip6-privacy=2
ipv6.addr-gen-mode=stable-privacy

[device]
wifi.scan-rand-mac-address=yes
EOF
}

function setup_grub {
	echo "Setting up grub"
	pacman -S grub efibootmgr
	grub-install --target=x86_64-efi --efi-directory="$BOOT_DIR" --bootloader-id=GRUB2
	grub-mkconfig -o /boot/grub/grub.cfg
}

function setup_time {
	echo "Setting time"
	ln -sf "/usr/share/zoneinfo/$ZONEINFO" /etc/localtime
	hwclock --systohc
	systemctl enable systemd-timesyncd
}

function setup_user {
	echo "Setting up user"
	groupadd "$USERNAME"
	useradd -g "$USERNAME" -G wheel --shell "$(which zsh)" -m "$USERNAME"
	passwd "$USERNAME"
}

function setup_fstrim {
	echo "Setting up fstrim"
	systemctl enable fstrim.timer
}

function setup_login_manager {
	echo "Setting up plasmalogin"
	systemctl enable plasmalogin
}

setup_locale "$LOCALE"
setup_locale "$EN_LOCALE"
setup_locale_conf
locale-gen
setup_grub
setup_packages
setup_user
setup_time
setup_hostname
setup_root_password
setup_pacman_configs
setup_fstrim
setup_login_manager


setup_gitconfig
setup_tmux
setup_paccache
setup_firewall
setup_dotfiles
setup_xremap
setup_ratemirrors
setup_fonts
setup_networkmanager

setup_docker

echo "Finisihed! You might want to change /etc/mkinitcpio.conf, /etc/default/grub"
echo "Also if using encryption enable discard support /etc/crypttab"
