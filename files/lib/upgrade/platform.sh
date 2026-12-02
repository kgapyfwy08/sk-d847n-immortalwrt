# SPDX-License-Identifier: GPL-2.0-only

. /lib/functions.sh

# Copy required UBI and sysupgrade helpers into the stage2 RAM rootfs
RAMFS_COPY_BIN="${RAMFS_COPY_BIN:-} mktemp /usr/sbin/ubiblock /usr/sbin/ubinfo /usr/sbin/ubirmvol /usr/sbin/ubimkvol /usr/sbin/ubiupdatevol"

skd847n_part_size() {
	local index size
	index=$(awk -F'"' -v name="$1" '$2 == name {
		sub(/^mtd/, "", $1); sub(/:.*/, "", $1); print $1
	}' /proc/mtd)
	case "$index" in ''|*[!0-9]*) return 1 ;; esac
	size=$(cat "/sys/class/mtd/mtd$index/size" 2>/dev/null) || return 1
	case "$size" in ''|*[!0-9]*|0) return 1 ;; esac
	printf '%s\n' "$size"
}

skd847n_tar_z() {
	local magic
	magic="$(dd if="$1" bs=2 count=1 2>/dev/null | hexdump -v -n 2 -e '1/1 "%02x"')"
	case "$magic" in
	1f8b*) echo z ;;
	esac
}

skd847n_unpack_image() {
	local file="$1" dir="$2" z listing member part
	local prefix="sysupgrade-skyworth_sk-d847n"
	local kcap ksize rsize kmagic rmagic

	z=$(skd847n_tar_z "$file")
	listing=$(tar t${z}f "$file" 2>/dev/null) || {
		v "Invalid image: cannot list sysupgrade tar"
		return 1
	}

	for member in $listing; do
		case "$member" in
		"$prefix"|"$prefix/"|"$prefix/CONTROL"|"$prefix/kernel"|"$prefix/root") ;;
		*)
			v "Invalid image: unexpected archive member $member"
			return 1
			;;
		esac
	done

	if tar t${z}vf "$file" 2>/dev/null | grep -q '^[^d-]'; then
		v "Invalid image: archive contains a link or special file"
		return 1
	fi

	for part in CONTROL kernel root; do
		if [ "$(printf '%s\n' "$listing" | grep -Fxc "$prefix/$part")" != 1 ]; then
			v "Invalid image: missing or duplicate $part member"
			return 1
		fi
		tar x${z}Of "$file" "$prefix/$part" > "$dir/$part" || {
			v "Invalid image: cannot extract $part member"
			return 1
		}
	done

	grep -q '^BOARD=skyworth_sk-d847n$' "$dir/CONTROL" || {
		v "Invalid image: wrong CONTROL board"
		return 1
	}

	kcap=$(skd847n_part_size "kernel1") || {
		v "Invalid image: kernel1 partition not found"
		return 1
	}
	ksize=$(wc -c < "$dir/kernel") || return 1
	if [ "$ksize" -eq 0 ] || [ "$ksize" -gt "$kcap" ]; then
		v "Invalid image: kernel size $ksize exceeds kernel1 capacity $kcap"
		return 1
	fi
	kmagic=$(dd if="$dir/kernel" bs=4 count=1 2>/dev/null | hexdump -v -n 4 -e '1/1 "%02x"')
	[ "$kmagic" = "d00dfeed" ] || {
		v "Invalid image: kernel is not a valid FIT image (magic=$kmagic)"
		return 1
	}

	rsize=$(wc -c < "$dir/root") || return 1
	[ "$rsize" -gt 0 ] || {
		v "Invalid image: empty rootfs"
		return 1
	}
	rmagic=$(dd if="$dir/root" bs=4 count=1 2>/dev/null | hexdump -v -n 4 -e '1/1 "%02x"')
	[ "$rmagic" = "68737173" ] || {
		v "Invalid image: root is not a SquashFS image (magic=$rmagic)"
		return 1
	}

	[ -c /dev/ubi0 ] || {
		v "Invalid target: /dev/ubi0 not attached (UBI rootfs required)"
		return 1
	}

	return 0
}

platform_check_image() {
	[ "$#" -eq 1 ] || return 1
	local dir rc=0
	dir=$(mktemp -d) || return 1
	skd847n_unpack_image "$1" "$dir" || rc=1
	rm -rf "$dir"
	return "$rc"
}

platform_do_upgrade() {
	local file="$1" dir rsize
	dir=$(mktemp -d) || return 1
	skd847n_unpack_image "$file" "$dir" || { rm -rf "$dir"; return 1; }

	rsize=$(wc -c < "$dir/root")

	# Detach ubiblock wrapper on ubi0_0 before recreating UBI volumes
	for _ in 1 2 3 4 5; do
		/usr/sbin/ubiblock -r /dev/ubi0_0 2>/dev/null && break
		[ ! -b /dev/ubiblock0_0 ] && break
		sleep 1
	done
	/usr/sbin/ubirmvol /dev/ubi0 -n 1 2>/dev/null || true
	/usr/sbin/ubirmvol /dev/ubi0 -n 0 2>/dev/null || true

	# Recreate static rootfs volume and write new SquashFS image
	/usr/sbin/ubimkvol /dev/ubi0 -n 0 -N rootfs -t static -s "$rsize" || { rm -rf "$dir"; return 1; }
	/usr/sbin/ubiupdatevol /dev/ubi0_0 "$dir/root" || { rm -rf "$dir"; return 1; }

	# Recreate dynamic rootfs_data volume using all remaining LEBs
	/usr/sbin/ubimkvol /dev/ubi0 -n 1 -N rootfs_data -t dynamic -m || { rm -rf "$dir"; return 1; }

	# Preserve sysupgrade backup archive on the new UBIFS overlay if requested
	if [ -f /tmp/sysupgrade.tgz ]; then
		mkdir -p /tmp/ovl_save
		if mount -t ubifs /dev/ubi0_1 /tmp/ovl_save; then
			mkdir -p /tmp/ovl_save/upper /tmp/ovl_save/work
			cp /tmp/sysupgrade.tgz /tmp/ovl_save/upper/sysupgrade.tgz
			sync
			umount /tmp/ovl_save
		fi
		rmdir /tmp/ovl_save 2>/dev/null || true
	fi

	# Flash kernel FIT to kernel1 LAST so stock kernel0 is never touched
	mtd write "$dir/kernel" kernel1 || { rm -rf "$dir"; return 1; }

	sync
	rm -rf "$dir"
	return 0
}
