# kdeconnect-mount

Are you having trouble with Pixel (or other Android) phones not being able to mount files via USB?

This bash script mounts the Android filesystem by using the [KDE Connect](https://kdeconnect.kde.org/) utility and some CLI tools.

Tested on Arch Linux and Omarchy.


## 🛠️ Pre-requisites

Before using this script, ensure you have the following installed:  

✅ **KDE Connect** with `kdeconnect-cli`  
✅ **SSHFS** for mounting remote file systems  
✅ **FUSE** with `fusermount3` (FUSE 3) or `fusermount` (FUSE 2) for unmounting  
✅ **D-Bus client** – any of `busctl` (systemd), `gdbus`, `dbus-send`, `qdbus6` or `qdbus`  


## ⚡ Usage

```bash
./kdeconnect-mount.sh (-d <device_id> | -n <device_name>) <mount_path>
```

Example:

```bash
./kdeconnect-mount.sh -n "Pixel 8" /mnt/android
```

To unmount, use:

```bash
./kdeconnect-mount.sh --unmount <mount_path>
```

### Environment variables

| Variable       | Default | Description |
|----------------|---------|-------------|
| `ANDROID_USER` | `kdeconnect` | SFTP user name the KDE Connect app on the phone accepts. |
| `ANDROID_DIR`  | `/storage/emulated/0` | Directory on the phone to mount (internal shared storage). |
| `SSH_KEY`      | `$HOME/.config/kdeconnect/privateKey.pem` | KDE Connect private key used to authenticate to the phone. |
| `ALLOW_OTHER`  | `0`     | Set to `1` to let other users (including root, e.g. a `sudo` backup script) access the mount. Requires `user_allow_other` in `/etc/fuse.conf`. |
| `DBUS_TOOL`    | empty   | Force a D-Bus client (`busctl`, `gdbus`, `dbus-send`, `qdbus6`, `qdbus`). Empty means auto-detect. |

Example:

```bash
ALLOW_OTHER=1 ./kdeconnect-mount.sh -n "Pixel 8" /mnt/android
```


## 🚀 Improvement Suggestions

Expand OS Support – Improve compatibility with more Linux distributions and Windows.


## 🗂️ Versioning

| Version | Date         | Changes                                   |
|---------|-------------|-------------------------------------------|
| 1.2.0   | December 2026  | Support for any D-Bus client (busctl, gdbus, dbus-send, qdbus6, qdbus) instead of qdbus only; FUSE 3 `fusermount3` support; device lookup for newer `kdeconnect-cli` output; optional `allow_other` via `ALLOW_OTHER`     |
| 1.1.1   | July 2026  | Unmount flag     |
| 1.1.0   | October 2025  | Automatic detection of host and port     |
| 1.0.0   | April 2025  | Initial release                            |


## 📝 License

This project is licensed under the MIT License. Feel free to use, modify, and share!
  
Got ideas or want to contribute? Open an issue or submit a pull request!
  
Happy mounting! 🎉
