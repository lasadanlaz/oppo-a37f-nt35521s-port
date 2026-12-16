# Oppo A37 (15399) — panel Truly NT35521S untuk postmarketOS mainline

> **Status: ITERASI PERTAMA, BELUM TERUJI DI HARDWARE UNTUK PANEL INI.**
> Driver di bawah ini hasil terjemahan dari device tree downstream unit
> fisik, struktur driver-nya meniru panel NT35521S yang sudah ada di
> kernel msm8916-mainline. Urutan init diterjemahkan kata-per-kata,
> tapi timing reset dan beberapa parameter masih tebakan wajar yang
> perlu iterasi langsung di perangkat.

## Kenapa repo ini ada

Porting postmarketOS untuk Oppo A37f oleh
[shitodcy/postmarketos-oppo-a37f-mainline-kernel](https://github.com/shitodcy/postmarketos-oppo-a37f-mainline-kernel)
hanya mendukung **satu** dari tiga varian panel A37: BOE ILI9881C.
Unit yang dipakai mengembangkan port ini (panel terverifikasi lewat
ADB root) ternyata varian lain:

```
/proc/cmdline:
mdss_mdp.panel=1:dsi:0:qcom,mdss_dsi_oppo15399tm_nt35521s_720p_video:1:none

/proc/device-tree/soc/qcom,mdss_mdp@1a00000/
  qcom,mdss_dsi_oppo15399truly_nt35521s_720p_video
  qcom,mdss-dsi-panel-name        = "oppo15399truly nt35521s 720p video mode dsi panel"
  qcom,mdss-dsi-panel-manufacture = "TRULY"
  720x1280 @ 60 Hz, burst_mode, 4 lane (lane-map 0123), bpp 24 tight
  fisik panel 62 x 110 mm
```

Semua varian A37 berbagi board yang sama (reset TLMM 25, panel_vdd
TLMM 97 @ 2.8 V, backlight TI LM3630A @ 0x38 dengan enable TLMM 69 +
bl_vdd TLMM 98), jadi porting ini hanya menyentuh node panel + driver:

- compatible: `oppo,a37-boe-ili9881c` → `oppo,a37-truly-nt35521s`
  (nama mengikuti konvensi yang sudah tertulis di komentar DTS
  maintainer: *"Truly NT35521S -> oppo,a37-truly-nt35521s"*)

## Isi repo ini

| File | Keterangan |
|---|---|
| `panel-oppo-a37-truly-nt35521s.c` | Driver panel. Berbasis template `panel-wingtech-boe-nt35521s.c` dari kernel msm8916-mainline, dengan urutan init/off diterjemahkan dari DT downstream (153 paket DSI), mode 720x1280 dari properti downstream (hfp 240, hpw 8, hbp 230, vfp 26, vpw 8, vbp 26), 4 lane. |
| `panel-downstream-props.txt` | Dump semua properti node panel downstream dari unit fisik (`od -tx1` per properti). |
| `panel-on-command.bin` dll. | Binary mentah `mdss-dsi-on-command` (1860 byte), `off-command`, `reset-sequence`, `panel-timings`. Format downstream per paket: `[dtype][01][00][00][delay][len:be16][payload]` — decode ini terverifikasi habis tanpa sisa. |
| `panel-wingtech-boe-nt35521s.c` | Template driver asli dari kernel, untuk referensi/perbandingan. |
| `0001-BOE-template.patch` | Patch DTS BOE dari repo maintainer, referensi struktur board. |
| `generated-on-seq.txt` | Output mentah decode on-command sebelum dirakit jadi driver. |
| `scripts/build-kernel.sh` | Script build kernel (dipakai juga oleh GitHub Actions). |
| `.github/workflows/build-kernel.yml` | Workflow GitHub Actions untuk build kernel. |

## Build lewat GitHub Actions (disarankan)

Build kernel **bisa** dilakukan di GitHub Actions, dan untuk iterasi
pertama inilah jalur yang benar: cukup compile kernel-nya saja
(~30-60 menit di runner), bukan seluruh image pmOS. Alasannya:

- Script meniru persis `linux-postmarketos-qcom-msm8916/APKBUILD`:
  tarball kernel `v6.12.1-msm8916` dari msm8916-mainline (sha512
  diverifikasi), patch yang sama persis dengan yang dipakai build
  prebuilt (0001 kbuild, 0002 panel+DTS, 0003 wcn36xx; 0005 otg/audio
  opsional karena tidak ada di `source=` APKBUILD), config yang sama,
  `LLVM=1`, dan **`KBUILD_BUILD_VERSION=112`** (= pkgrel 111 + 1)
  supaya vermagic modulnya identik dengan rootfs prebuilt pmOS v1.2.
  Artinya `vmlinuz` + `.dtb` hasil build ini bisa langsung dipasangkan
  ke rootfs prebuilt tanpa rebuild modul.
- Yang diubah hanya dua hal: driver NT35521S di-copy ke
  `drivers/gpu/drm/panel/msm8916-generated/` + `obj-y` (pola integrasi
  yang sama dengan driver BOE di APKBUILD), dan compatible panel di
  `msm8916-oppo-a37.dts` ditukar ke NT35521S.

Cara pakai:

1. Buat repo GitHub baru, push **isi folder ini** ke repo tersebut
   (workflow harus di `.github/workflows/` agar terbaca Actions).
2. Buka tab **Actions → "Build kernel - Oppo A37 Truly NT35521S" →
   Run workflow** (atau push perubahan ke file yang di-watch).
3. Unduh artifact `kernel-oppo-a37f-truly-nt35521S`, isinya:
   `vmlinuz` (Image.gz), `msm8916-oppo-a37.dtb`, `modules.tar.zst`,
   `SHA256SUMS`.

Build **image pmOS utuh** lewat pmbootstrap di GitHub Actions juga
secara teknis mungkin (runner Ubuntu punya sudo, script bisa
non-interaktif lewat file config pmbootstrap), tapi jauh lebih berat
dan rapuh untuk iterasi panel seperti ini — tunda sampai panelnya
terbukti tampil. Cheip OS adalah contoh proyek yang membangun image
HP di GitHub Actions dengan cara itu.

## Build lokal (opsional)

Di PC Linux (x86_64 cukup, cross-compile arm64):

```bash
sudo apt-get install -y clang lld llvm bc flex bison libssl-dev \
  libelf-dev dwarves python3 zstd curl git patch kmod cpio
./scripts/build-kernel.sh   # hasil di ./out/
```

## Cara tes di perangkat

1. **Backup LineageOS dulu via TWRP dan copy backup keluar dari
   internal storage** (ke microSD/PC) — instalasi pmOS memformat
   userdata dan partisi system, backup di internal ikut hilang.
   Tanpa backup ini tidak ada jalan pulang yang gampang.
2. Install pmOS prebuilt v1.2 seperti biasa (format userdata ext4 →
   `dd` rootfs → install installer.zip via TWRP), tapi **sebelum
   installer dijalankan**, ganti file di dalam `pmos_boot/` dari
   zip installer dengan `vmlinuz` + `msm8916-oppo-a37.dtb` hasil
   build di atas (atau timpa file kernel/dtb yang sama di partisi
   boot/system setelah instalasi lewat TWRP).
3. Reboot. Kalau layar menyala sampai Phosh: berhasil, lanjutkan
   dengan tes yang sudah diketahui masih bermasalah di port ini
   (WiFi *Partial*, kamera belum jalan).
   Kalau layar hitam/bergaris: kemungkinan besar urutan init/tegas
   yang perlu disesuaikan. Ambil `dmesg` lewat jalur yang masih
   hidup (mis. initramfs debug shell / SSH bila WiFi sempat naik)
   dan iterasikan driver-nya.

## Yang masih belum pasti (TODO iterasi)

- Urutan init diterjemahkan verbatim dari downstream, tapi timing
  reset memakai pola driver NT35521S existing (5 ms / 10 ms / 30 ms),
  bukan terjemahan harfiah dari `qcom,mdss-dsi-reset-sequence`
  mentah yang tersimpan di `panel-reset-seq.bin`.
- `qcom,mdss-dsi-init-delay-us = 50000` downstream diterjemahkan
  menjadi `msleep(50)` di awal `on()`.
- Flag DSI memakai pola template Wingtech (VIDEO | VIDEO_HSE |
  NO_EOT_PACKET | CLOCK_NON_CONTINUOUS); downstream memakai
  burst_mode. Bila gambar sobek/rolling, flag ini kandidat pertama
  untuk diubah.
- Tidak ada Kconfig baru: driver di-inject sebagai `obj-y` persis
  seperti cara maintainer meng-inject driver BOE. Untuk upstreaming
  nanti perlu Kconfig + Makefile resmi dan DTS per varian
  (lk2nd memilih DTB berdasarkan panel terpasang).

## Fase 2: image pmOS TTY-only lewat GitHub Actions

Selain build kernel saja, repo ini juga menyiapkan build **image
pmOS utuh varian TTY-only** (UI `none`: console saja tanpa GUI,
untuk pemakaian server/headless yang ringan) lewat GitHub Actions:

- **Workflow:** `.github/workflows/build-pmos-image.yml` — jalan
  manual (`workflow_dispatch`), `timeout` 330 menit, di
  `ubuntu-24.04`. Setup pmbootstrap-nya mengikuti pola workflow
  *Port images* milik Cheip OS (yang membangun image berbasis pmOS
  di GitHub Actions): clone pmbootstrap dari GitLab, init dengan
  jawaban kosong, lalu `pmbootstrap config ...` untuk
 menyetel nilai.
- **Script:** `scripts/build-pmos-image.sh` — menyalin aport
  device+kernel dari repo maintainer ke `device/testing/`,
  meng-inject driver NT35521S ke APKBUILD kernel (source + sha512 +
  prepare), `pmbootstrap config device oppo-a37f`,
  `config ui none`, checksum, build kernel, lalu
  `pmbootstrap -y install --zap --split --password 147147 --add openssh`,
  export, dan merakit `pmos-oppo-a37f-tty-installer.zip` dari
  template `twrp_installer/` maintainer (META-INF + lk2nd.img +
  vmlinuz/initramfs/dtb hasil build).
- **Hasil:** artifact workflow berisi installer zip tersebut,
  `oppo-a37f-root.img`, `vmlinuz`, `initramfs`, `.dtb`, dan
  `SHA256SUMS`. Flash mengikuti alur release v1.2 maintainer
  (backup TWRP dulu dan copy keluar internal storage, format
  userdata ext4, `dd` rootfs, install installer zip). Login
  pertama di console TTY: `user` / `147147`.
- Build image penuh di GitHub Actions itu berat (clone pmaports,
  chroot native aarch64 via qemu, build kernel dari source) —
  estimasi 1–3 jam per run. Workflow build-kernel terpisah tetap
  dipertahankan untuk iterasi panel yang lebih cepat.

## Fase 3: SXMO (sxmo-de-sway) + flash 1 zip

Build sekarang menghasilkan UI **SXMO** (`sxmo-de-sway`) dengan font
lebih besar (`Monospace 22` untuk wvkbd, `foot` 14, console
`ter-v32b`), plus paket CLI `openssh,tmux,vim,nano,less,curl,wget,git,
htop,usbutils,util-linux,shadow`.

Artifact `out/` berisi:

1. **`pmos-oppo-a37f-sxmo-flash.zip`** — installer + rootfs dalam
   **satu zip**:
   - flash `lk2nd.img` ke partisi `boot`
   - format `pmOS_boot` (`system`) ke ext2, copy kernel/initramfs/dtb
   - tulis rootfs ke `userdata` per chunk 64 MiB (isi zip,
     diekstrak satu per satu lalu `dd`, karena `/tmp` TWRP tmpfs
     tidak cukup untuk image ~1,8 GB)
   - perbarui `pmos_boot_uuid` / `pmos_root_uuid` di `extlinux.conf`
     (UUID dibaca mentah dari superblock offset `1024+0x68`, bukan
     `blkid`/`tune2fs` TWRP lama)
   - **tidak reboot otomatis**
2. **`pmos-oppo-a37f-fix-uuid.zip`** — hanya memperbaiki UUID di
   `extlinux.conf`; tidak menulis apa pun selain file itu.

Cara flash: taruh zip di OTG (`/usb-otg/pmos-tty/`), flash
`pmos-oppo-a37f-sxmo-flash.zip` dari TWRP, reboot manual. Pesan TWRP
`Failed to mount '/data'` normal. Login `user` / `147147`.

### Perbaikan agar SXMO mau start

User pmOS di image ini **bukan uid 1000**, melainkan **uid 10000**
(lihat `/etc/passwd` + `/etc/conf.d/tinydm`). Overlay font lewat
`cp -a` sempat membuat `/home/user` milik uid runner/1000, sehingga
sesi SXMO gagal dengan
`mkdir: cannot create directory '/home/user/.local': Permission denied`
dan UI tidak pernah tampil. Perbaikan:

- saat build: uid/gid dibaca dari `/etc/passwd` image lalu
  `chown -R` `/home/user`; `/home` dan `/etc` dikembalikan ke
  `root:root`; `.cache`, `.local`, `.local/share`, `.local/state`,
  `.config` dibuat sebagai user tersebut; `AUTOLOGIN_UID` di
  `/etc/conf.d/tinydm` disamakan; user ditambahkan ke grup `audio`
- saat boot: service OpenRC `sxmo-home-perms` (`before tinydm`)
  memastikan ownership + direktori `/home/user` tetap benar
  walaupun image tertulis dengan owner lain.
