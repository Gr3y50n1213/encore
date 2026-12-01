# Installing Encore on Windows and Linux

Each release from 1.1.0 holds these files on the [Releases page](https://github.com/Gr3y50n1213/encore/releases/latest), under **Assets** (no GitHub account needed). The apps are new in 1.1.0: they are built and tested on build servers. Their SHA-256 sums are in `SHA256SUMS`.

| File | What it is |
| --- | --- |
| `encore-desktop-<version>-windows-x64-setup.exe` | Windows installer |
| `encore-desktop-<version>-windows-x64.zip` | Windows, portable: unpack and run |
| `encore-desktop-<version>-windows-arm64-setup.exe` | Windows installer, for Windows on ARM |
| `encore-desktop-<version>-windows-arm64.zip` | Windows on ARM, portable |
| `encore-desktop-<version>-linux-x64.tar.gz` | Linux, with an install script |
| `encore-desktop-<version>-linux-x86_64.AppImage` | Linux, one file |

## Windows

Windows 10 or later, 64-bit.

**Which file:** **Settings**, **System**, **About**, **System type** says what the computer has. "x64-based processor" (Intel or AMD): the `windows-x64` files. "ARM-based processor" (for example Snapdragon): the `windows-arm64` files, which run natively. The `x64` files also work on Windows 11 on ARM, where Windows emulates them, which is slower and uses more battery. The `arm64` installer does not run on Intel or AMD computers. To change from one to the other, close Encore and run the other installer: it replaces the app and keeps your data. The ARM build is built and tested on build servers only, not yet on a real computer.

### With the installer

1. Download the `setup.exe` file and open it.
2. Windows will probably show a blue box, **"Windows protected your PC"** (see below). Choose **More info**, then **Run anyway**.
3. Click through the installer. It installs for you only and asks for no administrator password. The app goes into `%LOCALAPPDATA%\Programs\Encore` and the Start menu gets **Encore**.

To update, run a newer installer. It asks you to close Encore first if it is open.

To remove it: **Settings**, **Apps**, **Installed apps**, **Encore**, **Uninstall**.

### The portable zip

Unpack it anywhere and run `Encore\encore.exe`. Nothing is added to the Start menu, so the Windows media controls may not show Encore's name and icon. "Portable" means no install: your data is still kept in `%APPDATA%\Encore`.

### Your data

Settings and history are in `%APPDATA%\Encore`, and sign-ins are in Windows Credential Manager. Updating and uninstalling leave both alone. To remove everything, sign out in the app first, uninstall, then delete the `%APPDATA%\Encore` folder.

### The "Windows protected your PC" warning

The installer and the app are **not code-signed**. A signature is a paid certificate that tells Windows who made a file. Without one, Windows SmartScreen cannot tell, so it warns about any such file downloaded from the internet. The warning does not mean something was found in the file. Your browser may also ask whether to keep the download.

To check that your file is the one the project built, compare its SHA-256 with the line in `SHA256SUMS` on the same release page. In PowerShell:

```powershell
Get-FileHash .\encore-desktop-<version>-windows-x64-setup.exe
```

Do not run it if the sums differ, or if you got the file from anywhere else.

Some computers (Smart App Control on Windows 11, or a work computer's rules) refuse unsigned programs entirely, with no "Run anyway" button.

### What signing would need

Nothing here is set up, and each choice costs money or needs the owner's identity. Check the current terms before choosing.

- **A way to sign**, one of:
  - Microsoft's own signing service (called Azure Artifact Signing, earlier Trusted Signing): a monthly fee, an Azure account, and an identity check that is open only in some countries;
  - a code-signing certificate from a certificate authority: a yearly fee and an identity check; the key has to live on a hardware token or the authority's cloud signing service;
  - the SignPath Foundation's free signing for open-source projects, if it accepts the project (the publisher shown is theirs);
  - the Microsoft Store, which signs the packages it distributes (an MSIX build, not this installer).
- **In the build:** the credentials as repository secrets, and a step in `.github/actions/desktop-package` that signs `encore.exe`, the DLLs, the installer and its uninstaller (Inno Setup's `SignTool` setting), with a timestamp.
- A new certificate does not silence SmartScreen at once: the warning fades as the signed releases are downloaded and earn a reputation.

### Slow computers and motion

If "Animation effects" is off in Windows, Encore keeps still too. **Appearance**, **Motion** in the app turns its motion on or off whatever Windows says; off uses less of the processor.

## Linux

64-bit Intel or AMD, with glibc 2.39 or later (Ubuntu 24.04, Fedora 40, Debian 13, or newer), GTK 3 and ALSA. Sign-ins need a keyring that offers the Secret Service (GNOME Keyring or KWallet). The Linux build is tested on build servers only, not yet on a real computer.

### The tar.gz

```sh
tar -xzf encore-desktop-<version>-linux-x64.tar.gz
./encore/install.sh
```

This puts the app in `~/.local/opt/encore`, adds Encore to the applications menu and an `encore` command in `~/.local/bin`. No administrator rights. Run a newer `install.sh` to update, and `~/.local/opt/encore/uninstall.sh` to remove it. You can also skip the script and run `./encore/encore` from the unpacked folder.

### The AppImage

```sh
chmod +x encore-desktop-<version>-linux-x86_64.AppImage
./encore-desktop-<version>-linux-x86_64.AppImage
```

If it says FUSE is missing, add `--appimage-extract-and-run`.

### Your data

It is in `~/.local/share/encore`, and sign-ins are in the keyring. Removing the app leaves both.
