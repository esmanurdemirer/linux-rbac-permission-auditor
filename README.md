# linux-rbac-permission-auditor
# 🛡️ Linux RBAC & File System Permission Auditor

![Bash](https://img.shields.io/badge/Language-Bash-4EAA25?style=flat-square&logo=gnu-bash&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Linux%20(Ubuntu%2FDebian)-E95420?style=flat-square&logo=ubuntu&logoColor=white)
![Security](https://img.shields.io/badge/Focus-Least%20Privilege%20%26%20RBAC-blue?style=flat-square)
![License](https://img.shields.io/badge/License-MIT-green?style=flat-square)

An automated, idempotent Bash security auditing and remediation tool designed to enforce **Role-Based Access Control (RBAC)** and the **Principle of Least Privilege (PoLP)** across Linux file systems. 

Originally developed for an Operating Systems Security module, this utility provisions isolated test environments, detects misconfigured permissions (`777` world-writable exposures, unauthorized SUID/SGID binaries), applies granular access policies, and validates real kernel-level user access via privilege dropping (`setpriv`).

---

## ✨ Key Features

* **Automated RBAC Provisioning:** Creates segregated system roles (`sistem_uzmani`, `yazilimci_user`, `denetci_user`) and security groups (`sistem_yoneticileri`, `yazilim_ekibi`) with restricted shells (`/usr/sbin/nologin`).
* **Idempotent Policy Enforcement:** Compares current file/directory octal permissions and ownership (`stat`) against security baselines before applying `chmod` or `chown`, avoiding redundant operations.
* **Kernel-Level Access Verification Matrix:** Evaluates true `r/w/x` permissions by dropping privileges via `setpriv` (preserving supplementary groups) and invoking Bash's built-in `test` command directly against the Linux kernel.
* **Special Permission Bit Simulation:** Demonstrates and verifies **SGID** group inheritance, **Sticky Bit (`3775`)** deletion protection in shared directories, **SUID (`4750`)** security behavior on scripts vs. ELF binaries, and `umask` calculations.
* **Vulnerability Scanning:** Scans directories for world-writable (`o+w`) exposures and unauthorized `SUID/SGID` flags before and after remediation.
* **Dual-Stream Reporting & Interactive Mode:** Outputs color-coded logs to `stdout` while simultaneously generating a clean, ANSI-stripped audit log file. Includes a `--adim` (step-by-step) flag for controlled demonstrations.

---

## 🏗️ Security Policy Architecture

The script enforces the following access control matrix inside an isolated `/srv` workspace:

| Target Path | Octal | Symbolic | Owner : Group | Access Policy |
| :--- | :---: | :---: | :--- | :--- |
| `sistem_konfigurasyon/` | `700` | `drwx------` | `sistem_uzmani:sistem_yoneticileri` | Admin-only restricted directory |
| `↳ gizli_ayarlar.conf` | `600` | `-rw-------` | `sistem_uzmani:sistem_yoneticileri` | Sensitive configuration & API keys |
| `kaynak_kodlar/` | `750` | `drwxr-x---` | `yazilimci_user:yazilim_ekibi` | Developer team workspace |
| `↳ cekirdek_modul.c` | `640` | `-rw-r-----` | `yazilimci_user:yazilim_ekibi` | Source code (read-only for group) |
| `ortak_belgeler/` | `3775` | `drwxrwsr-t` | `<admin>:sistem_yoneticileri` | Shared folder with SGID & Sticky Bit |
| `↳ duyuru.txt` | `644` | `-rw-r--r--` | `<admin>:sistem_yoneticileri` | Public read-only announcement |
| `calistirilabilir_betikler/` | `755` | `drwxr-xr-x` | `sistem_uzmani:sistem_yoneticileri` | System scripts directory |
| `↳ servis_kontrol.sh` | `750` | `-rwxr-x---` | `sistem_uzmani:sistem_yoneticileri` | Executable admin script |

---

## 🚀 Quick Start

### Prerequisites
* Linux distribution (tested on Ubuntu 22.04 / 24.04+)
* `root` or `sudo` privileges (required for `useradd`, `chown`, and `setpriv`)
* Core GNU utilities (`stat`, `find`, `getent`, `setpriv` / `runuser`)

### Installation & Execution

```bash
# 1. Clone the repository
git clone [https://github.com/esmanurdemirer/linux-rbac-permission-auditor.git](https://github.com/esmanurdemirer/linux-rbac-permission-auditor.git)
cd linux-rbac-permission-auditor

# 2. Make the script executable
chmod +x audit_permission.sh

# 3. Run full automated audit & remediation
sudo ./audit_permission.sh

# Optional: Run in interactive step-by-step mode (pauses between sections)
sudo ./audit_permission.sh --adim
