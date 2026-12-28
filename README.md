<div align="center">

# BaoEFI

**Edit the EFI partition of an OpenCore Mac without mounting it.**

Back up, edit a copy, check it, write it back, verify every byte.

[![Platform: macOS 26](https://img.shields.io/badge/macOS-26-black?logo=apple)](#requirements)
[![Architecture: Intel x86_64](https://img.shields.io/badge/Intel-x86__64-0071C5?logo=intel)](#requirements)
[![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)](App/Package.swift)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)
[![Donate with PayPal](https://img.shields.io/badge/Donate-PayPal-00457C?logo=paypal)](https://paypal.me/baobaoit)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/review-dark.png">
  <img src="docs/images/review-light.png" width="800" alt="The Review step of BaoEFI: the files that will change, the destination drive, and what happens during the write">
</picture>

</div>

> [!WARNING]
> **BaoEFI is in development. Use it at your own risk.**
> A failed write can leave your computer unable to boot. Writing has been tested on virtual disks, on one USB drive and on the internal SSD of one Hackintosh, so your hardware may behave differently. **Restoring a real drive has not been tested yet**, only virtual disks. Before your first write, prepare a USB drive that can boot the computer and keep a backup on another drive.

## Contents

- [Why BaoEFI?](#why-baoefi)
- [Features](#features)
- [How it works](#how-it-works)
- [Requirements](#requirements)
- [Installation](#installation)
- [Usage](#usage)
- [Safety and known limits](#safety-and-known-limits)
- [FAQ](#faq)
- [Building from source](#building-from-source)
- [Documentation](#documentation)
- [Contributing](#contributing)
- [Support the project](#support-the-project)
- [Credits](#credits)
- [License](#license)

## Why BaoEFI?

The usual way to update OpenCore files is to mount the EFI partition and copy files in Finder. This project started after that went wrong: a kext on the EFI was empty after unmounting. You only notice a problem like that when the computer no longer boots.

BaoEFI never mounts the EFI and never writes files to it through the FAT driver of macOS. It copies the whole partition to an image, edits the image with [GNU mtools](https://www.gnu.org/software/mtools/), and writes it back only when every check has passed.

The project has two parts:

- **BaoEFI**, a macOS app for updating `config.plist`, kexts, ACPI files and drivers.
- **`efi-safe`**, the command-line tool that does the reading and writing. The app contains it, and you can also use it on its own.

## Features

- **Automatic backups.** Every edit starts with a full copy of the partition, read twice and compared. Backups are never deleted automatically.
- **Review before writing.** See which files will be added, updated or removed, including kext versions.
- **Checks that block bad writes.** Empty or damaged files, kexts that do not match `config.plist`, sample serial numbers, a full partition and more.
- **The right `ocvalidate`.** The app detects your OpenCore version and downloads the matching validator.
- **Verified writes.** The partition is read back and compared. If it differs, the original is put back.
- **Drive-specific settings stay in place.** Serial numbers are kept from the drive unless you choose otherwise.
- **Windows files are left alone.** Normal edits and restores only change `EFI/OC`.
- **Dry runs.** Add `--dry-run` to any `efi-safe` command to see what it would do.

## How it works

```mermaid
flowchart LR
    copy["1. Copy<br/>read the EFI twice,<br/>save a backup"] --> edit["2. Edit<br/>apply your folder<br/>to a copy"]
    edit --> review["3. Review<br/>run the checks,<br/>show the changes"]
    review --> write["4. Write<br/>write, read back,<br/>compare"]
    write -->|matches| done["Done"]
    write -->|differs| back["Original<br/>put back"]
```

Nothing is written to the drive before step 4. Just before writing, `efi-safe` checks that the EFI has not changed since it was copied. The write runs in its own process, so it continues even if the app or the Terminal window is closed.

## Requirements

- A computer with an Intel (x86_64) processor
- macOS 26
- An official release of OpenCore, 0.6.7 or later, without Vault or your own Secure Boot signature
- An EFI partition on a GPT drive
- Strongly recommended: a USB drive that you know can boot the computer

## Installation

There is no release yet. Test builds are available from GitHub Actions; you need to be signed in to GitHub to download them.

1. Open the [`app` workflow](https://github.com/baobaoit/BaoEFI/actions/workflows/app.yml) and choose a recent run with a green check mark.
2. Under **Artifacts**, download the file whose name starts with `BaoEFI-`. To write to a drive, use one that ends in `write-tested`. Do not write with builds named `BaoEFI-arm-trial`.
3. Unzip until you see `BaoEFI.app`, then move it to **Applications**.
4. Open the app. macOS blocks it because it is not signed with an Apple Developer account. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.

Builds are deleted after 30 days. If there is none, you can [build the app yourself](#building-from-source).

`efi-safe` and mtools are inside the app, so there is nothing else to install. For the command line only, download `mtools-macos-x86_64` from the same page and add its `bin` folder to your `PATH`:

```sh
tar -xzf mtools-*-macos-x86_64.tar.gz
export PATH="$PWD/$(ls -d mtools-*-macos-x86_64)/bin:$PATH"
```

If macOS blocks the downloaded tools, run `xattr -dr com.apple.quarantine mtools-*-macos-x86_64`.

## Usage

### The app

1. **Copy.** Select a drive and click **Copy to This Mac**.
2. **Edit.** Choose the folder that contains your `config.plist`, with `Kexts`, `ACPI` and `Drivers` next to it. The app only reads this folder.
3. **Review.** Look through the changes. If a check fails, the app explains how to fix it.
4. **Write.** Click **Write to …** and enter your password. Do not turn off the computer or unplug the drive.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/edit-dark.png">
  <img src="docs/images/edit-light.png" width="800" alt="The Edit step of BaoEFI: the files on the EFI compared with those in your folder, and the list of checks">
</picture>

To go back to an earlier state, click a backup in the sidebar.

### The command line

```sh
efi-safe list                       # find the EFI partition, for example disk4s1
efi-safe pull disk4s1 ~/efi-work    # copy it into a new folder

IMG=~/efi-work/work.img
mdir  -i $IMG ::/EFI                                  # list files
mcopy -i $IMG ::/EFI/OC/config.plist .                # copy a file out
mcopy -o -i $IMG config.plist ::/EFI/OC/config.plist  # copy it back in

# To update a kext, delete the old one first so that no old files are left
mdeltree -i $IMG ::/EFI/OC/Kexts/Lilu.kext
mcopy -s -i $IMG Lilu.kext ::/EFI/OC/Kexts/

efi-safe check ~/efi-work           # check the edited image
efi-safe push  ~/efi-work --dry-run # preview the write
efi-safe push  ~/efi-work           # write it, after you type the partition name
```

To undo a write, run `efi-safe restore ~/efi-work`. This restores the **whole** partition, including files of Windows.

Add the folder that contains your `config.plist` to `check` or `push` to make sure the image matches it byte for byte:

```sh
efi-safe push ~/efi-work ~/Documents/OpenCore/OC
```

> [!IMPORTANT]
> Unlike the app, the command line copies your `config.plist` as it is, including its serial numbers and `Misc → Debug → Target`. Do not replace a working file with one that has sample serial numbers.

After a `push`, `pull` into a new folder before you edit again. Run `efi-safe --help` for all commands.

## Safety and known limits

- **Losing power during a write can still damage the EFI.** BaoEFI makes the risky moment short, but cannot remove it. Keep the computer plugged in and a bootable USB drive nearby.
- **Backups contain your serial numbers.** Never upload a backup, an image or your real `config.plist`.
- **Keep a backup on another drive** before your first write.
- **Do not mount the EFI between copying and writing.** Mounting can change it, and the write is then refused.
- **OpenCore itself is not updated.** The app does not touch `OpenCore.efi`, `Tools` or `Resources`.
- **`efi-safe` does not run `ocvalidate`.** The app does. On the command line, run it yourself.
- **macOS may refuse the write** with `Operation not permitted`. `efi-safe` does not try to get around this.

## FAQ

<details>
<summary><b>The app says the EFI is damaged. What now?</b></summary>

Do not restart the computer. Click **Restore Backup Now…**.
</details>

<details>
<summary><b>My computer does not boot after a write. How do I recover?</b></summary>

Start macOS with your bootable USB drive, open BaoEFI, select the drive, and restore the latest backup that worked.

If the app does not open, use Terminal. Type the line below, add a space, drag the backup folder into the window and press Return. This restores the whole partition.

```sh
"/Applications/BaoEFI.app/Contents/Resources/bin/efi-safe" restore
```
</details>

<details>
<summary><b>Where are my backups?</b></summary>

In `~/Library/Application Support/BaoEFI/Backups`. Each one is about the size of the EFI partition, often 200 MB. Click **…** next to a backup in the app to export or delete it.
</details>

<details>
<summary><b>Does it change the files of Windows?</b></summary>

Normal edits and restores only change `EFI/OC`. Restoring the whole partition also returns the files of Windows to their state in the backup. The app asks before it does that, unless an earlier write was interrupted or failed: then **Restore Backup Now…** always restores the whole partition.
</details>

<details>
<summary><b>Does the app see my password?</b></summary>

No. macOS shows the password dialog and does not pass the password to the app.
</details>

## Building from source

You need an Intel Mac with macOS 26 and the Xcode Command Line Tools with Swift 6.2 or later.

```sh
git clone https://github.com/baobaoit/BaoEFI.git
cd BaoEFI
scripts/build.sh                                    # mtools and efi-safe
scripts/build-app.sh dist/mtools-*-macos-x86_64     # the app
```

The results are `dist/mtools-<version>-macos-x86_64.tar.gz` and `dist/BaoEFI.zip`.

### Tests

| Command | Where | What it tests |
|---|---|---|
| `tests/all.sh` | Linux x86_64, with root access | Everything that does not need a Mac |
| `tests/app.sh <mtools bin folder>` | macOS | The app, with a full write and restore on a virtual disk |
| `tests/e2e.sh <mtools bin folder> <group>` | A Mac used only for testing | `efi-safe`, on a virtual disk |

The comments at the top of each script list what it needs. Do not run the `dialog` and `quit` groups of `tests/e2e.sh` on your own Mac: they create a temporary administrator account and leave it there.

### Releasing

1. Run `tests/all.sh`. GitHub does not run it for you.
2. Push a tag such as `v0.1.0`. GitHub Actions builds everything and creates a draft release.
3. Download the draft, try it, then click **Publish**.

## Documentation

The detailed documents are in Vietnamese for now:

- [User guide](docs/HUONG_DAN_APP.md)
- [Diagrams](docs/SO_DO.md)
- [Design and plan](docs/PLAN.md)
- [Progress](docs/TASKS.md)

## Contributing

Bug reports and ideas are welcome in [Issues](https://github.com/baobaoit/BaoEFI/issues). Please include your versions of macOS, OpenCore and BaoEFI, and what the app or `efi-safe` said.

**Remove serial numbers before you post anything**, and never attach a backup or an EFI image.

For code changes, please open an issue first. Run `tests/all.sh` before you send a pull request.

## Support the project

BaoEFI is free. If it is useful to you, you can support its development:

[![Donate with PayPal](https://img.shields.io/badge/Donate_with-PayPal-00457C?style=for-the-badge&logo=paypal)](https://paypal.me/baobaoit)

## Credits

- [GNU mtools](https://www.gnu.org/software/mtools/), which reads and edits the EFI image
- [OpenCore](https://github.com/acidanthera/OpenCorePkg) by Acidanthera, and its `ocvalidate`

BaoEFI is an independent project and is not affiliated with Acidanthera or Apple.

## License

BaoEFI and `efi-safe` are available under the [MIT License](LICENSE).

The downloads also contain GNU mtools as separate programs. mtools is licensed under the GNU General Public License, version 3 or later; its license text is included in each download.
