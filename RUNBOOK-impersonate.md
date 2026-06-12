# Runbook: Admin Impersonation (Login as User)

Fitur ini memungkinkan admin membuka Roundcube webmail sebagai user lain tanpa mengetahui password user tersebut. Dokumen ini menjelaskan seluruh proses dari konfigurasi awal sampai fitur bisa dipakai.

---

## Daftar Isi

1. [Prasyarat](#1-prasyarat)
2. [Arsitektur & Cara Kerja](#2-arsitektur--cara-kerja)
3. [Konfigurasi Dovecot Master User](#3-konfigurasi-dovecot-master-user)
4. [Instalasi Plugin Roundcube](#4-instalasi-plugin-roundcube)
5. [Konfigurasi Roundcube](#5-konfigurasi-roundcube)
6. [API Endpoint di Management Daemon](#6-api-endpoint-di-management-daemon)
7. [UI di Admin Panel](#7-ui-di-admin-panel)
8. [Verifikasi Keseluruhan](#8-verifikasi-keseluruhan)
9. [Cara Pakai](#9-cara-pakai)
10. [Troubleshooting](#10-troubleshooting)
11. [Pemeliharaan](#11-pemeliharaan)
12. [Security Notes](#12-security-notes)

---

## 1. Prasyarat

- Mail-in-a-Box sudah terinstall dan berjalan
- Akses root ke server
- Dovecot, Roundcube, dan management daemon dalam kondisi aktif

Cek kondisi awal:
```bash
systemctl is-active dovecot nginx mailinabox
# Output yang diharapkan: active active active
```

---

## 2. Arsitektur & Cara Kerja

Fitur impersonasi bekerja dengan memanfaatkan **Dovecot Master User** — mekanisme bawaan Dovecot yang memungkinkan satu akun "master" login sebagai user mana pun tanpa tahu password-nya.

### Alur lengkap dari klik sampai masuk webmail:

```
Admin klik "login as user@domain.com" di admin panel
        │
        ▼
JS: buka tab baru (about:blank)
    ← dilakukan SEBELUM AJAX agar tidak diblok popup blocker
        │
        ▼
JS: POST /admin/mail/users/impersonate
    dengan header Authorization: Basic <admin_credentials>
        │
        ▼
management daemon (daemon.py):
  [1] Validasi: cek user target ada di database
  [2] Baca file /home/user-data/dovecot-master.key
        → berisi: dovecotmaster@box.domain:RandomPassword32char
  [3] GET https://box.domain/mail/
        → ambil CSRF token (_token) + session cookie awal dari Roundcube
  [4] POST https://box.domain/mail/?_task=login
        → _user = "target@domain*dovecotmaster@box.domain"
        → _pass = RandomPassword32char
  [5] Dovecot terima login → cek /etc/dovecot/master-users
        → verifikasi master user valid → buka mailbox target@domain
  [6] Roundcube buat sesi untuk target@domain
  [7] daemon kirim HTTP response dengan Set-Cookie session Roundcube
        │
        ▼
Browser set cookie Roundcube (same-origin, path=/mail/)
        │
        ▼
JS: arahkan tab baru ke /mail/
        │
        ▼
Tab baru terbuka → langsung masuk inbox target@domain
```

### File-file yang terlibat:

| File | Fungsi |
|---|---|
| `setup/mail-users.sh` | Konfigurasi Dovecot master auth + generate master key |
| `setup/webmail.sh` | Install plugin + konfigurasi Roundcube |
| `management/daemon.py` | API endpoint impersonasi |
| `management/templates/users.html` | UI tombol + JS handler |
| `/home/user-data/dovecot-master.key` | Kredensial master user (plain-text, root-only) |
| `/etc/dovecot/master-users` | File auth Dovecot (dibaca Dovecot saat login) |
| `/etc/dovecot/conf.d/10-auth.conf` | Konfigurasi utama Dovecot auth |
| `/usr/local/lib/roundcubemail/plugins/dovecot_impersonate/` | Plugin Roundcube |

---

## 3. Konfigurasi Dovecot Master User

Bagian ini dilakukan otomatis oleh `setup/mail-users.sh` saat setup dijalankan.

### 3a. Aktifkan auth-master di Dovecot

Edit `/etc/dovecot/conf.d/10-auth.conf` — uncomment baris `auth-master`:

```bash
sed -i "s/#\(\!include auth-master.conf.ext\)/\1/" /etc/dovecot/conf.d/10-auth.conf
sed -i "s/#\?auth_master_user_separator.*/auth_master_user_separator = */" /etc/dovecot/conf.d/10-auth.conf
```

Setelah dijalankan, pastikan file berisi:
```
auth_master_user_separator = *
!include auth-master.conf.ext
```

Tanda `*` adalah separator antara user target dan master user. Format login menjadi: `target@domain*masteruser@domain`.

### 3b. Generate master user credential

Script `mail-users.sh` membuat credential secara otomatis jika belum ada:

```bash
MASTER_KEY_FILE="$STORAGE_ROOT/dovecot-master.key"  # = /home/user-data/dovecot-master.key

if [ ! -f "$MASTER_KEY_FILE" ]; then
    MASTER_PASS=$(dd if=/dev/urandom bs=1 count=24 2>/dev/null | base64 | tr -d '=/+' | head -c 32)
    MASTER_USER="dovecotmaster@$PRIMARY_HOSTNAME"
    echo "$MASTER_USER:$MASTER_PASS" > "$MASTER_KEY_FILE"
    chmod 0600 "$MASTER_KEY_FILE"
fi
```

File `/home/user-data/dovecot-master.key` akan berisi satu baris:
```
dovecotmaster@box.kacangpanas.my.id:UXWc2PZbJNNnuXUUImhV9Bsa7cZICZ02
```

Permission `0600` → hanya root yang bisa baca.

### 3c. Sync ke file Dovecot master-users

```bash
IFS=: read -r MASTER_USER MASTER_PASS < "$MASTER_KEY_FILE"
echo "$MASTER_USER:{PLAIN}$MASTER_PASS" > /etc/dovecot/master-users
chown root:dovecot /etc/dovecot/master-users
chmod 0640 /etc/dovecot/master-users
```

File `/etc/dovecot/master-users` akan berisi:
```
dovecotmaster@box.kacangpanas.my.id:{PLAIN}UXWc2PZbJNNnuXUUImhV9Bsa7cZICZ02
```

Permission `0640` → bisa dibaca oleh grup `dovecot`.

### 3d. Restart Dovecot

```bash
systemctl restart dovecot
```

### Verifikasi Dovecot:
```bash
# Pastikan konfigurasi terbaca
grep "auth-master\|auth_master_user_separator" /etc/dovecot/conf.d/10-auth.conf

# Cek isi master-users
cat /etc/dovecot/master-users

# Cek tidak ada error di log
journalctl -u dovecot --since "5 minutes ago" | grep -i error
```

---

## 4. Instalasi Plugin Roundcube

Plugin `dovecot_impersonate` dari [corbosman/dovecot_impersonate](https://github.com/corbosman/dovecot_impersonate) bertugas menangani format username `user*master` saat login ke IMAP.

Dilakukan otomatis oleh `setup/webmail.sh`:

```bash
RCM_PLUGIN_DIR=/usr/local/lib/roundcubemail/plugins

# Install saat Roundcube diupdate
git_clone https://github.com/corbosman/dovecot_impersonate.git HEAD '' ${RCM_PLUGIN_DIR}/dovecot_impersonate

# Install juga jika plugin belum ada (tidak ada update Roundcube)
if [ ! -f ${RCM_PLUGIN_DIR}/dovecot_impersonate/dovecot_impersonate.php ]; then
    git_clone https://github.com/corbosman/dovecot_impersonate.git HEAD '' ${RCM_PLUGIN_DIR}/dovecot_impersonate
fi
```

### Verifikasi plugin:
```bash
ls /usr/local/lib/roundcubemail/plugins/dovecot_impersonate/
# Output yang diharapkan:
# config.inc.php  dovecot_impersonate.php
```

---

## 5. Konfigurasi Roundcube

Dua perubahan penting di `config.inc.php` Roundcube (diatur oleh `setup/webmail.sh`):

### 5a. Aktifkan plugin di daftar plugin

```php
$config['plugins'] = array(
    'html5_notifier', 'archive', 'zipdownload', 'password',
    'managesieve', 'jqueryui', 'persistent_login', 'carddav',
    'dovecot_impersonate'   // ← tambahan ini
);
```

### 5b. Hapus filter username

```php
$config['login_username_filter'] = '';
// Sebelumnya: 'email' — filter ini menolak format user*master karena bukan email valid
```

Filter dikosongkan agar Roundcube menerima format `user@domain*masteruser@domain` di form login.

### Verifikasi konfigurasi Roundcube:
```bash
grep "dovecot_impersonate\|login_username_filter" /usr/local/lib/roundcubemail/config/config.inc.php
# Output yang diharapkan:
# ...'dovecot_impersonate');
# $config['login_username_filter'] = '';
```

---

## 6. API Endpoint di Management Daemon

Endpoint baru di `management/daemon.py`:

```
POST /admin/mail/users/impersonate
Authorization: Basic <admin_credentials>
Body: email=target@domain.com
```

Cara kerja endpoint:
1. Validasi email ada di database
2. Baca credential dari `/home/user-data/dovecot-master.key`
3. GET ke Roundcube untuk ambil CSRF token
4. POST login ke Roundcube dengan `_user = target@domain*masteruser@domain`
5. Kirim response dengan `Set-Cookie` session Roundcube ke browser admin

Endpoint ini dilindungi decorator `@authorized_personnel_only` — hanya admin yang bisa akses.

Untuk mengaktifkan endpoint ini, restart management daemon:
```bash
systemctl restart mailinabox
```

### Verifikasi endpoint:
```bash
# Ganti TOKEN dengan API key admin
API_KEY=$(cat /var/lib/mailinabox/api.key)
curl -s -o /dev/null -w "%{http_code}" \
  -X POST \
  -u "admin@domain.com:$PASSWORD" \
  -d "email=user@domain.com" \
  https://box.kacangpanas.my.id/admin/mail/users/impersonate
# Jika berhasil: 200
```

---

## 7. UI di Admin Panel

### Tombol di daftar user (`users.html`):

```html
<span class="if_active">
  <a href="#" onclick="users_impersonate(this); return false;" class='impersonate'
     title="Open Webmail as This User">
    login as
  </a>
  |
</span>
```

Link hanya muncul jika user statusnya aktif (class `if_active`).

### JavaScript handler:

```javascript
function users_impersonate(elem) {
  var email = $(elem).parents('tr').attr('data-email');

  // Buka tab baru SEBELUM AJAX call agar tidak diblok popup blocker
  var w = window.open('about:blank', '_blank');

  api(
    "/mail/users/impersonate",
    "POST",
    { email: email },
    function(r) {
      // AJAX selesai → cookies sudah di-set → arahkan tab ke Roundcube
      w.location.href = '/mail/';
    },
    function(r) {
      w.close();
      show_modal_error("Open Webmail", r);
    });
}
```

---

## 8. Verifikasi Keseluruhan

Jalankan semua pengecekan ini setelah setup selesai:

```bash
# 1. Dovecot master auth aktif
grep "!include auth-master" /etc/dovecot/conf.d/10-auth.conf
grep "auth_master_user_separator = \*" /etc/dovecot/conf.d/10-auth.conf

# 2. Master key ada dan berisi credential
cat /home/user-data/dovecot-master.key

# 3. Dovecot master-users tersinkron
cat /etc/dovecot/master-users

# 4. Plugin Roundcube terinstall
ls /usr/local/lib/roundcubemail/plugins/dovecot_impersonate/dovecot_impersonate.php

# 5. Plugin aktif di config Roundcube
grep "dovecot_impersonate" /usr/local/lib/roundcubemail/config/config.inc.php

# 6. Filter username dikosongkan
grep "login_username_filter" /usr/local/lib/roundcubemail/config/config.inc.php

# 7. Semua service berjalan
systemctl is-active dovecot nginx mailinabox
```

Semua output harus menunjukkan data yang sesuai / `active`.

---

## 9. Cara Pakai

1. Login ke admin panel: `https://box.kacangpanas.my.id/admin`
2. Pergi ke **Mail → Users**
3. Temukan user yang ingin dibuka webmail-nya
4. Klik link **"login as"** di baris user tersebut
5. Tab baru terbuka → langsung masuk ke Roundcube sebagai user tersebut

---

## 10. Troubleshooting

### "login as" tidak muncul di daftar user
User mungkin berstatus archived (nonaktif). Link hanya muncul untuk user aktif. Hard refresh browser: `Ctrl+Shift+R`.

### Error: "Impersonate credentials not configured"
File master key belum ada. Jalankan ulang:
```bash
source /etc/mailinabox.conf && bash /root/mailinabox/setup/mail-users.sh
systemctl restart dovecot
```

### Error: "Could not retrieve login token from Roundcube"
Roundcube tidak bisa diakses dari daemon. Cek:
```bash
curl -sk https://box.kacangpanas.my.id/mail/ | grep "_token"
systemctl status nginx
```

### Error: "Login to Roundcube failed"
Dovecot menolak master user. Cek:
```bash
# Pastikan konfigurasi aktif
grep "auth-master\|auth_master_user_separator" /etc/dovecot/conf.d/10-auth.conf

# Cek isi master-users
cat /etc/dovecot/master-users

# Cek log Dovecot
journalctl -u dovecot -n 50 | grep -i "master\|impersonate\|error"

# Restart jika perlu
systemctl restart dovecot
```

### Tab baru terbuka tapi muncul halaman login Roundcube biasa
Session cookie tidak terbawa dengan benar. Cek di browser DevTools → Application → Cookies → pastikan ada cookie `roundcube_sessid` dengan path `/mail/`.

---

## 11. Pemeliharaan

### Rotate master password
```bash
# Hapus key lama agar di-generate ulang
rm /home/user-data/dovecot-master.key

# Generate ulang dan sync ke Dovecot
source /etc/mailinabox.conf && bash /root/mailinabox/setup/mail-users.sh

# Restart Dovecot
systemctl restart dovecot

# Verifikasi
cat /home/user-data/dovecot-master.key
cat /etc/dovecot/master-users
```

### Setelah upgrade Mail-in-a-Box
Plugin `dovecot_impersonate` bisa terhapus jika Roundcube diupgrade. Jalankan:
```bash
source /etc/mailinabox.conf && bash /root/mailinabox/setup/webmail.sh
```

### Disable fitur
```bash
# Hapus plugin dari config Roundcube
sed -i "s/, 'dovecot_impersonate'//" /usr/local/lib/roundcubemail/config/config.inc.php

# Nonaktifkan master auth di Dovecot
sed -i "s/^\(!include auth-master.conf.ext\)/#\1/" /etc/dovecot/conf.d/10-auth.conf
systemctl restart dovecot
```

---

## 12. Security Notes

- Master key tersimpan plain-text di `/home/user-data/dovecot-master.key` dengan permission `0600` — hanya root yang bisa baca
- Endpoint `/admin/mail/users/impersonate` dilindungi `@authorized_personnel_only` — hanya admin yang bisa akses
- Password master tidak pernah dikirim ke browser — semua proses login dilakukan server-side oleh daemon
- Audit log akses impersonasi bisa dipantau via nginx access log:
  ```bash
  grep "impersonate" /var/log/nginx/access.log
  ```
