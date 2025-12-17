#!/usr/bin/env bash

# ============================================
# Expert Arch Linux Installation Script
# For kernel developers and system programmers
# ============================================

set -euo pipefail
trap 'cleanup' EXIT INT TERM

# ============================================
# EXPERT CONFIGURATION
# ============================================

# Disk and partitioning
DISK="/dev/nvme0n1"
BOOT_PARTITION_SIZE=512M
SWAP_SIZE=16G  # Set to 0 to disable
USE_LVM="yes"
USE_LUKS="yes"
LUKS_CIPHER="aes-xts-plain64"
LUKS_HASH="sha512"
LUKS_ITER_TIME=5000

# Filesystem advanced options
FILESYSTEM="btrfs"
BTRFS_OPTIONS="rw,noatime,compress=zstd:3,space_cache=v2,autodefrag,ssd"
EXT4_OPTIONS="rw,noatime,data=ordered,discard,stripe=64"
XFS_OPTIONS="rw,noatime,inode64,allocsize=16m,logbufs=8,logbsize=256k"

# Kernel compilation options
CUSTOM_KERNEL="yes"
KERNEL_VERSION="6.10"  # Leave empty for latest stable
KERNEL_CONFIG="custom"  # custom, minimal, performance, debug
ENABLE_KERNEL_DEBUG="yes"
INSTALL_KERNEL_HEADERS="yes"

# CPU optimizations
CPU_MICROCODE="auto"  # auto, intel, amd, none
CPU_OPTIMIZE="yes"  # Build kernel with -march=native
ENABLE_HUGEPAGES="yes"
HUGEPAGE_SIZE="1G"
NR_HUGEPAGES=16

# Performance tuning
IO_SCHEDULER="bfq"  # bfq, kyber, none, mq-deadline
TCP_CONGESTION="bbr"
ENABLE_ZRAM="yes"
ZRAM_SIZE="4G"

# Kernel parameters
KERNEL_CMDLINE=""
if [[ "$ENABLE_HUGEPAGES" == "yes" ]]; then
    KERNEL_CMDLINE+=" hugepagesz=${HUGEPAGE_SIZE} hugepages=${NR_HUGEPAGES} transparent_hugepage=always"
fi
KERNEL_CMDLINE+=" mitigations=off"  # For maximum performance in controlled environments
KERNEL_CMDLINE+=" random.trust_cpu=on"
KERNEL_CMDLINE+=" console=ttyS0,115200n8"  # Serial console for kernel debugging

# Developer tools
ENABLE_KGDB="yes"
ENABLE_FTRACE="yes"
ENABLE_PERF="yes"
ENABLE_BPF="yes"
ENABLE_DEBUGFS="yes"
INSTALL_LLVM="yes"
LLVM_VERSION=18

# System configuration
HOSTNAME="kernel-dev"
TIMEZONE="UTC"
LOCALES=("en_US.UTF-8 UTF-8")
DEFAULT_LOCALE="en_US.UTF-8"
KEYMAP="us"
USERNAME="dev"
ROOT_PASSWORD=""
USER_PASSWORD=""

# Package sets
BASE_PACKAGES=(
    "base"
    "linux-firmware"
    "man-db"
    "man-pages"
    "texinfo"
    "openssh"
    "git"
    "sudo"
    "vim"
    "neovim"
    "tmux"
    "zsh"
    "fish"
    "bash-completion"
    "lsof"
    "strace"
    "ltrace"
    "gdb"
    "cgdb"
    "valgrind"
    "perf"
    "bpftool"
    "trace-cmd"
    "crash"
    "systemd-coredump"
    "python"
    "python-pip"
    "go"
    "rust"
    "jq"
    "yaml-cpp"
    "sqlite"
    "fuse2"
    "fuse3"
    "rsync"
    "unzip"
    "p7zip"
    "bc"
    "numactl"
    "hwloc"
    "dmidecode"
    "pciutils"
    "usbutils"
    "lshw"
    "inetutils"
    "bind-tools"
    "tcpdump"
    "iptables-nft"
    "nftables"
    "networkmanager"
    "grub"
    "efibootmgr"
    "dracut"
    "mkinitcpio"
    "btrfs-progs"
    "e2fsprogs"
    "xfsprogs"
    "dosfstools"
    "mtools"
    "cryptsetup"
    "lvm2"
    "mdadm"
    "smartmontools"
    "hdparm"
    "nvme-cli"
    "sdparm"
    "fio"
    "ioping"
    "bonnie++"
    "stress-ng"
    "sysstat"
    "htop"
    "iotop"
    "iftop"
    "nethogs"
    "bandwhich"
    "dstat"
    "glances"
    "nmon"
)

# Development packages
DEV_PACKAGES=(
    "base-devel"
    "clang"
    "lld"
    "lldb"
    "gcc"
    "gcc-libs"
    "make"
    "cmake"
    "ninja"
    "meson"
    "autoconf"
    "automake"
    "libtool"
    "pkgconf"
    "flex"
    "bison"
    "elfutils"
    "binutils"
    "glibc"
    "glib2"
    "pcre"
    "zlib"
    "xz"
    "bzip2"
    "openssl"
    "libarchive"
    "ncurses"
    "readline"
    "libedit"
    "libffi"
    "gmp"
    "mpfr"
    "mpc"
    "isl"
    "libmpc"
    "guile"
)

# Kernel development packages
KERNEL_DEV_PACKAGES=(
    "libelf"
    "zstd"
    "lz4"
    "xz"
    "bzip2"
    "cpio"
    "gettext"
    "pahole"
    "dwarves"
    "libbpf"
    "libcap"
    "libcap-ng"
    "keyutils"
    "libmnl"
    "libnetfilter_conntrack"
    "libnftnl"
    "libnl"
    "libpcap"
    "libseccomp"
    "liburing"
    "numactl"
    "openssl"
    "pciutils"
    "util-linux"
    "kmod"
    "inetutils"
    "linux-api-headers"
)

# ============================================
# GLOBALS
# ============================================

readonly LOG_FILE="/tmp/arch-expert-install-$(date +%Y%m%d%H%M%S).log"
readonly BOOT_UUID=""
readonly ROOT_UUID=""
readonly SWAP_UUID=""
readonly LUKS_UUID=""
readonly LVM_VG_NAME="archvg"
readonly LVM_LV_ROOT="root"
readonly LVM_LV_SWAP="swap"
readonly LUKS_NAME="cryptroot"

# ============================================
# UTILITY FUNCTIONS
# ============================================

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"
}

log_section() {
    echo "========================================" | tee -a "$LOG_FILE"
    echo "== $*" | tee -a "$LOG_FILE"
    echo "========================================" | tee -a "$LOG_FILE"
}

run() {
    echo ">>> $*" | tee -a "$LOG_FILE"
    "$@" 2>&1 | tee -a "$LOG_FILE"
    return ${PIPESTATUS[0]}
}

run_silent() {
    "$@" >> "$LOG_FILE" 2>&1
}

check_efi() {
    [[ -d /sys/firmware/efi/efivars ]] || {
        log "ERROR: System must boot in UEFI mode"
        exit 1
    }
}

check_network() {
    ping -c 1 archlinux.org >/dev/null 2>&1 || {
        log "ERROR: No network connectivity"
        exit 1
    }
}

cleanup() {
    local exit_code=$?
    
    # Unmount everything
    umount -R /mnt 2>/dev/null || true
    
    # Close LUKS
    if [[ -e /dev/mapper/"$LUKS_NAME" ]]; then
        cryptsetup close "$LUKS_NAME" 2>/dev/null || true
    fi
    
    # Deactivate LVM
    vgchange -an "$LVM_VG_NAME" 2>/dev/null || true
    
    log "Cleanup completed"
    return $exit_code
}

get_disk_info() {
    local disk="$1"
    echo "=== Disk Information for $disk ==="
    run lsblk -o NAME,SIZE,TYPE,MOUNTPOINT,FSTYPE,UUID,PARTUUID "$disk"
    run blockdev --getsize64 "$disk"
    run blockdev --getss "$disk"
    run blockdev --getbsz "$disk"
    run hdparm -I "$disk" 2>/dev/null || true
    run nvme id-ctrl "$disk" 2>/dev/null || true
}

# ============================================
# LOW-LEVEL PARTITIONING WITH sfdisk
# ============================================

create_gpt_layout() {
    local disk="$1"
    
    log_section "Creating GPT partition table"
    
    # Get disk size in bytes
    local disk_size
    disk_size=$(blockdev --getsize64 "$disk")
    
    # Calculate partition boundaries
    local boot_start=1M
    local boot_end=$(( 512 * 1024 * 1024 ))  # 512M in bytes
    
    local swap_start=$((boot_end + 1))
    local swap_end=$((swap_start + ${SWAP_SIZE/G/} * 1024 * 1024 * 1024 - 1))
    
    # Create sfdisk script
    cat > /tmp/partitions.sfdisk << EOF
label: gpt
label-id: $(uuidgen)
device: $disk
unit: sectors
first-lba: 2048
last-lba: $((disk_size / 512 - 1))

$disk : start=2048, size=$((boot_end / 512)), type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="EFI System Partition"
EOF

    if [[ "$SWAP_SIZE" != "0" ]]; then
        cat >> /tmp/partitions.sfdisk << EOF
$disk : start=$((swap_start / 512)), size=$(( (swap_end - swap_start + 1) / 512 )), type=0657FD6D-A4AB-43C4-84E5-0933C84B4F4F, name="Linux swap"
$disk : start=$((swap_end / 512 + 1)), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="Linux filesystem"
EOF
    else
        cat >> /tmp/partitions.sfdisk << EOF
$disk : start=$((swap_start / 512)), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="Linux filesystem"
EOF
    fi
    
    # Apply partition table
    run sfdisk --force "$disk" < /tmp/partitions.sfdisk
    
    # Reread partition table
    run partprobe "$disk"
    sleep 2
    
    # Get partition names
    if [[ "$disk" =~ nvme ]]; then
        BOOT_PART="${disk}p1"
        if [[ "$SWAP_SIZE" != "0" ]]; then
            SWAP_PART="${disk}p2"
            ROOT_PART="${disk}p3"
        else
            ROOT_PART="${disk}p2"
        fi
    else
        BOOT_PART="${disk}1"
        if [[ "$SWAP_SIZE" != "0" ]]; then
            SWAP_PART="${disk}2"
            ROOT_PART="${disk}3"
        else
            ROOT_PART="${disk}2"
        fi
    fi
    
    log "Created partitions:"
    log "  Boot: $BOOT_PART"
    [[ "$SWAP_SIZE" != "0" ]] && log "  Swap: $SWAP_PART"
    log "  Root: $ROOT_PART"
}

# ============================================
# DISK ENCRYPTION WITH LUKS2
# ============================================

setup_luks() {
    local partition="$1"
    local name="$2"
    
    log_section "Setting up LUKS2 encryption"
    
    # Get and verify passphrase
    local passphrase
    if [[ -z "$ROOT_PASSWORD" ]]; then
        read -rsp "Enter LUKS passphrase: " passphrase
        echo
        read -rsp "Confirm LUKS passphrase: " passphrase2
        echo
        [[ "$passphrase" == "$passphrase2" ]] || {
            log "ERROR: Passphrases don't match"
            exit 1
        }
    else
        passphrase="$ROOT_PASSWORD"
    fi
    
    # Create LUKS2 container with advanced options
    log "Creating LUKS2 container with cipher: $LUKS_CIPHER, hash: $LUKS_HASH"
    
    echo -n "$passphrase" | run cryptsetup luksFormat \
        --type luks2 \
        --cipher "$LUKS_CIPHER" \
        --hash "$LUKS_HASH" \
        --iter-time "$LUKS_ITER_TIME" \
        --key-size 512 \
        --pbkdf argon2id \
        --sector-size 4096 \
        --label "CRYPTROOT" \
        "$partition"
    
    # Open container
    echo -n "$passphrase" | run cryptsetup open "$partition" "$name"
    
    # Add keyfile for faster boot (optional)
    run dd bs=512 count=4 if=/dev/urandom of=/mnt/keyfile.bin
    run chmod 600 /mnt/keyfile.bin
    echo -n "$passphrase" | run cryptsetup luksAddKey "$partition" /mnt/keyfile.bin
}

# ============================================
# LVM SETUP
# ============================================

setup_lvm() {
    local device="$1"
    
    log_section "Setting up LVM"
    
    # Create physical volume
    run pvcreate --dataalignment 1m "$device"
    
    # Create volume group
    run vgcreate "$LVM_VG_NAME" "$device"
    
    # Create logical volumes
    if [[ "$SWAP_SIZE" != "0" ]]; then
        run lvcreate -L "$SWAP_SIZE" -n "$LVM_LV_SWAP" "$LVM_VG_NAME"
    fi
    
    # Use remaining space for root
    run lvcreate -l 100%FREE -n "$LVM_LV_ROOT" "$LVM_VG_NAME"
}

# ============================================
# FILESYSTEM CREATION
# ============================================

create_filesystems() {
    log_section "Creating filesystems"
    
    # EFI partition
    run mkfs.fat -F32 -n "EFI" "$BOOT_PART"
    
    # Root filesystem
    local root_dev
    if [[ "$USE_LUKS" == "yes" ]]; then
        if [[ "$USE_LVM" == "yes" ]]; then
            root_dev="/dev/mapper/$LVM_VG_NAME-$LVM_LV_ROOT"
        else
            root_dev="/dev/mapper/$LUKS_NAME"
        fi
    else
        root_dev="$ROOT_PART"
    fi
    
    case "$FILESYSTEM" in
        btrfs)
            run mkfs.btrfs -f -L "ROOT" "$root_dev"
            run mount "$root_dev" /mnt
            run btrfs subvolume create /mnt/@
            run btrfs subvolume create /mnt/@home
            run btrfs subvolume create /mnt/@var
            run btrfs subvolume create /mnt/@tmp
            run btrfs subvolume create /mnt/@snapshots
            run btrfs subvolume create /mnt/@var_log
            run btrfs subvolume create /mnt/@var_cache
            run umount /mnt
            
            # Mount with advanced options
            run mount -o "$BTRFS_OPTIONS,subvol=@" "$root_dev" /mnt
            run mkdir -p /mnt/{home,var,tmp,.snapshots,boot}
            run mount -o "$BTRFS_OPTIONS,subvol=@home" "$root_dev" /mnt/home
            run mount -o "$BTRFS_OPTIONS,subvol=@var" "$root_dev" /mnt/var
            run mount -o "$BTRFS_OPTIONS,subvol=@tmp" "$root_dev" /mnt/tmp
            run mount -o "$BTRFS_OPTIONS,subvol=@snapshots" "$root_dev" /mnt/.snapshots
            run mount -o "$BTRFS_OPTIONS,subvol=@var_log" "$root_dev" /mnt/var/log
            run mount -o "$BTRFS_OPTIONS,subvol=@var_cache" "$root_dev" /mnt/var/cache
            ;;
            
        ext4)
            run mkfs.ext4 -F -L "ROOT" -O "^has_journal,metadata_csum" "$root_dev"
            run tune2fs -o journal_data_writeback "$root_dev"
            run tune2fs -O ^metadata_csum "$root_dev"
            run mount -o "$EXT4_OPTIONS" "$root_dev" /mnt
            ;;
            
        xfs)
            run mkfs.xfs -f -L "ROOT" "$root_dev"
            run mount -o "$XFS_OPTIONS" "$root_dev" /mnt
            ;;
    esac
    
    # Mount boot
    run mount "$BOOT_PART" /mnt/boot
    
    # Setup swap if enabled
    if [[ "$SWAP_SIZE" != "0" ]]; then
        local swap_dev
        if [[ "$USE_LVM" == "yes" ]]; then
            swap_dev="/dev/mapper/$LVM_VG_NAME-$LVM_LV_SWAP"
        else
            swap_dev="$SWAP_PART"
        fi
        run mkswap -L "SWAP" "$swap_dev"
        run swapon "$swap_dev"
    fi
}

# ============================================
# KERNEL COMPILATION
# ============================================

compile_kernel() {
    log_section "Compiling custom kernel"
    
    local kernel_src_dir="/mnt/usr/src/linux"
    run mkdir -p "$kernel_src_dir"
    run chown "$USERNAME:" "$kernel_src_dir"
    
    # Install kernel build dependencies
    run pacstrap /mnt "${KERNEL_DEV_PACKAGES[@]}"
    
    # Download kernel source
    if [[ -n "$KERNEL_VERSION" ]]; then
        local kernel_url="https://cdn.kernel.org/pub/linux/kernel/v${KERNEL_VERSION%%.*}.x/linux-${KERNEL_VERSION}.tar.xz"
        run curl -L "$kernel_url" -o /mnt/tmp/linux.tar.xz
        run tar -xJf /mnt/tmp/linux.tar.xz -C "$kernel_src_dir" --strip-components=1
    else
        run git clone --depth 1 https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git "$kernel_src_dir"
    fi
    
    # Create chroot script for kernel compilation
    cat > /mnt/root/compile_kernel.sh << 'EOF'
#!/usr/bin/env bash
set -euo pipefail

cd /usr/src/linux

# Get current config as base
cp /proc/config.gz . || true
if [[ -f config.gz ]]; then
    zcat config.gz > .config
fi

# Configure kernel
case "$KERNEL_CONFIG" in
    minimal)
        make allnoconfig
        ;;
    custom)
        make menuconfig
        ;;
    performance)
        make localmodconfig
        scripts/config \
            --disable DEBUG_KERNEL \
            --disable DEBUG_INFO \
            --disable SLUB_DEBUG \
            --enable CC_OPTIMIZE_FOR_PERFORMANCE \
            --disable PROFILING \
            --disable KPROBES
        ;;
    debug)
        make defconfig
        scripts/config \
            --enable DEBUG_KERNEL \
            --enable DEBUG_INFO \
            --enable DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT \
            --enable GDB_SCRIPTS \
            --enable KGDB \
            --enable FTRACE \
            --enable FUNCTION_TRACER \
            --enable FUNCTION_GRAPH_TRACER \
            --enable KPROBES \
            --enable UPROBES \
            --enable BPF_SYSCALL \
            --enable BPF_EVENTS
        ;;
esac

# CPU optimization
if [[ "$CPU_OPTIMIZE" == "yes" ]]; then
    local cpu_flags
    cpu_flags=$(grep -m1 -o -P '(?<=flags\s+:).*' /proc/cpuinfo | head -1)
    
    # Set optimization flags
    if echo "$cpu_flags" | grep -q avx512; then
        scripts/config --set-val CONFIG_GCC_PLUGINS_ARM_SSP_PER_TASK n
    fi
    
    # Enable performance features
    scripts/config \
        --enable PERF_EVENTS \
        --enable HW_PERF_EVENTS \
        --enable KVM \
        --enable KVM_AMD \
        --enable KVM_INTEL \
        --enable VFIO \
        --enable VFIO_PCI \
        --enable IOMMU_SUPPORT \
        --enable INTEL_IOMMU \
        --enable AMD_IOMMU
fi

# Build kernel
local cpu_count
cpu_count=$(nproc)
make -j$((cpu_count + 1))

# Install kernel
make modules_install
cp -v arch/x86/boot/bzImage /boot/vmlinuz-linux-custom
cp -v System.map /boot/System.map-linux-custom
cp -v .config /boot/config-linux-custom

# Generate initramfs
mkinitcpio -k /boot/vmlinuz-linux-custom -g /boot/initramfs-linux-custom.img

# Update GRUB
grub-mkconfig -o /boot/grub/grub.cfg
EOF
    
    # Make script executable and run in chroot
    run chmod +x /mnt/root/compile_kernel.sh
    
    cat > /mnt/root/kernel_env.sh << EOF
export KERNEL_CONFIG="$KERNEL_CONFIG"
export CPU_OPTIMIZE="$CPU_OPTIMIZE"
export ENABLE_KERNEL_DEBUG="$ENABLE_KERNEL_DEBUG"
EOF
    
    run chroot /mnt /bin/bash -c "source /root/kernel_env.sh && /root/compile_kernel.sh"
}

# ============================================
# SYSTEM CONFIGURATION
# ============================================

configure_system() {
    log_section "Configuring system"
    
    # Create chroot configuration script
    cat > /mnt/root/configure_system.sh << 'EOF'
#!/usr/bin/env bash
set -euo pipefail

# Timezone
ln -sf /usr/share/zoneinfo/$TIMEZONE /etc/localtime
hwclock --systohc --utc

# Localization
for locale in "${LOCALES[@]}"; do
    sed -i "/^#.*${locale% *}/s/^#//" /etc/locale.gen
done
locale-gen
echo "LANG=$DEFAULT_LOCALE" > /etc/locale.conf
echo "KEYMAP=$KEYMAP" > /etc/vconsole.conf

# Hostname
echo "$HOSTNAME" > /etc/hostname
cat > /etc/hosts << HOSTS
127.0.0.1    localhost
::1          localhost
127.0.1.1    $HOSTNAME.localdomain    $HOSTNAME
HOSTS

# Users and passwords
echo "root:$ROOT_PASSWORD" | chpasswd
useradd -m -G wheel,storage,power,disk,audio,video,input,kvm -s /usr/bin/zsh "$USERNAME"
echo "$USERNAME:$USER_PASSWORD" | chpasswd

# Sudo
echo "%wheel ALL=(ALL:ALL) ALL" > /etc/sudoers.d/wheel
echo "Defaults timestamp_timeout=60" >> /etc/sudoers.d/wheel
echo "Defaults env_keep += \"EDITOR VISUAL\""

# CPU microcode
case "$CPU_MICROCODE" in
    intel|auto)
        if grep -q "GenuineIntel" /proc/cpuinfo; then
            pacman -S --noconfirm intel-ucode
        fi
        ;;
    amd|auto)
        if grep -q "AuthenticAMD" /proc/cpuinfo; then
            pacman -S --noconfirm amd-ucode
        fi
        ;;
esac

# Performance tuning
echo "vm.swappiness=10" > /etc/sysctl.d/99-sysctl.conf
echo "vm.vfs_cache_pressure=50" >> /etc/sysctl.d/99-sysctl.conf
echo "vm.dirty_background_ratio=5" >> /etc/sysctl.d/99-sysctl.conf
echo "vm.dirty_ratio=10" >> /etc/sysctl.d/99-sysctl.conf
echo "net.core.default_qdisc=fq" >> /etc/sysctl.d/99-sysctl.conf
echo "net.ipv4.tcp_congestion_control=$TCP_CONGESTION" >> /etc/sysctl.d/99-sysctl.conf
echo "kernel.sched_autogroup_enabled=1" >> /etc/sysctl.d/99-sysctl.conf

# Hugepages
if [[ "$ENABLE_HUGEPAGES" == "yes" ]]; then
    echo "vm.nr_hugepages=$NR_HUGEPAGES" >> /etc/sysctl.d/99-sysctl.conf
    mkdir -p /etc/systemd/system/
    cat > /etc/systemd/system/hugetlb-gigantic-pages.service << HUGE
[Unit]
Description=HugeTLB Gigantic Pages Reservation
DefaultDependencies=no
Before=dev-hugepages.mount
ConditionPathExists=/sys/devices/system/node
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/bin/bash -c 'echo $NR_HUGEPAGES > /sys/kernel/mm/hugepages/hugepages-${HUGEPAGE_SIZE}/nr_hugepages'
[Install]
WantedBy=sysinit.target
HUGE
    systemctl enable hugetlb-gigantic-pages.service
fi

# ZRAM
if [[ "$ENABLE_ZRAM" == "yes" ]]; then
    pacman -S --noconfirm zram-generator
    cat > /etc/systemd/zram-generator.conf << ZRAM
[zram0]
zram-size = $ZRAM_SIZE
compression-algorithm = zstd
swap-priority = 100
fs-type = swap
ZRAM
fi

# I/O scheduler
if [[ -n "$IO_SCHEDULER" ]]; then
    cat > /etc/udev/rules.d/60-io-scheduler.rules << IOSCHED
# set scheduler for NVMe
ACTION=="add|change", KERNEL=="nvme[0-9]*", ATTR{queue/scheduler}="$IO_SCHEDULER"
# set scheduler for SSD and eMMC
ACTION=="add|change", KERNEL=="sd[a-z]|mmcblk[0-9]*", ATTR{queue/rotational}=="0", ATTR{queue/scheduler}="$IO_SCHEDULER"
# set scheduler for rotational disks
ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", ATTR{queue/scheduler}="mq-deadline"
IOSCHED
fi

# Kernel parameters in bootloader
if [[ "$USE_LUKS" == "yes" ]]; then
    local root_uuid
    root_uuid=$(blkid -s UUID -o value $ROOT_PART)
    sed -i "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"cryptdevice=UUID=$root_uuid:$LUKS_NAME $KERNEL_CMDLINE\"|" /etc/default/grub
else
    sed -i "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"$KERNEL_CMDLINE\"|" /etc/default/grub
fi

# Install bootloader
grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB --recheck
grub-mkconfig -o /boot/grub/grub.cfg

# Initramfs hooks for LUKS
if [[ "$USE_LUKS" == "yes" ]]; then
    sed -i 's/^HOOKS=.*/HOOKS=(base systemd autodetect keyboard sd-vconsole modconf block sd-encrypt lvm2 filesystems fsck)/' /etc/mkinitcpio.conf
fi

# Enable important services
systemctl enable NetworkManager
systemctl enable systemd-resolved
systemctl enable sshd
systemctl enable fstrim.timer
systemctl enable paccache.timer
systemctl enable systemd-oomd

# Developer tools setup
if [[ "$INSTALL_LLVM" == "yes" ]]; then
    pacman -S --noconfirm llvm llvm-libs clang lld lldb compiler-rt
fi

# Create kernel development environment
cat > /home/$USERNAME/.kernel_dev.env << KD
export KERNEL_DIR=/usr/src/linux
export KBUILD_OUTPUT=/usr/src/linux-build
export CROSS_COMPILE=""
export ARCH=x86_64
export LLVM=1
export CC=clang
export LD=ld.lld
export AR=llvm-ar
export NM=llvm-nm
export OBJCOPY=llvm-objcopy
export OBJDUMP=llvm-objdump
export READELF=llvm-readelf
export STRIP=llvm-strip
KD

# Set ownership
chown $USERNAME:$USERNAME /home/$USERNAME/.kernel_dev.env

# Create useful aliases
cat > /home/$USERNAME/.zshrc.local << ZSHRC
alias kgdb='gdb -ex "target remote /dev/ttyS0" -ex "continue"'
alias kconfig='make menuconfig'
alias kmake='make -j\$(nproc)'
alias kmodules='make modules_install'
alias kinstall='cp arch/x86/boot/bzImage /boot/vmlinuz-linux-custom'
alias kinitramfs='mkinitcpio -k /boot/vmlinuz-linux-custom -g /boot/initramfs-linux-custom.img'
alias ktrace='trace-cmd record -e sched -e syscalls'
ZSHRC

chown $USERNAME:$USERNAME /home/$USERNAME/.zshrc.local

# Update shell for user
chsh -s /usr/bin/zsh $USERNAME
chsh -s /usr/bin/zsh root

# Cleanup
rm -f /var/cache/pacman/pkg/*
EOF
    
    # Make executable and run
    run chmod +x /mnt/root/configure_system.sh
    
    # Export variables for the chroot
    export TIMEZONE LOCALES DEFAULT_LOCALE KEYMAP HOSTNAME USERNAME
    export ROOT_PASSWORD USER_PASSWORD CPU_MICROCODE ENABLE_HUGEPAGES
    export HUGEPAGE_SIZE NR_HUGEPAGES IO_SCHEDULER TCP_CONGESTION
    export ENABLE_ZRAM ZRAM_SIZE KERNEL_CMDLINE USE_LUKS ROOT_PART
    export LUKS_NAME INSTALL_LLVM
    
    run chroot /mnt /root/configure_system.sh
}

# ============================================
# PACKAGE INSTALLATION
# ============================================

install_packages() {
    log_section "Installing packages"
    
    # Update mirrorlist for optimal performance
    run reflector --protocol https --latest 20 --sort rate --save /etc/pacman.d/mirrorlist
    
    # Install base system with all packages
    local all_packages=("${BASE_PACKAGES[@]}" "${DEV_PACKAGES[@]}")
    
    run pacstrap /mnt "${all_packages[@]}"
    
    # Generate fstab with UUIDs
    run genfstab -U /mnt >> /mnt/etc/fstab
    
    # Add discard option for SSDs if using LUKS
    if [[ "$USE_LUKS" == "yes" ]] && [[ "$FILESYSTEM" != "btrfs" ]]; then
        sed -i 's|\(UUID=.*\s\+/\s\+.*\)|\1,discard|' /mnt/etc/fstab
    fi
}

# ============================================
# MAIN INSTALLATION FLOW
# ============================================

main() {
    log_section "Starting Expert Arch Linux Installation"
    
    # Verify prerequisites
    check_efi
    check_network
    
    # Get disk information
    get_disk_info "$DISK"
    
    # Confirm disk selection
    read -rp "WARNING: This will DESTROY ALL DATA on $DISK. Continue? (type: YES): " confirm
    [[ "$confirm" == "YES" ]] || exit 1
    
    # Get passwords if not set
    if [[ -z "$ROOT_PASSWORD" ]]; then
        read -rsp "Enter root password: " ROOT_PASSWORD
        echo
        read -rsp "Confirm root password: " ROOT_PASSWORD2
        echo
        [[ "$ROOT_PASSWORD" == "$ROOT_PASSWORD2" ]] || {
            log "ERROR: Root passwords don't match"
            exit 1
        }
    fi
    
    if [[ -z "$USER_PASSWORD" ]]; then
        read -rsp "Enter user password for $USERNAME: " USER_PASSWORD
        echo
        read -rsp "Confirm user password: " USER_PASSWORD2
        echo
        [[ "$USER_PASSWORD" == "$USER_PASSWORD2" ]] || {
            log "ERROR: User passwords don't match"
            exit 1
        }
    fi
    
    # Installation steps
    create_gpt_layout "$DISK"
    
    if [[ "$USE_LUKS" == "yes" ]]; then
        setup_luks "$ROOT_PART" "$LUKS_NAME"
        if [[ "$USE_LVM" == "yes" ]]; then
            setup_lvm "/dev/mapper/$LUKS_NAME"
        fi
    elif [[ "$USE_LVM" == "yes" ]]; then
        setup_lvm "$ROOT_PART"
    fi
    
    create_filesystems
    install_packages
    
    if [[ "$CUSTOM_KERNEL" == "yes" ]]; then
        compile_kernel
    else
        configure_system
    fi
    
    log_section "Installation Complete"
    log "Hostname: $HOSTNAME"
    log "Username: $USERNAME"
    log "Kernel: $([[ "$CUSTOM_KERNEL" == "yes" ]] && echo "Custom compiled" || echo "Stock")"
    log "Filesystem: $FILESYSTEM with $( [[ "$USE_LUKS" == "yes" ]] && echo "LUKS encryption" )"
    log ""
    log "Important:"
    log "1. umount -R /mnt"
    log "2. reboot"
    log "3. Remove installation media"
    log ""
    log "Kernel development tools are installed in /usr/src/linux"
    log "Check /home/$USERNAME/.kernel_dev.env for environment variables"
}

# ============================================
# EXECUTION
# ============================================

if [[ $EUID -ne 0 ]]; then
    log "This script must be run as root"
    exit 1
fi

main "$@"
