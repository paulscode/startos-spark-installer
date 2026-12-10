#!/usr/bin/env bash
#
# flash-startos-usb.sh - make a bootable StartOS USB installer for the
# ASUS Ascent GX10 / NVIDIA DGX Spark (and other ARM64 UEFI computers).
#
# Works on macOS and Linux. Easiest way to use it:
#
#     bash flash-startos-usb.sh
#
# ...then answer the questions. It finds the StartOS .iso in your Downloads
# folder, lists your USB drives, and asks before erasing anything.
#
# Or, without questions:
#
#     bash flash-startos-usb.sh [-y] <installer.iso> <usb-drive>
#
#     Linux:  bash flash-startos-usb.sh ~/Downloads/startos-..._aarch64-nvidia.iso /dev/sdc
#     macOS:  bash flash-startos-usb.sh ~/Downloads/startos-..._aarch64-nvidia.iso /dev/disk4
#
#     -y   don't ask for confirmation before erasing the USB drive
#
# Why not dd / balenaEtcher / Raspberry Pi Imager?
#   The StartOS ARM64 .iso files only contain a boot record for optical
#   discs (El Torito) and no partition table. Copied byte-for-byte onto a USB
#   drive, the computer's firmware finds nothing it can boot. This script
#   instead creates a FAT32 partition and copies the installer's files onto
#   it - the layout UEFI firmware boots from USB drives - then checks every
#   file against the installer's own checksums.

set -eo pipefail

LABEL="STARTOS"
MIN_DISK_BYTES=1000000000      # hide "drives" under 1 GB (card readers, audio interfaces...)
OS=$(uname -s)

if [ -t 1 ]; then
    B=$'\033[1m'; RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; N=$'\033[0m'
else
    B=""; RED=""; GRN=""; YEL=""; N=""
fi

say()  { printf '%s\n' "$*"; }
step() { printf '\n%s==> %s%s\n' "$B" "$*" "$N"; }
warn() { printf '%sWARNING:%s %s\n' "$YEL" "$N" "$*" >&2; }
die()  { printf '\n%sERROR:%s %s\n' "$RED" "$N" "$*" >&2; exit 1; }

# Read an answer from the keyboard (works even when the script is piped in).
ask() {
    printf '%s' "$1" >/dev/tty
    IFS= read -r REPLY </dev/tty || REPLY=""
}

usage() {
    sed -n '/^#     bash flash-startos-usb.sh \[-y\]/,/^#     -y/s/^# \{0,1\}//p' "$0" 2>/dev/null
    exit "${1:-1}"
}

# ---------------------------------------------------------------------------
# small helpers
# ---------------------------------------------------------------------------

# bytes -> "30.8 GB"
human() {
    awk -v b="${1:-0}" 'BEGIN { split("B KB MB GB TB", u, " "); i = 1
        while (b >= 1000 && i < 5) { b /= 1000; i++ }
        if (i == 1) printf "%d %s", b, u[i]; else printf "%.1f %s", b, u[i] }'
}

file_size() { ls -ln -- "$1" | awk '{print $5}'; }

abspath() {
    local dir
    dir=$(cd "$(dirname -- "$1")" && pwd -P) || return 1
    printf '%s/%s\n' "$dir" "$(basename -- "$1")"
}

# Turn a path typed or dragged into the terminal into a plain path.
clean_path() {
    local p="$1"
    p="${p#"${p%%[![:space:]]*}"}"          # trim leading space
    p="${p%"${p##*[![:space:]]}"}"          # trim trailing space
    case "$p" in
        \'*\') p="${p#\'}"; p="${p%\'}" ;;
        \"*\") p="${p#\"}"; p="${p%\"}" ;;
        *)     p=$(printf '%s' "$p" | sed 's/\\\(.\)/\1/g') ;;  # "My\ File" -> "My File"
    esac
    case "$p" in
        file://*) p="${p#file://}"; p=$(printf '%b' "${p//%/\\x}") ;;
        "~/"*)    p="$HOME/${p#\~/}" ;;
    esac
    printf '%s' "$p"
}

# ---------------------------------------------------------------------------
# platform-specific: listing and describing USB drives
# ---------------------------------------------------------------------------

linux_system_disk() {   # true if $1 holds a filesystem this computer runs from
    local mp
    while IFS= read -r mp; do
        case "$mp" in
            /|/boot|/boot/*|/home|/home/*|/usr|/usr/*|/var|/var/*|/etc|/opt|/srv|/gnu/store|\[SWAP\])
                return 0 ;;
        esac
    done < <( { lsblk -nlo MOUNTPOINTS "$1" 2>/dev/null || lsblk -nlo MOUNTPOINT "$1"; } \
              | sed 's/^[[:space:]]*//; /^$/d')
    return 1
}

disk_bytes() {
    case "$OS" in
        Linux)  lsblk -dbno SIZE "$1" 2>/dev/null | tr -d ' ' ;;
        Darwin) diskutil info "$1" 2>/dev/null \
                    | sed -nE 's/^ *(Disk|Total) Size: .*\(([0-9]+) Bytes\).*/\2/p' | head -n1 ;;
    esac
}

list_usb_disks() {
    local d tran rm size
    case "$OS" in
        Linux)
            for d in $(lsblk -dpno NAME,TYPE 2>/dev/null | awk '$2 == "disk" {print $1}'); do
                tran=$(lsblk -dno TRAN "$d" 2>/dev/null | tr -d ' ')
                rm=$(lsblk -dno RM "$d" 2>/dev/null | tr -d ' ')
                [ "$tran" = usb ] || [ "$rm" = 1 ] || continue
                size=$(disk_bytes "$d")
                [ "${size:-0}" -ge "$MIN_DISK_BYTES" ] || continue   # empty reader, audio interface, etc.
                linux_system_disk "$d" && continue
                printf '%s\n' "$d"
            done
            ;;
        Darwin)
            for d in $(diskutil list external physical 2>/dev/null | awk '/^\/dev\/disk[0-9]+/ {print $1}'); do
                size=$(disk_bytes "$d")
                [ "${size:-0}" -ge "$MIN_DISK_BYTES" ] || continue
                printf '%s\n' "$d"
            done
            ;;
    esac
}

disk_desc() {
    local d="$1" name="" labels="" p
    case "$OS" in
        Linux)
            name=$(lsblk -dno VENDOR,MODEL "$d" 2>/dev/null | tr -s ' ' | sed 's/^ //; s/ $//')
            labels=$(lsblk -lno LABEL "$d" 2>/dev/null | sed '/^[[:space:]]*$/d' | paste -sd, - | sed 's/,/, /g')
            ;;
        Darwin)
            name=$(diskutil info "$d" 2>/dev/null | sed -n 's/^ *Device \/ Media Name: *//p' | head -n1)
            labels=$(
                for p in $(diskutil list "$d" 2>/dev/null | awk '{print $NF}' | grep -E "^${d#/dev/}s[0-9]+$"); do
                    diskutil info "$p" 2>/dev/null | sed -n 's/^ *Volume Name: *//p' | head -n1
                done | sed '/^[[:space:]]*$/d; /Not applicable/d' | paste -sd, - | sed 's/,/, /g'
            ) || labels=""
            ;;
    esac
    printf '%s  %s' "$(human "$(disk_bytes "$d")")" "${name:-USB drive}"
    if [ -n "$labels" ]; then printf '  (currently holds: %s)' "$labels"; fi
    return 0
}

# ---------------------------------------------------------------------------
# questions
# ---------------------------------------------------------------------------

choose_iso() {
    local list=() seen="|" f a i n pattern
    # Offer the ARM64 installers (what the GX10 needs); if there are none, any StartOS .iso.
    for pattern in '*aarch64*' '*arm64*' '*'; do
        while IFS= read -r f; do
            [ -f "$f" ] || continue
            case "$(basename "$f")" in $pattern) ;; *) continue ;; esac
            a=$(abspath "$f") || continue
            case "$seen" in *"|$a|"*) continue ;; esac
            seen="$seen$a|"
            list+=("$a")
        done < <(ls -t "$HOME"/Downloads/startos*.iso "$HOME"/Desktop/startos*.iso ./startos*.iso 2>/dev/null || true)
        if [ "$pattern" = '*arm64*' ] && [ ${#list[@]} -gt 0 ]; then break; fi
    done

    n=${#list[@]}
    if [ "$n" -gt 0 ]; then
        step "Which StartOS installer should go on the USB drive?"
        i=1
        for f in "${list[@]}"; do
            printf '  %s[%d]%s %s  (%s)\n' "$B" "$i" "$N" "$(basename "$f")" "$(human "$(file_size "$f")")"
            i=$((i + 1))
        done
        printf '  %s[O]%s Other file...\n' "$B" "$N"
        while :; do
            ask "Type a number and press Enter [1]: "
            case "$REPLY" in
                "")       ISO="${list[0]}"; return ;;
                [oO])     break ;;
                *[!0-9]*) ;;
                *)  if [ "$REPLY" -ge 1 ] && [ "$REPLY" -le "$n" ]; then
                        ISO="${list[$((REPLY - 1))]}"; return
                    fi ;;
            esac
            say "Please type one of the numbers above, or O."
        done
    else
        step "Couldn't find a StartOS installer (startos*.iso) in Downloads or Desktop."
    fi

    while :; do
        ask "Drag the StartOS .iso file into this window, then press Enter: "
        f=$(clean_path "$REPLY")
        if [ -n "$f" ] && [ -f "$f" ]; then ISO="$f"; return; fi
        say "Couldn't find a file at: ${f:-(nothing entered)}"
    done
}

choose_disk() {
    local disks=() d i n
    step "Which USB drive should become the StartOS installer?"
    while :; do
        disks=()
        while IFS= read -r d; do [ -n "$d" ] && disks+=("$d"); done < <(list_usb_disks)
        n=${#disks[@]}
        if [ "$n" -eq 0 ]; then
            ask "No USB drive found. Plug one in, wait a few seconds, then press Enter... "
            continue
        fi
        i=1
        for d in "${disks[@]}"; do
            printf '  %s[%d]%s %s   %s\n' "$B" "$i" "$N" "$(disk_desc "$d")" "$d"
            i=$((i + 1))
        done
        printf '  %s[R]%s Look again (if your drive is not listed)\n' "$B" "$N"
        ask "Type a number and press Enter: "
        case "$REPLY" in
            ""|[rR])  continue ;;
            *[!0-9]*) ;;
            *)  if [ "$REPLY" -ge 1 ] && [ "$REPLY" -le "$n" ]; then
                    DEV="${disks[$((REPLY - 1))]}"; return
                fi ;;
        esac
        say "Please type one of the numbers above, or R."
    done
}

# ---------------------------------------------------------------------------
# platform-specific: writing
# ---------------------------------------------------------------------------

SUDO=""
WORK=""
ISO_MNT=""
ISO_ATTACHED=""
USB_MNT=""
PART=""

cleanup() {
    set +e
    if [ -n "$ISO_ATTACHED" ]; then
        case "$OS" in
            Linux)  $SUDO umount "$ISO_MNT" 2>/dev/null ;;
            Darwin) hdiutil detach "$ISO_MNT" >/dev/null 2>&1 || hdiutil detach -force "$ISO_MNT" >/dev/null 2>&1 ;;
        esac
    fi
    if [ "$OS" = Linux ] && [ -n "$PART" ]; then
        $SUDO umount -A "$PART" 2>/dev/null
    fi
    # Remove only empty directories: never rm -rf something that might be a mount.
    [ -n "$WORK" ] && rmdir "$WORK/iso" "$WORK/usb" "$WORK" 2>/dev/null
    return 0
}

attach_iso() {
    WORK=$(mktemp -d "${TMPDIR:-/tmp}/startos-flash.XXXXXX")
    ISO_MNT="$WORK/iso"
    mkdir -p "$ISO_MNT"
    case "$OS" in
        Linux)  $SUDO mount -o loop,ro "$ISO" "$ISO_MNT" ;;
        Darwin) hdiutil attach -readonly -nobrowse -noverify -mountpoint "$ISO_MNT" "$ISO" >/dev/null ;;
    esac || die "Couldn't open $ISO. Is it a complete, valid .iso file? Try downloading it again."
    ISO_ATTACHED=1
}

check_iso() {
    [ -f "$ISO_MNT/EFI/boot/bootaa64.efi" ] || [ -f "$ISO_MNT/EFI/BOOT/BOOTAA64.EFI" ] \
        || die "This .iso has no ARM64 UEFI boot loader (EFI/boot/bootaa64.efi). Make sure you downloaded the aarch64 StartOS installer."
    [ -z "$(find "$ISO_MNT" -type l -print 2>/dev/null | head -n1)" ] \
        || die "This .iso contains symbolic links, which can't be stored on a FAT32 USB drive."
    local big need have
    big=$(find "$ISO_MNT" -type f -size +4194303k -print 2>/dev/null | head -n1)
    [ -z "$big" ] || die "${big#"$ISO_MNT"/} is larger than 4 GB, which FAT32 can't store. This tool can't flash this installer."

    ISO_KB=$(du -sk "$ISO_MNT" | awk '{print $1}')
    need=$(( (ISO_KB + 100 * 1024) * 1024 ))
    have=$(disk_bytes "$DEV")
    [ "${have:-0}" -ge "$need" ] \
        || die "The USB drive is too small: it holds $(human "$have"), but the installer needs at least $(human "$need")."
}

erase_and_format() {
    case "$OS" in
    Linux)
        local p
        # Unmount everything on the drive (desktops often auto-mount USB drives).
        for p in $(lsblk -lnpo NAME "$DEV"); do
            $SUDO swapoff "$p" 2>/dev/null || true
            if findmnt -S "$p" >/dev/null 2>&1; then
                $SUDO umount -A "$p" || die "Couldn't unmount $p. Close any windows showing the USB drive's files and try again."
            fi
        done
        for p in $(lsblk -lnpo NAME,TYPE "$DEV" | awk '$2 == "part" {print $1}') "$DEV"; do
            $SUDO wipefs -a -q "$p" 2>/dev/null || true
        done
        # One FAT32 (LBA) partition starting at 1 MiB, marked bootable.
        printf 'label: dos\nstart=2048, type=c, bootable\n' \
            | $SUDO sfdisk -q --wipe always --wipe-partitions always "$DEV" >/dev/null \
            || die "Couldn't create a partition on $DEV."
        $SUDO blockdev --rereadpt "$DEV" 2>/dev/null || true
        if command -v udevadm >/dev/null; then $SUDO udevadm settle 2>/dev/null || true; fi
        case "$DEV" in *[0-9]) PART="${DEV}p1" ;; *) PART="${DEV}1" ;; esac
        for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
            [ -b "$PART" ] && break; sleep 0.5
        done
        [ -b "$PART" ] || die "The new partition $PART didn't appear. Unplug the drive, plug it back in, and try again."
        $SUDO mkfs.vfat -F 32 -n "$LABEL" "$PART" >/dev/null || die "Couldn't format $PART."
        USB_MNT="$WORK/usb"
        mkdir -p "$USB_MNT"
        mount_usb
        ;;
    Darwin)
        diskutil unmountDisk force "$DEV" >/dev/null 2>&1 || true
        diskutil eraseDisk FAT32 "$LABEL" MBRFormat "$DEV" >/dev/null \
            || die "Couldn't erase $DEV. Close any windows showing the USB drive's files and try again."
        PART="${DEV}s1"
        mount_usb
        ;;
    esac
}

mount_usb() {
    case "$OS" in
        Linux)
            $SUDO mount -t vfat -o "uid=$(id -u),gid=$(id -g),flush" "$PART" "$USB_MNT" \
                || die "Couldn't mount the USB drive."
            ;;
        Darwin)
            USB_MNT=$(diskutil info "$PART" 2>/dev/null | sed -n 's/^ *Mount Point: *//p' | head -n1)
            if [ -z "$USB_MNT" ]; then
                diskutil mount "$PART" >/dev/null 2>&1 || true
                USB_MNT=$(diskutil info "$PART" 2>/dev/null | sed -n 's/^ *Mount Point: *//p' | head -n1)
            fi
            [ -n "$USB_MNT" ] || die "Couldn't mount the USB drive after formatting it."
            ;;
    esac
}

unmount_usb() {
    sync
    case "$OS" in
        Linux)  $SUDO umount -A "$PART" 2>/dev/null || $SUDO umount "$USB_MNT" ;;
        Darwin) diskutil unmount "$PART" >/dev/null ;;
    esac
}

copy_files() {
    local pid done_kb pct
    case "$OS" in
        Linux)  cp -r --no-preserve=mode,ownership "$ISO_MNT/." "$USB_MNT/" & ;;
        Darwin) touch "$USB_MNT/.metadata_never_index" 2>/dev/null || true
                COPYFILE_DISABLE=1 cp -RX "$ISO_MNT/." "$USB_MNT/" & ;;
    esac
    pid=$!
    while kill -0 "$pid" 2>/dev/null; do
        done_kb=$(du -sk "$USB_MNT" 2>/dev/null | awk '{print $1}')
        pct=$(( ${done_kb:-0} * 100 / (ISO_KB > 0 ? ISO_KB : 1) ))
        [ "$pct" -gt 99 ] && pct=99
        printf '\r    %3d%% copied' "$pct" >/dev/tty
        sleep 2
    done
    wait "$pid" || die "Copying files to the USB drive failed. The drive may be faulty; try another one."
    printf '\r    100%% copied\n' >/dev/tty
    if [ "$OS" = Darwin ]; then chmod -R u+w "$USB_MNT" 2>/dev/null || true; fi
}

verify_files() {
    local log="$WORK/verify.log" hash
    if [ ! -f "$USB_MNT/sha256sum.txt" ]; then
        warn "The installer has no sha256sum.txt, so the copy can't be checked."
        return 0
    fi
    if command -v sha256sum >/dev/null; then hash="sha256sum"; else hash="shasum -a 256"; fi
    if ! ( cd "$USB_MNT" && $hash -c sha256sum.txt ) >"$log" 2>&1; then
        grep -v ': OK$' "$log" | head -n 20 >&2
        rm -f "$log"
        die "Some files on the USB drive don't match the installer. The drive may be faulty; try another one."
    fi
    rm -f "$log"
}

# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------

ASSUME_YES=0
while getopts ":yh" opt; do
    case "$opt" in
        y) ASSUME_YES=1 ;;
        h) usage 0 ;;
        *) usage ;;
    esac
done
shift $((OPTIND - 1))
[ $# -le 2 ] || usage

case "$OS" in
    Linux)
        PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
        for c in lsblk findmnt sfdisk wipefs blockdev mount umount sha256sum; do
            command -v "$c" >/dev/null || die "The '$c' command is missing. Install util-linux and coreutils, then try again."
        done
        command -v mkfs.vfat >/dev/null || die "The 'mkfs.vfat' command is missing. Install it with
    Debian/Ubuntu:  sudo apt install dosfstools
    Fedora:         sudo dnf install dosfstools
    Arch:           sudo pacman -S dosfstools"
        [ "$(id -u)" -eq 0 ] || SUDO="sudo"
        ;;
    Darwin) ;;
    *) die "This script works on macOS and Linux. On Windows, use Flash-StartOS-USB.bat instead." ;;
esac

printf '\n%sStartOS USB installer maker%s - for ASUS Ascent GX10 / NVIDIA DGX Spark\n' "$B" "$N"

# 1. the installer file
if [ $# -ge 1 ]; then
    ISO=$(clean_path "$1")
    [ -f "$ISO" ] || die "File not found: $1"
else
    choose_iso
fi
ISO=$(abspath "$ISO")
case "$(basename "$ISO")" in
    *aarch64*|*arm64*) ;;
    *) warn "$(basename "$ISO") doesn't look like an ARM64 (aarch64) installer, which the GX10 needs." ;;
esac

# 2. the USB drive
if [ $# -ge 2 ]; then
    DEV="$2"
    case "$OS" in
        Linux)  DEV=$(readlink -f "$DEV") ;;
        Darwin) case "$DEV" in disk*) DEV="/dev/$DEV" ;; /dev/rdisk*) DEV="/dev/${DEV#/dev/r}" ;; esac ;;
    esac
    found=0
    while IFS= read -r d; do [ "$d" = "$DEV" ] && found=1; done < <(list_usb_disks)
    [ "$found" = 1 ] || die "$2 isn't a USB drive. To protect your computer's own disks, this tool only writes to whole USB drives (for example /dev/sdc on Linux or /dev/disk4 on macOS, not a partition like /dev/sdc1)."
else
    choose_disk
fi

# 3. confirm
say ""
say "  Installer:  $(basename "$ISO")"
say "  USB drive:  $(disk_desc "$DEV")   $DEV"
say ""
if [ "$ASSUME_YES" -ne 1 ]; then
    say "${RED}${B}Everything on this USB drive will be permanently erased.${N}"
    ask "Type ERASE and press Enter to continue (anything else cancels): "
    case "$REPLY" in
        [eE][rR][aA][sS][eE]) ;;
        *) say "Cancelled. Nothing was changed."; exit 0 ;;
    esac
fi

trap cleanup EXIT
trap 'exit 130' INT TERM

if [ -n "$SUDO" ]; then
    step "Your computer password is needed to write to the USB drive"
    sudo -v || die "Couldn't get administrator permission."
fi

step "Opening the installer"
attach_iso
check_iso

step "Erasing and formatting the USB drive"
erase_and_format

step "Copying the installer to the USB drive (this takes a few minutes)"
copy_files
say "    Finishing writing to the drive..."
sync

step "Checking every file on the USB drive"
# Unmount and remount (and on Linux drop the read cache) so the check reads
# what really reached the drive, not copies still held in memory.
unmount_usb
if [ "$OS" = Linux ]; then echo 3 | $SUDO tee /proc/sys/vm/drop_caches >/dev/null || true; fi
mount_usb
verify_files
say "    All files OK."

step "Ejecting the USB drive"
case "$OS" in
    Linux)  unmount_usb ;;
    Darwin) diskutil eject "$DEV" >/dev/null 2>&1 || unmount_usb ;;
esac

printf '\n%s%sDone! Your StartOS USB installer is ready.%s\n' "$GRN" "$B" "$N"
say "Unplug it, plug it into the GX10, and turn the GX10 on. After a few minutes,"
say "open http://start.local in a web browser (see Step 2 in the README)."
