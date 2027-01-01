#!/usr/bin/env bash
# Sets up t3os on an Ubuntu 26.04 that already runs, on x86_64 or arm64, such as an OrbStack
# machine on a Mac with Apple silicon. It does what late.sh does, without the parts for a PC:
# no stick, and no change to the disks, the boot, the kernel, the network, SSH or the name.
#   sudo stick/existing.sh     run it ON that machine, from a checkout
# Use a new machine. Agents get `sudo` without a password, and the firewall closes every port
# except SSH to the internet. T3OS_USER, T3CODE_CHANNEL and T3CODE_PORT can be set.
# It waits for t3os-firstboot, which retries by itself. Then run desktop.sh, see docs/setup-by-hand.md.
set -euo pipefail
fail() { echo "existing: $*" >&2; exit 1; }

# A wrong machine gets no change at all.
[[ $(uname -s) == Linux ]] || fail "run this on the Linux machine, not on your own computer"
((EUID == 0)) || fail "run it with sudo"
# shellcheck source=/dev/null
[[ $(. /etc/os-release && echo "$ID $VERSION_ID") == "ubuntu 26.04" ]] || fail "this is not Ubuntu 26.04"
case $(dpkg --print-architecture) in amd64 | arm64) ;; *) fail "the processor must be x86_64 or arm64" ;; esac
[[ -d /run/systemd/system ]] || fail "systemd does not run here"
user=${T3OS_USER:-${SUDO_USER:-}}
channel=${T3CODE_CHANNEL:-stable} port=${T3CODE_PORT:-}
[[ $user =~ ^[a-z_][a-z0-9_-]*$ && $user != root ]] && home=$(getent passwd "$user" | cut -d: -f6) ||
  fail "name the login user: T3OS_USER=<name>"
# First boot and its services use this path.
[[ $home == "/home/$user" ]] || fail "the home folder of $user must be /home/$user"
[[ $channel =~ ^(stable|nightly|preview)$ ]] || fail "T3CODE_CHANNEL must be stable, nightly, or preview"
[[ -z $port || $port =~ ^[1-9][0-9]{3,4}$ ]] || fail "T3CODE_PORT must be a number from 1024 to 65535"
[[ ! -e /etc/t3os/settings ]] || grep -qx T3OS_EXISTING=1 /etc/t3os/settings || fail "this is a t3os PC already"
# The firewall opens only port 22.
if command -v sshd >/dev/null && sshd -T 2>/dev/null | grep '^port ' | grep -qvx 'port 22'; then
  fail "SSH uses another port than 22. Add it to public_tcp in stick/root/etc/t3os/firewall.nft, then remove this check"
fi

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
field_of() { sed -n "s/^$1=//p" "$root/VERSION"; }
# Git writes the commit into VERSION when it makes a tarball. In a clone, ask Git. The
# clone belongs to the user and this is root, so Git wants to hear that the folder is safe.
commit=$(field_of commit) modified=false
if [[ ! $commit =~ ^[0-9a-f]{40}$ ]]; then
  git=(git -c safe.directory="$root" -C "$root")
  commit=$("${git[@]}" rev-parse HEAD) || fail "$root is not a release or a Git clone"
  [[ -z $("${git[@]}" status --porcelain -- stick bin docs VERSION) ]] || modified=true
fi

# What the PC gets from Ubuntu Server, and smaller images do not have.
export DEBIAN_FRONTEND=noninteractive
apt-get -q update
apt-get -qy install nftables openssh-client rsync strace xz-utils zstd ca-certificates dbus-user-session

umask 022
paths=(etc/claude-code etc/codex etc/gtk-3.0 etc/gtk-4.0 etc/needrestart etc/security etc/tmux.conf
  etc/t3os/AGENTS.md etc/t3os/firewall.nft etc/tmpfiles.d/t3os-spaces.conf etc/tmpfiles.d/t3os-terminals.conf
  etc/update-motd.d etc/xdg etc/apt/apt.conf.d/53t3os-apps etc/apt/apt.conf.d/55t3os-lock
  etc/systemd/user etc/systemd/user.conf.d etc/systemd/system/t3os-firstboot.service
  etc/systemd/system/t3os-firewall.service etc/systemd/system/t3os-tailscale.service usr)
# A container shares the kernel settings with its host.
systemd-detect-virt -cq || paths+=(etc/sysctl.d/90-t3os.conf)
# The modes of the checkout can be private, so set them, as build.sh does.
tar -C "$here/root" --owner=root --group=root --mode=u=rwX,go=rX -cf - "${paths[@]}" | tar -C / --no-overwrite-dir -xf -
install -m 755 "$root/bin/t3os-doctor" /usr/local/bin/
install -m 644 "$here/install-linux-user.sh" /usr/local/share/t3os/
while read -r _ file _; do
  file=${file%%#*}
  install -D -m 644 "$root/$file" "/usr/local/share/t3os/guide/$file"
done < <(echo "- docs/guide.txt" && grep -v '^#' "$root/docs/guide.txt")
systemd-detect-virt -cq || sysctl -q -p /etc/sysctl.d/90-t3os.conf

cat >/etc/t3os/settings <<EOF
T3OS_USER=$user
T3OS_HOSTNAME=
T3OS_HOSTNAME_PREFIX=t3os
T3CODE_CHANNEL=$channel
T3OS_INSTALL_PING=0
T3OS_LOCK_PASSWORD=0
T3OS_EXISTING=1
EOF
echo "$user ALL=(ALL) NOPASSWD:ALL" >/etc/sudoers.d/90-t3os
chmod 440 /etc/sudoers.d/90-t3os

mkdir -p /var/lib/t3os
touch /var/lib/t3os/{storage,name}.done # the disks and the name stay
if [[ ! -e /var/lib/t3os/history.jsonl ]]; then
  build=$(date -u +%Y%m%d-%H%M%S)
  echo "$build" >/etc/t3os/build-id
  printf '{"time":"%s","kind":"install","version":"%s","stage":"%s","commit":"%s","modified":%s,"build":"%s","by":"existing.sh"}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(field_of version)" "$(field_of stage)" "$commit" "$modified" "$build" \
    >/var/lib/t3os/history.jsonl
fi
# Before T3 Code is there, so that it never opens its default port.
if [[ -n $port ]]; then
  folder=$home/.config/systemd/user/t3code.service.d
  runuser -u "$user" -- mkdir -p "$folder"
  printf '[Service]\nEnvironment=T3CODE_PORT=%s\n' "$port" | runuser -u "$user" -- tee "$folder/port.conf" >/dev/null
fi

systemctl daemon-reload
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target
# /tmp on disk from the next restart, as in late.sh. A RAM /tmp fills up.
systemctl mask tmp.mount
systemctl enable --now t3os-firewall.service
# An OrbStack machine has no systemd-resolved, and then this service waits 2 minutes for DNS at
# each start. Not disable: netplan enables it again. First boot has its own wait for the internet.
systemctl -q is-active systemd-resolved.service || systemctl mask systemd-networkd-wait-online.service
systemctl enable t3os-firstboot.service
systemctl start --no-block t3os-firstboot.service
echo "existing: first boot runs. Log: journalctl -fu t3os-firstboot"
# It restarts itself after a failure, and it ends with this file.
until [[ -e /var/lib/t3os/done ]] && ! systemctl -q is-active t3os-firstboot.service; do sleep 3; done
journalctl -u t3os-firstboot.service -o cat --no-pager | grep '^t3os: ' | tail -n 1
