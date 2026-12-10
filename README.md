# StartOS USB Installer Maker for the ASUS Ascent GX10 / NVIDIA DGX Spark

Make a USB drive that installs [StartOS](https://start9.com) on an **ASUS Ascent GX10**,
an **NVIDIA DGX Spark**, or a similar ARM64 computer, from **Windows, macOS, or Linux**.

> **Why do I need this?** If you wrote the StartOS installer to a USB drive with balenaEtcher,
> Rufus (DD mode), Raspberry Pi Imager or `dd`, and the GX10 won't boot from it, this is the fix.
> [More detail below.](#why-the-usual-tools-dont-work)

It also explains how to [move StartOS to a bigger NVMe drive](#upgrading-to-a-bigger-nvme-drive)
without losing your services, server name, or certificate. AI models fill drives quickly, so this
is a common upgrade on the GX10.

*This is a community tool. It is not made or supported by Start9, ASUS, or NVIDIA.*

---

## What you need

- **A USB drive of 8 GB or more.** Everything on it will be erased.
- **The StartOS installer for ARM computers with NVIDIA graphics.** Its file name ends in
  **`_aarch64-nvidia.iso`**, for example `startos-0.4.2.1-44a6f80_aarch64-nvidia.iso`.
  Download it from the [StartOS releases page](https://github.com/Start9Labs/start-technologies/releases)
  (look for the newest **start-os** release, under "Image Downloads") and leave it in your
  **Downloads** folder. Start9's guide explains how to
  [check that the download is genuine](https://docs.start9.com/start-os/installing-startos.html#verify-your-download).
- **This tool.** At the top of this page, click the green **Code** button, then
  **Download ZIP**. Open (unzip) the downloaded file.

---

## Step 1: Make the USB drive

Plug in the USB drive, then follow the steps for your computer.

### Windows

1. In the unzipped folder, double-click **`Flash-StartOS-USB.bat`**.
2. If Windows shows a blue **"Windows protected your PC"** box, click **More info**, then
   **Run anyway**. When it asks *"Do you want to allow this app to make changes?"*, click **Yes**.
3. Answer the questions in the window that opens (see [Answering the questions](#answering-the-questions)).

### Mac

1. Open **Terminal**: press **Command + Space**, type `Terminal`, and press **Return**.
2. Type `bash ` (the word *bash* followed by a space). Don't press Return yet.
3. Drag **`flash-startos-usb.sh`** from the unzipped folder into the Terminal window and let go.
   Its location appears after `bash `.
4. **Click once on the Terminal window**, then press **Return**. (After dragging, the folder window
   is still the active one, so without this click your Mac sends Return to the folder instead.)
5. Answer the questions (see [Answering the questions](#answering-the-questions)).
   If your Mac asks whether Terminal may access your **Downloads folder** or a **removable volume**,
   click **Allow**.

### Linux

1. Open a terminal.
2. Type `bash ` (with a space after it), then drag **`flash-startos-usb.sh`** into the terminal
   window and let go.
3. **Click once on the terminal window**, then press **Enter**. (After dragging, the file manager is
   still the active window, so without this click Enter would open the file instead.)
4. Answer the questions (see [Answering the questions](#answering-the-questions)). Type your
   password when asked; nothing appears on screen as you type it, which is normal.

If it says `mkfs.vfat` is missing, install it first with `sudo apt install dosfstools` (Ubuntu or
Debian) or `sudo dnf install dosfstools` (Fedora), then run it again.

### Answering the questions

The tool asks three things:

1. **Which installer?** It lists the StartOS ARM installers it found in your Downloads folder,
   newest first. Press **Enter** to use the newest one.
2. **Which USB drive?** It lists only USB drives, showing their size and name. Type the number
   of your drive and press **Enter**. If it isn't listed, unplug it, plug it back in, and type **R**.
3. **Are you sure?** Check that the drive is the right one, then type **`ERASE`** and press **Enter**.

It then copies the installer and checks every file, which takes about 5 to 15 minutes depending
on the USB drive. When it says **"Done! Your StartOS USB installer is ready."**, unplug the drive.

---

## Step 2: Install StartOS on the GX10

1. With the GX10 turned off, plug in the USB drive and an Ethernet cable.
2. Turn the GX10 on. If it has nothing else to start from, for example a new, empty drive, it starts
   the installer from the USB drive on its own.
3. Wait a few minutes. Then, on a computer on the same network, open
   [http://start.local](http://start.local) in a web browser.
4. The StartOS install wizard appears. Choose your language, then at **Select Drives** choose the
   GX10's internal NVMe drive.
5. When the install finishes, continue to setup and follow Start9's
   [Initial Setup guide](https://docs.start9.com/start-os/initial-setup.html).

**If start.local doesn't load after about 5 minutes,** the GX10 probably started from its internal
drive instead of the USB drive. This is usual the first time, while the GX10 still has its original
operating system (DGX OS) installed. Choose the USB drive yourself:

1. Connect a keyboard and monitor to the GX10, and turn it off.
2. Turn it on and immediately tap the key that opens the **boot menu** or the
   **firmware (BIOS) setup**. On ASUS computers this is usually **Delete**, **F2**, **F8**, or **Esc**.
   If you miss it, turn the GX10 off and try again.
3. Choose the USB drive. It may be called *SanDisk*, *USB*, *UEFI: …* or *STARTOS*.
   If you're in the firmware setup, find **Boot Override** on the **Boot** or **Save & Exit** page.
4. When the StartOS menu appears, choose **Live system** (it starts by itself after a few seconds).
   Then continue from step 3 above. The wizard also appears on the GX10's monitor.

**Important: watch for a blue "MokManager" screen.** On the first restart after setup, the NVIDIA
version of StartOS asks you to approve ("enroll") a security key so the graphics driver can load.
It appears only on the GX10's own screen, so **connect a keyboard and monitor before that
restart**, even if you didn't need them for anything else. When the blue screen
appears, don't let it time out: choose **Enroll MOK**, then **Continue**, then **Yes**, then type your
StartOS **master password**. If you skip this, StartOS works but can't use the GPU.

---

## Upgrading to a bigger NVMe drive

StartOS has a built-in **Transfer** option that copies everything from your old drive onto a new
one: your services and their data, your server name (`yourname.local`), your master password, and
your server's Root CA certificate. Devices that already trust your server keep working without
changes. These steps follow Start9's
[Initial Setup guide](https://docs.start9.com/start-os/initial-setup.html) and
[FAQ](https://docs.start9.com/start-os/faq.html#can-i-add-a-second-drive-to-give-a-service-more-storage).

### What you need

- **The new NVMe drive.** As shipped, the GX10 only has room for a short **M.2 2242** drive (42 mm
  long). Larger-capacity drives are mostly the common **2280** size (80 mm). To fit one, see
  [Optional: fit a full-size 2260/2280 drive](#optional-fit-a-full-size-22602280-drive) below.
- **A USB NVMe enclosure** (an adapter case) that fits your **old** drive. Most fit 2242 drives,
  but check before you buy. The GX10 has only one internal NVMe slot, so the old drive is connected
  over USB while its data is copied. A basic USB enclosure is fine: StartOS's Transfer copies your
  files across, rather than making an exact clone of the drive.
- **A StartOS USB installer**, made with this tool from the newest StartOS release. It must never
  be older than the version your server runs now.
- **A keyboard and monitor**, just in case: they're only needed if the GX10 doesn't start the
  installer on its own, or if the blue MokManager screen appears. Also the small screwdriver the
  bottom cover needs.
- **Time.** The transfer itself can take several hours.
- **Your StartOS master password.**

### Before you start

1. **Make a backup.** Transfer doesn't change your old drive, but a backup is your safety net if
   anything goes wrong. See Start9's [Creating Backups](https://docs.start9.com/start-os/backup-create.html).
2. **Update StartOS and your services** to their latest versions, then make your USB installer
   from that same StartOS version or newer.
3. **Shut the server down**: in the StartOS dashboard, open the menu at the top of the page and
   choose **Shutdown**. Wait for the GX10 to power off, then unplug its power.

### Swap the drives

1. Open the GX10, take out the old NVMe drive, and put in the new one. If the new drive is a 2260
   or 2280, follow [Optional: fit a full-size 2260/2280 drive](#optional-fit-a-full-size-22602280-drive)
   for this step, then come back here.
2. **Label the old drive.** It holds your only working copy until the transfer is done. Put it into
   the USB enclosure, but **don't plug it into the GX10 yet.** Leaving it out while StartOS installs
   means it can't be chosen by mistake.

### Install and transfer

1. Plug the USB installer and an Ethernet cable into the GX10, and turn it on. The new drive is
   empty, so the GX10 starts the installer on its own. After a few minutes, open
   [http://start.local](http://start.local) on a computer on the same network. If it doesn't load,
   see [Step 2](#step-2-install-startos-on-the-gx10).
2. At **Select Drives**, choose the **new** NVMe drive. It should be the only drive listed.
3. When the install finishes and you're asked to continue to setup, **plug the old drive (in its
   enclosure) into the GX10** and wait a few seconds.
4. Choose **Transfer**. On the **Transfer Data** screen, click **Refresh**, then **Select Drive**,
   and choose your old drive. Read the warning and click **Continue**.
5. On **Set New Password (Optional)**, leave the boxes **empty** to keep your current master
   password, or type a new one.
6. Wait for the transfer to finish. **This can take several hours.** Everything is copied over the
   USB connection, and moving from a 1 TB drive took several hours in testing. Leave the browser
   page open, and don't unplug anything or turn the GX10 off until it's done.
7. When setup completes, StartOS shows your server's address. It has the **same name as before**.
   Follow the wizard to the end. When it tells you to, unplug the USB installer and the old drive,
   then let it restart the server.
8. **The GX10 may not restart on its own** at this point. In testing it stayed on, showing nothing
   new, for several minutes. Wait about 10 minutes. If it still hasn't restarted, hold the power
   button until it turns off, then press it again to turn the GX10 back on. Your data was already
   saved when the transfer finished, so this is safe.
9. The GX10 starts StartOS from the new drive, and your server is back at its usual address.
10. You probably won't see the blue **MokManager** screen this time, because the GX10 still trusts the
    key you enrolled before. If it does appear, enroll the key again (see
    [Step 2](#step-2-install-startos-on-the-gx10)), using your master password.

### After the transfer

- Open your server as usual and check that your services start and your data is there.
- **Never boot the old drive as a StartOS server again**, in the GX10 or in any other computer. Two
  servers with the same identity can corrupt data or, for services like Bitcoin Lightning, **lose
  funds**. Keep the old drive unplugged as a spare copy until you're happy, then erase it.
- If the transfer fails, your old drive is unchanged. You can put it back in the GX10 and carry on as
  before, or try the transfer again.

### Optional: fit a full-size 2260/2280 drive

The GX10's drive bay only fits short 2242 drives, but nothing electrical or in the firmware limits
it to them: the only problem is room. Forum member **Mecworks** designed a 3D-printed spacer that
raises the GX10's bottom plate by 9 mm. The drive then sits in that extra space, connected to the
original M.2 slot by a short extension cable.

**Original guide:**
[ASUS Ascent GX10 storage expansion: printable spacer enabling 2260/2280 NVMe installation](https://forums.developer.nvidia.com/t/asus-ascent-gx10-storage-expansion-printable-spacer-enabling-2260-2280-nvme-installation-free-files/389617)
on the NVIDIA Developer Forums, and the
[Printables listing](https://www.printables.com/model/1913664-asus-ascent-gx10-spacer-for-full-sized-nvme),
which has **photos of how to fold the cable**.

**Print files:** copies are in [`hardware/gx10-nvme-spacer/`](hardware/gx10-nvme-spacer/): an STL
to print and a STEP to edit. They're shared under the designer's
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) license, not this project's MIT license.

> **This is a physical modification to an expensive machine.** In the designer's words: "I am not
> responsible for any damage you may cause to your very expensive computer. Modding hardware is a
> personal decision. Proceed at your own risk."

**Parts**

- The printed spacer, in **PETG or PLA**. The designer painted theirs metallic silver to match the
  case; that's optional.
- 4 × **M2.5 × 12 mm countersunk-head** bolts. They hold the bottom plate on; the original bolts are
  too short once the spacer is added.
- 1 × **270° M.2 M-key extension cable**
- 1 × **low-profile NVMe heatsink**
- **Thin double-sided tape or Kapton tape.** Don't use foam double-sided tape, which is too thick.

**Steps** (from the designer's guide)

1. Shut the GX10 down and unplug its power (see [Before you start](#before-you-start)).
2. Remove the bottom plate.
3. Remove the plate covering the NVMe drive (4 screws), and take out the old 2242 drive.
4. **Cut the extension cable's adapter board down to the size of a 2242 drive**, so it fits where the
   old drive was.
5. Install the extension cable's adapter in the M.2 slot.
6. Put the cover plate back over it. One of its screws won't go back in, because the cable now
   blocks that hole.
7. Fold the cable gently, as shown in the photos on the Printables listing. Avoid sharp kinks.
8. Stick the cable's adapter to the internal plates with the thin double-sided tape or Kapton tape.
9. Fit the heatsink to the new drive and install the drive in the cable's adapter.
10. Put the printed spacer on. It's marked **"F"** and **"B"** for the front and back.
11. Put the original bottom plate back on top, using the four M2.5 × 12 mm bolts.

Then carry on from step 2 of [Swap the drives](#swap-the-drives).

The designer's guide installs a *clone* of the old drive, made with `dd` over a true Thunderbolt
adapter, and then enlarges the filesystem by hand. **With StartOS, skip that.** Install StartOS on
the new drive and use **Transfer** as described above. It copies your data over an ordinary USB
enclosure and uses the whole new drive automatically.

---

## Something went wrong?

| Problem | What to do |
|---|---|
| **"No USB drive found"** | Unplug the drive, plug it back in, wait a few seconds, then type **R**. Try another USB port. Drives under 1 GB aren't listed. |
| **The installer isn't listed** | Make sure it's in your Downloads folder and its name starts with `startos`. Or choose **O** (Other file) and pick it yourself. |
| **"Some files on the USB drive don't match"** | The USB drive is probably faulty or fake. Try another one. |
| **"Couldn't unmount", "Couldn't erase" or "diskpart failed"** | Close any windows showing the USB drive's files, then try again. |
| **start.local doesn't load** | Wait 5 minutes. Then follow [If start.local doesn't load](#step-2-install-startos-on-the-gx10) in Step 2 to start the GX10 from the USB drive yourself. Make sure your computer is on the same network as the GX10, and not on a guest network. |
| **The GX10 doesn't restart after a transfer** | Wait about 10 minutes, then hold the power button until it turns off, and turn it back on. See [Install and transfer](#install-and-transfer), step 8. |
| **The GX10 doesn't list the USB drive** | Try a different USB port on the GX10, or turn off **Fast Boot** in the firmware setup. Leave **Secure Boot** on. |
| **Windows: double-clicking does nothing** | Make sure you unzipped the folder first, and that `flash-startos-usb.ps1` is next to the `.bat` file. |

---

## Why the usual tools don't work

Most Linux installer `.iso` files are *hybrid* images: they work both as a CD and, written
byte-for-byte, as a bootable USB drive. The StartOS ARM64 installers aren't hybrid. They contain a
boot record for CDs (El Torito) but no partition table, so when one is copied byte-for-byte to a USB
drive, the computer's firmware finds nothing it recognizes and skips it.

This tool builds the drive the way UEFI firmware expects instead:

1. It erases the drive and creates **one FAT32 partition** (MBR partition table, the same layout
   Microsoft's own Windows USB tool creates).
2. It **copies the files** out of the `.iso` onto it. The boot loader is already in the standard place
   (`EFI/boot/bootaa64.efi`), and StartOS finds the rest of its files from there.
3. It **checks every file** against the `sha256sum.txt` list inside the `.iso`, so a bad USB drive
   or a broken copy is caught before you reach the GX10.

To protect your computer, the tool only offers **USB drives**. It never lists your computer's own
disk, and it always asks you to type `ERASE` first.

### For StartOS developers

The ISO is built with `xorriso -as mkisofs ... -isohybrid-gpt-basdat -isohybrid-apm-hfsplus`, but
without an MBR template or an appended EFI partition, so nothing is written into the system area.
Appending the EFI image as a GPT partition (for example
`-append_partition 2 0xef boot/grub/efi.img -appended_part_as_gpt`) would make the ISO bootable
after a plain `dd`, and this tool unnecessary.

---

## Advanced use

All the scripts also run without questions:

```bash
# macOS / Linux
bash flash-startos-usb.sh [-y] <installer.iso> <usb-drive>
bash flash-startos-usb.sh ~/Downloads/startos-0.4.2.1-44a6f80_aarch64-nvidia.iso /dev/sdc     # Linux
bash flash-startos-usb.sh ~/Downloads/startos-0.4.2.1-44a6f80_aarch64-nvidia.iso /dev/disk4   # macOS
```

```powershell
# Windows (PowerShell; asks for administrator permission)
.\flash-startos-usb.ps1 -IsoPath C:\Users\me\Downloads\startos-..._aarch64-nvidia.iso -DiskNumber 2 [-Yes]
```

`-y` / `-Yes` skips the `ERASE` confirmation. The drive must still be a USB drive.

| File | What it is |
|---|---|
| `Flash-StartOS-USB.bat` | Windows: double-click this. It starts the PowerShell script. |
| `flash-startos-usb.ps1` | Windows: the script that does the work. |
| `flash-startos-usb.sh` | macOS and Linux. |
| `hardware/gx10-nvme-spacer/` | 3D-printable spacer for full-size NVMe drives, by Mecworks (CC BY 4.0). |

On Windows, the FAT32 partition is limited to 31 GB, because Windows can't format larger FAT32
partitions. That is plenty for the installer, and the rest of a bigger drive is left empty.

---

## License

The scripts and this guide are under the [MIT License](LICENSE). The 3D-printable spacer in
[`hardware/gx10-nvme-spacer/`](hardware/gx10-nvme-spacer/) is by Mecworks and stays under its own
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) license.
