# SPDX-License-Identifier: GPL-2.0-only
#
# ZTE ZX279133 unified sysupgrade:
#   - SR1010 (zte,zx279133-sr1010): vendor-format package flashed to the
#     inactive slot via zte-fwslot, shared overlay in Plugin/.owrt.
#   - SR1010 Max (zte,zx279133-sr1010-max): 16 MiB SR1010 kernel slot
#     (`kernel` @ 0x600000 via `zte-fwslot flash-single`) + 106 MiB shared
#     dynamic UBI (`ubi` @ 0x1600000 via `nand_do_upgrade` with CI_KERNPART=none).
#   - Standard OpenWrt NAND/UBI boards (e.g. ZTE ZXHN F7005MV3 / G7615 with raw
#     `kernel` MTD + shared `ubi` dynamic `rootfs` & `rootfs_data` volumes):
#     upstream sysupgrade-tar via /lib/upgrade/nand.sh (`nand_do_upgrade`).
#   - ZTE XGPON/10G-EPON ONUs using stock `zxboot` `kernel1` slot (STAR SG350H
#     and homologous models):
#       * Shared-UBI layout (`sysupgrade-tar`): 0x99999999 pure-FIT `kernel`
#         (`rootfs_size=0`) flashed to `kernel1` + dynamic `ubi0:rootfs` &
#         `ubi0:rootfs_data` volumes on concatenated `ubi` via `nand_do_upgrade`.
#       * Legacy / transit vendor layout: 0x99999999 FIT+SquashFS package
#         (`rootfs_size>0`, e.g. `initramfs-factory.bin` or Slot A rollback)
#         flashed to `kernel1` with automatic `ubi0:rootfs` cleanup.

RAMFS_COPY_BIN='zte-fwslot nandwrite flash_erase ubiattach ubidetach ubiformat ubimkvol ubirmvol ubiupdatevol ubiblock'

zte_board_name() {
	local name

	[ -r /tmp/sysinfo/board_name ] && name="$(cat /tmp/sysinfo/board_name 2>/dev/null)"
	if [ -z "$name" ] && [ -r /proc/device-tree/compatible ]; then
		name="$(/bin/busybox tr '\0' '\n' < /proc/device-tree/compatible 2>/dev/null | sed -n '1p')"
	fi
	echo "${name:-generic}"
}

zte_zx_has_pcie_wifi() {
	local st
	for st in /proc/device-tree/soc/pcie@*/status /proc/device-tree/pcie@*/status; do
		[ -r "$st" ] || continue
		case "$(tr -d '\0\r\n' < "$st" 2>/dev/null)" in
		okay|ok) return 0 ;;
		esac
	done
	return 1
}

zte_zx_caldata_dev() {
	local mtd
	[ -r /proc/mtd ] || return 1
	mtd="$(sed -n 's/^\(mtd[0-9]*\):.*"caldata".*$/\1/p' /proc/mtd 2>/dev/null | head -1)"
	[ -n "$mtd" ] || return 1
	[ -c "/dev/$mtd" ] || return 1
	echo "/dev/$mtd"
}

zte_zx_valid_caldata_file() {
	local f="$1"
	[ -f "$f" ] && [ -s "$f" ] || return 1
	[ "$(wc -c < "$f" 2>/dev/null)" -ge 4096 ] 2>/dev/null || return 1
	[ "$(dd if="$f" bs=1 skip=1 count=1 2>/dev/null | hexdump -v -e '1/1 "%02x"')" = "79" ]
}

# Store a 4 KiB MT7916 EEPROM in the dedicated "caldata" MTD partition.  It
# sits outside UBI/kernel1, so sysupgrade (including -n) cannot erase it.
zte_zx_write_caldata_mtd() {
	local dev src cur tmp
	dev="$(zte_zx_caldata_dev)" || return 0
	command -v flash_erase >/dev/null 2>&1 || return 0
	command -v nandwrite >/dev/null 2>&1 || return 0

	for src in /etc/caldata/mt7916_eeprom.bin \
		/tmp/zte-mtwifi/mt7916_eeprom.bin \
		/lib/firmware/mediatek/mt7916_eeprom.bin \
		/lib/firmware/mt7916_eeprom.bin; do
		zte_zx_valid_caldata_file "$src" && break
	done

	tmp="/tmp/zte-caldata-write.$$"
	if ! zte_zx_valid_caldata_file "$src"; then
		/usr/sbin/zte-wlan-caldata -o /dev/null -e "$tmp" >/dev/null 2>&1 || {
			rm -f "$tmp"
			return 0
		}
		src="$tmp"
	fi

	dd if="$src" of="$tmp.4k" bs=4096 count=1 2>/dev/null || {
		rm -f "$tmp" "$tmp.4k"
		return 0
	}
	dd if="$dev" of="$tmp.cur" bs=4096 count=1 2>/dev/null || true
	cmp -s "$tmp.4k" "$tmp.cur" && {
		rm -f "$tmp" "$tmp.4k" "$tmp.cur"
		return 0
	}
	flash_erase "$dev" 0 1 >/dev/null 2>&1 || {
		rm -f "$tmp" "$tmp.4k" "$tmp.cur"
		return 0
	}
	nandwrite -p "$dev" "$tmp.4k" >/dev/null 2>&1 || {
		rm -f "$tmp" "$tmp.4k" "$tmp.cur"
		return 0
	}
	v "Stored MT7916 EEPROM in dedicated caldata MTD ($dev)"
	rm -f "$tmp" "$tmp.4k" "$tmp.cur"
}

# sysupgrade -n drops the normal config tar. Force a minimal backup containing
# the persisted MT7916 EEPROM into the same /tmp/sysupgrade.tgz so nand.sh's
# nand_do_restore_config() still seeds it into rootfs_data and firstboot can
# restore /etc/caldata/ even after the factory caldata MTD was overwritten.
zte_zx_force_caldata_backup() {
	local conf_tar=/tmp/sysupgrade.tgz
	local tmp_tar="/tmp/zte-sysupgrade.$$.tgz"
	local raw_tar="/tmp/zte-sysupgrade.$$.tar"
	local root="/tmp/zte-caldata-backup.$$"
	local list="$root.list"
	local f rel added=0

	rm -rf "$root" "$list" "$tmp_tar" "$raw_tar" 2>/dev/null || true
	mkdir -p "$root/etc/caldata" || return 0

	for f in /etc/caldata/* /tmp/zte-mtwifi/* \
		 /lib/firmware/mediatek/mt7916_eeprom.bin \
		 /lib/firmware/mt7916_eeprom.bin /rom/etc/caldata/*; do
		[ -f "$f" ] && [ -s "$f" ] || continue
		rel="etc/caldata/${f##*/}"
		[ -e "$root/$rel" ] && continue
		cp -f "$f" "$root/$rel" 2>/dev/null || continue
		echo "$rel" >> "$list"
		added=1
	done

	if [ "$added" -eq 0 ] && zte_zx_has_pcie_wifi && [ -x /usr/sbin/zte-wlan-caldata ]; then
		/usr/sbin/zte-wlan-caldata \
			-o "$root/etc/caldata/MT7916_EEPROM.bin" \
			-e "$root/etc/caldata/mt7916_eeprom.bin" >/dev/null 2>&1
		for f in "$root"/etc/caldata/*; do
			[ -f "$f" ] && [ -s "$f" ] || continue
			echo "etc/caldata/${f##*/}" >> "$list"
			added=1
		done
	fi

	[ "$added" -eq 1 ] || {
		rm -rf "$root" "$list" 2>/dev/null || true
		return 0
	}

	if [ -f "$conf_tar" ]; then
		gzip -dc "$conf_tar" > "$raw_tar" 2>/dev/null || {
			rm -rf "$root" "$list" "$raw_tar" "$tmp_tar" 2>/dev/null || true
			return 0
		}
		tar -rf "$raw_tar" -C "$root" -T "$list" 2>/dev/null || {
			rm -rf "$root" "$list" "$raw_tar" "$tmp_tar" 2>/dev/null || true
			return 0
		}
		gzip -c "$raw_tar" > "$tmp_tar" 2>/dev/null || {
			rm -rf "$root" "$list" "$raw_tar" "$tmp_tar" 2>/dev/null || true
			return 0
		}
	else
		tar -czf "$tmp_tar" -C "$root" -T "$list" 2>/dev/null || {
			rm -rf "$root" "$list" "$tmp_tar" 2>/dev/null || true
			return 0
		}
	fi

	mv -f "$tmp_tar" "$conf_tar" 2>/dev/null || {
		rm -rf "$root" "$list" "$raw_tar" "$tmp_tar" 2>/dev/null || true
		return 0
	}
	export UPGRADE_BACKUP="$conf_tar"
	v "Forced MT7916 EEPROM into sysupgrade backup (survives sysupgrade -n)"
	rm -rf "$root" "$list" "$raw_tar" 2>/dev/null || true
}

platform_pre_upgrade() {
	zte_zx_force_caldata_backup
	zte_zx_write_caldata_mtd
}

zte_le32() {
	set -- $(dd if="$1" bs=4 skip="$2" count=1 2>/dev/null | hexdump -v -n 4 -e '1/1 "0x%02x "')
	[ $# -eq 4 ] || return 1
	echo $(( $1 + ($2 << 8) + ($3 << 16) + ($4 << 24) ))
}

zte_is_sr1010_vendor_pkg() {
	local magic

	magic="$(dd if="$1" bs=16 count=1 2>/dev/null | hexdump -v -n 16 -e '1/1 "%02x"')"
	[ "$magic" = "999999994444444455555555aaaaaaaa" ]
}

zte_sr1010_max_check_image() {
	local img="$1"
	local board cmd board_dir ktmp="/tmp/sr1010-max-kcheck.$$"
	local kmtd kpart_sz kimg_sz rootfs_type rootfs_sz rc=0

	if zte_is_sr1010_vendor_pkg "$img"; then
		v "SR1010 Max uses a one-way merged 122 MiB partition layout; dual-slot/vendor packages are permanently refused (restore backed-up MTD partitions to return to dual-slot layout)"
		return 74
	fi

	kmtd="$(find_mtd_index kernel)"
	if [ -z "$kmtd" ] || [ -z "$(find_mtd_index ubi)" ]; then
		v "SR1010 Max kernel/ubi MTD partitions not found"
		return 1
	fi

	board="$(zte_board_name)"
	nand_do_platform_check "$board" "$img" || return 1

	cmd="$(identify_if_gzip "$img")cat"
	board_dir="$($cmd < "$img" | tar tf - 2>/dev/null | grep -m 1 '^sysupgrade-.*/$')"
	board_dir="${board_dir%/}"
	if [ -z "$board_dir" ]; then
		v "sysupgrade tar is missing sysupgrade-<board>/ directory"
		return 1
	fi

	rootfs_sz="$( ($cmd < "$img" | tar xOf - "$board_dir/root" | wc -c) 2>/dev/null )"
	rootfs_type="$(identify_tar "$img" "$cmd" "$board_dir/root")"
	if [ -z "$rootfs_sz" ] || [ "$((rootfs_sz))" -le 0 ] || \
	   [ "$rootfs_type" != "squashfs" -a "$rootfs_type" != "ubifs" ]; then
		v "sysupgrade tar is missing a valid rootfs image in $board_dir/root (type=${rootfs_type:-none})"
		return 1
	fi

	if ! $cmd < "$img" | tar xOf - "$board_dir/kernel" > "$ktmp" 2>/dev/null || [ ! -s "$ktmp" ]; then
		rm -f "$ktmp"
		v "sysupgrade tar is missing $board_dir/kernel"
		return 1
	fi

	if ! zte-fwslot check-kernel "$ktmp"; then
		rm -f "$ktmp"
		v "invalid SR1010 Max kernel-slot image in $board_dir/kernel"
		return 1
	fi

	if [ -r "/sys/class/mtd/mtd${kmtd}/size" ]; then
		kpart_sz="$(cat "/sys/class/mtd/mtd${kmtd}/size" 2>/dev/null)"
		kimg_sz="$(wc -c < "$ktmp" 2>/dev/null)"
		if [ -n "$kpart_sz" ] && [ -n "$kimg_sz" ] && [ "$((kimg_sz))" -gt "$((kpart_sz))" ]; then
			v "kernel-slot image ($kimg_sz bytes) exceeds kernel partition ($kpart_sz bytes)"
			rc=1
		fi
	fi

	rm -f "$ktmp"
	return "$rc"
}

zte_sr1010_max_do_upgrade() {
	local img="$1"
	local kmtd kdev cmd board_dir ktmp="/tmp/sr1010-max-kernel.bin"
	local kpart_sz kimg_sz rootfs_type rootfs_sz

	if zte_is_sr1010_vendor_pkg "$img"; then
		v "refusing dual-slot/vendor image on SR1010 Max (one-way layout; restore backed-up MTD partitions to revert)"
		return 1
	fi

	kmtd="$(find_mtd_index kernel)"
	[ -n "$kmtd" ] || {
		v "kernel MTD partition not found"
		return 1
	}
	kdev="/dev/mtd${kmtd}"
	[ -c "$kdev" ] || {
		v "MTD character device $kdev not found"
		return 1
	}

	[ -n "$(find_mtd_index ubi)" ] || {
		v "ubi MTD partition not found"
		return 1
	}

	cmd="$(identify_if_gzip "$img")cat"
	nand_verify_tar_file "$img" "$cmd" || {
		v "sysupgrade tar integrity check failed; flash untouched"
		return 1
	}

	board_dir="$($cmd < "$img" | tar tf - 2>/dev/null | grep -m 1 '^sysupgrade-.*/$')"
	board_dir="${board_dir%/}"
	[ -n "$board_dir" ] || {
		v "sysupgrade tar is missing board directory; flash untouched"
		return 1
	}

	rootfs_sz="$( ($cmd < "$img" | tar xOf - "$board_dir/root" | wc -c) 2>/dev/null )"
	rootfs_type="$(identify_tar "$img" "$cmd" "$board_dir/root")"
	if [ -z "$rootfs_sz" ] || [ "$((rootfs_sz))" -le 0 ] || \
	   [ "$rootfs_type" != "squashfs" -a "$rootfs_type" != "ubifs" ]; then
		v "sysupgrade tar has missing or invalid $board_dir/root (type=${rootfs_type:-none}); flash untouched"
		return 1
	fi

	rm -f "$ktmp"
	if ! $cmd < "$img" | tar xOf - "$board_dir/kernel" > "$ktmp" || [ ! -s "$ktmp" ]; then
		rm -f "$ktmp"
		v "failed to extract $board_dir/kernel from sysupgrade tar; flash untouched"
		return 1
	fi

	if ! zte-fwslot check-kernel "$ktmp"; then
		rm -f "$ktmp"
		v "kernel-slot verification failed; flash untouched"
		return 1
	fi

	if [ -r "/sys/class/mtd/mtd${kmtd}/size" ]; then
		kpart_sz="$(cat "/sys/class/mtd/mtd${kmtd}/size" 2>/dev/null)"
		kimg_sz="$(wc -c < "$ktmp" 2>/dev/null)"
		if [ -n "$kpart_sz" ] && [ -n "$kimg_sz" ] && [ "$((kimg_sz))" -gt "$((kpart_sz))" ]; then
			rm -f "$ktmp"
			v "kernel-slot image ($kimg_sz bytes) exceeds kernel partition ($kpart_sz bytes); flash untouched"
			return 1
		fi
	fi

	v "Flashing SR1010 Max kernel slot ($kdev)..."
	if ! zte-fwslot flash-single "$kdev" "$ktmp"; then
		rm -f "$ktmp"
		v "failed to flash SR1010 Max kernel slot ($kdev)"
		return 1
	fi
	rm -f "$ktmp"
	sync

	CI_KERNPART="none"
	CI_UBIPART="ubi"
	nand_do_upgrade "$img"
}

zte_onu_check_kernel_slot() {
	local img="$1"
	local img_size magic flag0 flag_generic flag_dcmg150 fit_total_sz fit_sz aligned_fit
	local fit_ofs fit_magic rootfs_ofs total_sz rootfs_sz
	local mtd_idx erasesz part_sz max_sz

	[ -f "$img" ] || {
		v "ZTE ONU kernel-slot file not found: $img"
		return 1
	}

	img_size="$(wc -c < "$img" 2>/dev/null)"
	[ -n "$img_size" ] || return 1
	img_size=$((img_size))
	[ "$img_size" -ge 512 ] || {
		v "ZTE ONU kernel-slot image too small ($img_size bytes)"
		return 1
	}

	magic="$(dd if="$img" bs=16 count=1 2>/dev/null | hexdump -v -n 16 -e '1/1 "%02x"')"
	[ "$magic" = "999999994444444455555555aaaaaaaa" ] || {
		v "invalid ZTE ONU kernel-slot magic"
		return 1
	}

	flag0="$(zte_le32 "$img" 20)" || return 1
	fit_total_sz="$(zte_le32 "$img" 21)" || return 1
	fit_sz="$(zte_le32 "$img" 22)" || return 1
	fit_ofs="$(zte_le32 "$img" 23)" || return 1
	rootfs_ofs="$(zte_le32 "$img" 25)" || return 1
	total_sz="$(zte_le32 "$img" 26)" || return 1
	rootfs_sz="$(zte_le32 "$img" 27)" || return 1
	# Generic ZXIC images set the second flag at 0x10c and store the header
	# CRC at 0x110.  CMDC DCMG150's zxboot instead uses 0x14c / 0x150.
	flag_generic="$(zte_le32 "$img" 67)" || return 1
	flag_dcmg150="$(zte_le32 "$img" 83)" || return 1

	[ "$flag0" -eq 1 ] || {
		v "invalid ZTE ONU kernel-slot primary header flag ($flag0)"
		return 1
	}
	if [ "$flag_dcmg150" -eq 1 ] && [ "$flag_generic" -eq 0 ]; then
		:
	elif [ "$flag_generic" -eq 1 ] && [ "$flag_dcmg150" -eq 0 ]; then
		:
	else
		v "invalid ZTE ONU kernel-slot header flags (0x10c=$flag_generic 0x14c=$flag_dcmg150)"
		return 1
	fi

	[ "$fit_ofs" -eq 480 ] || {
		v "invalid ZTE ONU FIT header offset ($fit_ofs)"
		return 1
	}

	fit_magic="$(dd if="$img" bs=16 skip=30 count=1 2>/dev/null | hexdump -v -n 4 -e '1/1 "%02x"')"
	[ "$fit_magic" = "d00dfeed" ] || {
		v "invalid ZTE ONU FIT payload magic ($fit_magic)"
		return 1
	}

	[ "$fit_sz" -gt 0 ] || {
		v "invalid ZTE ONU FIT size ($fit_sz)"
		return 1
	}

	aligned_fit=$(( (fit_sz + 15) & ~15 ))
	[ "$fit_total_sz" -eq $((480 + aligned_fit)) ] || {
		v "ZTE ONU FIT total size mismatch (hdr=$fit_total_sz expected=$((480 + aligned_fit)))"
		return 1
	}

	[ "$rootfs_ofs" -eq 0 ] && [ "$rootfs_sz" -eq 0 ] || {
		v "ZTE ONU kernel-slot image unexpectedly embeds rootfs (ofs=$rootfs_ofs sz=$rootfs_sz)"
		return 1
	}

	[ "$total_sz" -eq "$fit_total_sz" ] && [ "$img_size" -eq "$total_sz" ] || {
		v "ZTE ONU kernel-slot size mismatch (file=$img_size total=$total_sz fit_total=$fit_total_sz)"
		return 1
	}

	mtd_idx="$(find_mtd_index kernel1)"
	[ -n "$mtd_idx" ] || {
		v "kernel1 MTD partition not found"
		return 1
	}

	if [ -r "/sys/class/mtd/mtd${mtd_idx}/size" ]; then
		part_sz="$(cat "/sys/class/mtd/mtd${mtd_idx}/size" 2>/dev/null)"
		erasesz="$(cat "/sys/class/mtd/mtd${mtd_idx}/erasesize" 2>/dev/null)"
		[ -n "$erasesz" ] && [ "$((erasesz))" -gt 0 ] || erasesz=131072
		if [ -n "$part_sz" ] && [ "$((part_sz))" -gt 0 ]; then
			max_sz=$((part_sz))
			[ "$max_sz" -gt $((4 * erasesz)) ] && max_sz=$((max_sz - 4 * erasesz))
			if [ "$img_size" -gt "$max_sz" ]; then
				v "ZTE ONU kernel-slot image ($img_size bytes) exceeds usable kernel1 slot ($max_sz bytes)"
				return 1
			fi
		fi
	fi

	return 0
}

zte_zxboot_ubi_check_image() {
	local img="$1"
	local board cmd board_dir ktmp="/tmp/zxboot-kcheck.$$"
	local rootfs_sz rootfs_type rc=0

	if [ -z "$(find_mtd_index kernel1)" ] || [ -z "$(find_mtd_index ubi)" ]; then
		v "kernel1/ubi MTD partitions not found"
		return 1
	fi

	board="$(zte_board_name)"
	nand_do_platform_check "$board" "$img" || return 1

	cmd="$(identify_if_gzip "$img")cat"
	board_dir="$($cmd < "$img" | tar tf - 2>/dev/null | grep -m 1 '^sysupgrade-.*/$')"
	board_dir="${board_dir%/}"
	if [ -z "$board_dir" ]; then
		v "sysupgrade tar is missing sysupgrade-<board>/ directory"
		return 1
	fi

	rootfs_sz="$( ($cmd < "$img" | tar xOf - "$board_dir/root" | wc -c) 2>/dev/null )"
	rootfs_type="$(identify_tar "$img" "$cmd" "$board_dir/root")"
	if [ -z "$rootfs_sz" ] || [ "$((rootfs_sz))" -le 0 ] || \
	   [ "$rootfs_type" != "squashfs" -a "$rootfs_type" != "ubifs" ]; then
		v "sysupgrade tar is missing a valid rootfs image in $board_dir/root (type=${rootfs_type:-none})"
		return 1
	fi

	if ! $cmd < "$img" | tar xOf - "$board_dir/kernel" > "$ktmp" 2>/dev/null || [ ! -s "$ktmp" ]; then
		rm -f "$ktmp"
		v "sysupgrade tar is missing $board_dir/kernel"
		return 1
	fi

	zte_onu_check_kernel_slot "$ktmp" || rc=1
	rm -f "$ktmp"
	return "$rc"
}

zte_zxboot_ubi_do_upgrade() {
	local img="$1"
	local kmtd kdev cmd board_dir ktmp="/tmp/zxboot-kernel1.bin"
	local rootfs_sz rootfs_type

	kmtd="$(find_mtd_index kernel1)"
	[ -n "$kmtd" ] || {
		v "kernel1 MTD partition not found"
		return 1
	}
	kdev="/dev/mtd${kmtd}"
	[ -c "$kdev" ] || {
		v "MTD character device $kdev not found"
		return 1
	}

	[ -n "$(find_mtd_index ubi)" ] || {
		v "ubi MTD partition not found"
		return 1
	}

	cmd="$(identify_if_gzip "$img")cat"
	nand_verify_tar_file "$img" "$cmd" || {
		v "sysupgrade tar integrity check failed; flash untouched"
		return 1
	}

	board_dir="$($cmd < "$img" | tar tf - 2>/dev/null | grep -m 1 '^sysupgrade-.*/$')"
	board_dir="${board_dir%/}"
	[ -n "$board_dir" ] || {
		v "sysupgrade tar is missing board directory; flash untouched"
		return 1
	}

	rootfs_sz="$( ($cmd < "$img" | tar xOf - "$board_dir/root" | wc -c) 2>/dev/null )"
	rootfs_type="$(identify_tar "$img" "$cmd" "$board_dir/root")"
	if [ -z "$rootfs_sz" ] || [ "$((rootfs_sz))" -le 0 ] || \
	   [ "$rootfs_type" != "squashfs" -a "$rootfs_type" != "ubifs" ]; then
		v "sysupgrade tar has missing or invalid $board_dir/root (type=${rootfs_type:-none}); flash untouched"
		return 1
	fi

	rm -f "$ktmp"
	if ! $cmd < "$img" | tar xOf - "$board_dir/kernel" > "$ktmp" || [ ! -s "$ktmp" ]; then
		rm -f "$ktmp"
		v "failed to extract $board_dir/kernel from sysupgrade tar; flash untouched"
		return 1
	fi

	if ! zte_onu_check_kernel_slot "$ktmp"; then
		rm -f "$ktmp"
		v "kernel1 pure-FIT verification failed; flash untouched"
		return 1
	fi

	v "Erasing kernel1 ($kdev)..."
	if ! flash_erase "$kdev" 0 0; then
		rm -f "$ktmp"
		v "failed to erase $kdev (kernel1); flash untouched"
		return 1
	fi

	v "Writing pure-FIT image to kernel1 ($kdev)..."
	if ! nandwrite -p "$kdev" "$ktmp"; then
		rm -f "$ktmp"
		v "failed to write pure-FIT image to $kdev (kernel1)"
		return 1
	fi
	rm -f "$ktmp"
	sync

	CI_KERNPART="none"
	CI_UBIPART="ubi"
	nand_do_upgrade "$img"
}

zte_onu_check_image() {
	local img="$1"
	local img_size magic fit_total_sz fit_ofs fit_magic
	local rootfs_ofs total_sz rootfs_sz mtd_idx erasesz part_sz

	[ -f "$img" ] || {
		v "image file not found: $img"
		return 1
	}

	img_size="$(wc -c < "$img" 2>/dev/null)"
	[ -n "$img_size" ] || return 1
	img_size=$((img_size))
	[ "$img_size" -ge 512 ] || {
		v "ZTE ONU image too small"
		return 1
	}

	magic="$(dd if="$img" bs=16 count=1 2>/dev/null | hexdump -v -n 16 -e '1/1 "%02x"')"
	[ "$magic" = "999999994444444455555555aaaaaaaa" ] || {
		v "invalid ZTE ONU firmware magic"
		return 1
	}

	fit_total_sz="$(zte_le32 "$img" 21)" || return 1
	fit_ofs="$(zte_le32 "$img" 23)" || return 1
	rootfs_ofs="$(zte_le32 "$img" 25)" || return 1
	total_sz="$(zte_le32 "$img" 26)" || return 1
	rootfs_sz="$(zte_le32 "$img" 27)" || return 1

	[ "$fit_ofs" -eq 480 ] || {
		v "invalid ZTE ONU FIT header offset ($fit_ofs)"
		return 1
	}

	fit_magic="$(dd if="$img" bs=16 skip=30 count=1 2>/dev/null | hexdump -v -n 4 -e '1/1 "%02x"')"
	[ "$fit_magic" = "d00dfeed" ] || {
		v "invalid ZTE ONU FIT payload magic ($fit_magic)"
		return 1
	}

	[ "$rootfs_ofs" -gt 0 ] && [ "$rootfs_sz" -gt 0 ] || {
		v "ZTE ONU image has no rootfs (initramfs images cannot be flashed to kernel1)"
		return 1
	}

	[ "$rootfs_ofs" -ge "$fit_total_sz" ] || {
		v "invalid ZTE ONU rootfs offset ($rootfs_ofs < $fit_total_sz)"
		return 1
	}

	[ "$total_sz" -eq $((rootfs_ofs + rootfs_sz)) ] || {
		v "ZTE ONU header total size mismatch ($total_sz)"
		return 1
	}

	[ "$img_size" -eq "$total_sz" ] || {
		v "ZTE ONU image size mismatch (file=$img_size header=$total_sz)"
		return 1
	}

	mtd_idx="$(find_mtd_index kernel1)"
	[ -n "$mtd_idx" ] || {
		v "kernel1 MTD partition not found"
		return 1
	}

	if [ -r "/sys/class/mtd/mtd${mtd_idx}/erasesize" ]; then
		erasesz="$(cat "/sys/class/mtd/mtd${mtd_idx}/erasesize" 2>/dev/null)"
		if [ -n "$erasesz" ] && [ "$erasesz" -gt 0 ] && [ $((rootfs_ofs % erasesz)) -ne 0 ]; then
			v "ZTE ONU rootfs offset ($rootfs_ofs) is not aligned to erasesize ($erasesz)"
			return 1
		fi
	fi

	if [ -r "/sys/class/mtd/mtd${mtd_idx}/size" ]; then
		part_sz="$(cat "/sys/class/mtd/mtd${mtd_idx}/size" 2>/dev/null)"
		if [ -n "$part_sz" ] && [ "$img_size" -gt "$part_sz" ]; then
			v "ZTE ONU image ($img_size bytes) exceeds kernel1 partition ($part_sz bytes)"
			return 1
		fi
	fi

	return 0
}

zte_ubi_mknod() {
	local sysdir="$1"
	local dev="/dev/${sysdir##*/}"
	local maj min

	[ -e "$dev" ] && return 0
	[ -r "$sysdir/dev" ] || return 1
	IFS=: read -r maj min < "$sysdir/dev"
	[ -n "$maj" ] && [ -n "$min" ] && mknod "$dev" c "$maj" "$min"
}

zte_find_ubi() {
	local mtd_idx="$1"
	local d

	for d in /sys/class/ubi/ubi*; do
		[ -r "$d/mtd_num" ] || continue
		case "${d##*/}" in
			*_*) continue ;;
		esac
		if [ "$(cat "$d/mtd_num" 2>/dev/null)" = "$mtd_idx" ]; then
			zte_ubi_mknod "$d" 2>/dev/null || true
			echo "${d##*/}"
			return 0
		fi
	done
	return 1
}

zte_find_ubi_vol() {
	local ubidev="$1"
	local name="$2"
	local d

	for d in /sys/class/ubi/${ubidev}_*; do
		[ -r "$d/name" ] || continue
		if [ "$(cat "$d/name" 2>/dev/null)" = "$name" ]; then
			zte_ubi_mknod "$d" 2>/dev/null || true
			echo "${d##*/}"
			return 0
		fi
	done
	return 1
}

zte_ubi_reset_overlay() {
	local mtd_idx ubidev rootvol rootblk ubivol avail mnt=/tmp/zte_overlay

	mtd_idx="$(find_mtd_index ubi)"
	[ -n "$mtd_idx" ] || mtd_idx="$(find_mtd_index rootfs_data)"
	[ -n "$mtd_idx" ] || {
		v "ubi partition not found; the overlay is left in place"
		return 0
	}

	ubidev="$(zte_find_ubi "$mtd_idx")"
	if [ -z "$ubidev" ]; then
		ubiattach -m "$mtd_idx" >/dev/null 2>&1 || true
		ubidev="$(zte_find_ubi "$mtd_idx")"
	fi

	if [ -z "$ubidev" ]; then
		v "Formatting ubi mtd${mtd_idx} with ubiformat..."
		if ! ubiformat "/dev/mtd${mtd_idx}" -y >/dev/null 2>&1; then
			flash_erase "/dev/mtd${mtd_idx}" 0 0 >/dev/null 2>&1 || true
			ubiformat "/dev/mtd${mtd_idx}" -y >/dev/null 2>&1 || true
		fi
		ubiattach -m "$mtd_idx" >/dev/null 2>&1 || true
		ubidev="$(zte_find_ubi "$mtd_idx")"
	fi

	[ -n "$ubidev" ] || {
		v "cannot attach ubi mtd${mtd_idx}; the overlay is left in place"
		return 0
	}

	# When flashing a single-file kernel1 image (e.g. rolling back to Slot A),
	# reclaim any shared-UBI rootfs volume so rootfs_data spans the full UBI.
	rootvol="$(zte_find_ubi_vol "$ubidev" rootfs)"
	if [ -n "$rootvol" ]; then
		rootblk="ubiblock${rootvol#ubi}"
		[ -e "/dev/$rootblk" ] && {
			umount "/dev/$rootblk" >/dev/null 2>&1 || true
			ubiblock -r "/dev/$rootvol" >/dev/null 2>&1 || true
		}
		umount "/dev/$rootvol" >/dev/null 2>&1 || true
		ubirmvol "/dev/$ubidev" -N rootfs >/dev/null 2>&1 || true
	fi

	ubivol="$(zte_find_ubi_vol "$ubidev" rootfs_data)"
	if [ -z "$ubivol" ]; then
		ubimkvol "/dev/$ubidev" -N rootfs_data -m >/dev/null 2>&1 || true
		ubivol="$(zte_find_ubi_vol "$ubidev" rootfs_data)"
	fi

	[ -n "$ubivol" ] || {
		v "rootfs_data UBI volume not found on $ubidev; the overlay is left in place"
		return 0
	}

	grep -qs "^/dev/${ubivol} " /proc/mounts &&
		umount -l "/dev/${ubivol}" 2>/dev/null || true

	avail="$(cat "/sys/class/ubi/${ubidev}/avail_eraseblocks" 2>/dev/null)"
	case "$avail" in
		''|*[!0-9]*) avail=0 ;;
	esac
	if [ "$avail" -gt 0 ]; then
		v "Expanding rootfs_data on $ubidev (+${avail} free LEBs)..."
		ubirmvol "/dev/$ubidev" -N rootfs_data >/dev/null 2>&1 || true
		if ubimkvol "/dev/$ubidev" -N rootfs_data -m >/dev/null 2>&1; then
			ubivol="$(zte_find_ubi_vol "$ubidev" rootfs_data)"
		fi
		[ -n "$ubivol" ] || {
			v "failed to recreate rootfs_data on $ubidev; the overlay is left in place"
			return 0
		}
	fi

	mkdir -p "$mnt"
	if ! mount -t ubifs "/dev/$ubivol" "$mnt" 2>/dev/null; then
		ubirmvol "/dev/$ubidev" -N rootfs_data >/dev/null 2>&1 || true
		if ubimkvol "/dev/$ubidev" -N rootfs_data -m >/dev/null 2>&1; then
			ubivol="$(zte_find_ubi_vol "$ubidev" rootfs_data)"
		fi
		if [ -z "$ubivol" ] || ! mount -t ubifs "/dev/$ubivol" "$mnt" 2>/dev/null; then
			v "cannot mount $ubivol; the overlay is left in place"
			rmdir "$mnt" 2>/dev/null || true
			return 0
		fi
	fi

	rm -rf "$mnt"/* "$mnt"/.[!.]* "$mnt"/..?* 2>/dev/null || true
	[ -n "$UPGRADE_BACKUP" ] && [ -f "$UPGRADE_BACKUP" ] &&
		cp "$UPGRADE_BACKUP" "$mnt/${BACKUP_FILE:-sysupgrade.tgz}"

	sync
	umount "$mnt"
	rmdir "$mnt" 2>/dev/null || true
}

zte_onu_do_upgrade() {
	local img="$1"
	local mtd_idx mtddev

	mtd_idx="$(find_mtd_index kernel1)"
	[ -n "$mtd_idx" ] || {
		v "kernel1 MTD partition not found"
		return 1
	}

	mtddev="/dev/mtd${mtd_idx}"
	[ -c "$mtddev" ] || {
		v "MTD character device $mtddev not found"
		return 1
	}

	v "Erasing kernel1 ($mtddev)..."
	flash_erase "$mtddev" 0 0 || {
		v "failed to erase $mtddev (kernel1); firmware unchanged"
		return 1
	}

	v "Writing firmware to kernel1 ($mtddev)..."
	nandwrite -p "$mtddev" "$img" || {
		v "failed to write firmware to $mtddev (kernel1)"
		return 1
	}

	sync
	zte_ubi_reset_overlay
}

zte_plugin_reset_overlay() {
	local part mnt=/tmp/zte_overlay

	part=$(find_mtd_part Plugin)
	[ -n "$part" ] || {
		v "Plugin partition not found; the overlay is left in place"
		return 0
	}

	mkdir -p "$mnt"
	mount -t jffs2 "$part" "$mnt" || {
		v "cannot mount the Plugin partition; the overlay is left in place"
		rmdir "$mnt"
		return 0
	}

	rm -rf "$mnt/.owrt"
	mkdir "$mnt/.owrt"
	[ -n "$UPGRADE_BACKUP" ] && [ -f "$UPGRADE_BACKUP" ] &&
		cp "$UPGRADE_BACKUP" "$mnt/.owrt/${BACKUP_FILE:-sysupgrade.tgz}"

	sync
	umount "$mnt"
	rmdir "$mnt"
}

zte_mtd_is_writeable() {
	local idx="$1" flags
	[ -n "$idx" ] && [ -r "/sys/class/mtd/mtd${idx}/flags" ] || return 1
	flags="$(cat "/sys/class/mtd/mtd${idx}/flags" 2>/dev/null)"
	[ -n "$flags" ] && [ $(( flags & 0x400 )) -ne 0 ]
}

platform_check_image() {
	local k1 k ubi
	case "$(zte_board_name)" in
		zte,zx279133-sr1010)
			zte-fwslot check "$1"
			;;
		zte,zx279133-sr1010-max)
			zte_sr1010_max_check_image "$1"
			;;
		*)
			k1="$(find_mtd_index kernel1)"
			ubi="$(find_mtd_index ubi)"
			if [ -n "$k1" ]; then
				if ! zte_mtd_is_writeable "$k1"; then
					v "flash upgrade disabled: kernel1 (mtd${k1}) is read-only"
					return 1
				fi
				if zte_is_sr1010_vendor_pkg "$1" || [ -z "$ubi" ]; then
					zte_onu_check_image "$1"
				else
					if ! zte_mtd_is_writeable "$ubi"; then
						v "flash upgrade disabled: ubi (mtd${ubi}) is read-only"
						return 1
					fi
					zte_zxboot_ubi_check_image "$1"
				fi
			elif [ -n "$(find_mtd_index kernel)" ] && [ -n "$ubi" ]; then
				k="$(find_mtd_index kernel)"
				if ! zte_mtd_is_writeable "$k" || ! zte_mtd_is_writeable "$ubi"; then
					v "flash upgrade disabled: target MTD partition is read-only"
					return 1
				fi
				CI_KERNPART="kernel"
				CI_UBIPART="ubi"
				nand_do_platform_check "$(zte_board_name)" "$1"
			elif command -v zte-fwslot >/dev/null 2>&1; then
				zte-fwslot check "$1"
			else
				v "unsupported ZTE board layout (no kernel1, kernel+ubi, or zte-fwslot)"
				return 1
			fi
			;;
	esac
}

platform_do_upgrade() {
	local k1 k ubi
	case "$(zte_board_name)" in
		zte,zx279133-sr1010)
			zte-fwslot flash "$1" || {
				v "firmware flash failed; the running slot is unchanged"
				return 1
			}
			zte_plugin_reset_overlay
			;;
		zte,zx279133-sr1010-max)
			zte_sr1010_max_do_upgrade "$1"
			;;
		*)
			k1="$(find_mtd_index kernel1)"
			ubi="$(find_mtd_index ubi)"
			if [ -n "$k1" ]; then
				if ! zte_mtd_is_writeable "$k1"; then
					v "flash upgrade disabled: kernel1 (mtd${k1}) is read-only"
					return 1
				fi
				if zte_is_sr1010_vendor_pkg "$1" || [ -z "$ubi" ]; then
					zte_onu_do_upgrade "$1" || {
						v "ZTE ONU kernel1 firmware flash failed"
						return 1
					}
				else
					if ! zte_mtd_is_writeable "$ubi"; then
						v "flash upgrade disabled: ubi (mtd${ubi}) is read-only"
						return 1
					fi
					zte_zxboot_ubi_do_upgrade "$1" || {
						v "ZTE ONU kernel1+UBI firmware flash failed"
						return 1
					}
				fi
			elif [ -n "$(find_mtd_index kernel)" ] && [ -n "$ubi" ]; then
				k="$(find_mtd_index kernel)"
				if ! zte_mtd_is_writeable "$k" || ! zte_mtd_is_writeable "$ubi"; then
					v "flash upgrade disabled: target MTD partition is read-only"
					return 1
				fi
				CI_KERNPART="kernel"
				CI_UBIPART="ubi"
				nand_do_upgrade "$1"
			elif command -v zte-fwslot >/dev/null 2>&1; then
				zte-fwslot flash "$1" || {
					v "firmware flash failed; the running slot is unchanged"
					return 1
				}
				zte_plugin_reset_overlay
			else
				v "unsupported ZTE board layout"
				return 1
			fi
			;;
	esac
}
