# Mail-in-a-Box LDAP - Modular Deployment Documentation

Complete documentation for deploying Mail-in-a-Box LDAP in modular configurations.

---

## Table of Contents

1. [Overview](#1-overview)
2. [Architecture](#2-architecture)
3. [Quick Start](#3-quick-start)
4. [Profile Details](#4-profile-details)
   - [LDAP-Only Profile](#41-ldap-only-profile)
   - [Mail-Only Profile](#42-mail-only-profile)
   - [Full Profile](#43-full-profile)
5. [Installation Guides](#5-installation-guides)
   - [LDAP-Only Setup](#51-ldap-only-setup)
   - [Mail-Only Setup](#52-mail-only-setup)
6. [Configuration Reference](#6-configuration-reference)
7. [Migration Guide](#7-migration-guide)
8. [Testing & Validation](#8-testing--validation)
9. [Troubleshooting](#9-troubleshooting)
10. [Security Recommendations](#10-security-recommendations)

---

## 1. Overview

This fork adds support for modular deployment profiles, allowing you to deploy Mail-in-a-Box LDAP components on separate servers.

### Deployment Profiles

| Profile | Description | Use Case |
|---------|-------------|----------|
| `full` | Mail + LDAP on same server | Small deployments, single server |
| `ldap-only` | Standalone LDAP server | Centralized directory for multiple mail servers |
| `mail-only` | Mail server with external LDAP | Distributed architecture, horizontal scaling |

### Components by Profile

| Component | Full | LDAP-Only | Mail-Only |
|-----------|:----:|:---------:|:---------:|
| OpenLDAP (slapd) | ✓ | ✓ | - |
| Postfix (SMTP) | ✓ | - | ✓ |
| Dovecot (IMAP/POP3) | ✓ | - | ✓ |
| SpamAssassin | ✓ | - | ✓ |
| DKIM | ✓ | - | ✓ |
| Roundcube (Webmail) | ✓ | - | ✓ |
| Z-Push (ActiveSync) | ✓ | - | ✓ |
| Nextcloud | ✓ | - | ✓ |
| nginx | ✓ | - | ✓ |
| nsd (DNS) | ✓ | - | ✓ |
| Management Daemon | ✓ | - | ✓ |

---

## 2. Architecture

### Single Server (Full Profile)

```
┌────────────────────────────────────────┐
│              Single Server             │
│  ┌──────────┐    ┌──────────────────┐  │
│  │   LDAP   │◄──►│   Mail Services  │  │
│  │  (local) │    │                  │  │
│  └──────────┘    └──────────────────┘  │
└────────────────────────────────────────┘
```

### Split Architecture (LDAP-Only + Mail-Only)

```
┌──────────────────┐         ┌──────────────────┐
│   LDAP Server    │  LDAPS  │   Mail Server    │
│  ┌────────────┐  │◄───────►│  ┌────────────┐  │
│  │   slapd    │  │   636   │  │  Postfix   │  │
│  │   (636)    │  │         │  │  Dovecot   │  │
│  └────────────┘  │         │  │  nginx     │  │
│                  │         │  │  Webmail   │  │
│  ldap.example.com│         │  │  Admin UI  │  │
└──────────────────┘         └──────────────────┘
                               mail.example.com
```

### Multi-Mail-Node Architecture

```
                    ┌──────────────────┐
                    │   LDAP Server    │
                    │  (Central Auth)  │
                    └────────┬─────────┘
                             │ LDAPS (636)
           ┌─────────────────┼─────────────────┐
           │                 │                 │
    ┌──────┴──────┐   ┌──────┴──────┐   ┌──────┴──────┐
    │ Mail Server │   │ Mail Server │   │ Mail Server │
    │     #1      │   │     #2      │   │     #3      │
    │ mx1.example │   │ mx2.example │   │ mx3.example │
    └─────────────┘   └─────────────┘   └─────────────┘
```

### Role Separation

```
┌─────────────────────────────────────────────────────────────────┐
│                     SHARED / COMMON ROLE                        │
│  - Base system configuration (system.sh)                        │
│  - SSL certificate management (ssl.sh)                          │
│  - Profile configuration loading                                │
│  - Utility functions (functions.sh)                             │
└─────────────────────────────────────────────────────────────────┘
              │                              │
              ▼                              ▼
┌─────────────────────────┐    ┌─────────────────────────────────┐
│      LDAP ROLE          │    │          MAIL ROLE              │
│  - OpenLDAP (slapd)     │    │  - Postfix (MTA)                │
│  - LDAP schema          │    │  - Dovecot (IMAP/LDA)           │
│  - Service accounts     │    │  - SpamAssassin                 │
│  - Directory structure  │    │  - DKIM, DNS (nsd)              │
│  - Backup (LDAP data)   │    │  - Roundcube, Z-Push            │
│                         │    │  - Nextcloud                    │
│                         │    │  - nginx, Management Daemon     │
│                         │    │  - Backup (mailboxes)           │
└─────────────────────────┘    └─────────────────────────────────┘
```

---

## 3. Quick Start

### Full Profile (Default - Original Behavior)

```bash
curl -s https://raw.githubusercontent.com/downtownallday/mailinabox-ldap/master/setup/bootstrap.sh | sudo bash
```

### LDAP-Only Profile

```bash
curl -L https://github.com/downtownallday/mailinabox-ldap/archive/master.tar.gz | tar xz
cd mailinabox-ldap-master
export INSTALL_PROFILE=ldap-only
sudo -E ./setup/start-modular.sh
```

### Mail-Only Profile

```bash
# Step 1: Copy credentials from LDAP server
mkdir -p /home/user-data/ldap
# Copy ldap-credentials.conf from LDAP server to /home/user-data/ldap/miab_ldap.conf

# Step 2: Install
curl -L https://github.com/downtownallday/mailinabox-ldap/archive/master.tar.gz | tar xz
cd mailinabox-ldap-master
export INSTALL_PROFILE=mail-only
sudo -E ./setup/start-modular.sh
```

### Profile Selection Methods

Profiles can be selected via:

1. **Environment variable**:
   ```bash
   export INSTALL_PROFILE=mail-only
   sudo -E ./setup/start-modular.sh
   ```

2. **Command-line flag**:
   ```bash
   sudo ./setup/start-modular.sh --profile=ldap-only
   ```

3. **Interactive menu** (when running without options)

---

## 4. Profile Details

### 4.1 LDAP-Only Profile

**Purpose**: Standalone LDAP directory server for centralized authentication.

**Services Installed**:
- OpenLDAP (slapd) - port 636 (LDAPS)
- SSL certificates

**Services NOT Installed**:
- nginx (web server)
- Management daemon (use CLI tools or admin panel on mail server)
- Mail services (Postfix, Dovecot)
- Webmail (Roundcube), Z-Push, Nextcloud
- DNS server (nsd)

**Ports**:
| Port | Protocol | Purpose |
|------|----------|---------|
| 636 | TCP | LDAPS (encrypted) |

**User Management Options**:
- CLI tools: `ldapadd`, `ldapmodify`, `ldapsearch`
- Admin panel on connected mail server
- GUI tools: Apache Directory Studio, phpLDAPadmin

### 4.2 Mail-Only Profile

**Purpose**: Mail server using external LDAP for authentication.

**Services Installed**:
- Postfix (SMTP/MTA)
- Dovecot (IMAP/POP3/LDA)
- SpamAssassin (spam filtering)
- DKIM (email signing)
- nginx (web server)
- Roundcube (webmail)
- Z-Push (ActiveSync)
- Nextcloud (contacts/calendar)
- nsd (authoritative DNS)
- Management daemon

**Services NOT Installed**:
- OpenLDAP (slapd)

**Ports**:
| Port | Protocol | Purpose |
|------|----------|---------|
| 25 | TCP | SMTP |
| 465 | TCP | SMTPS |
| 587 | TCP | Submission |
| 993 | TCP | IMAPS |
| 995 | TCP | POP3S |
| 80 | TCP | HTTP |
| 443 | TCP | HTTPS |
| 53 | TCP/UDP | DNS |

### 4.3 Full Profile

**Purpose**: Combined mail + LDAP on single server (original behavior).

**Services Installed**: All components

**Configuration**: Same as current mailinabox-ldap (LDAP bound to localhost)

---

## 5. Installation Guides

### 5.1 LDAP-Only Setup

#### Prerequisites

- Ubuntu 22.04 LTS server
- Root access
- Static IP address (public or private)
- Hostname configured (e.g., `ldap.example.com`)

#### Quick Install

```bash
# Download the project
curl -L https://github.com/downtownallday/mailinabox-ldap/archive/master.tar.gz | tar xz
cd mailinabox-ldap-master

# Run setup with ldap-only profile
export INSTALL_PROFILE=ldap-only
sudo -E ./setup/start-modular.sh
```

#### Non-Interactive Install

```bash
export INSTALL_PROFILE=ldap-only
export PRIMARY_HOSTNAME=ldap.example.com
export PUBLIC_IP=203.0.113.10
export LDAP_ALLOWED_NETWORKS="10.0.0.0/8,192.168.0.0/16"
export NONINTERACTIVE=1

sudo -E ./setup/start-modular.sh
```

#### Environment Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `PRIMARY_HOSTNAME` | FQDN of this server | (prompted) |
| `PUBLIC_IP` | Public IP address | (auto-detected) |
| `LDAP_BIND_ADDRESSES` | IP addresses slapd listens on | `0.0.0.0` |
| `LDAP_ALLOWED_NETWORKS` | Networks allowed to access LDAPS | All |

#### Post-Installation

**1. Export Credentials for Mail Servers**

```bash
sudo /usr/local/bin/export-ldap-credentials > ldap-credentials.conf
```

**2. Secure Credential Transfer**

```bash
# Option 1: SCP
scp ldap-credentials.conf root@mail.example.com:/root/

# Option 2: Display and manually copy
cat ldap-credentials.conf
```

**3. Verify LDAP is Running**

```bash
# Check service status
sudo systemctl status slapd

# Test local LDAP connection
ldapsearch -x -H ldap://127.0.0.1/ -b "dc=mailinabox" -s base "(objectclass=*)"

# Test LDAPS connection (external)
ldapsearch -x -H ldaps://ldap.example.com/ -b "dc=mailinabox" -s base "(objectclass=*)"
```

#### Directory Structure

```
/etc/mailinabox.conf              # Global configuration
/home/user-data/                  # STORAGE_ROOT
├── ldap/
│   ├── db/                       # LDAP database files
│   ├── slapd.d/                  # LDAP configuration
│   └── miab_ldap.conf            # Credentials and settings
└── ssl/
    ├── ssl_certificate.pem       # TLS certificate
    ├── ssl_private_key.pem       # TLS private key
    └── ca_certificate.pem        # CA certificate
```

#### Backup & Restore

**Manual Backup**:
```bash
sudo slapcat -F /home/user-data/ldap/slapd.d -o ldif-wrap=no -b "dc=mailinabox" | \
  xz > backup-ldap-$(date +%Y%m%d).ldif.xz
```

**Restore from Backup**:
```bash
# Stop slapd
sudo systemctl stop slapd

# Clear existing data
sudo rm -rf /home/user-data/ldap/db/*

# Restore
xzcat backup-ldap-20241201.ldif.xz | sudo slapadd -F /home/user-data/ldap/slapd.d

# Fix permissions
sudo chown -R openldap:openldap /home/user-data/ldap/db/

# Start slapd
sudo systemctl start slapd
```

---

### 5.2 Mail-Only Setup

#### Prerequisites

- Ubuntu 22.04 LTS server
- Root access
- Static public IP address
- Hostname configured (e.g., `mail.example.com`)
- **Working LDAP server** with Mail-in-a-Box LDAP schema
- LDAP credentials exported from the LDAP server

#### Before You Begin

**1. Set Up LDAP Server First**

Use the `ldap-only` profile on another server or use an existing Mail-in-a-Box LDAP installation.

**2. Export LDAP Credentials**

On the LDAP server:
```bash
sudo /usr/local/bin/export-ldap-credentials > ldap-credentials.conf
```

**3. Prepare Credential File on Mail Server**

```bash
mkdir -p /home/user-data/ldap
cp ldap-credentials.conf /home/user-data/ldap/miab_ldap.conf
chmod 640 /home/user-data/ldap/miab_ldap.conf
```

#### Quick Install

```bash
# Ensure credentials are in place first
cat /home/user-data/ldap/miab_ldap.conf

# Download the project
curl -L https://github.com/downtownallday/mailinabox-ldap/archive/master.tar.gz | tar xz
cd mailinabox-ldap-master

# Run setup with mail-only profile
export INSTALL_PROFILE=mail-only
sudo -E ./setup/start-modular.sh
```

#### Install with Environment Variables

```bash
export INSTALL_PROFILE=mail-only
export PRIMARY_HOSTNAME=mail.example.com

# LDAP Connection
export LDAP_SERVER=ldap.example.com
export LDAP_SERVER_PORT=636
export LDAP_SERVER_TLS=yes
export LDAP_URL=ldaps://ldap.example.com/

# LDAP Structure
export LDAP_BASE=dc=mailinabox
export LDAP_USERS_BASE=ou=Users,dc=mailinabox
export LDAP_ALIASES_BASE=ou=aliases,ou=Users,dc=mailinabox
export LDAP_SERVICES_BASE=ou=Services,dc=mailinabox
export LDAP_CONFIG_BASE=ou=Config,dc=mailinabox
export LDAP_DOMAINS_BASE=ou=domains,ou=Config,dc=mailinabox
export LDAP_PERMITTED_SENDERS_BASE=ou=permitted-senders,ou=Config,dc=mailinabox

# Credentials
export LDAP_ADMIN_DN=cn=admin,dc=mailinabox
export LDAP_ADMIN_PASSWORD="<admin-password>"
export LDAP_DOVECOT_DN=cn=dovecot,ou=Services,dc=mailinabox
export LDAP_DOVECOT_PASSWORD="<dovecot-password>"
export LDAP_POSTFIX_DN=cn=postfix,ou=Services,dc=mailinabox
export LDAP_POSTFIX_PASSWORD="<postfix-password>"
export LDAP_WEBMAIL_DN=cn=webmail,ou=Services,dc=mailinabox
export LDAP_WEBMAIL_PASSWORD="<webmail-password>"
export LDAP_MANAGEMENT_DN=cn=management,ou=Services,dc=mailinabox
export LDAP_MANAGEMENT_PASSWORD="<management-password>"
export LDAP_NEXTCLOUD_DN=cn=nextcloud,ou=Services,dc=mailinabox
export LDAP_NEXTCLOUD_PASSWORD="<nextcloud-password>"

sudo -E ./setup/start-modular.sh
```

#### Post-Installation

**1. Verify LDAP Connection**

```bash
sudo /usr/local/bin/test-ldap-connection
```

**2. Configure DNS Records**

```
; MX record
example.com.        MX  10 mail.example.com.

; A record
mail.example.com.   A   203.0.113.20

; SPF record
example.com.        TXT "v=spf1 mx -all"

; DKIM record (get key from admin panel)
mail._domainkey.example.com. TXT "v=DKIM1; k=rsa; p=..."

; DMARC record
_dmarc.example.com. TXT "v=DMARC1; p=quarantine; rua=mailto:admin@example.com"
```

**3. Verify Mail Flow**

```bash
# Test sending
apt install swaks
swaks --to external@gmail.com --from user@example.com --server localhost

# Check logs
sudo journalctl -u postfix -f
sudo journalctl -u dovecot -f
```

**4. Access Web Interfaces**

- Webmail: `https://mail.example.com/mail/`
- Admin Panel: `https://mail.example.com/admin/`

#### Configuration Files

**Main Configuration** (`/etc/mailinabox.conf`):
```ini
STORAGE_USER=user-data
STORAGE_ROOT=/home/user-data
PRIMARY_HOSTNAME=mail.example.com
PUBLIC_IP=203.0.113.20
INSTALL_PROFILE=mail-only
FEATURE_LDAP_LOCAL=false
```

**LDAP Configuration** (`/home/user-data/ldap/miab_ldap.conf`):
```ini
LDAP_SERVER=ldap.example.com
LDAP_SERVER_PORT=636
LDAP_SERVER_TLS=yes
LDAP_URL=ldaps://ldap.example.com/
LDAP_BASE=dc=mailinabox
LDAP_USERS_BASE=ou=Users,dc=mailinabox
# ... credentials ...
```

#### Backup

**What to Backup**:
- `/home/user-data/mail/mailboxes/` - User mailboxes
- `/home/user-data/ssl/` - SSL certificates
- `/home/user-data/ldap/miab_ldap.conf` - LDAP credentials
- `/etc/mailinabox.conf` - System configuration

**Backup Script**:
```bash
#!/bin/bash
BACKUP_DIR=/backup/mail-$(date +%Y%m%d)
mkdir -p $BACKUP_DIR

cp /etc/mailinabox.conf $BACKUP_DIR/
cp /home/user-data/ldap/miab_ldap.conf $BACKUP_DIR/
tar czf $BACKUP_DIR/ssl.tar.gz /home/user-data/ssl/
tar czf $BACKUP_DIR/mailboxes.tar.gz /home/user-data/mail/mailboxes/
tar czf $BACKUP_DIR/dkim.tar.gz /home/user-data/mail/dkim/
```

---

## 6. Configuration Reference

### Profile Configuration (`/etc/mailinabox.conf`)

```ini
# Profile selection
INSTALL_PROFILE=mail-only    # full | ldap-only | mail-only

# Common settings
STORAGE_USER=user-data
STORAGE_ROOT=/home/user-data
PRIMARY_HOSTNAME=mail.example.com
PUBLIC_IP=203.0.113.20

# Feature flags (auto-set based on profile)
FEATURE_LDAP_LOCAL=false     # true for full/ldap-only
```

### LDAP Configuration (`$STORAGE_ROOT/ldap/miab_ldap.conf`)

```ini
# Connection Settings
LDAP_SERVER=ldap.example.com
LDAP_SERVER_PORT=636
LDAP_SERVER_TLS=yes
LDAP_SERVER_STARTTLS=no
LDAP_URL=ldaps://ldap.example.com/

# Directory Structure
LDAP_BASE=dc=mailinabox
LDAP_SERVICES_BASE=ou=Services,dc=mailinabox
LDAP_CONFIG_BASE=ou=Config,dc=mailinabox
LDAP_DOMAINS_BASE=ou=domains,ou=Config,dc=mailinabox
LDAP_PERMITTED_SENDERS_BASE=ou=permitted-senders,ou=Config,dc=mailinabox
LDAP_USERS_BASE=ou=Users,dc=mailinabox
LDAP_ALIASES_BASE=ou=aliases,ou=Users,dc=mailinabox

# Admin Credentials
LDAP_ADMIN_DN=cn=admin,dc=mailinabox
LDAP_ADMIN_PASSWORD=<secure-password>

# Service Account Credentials
LDAP_DOVECOT_DN=cn=dovecot,ou=Services,dc=mailinabox
LDAP_DOVECOT_PASSWORD=<dovecot-password>
LDAP_POSTFIX_DN=cn=postfix,ou=Services,dc=mailinabox
LDAP_POSTFIX_PASSWORD=<postfix-password>
LDAP_WEBMAIL_DN=cn=webmail,ou=Services,dc=mailinabox
LDAP_WEBMAIL_PASSWORD=<webmail-password>
LDAP_MANAGEMENT_DN=cn=management,ou=Services,dc=mailinabox
LDAP_MANAGEMENT_PASSWORD=<management-password>
LDAP_NEXTCLOUD_DN=cn=nextcloud,ou=Services,dc=mailinabox
LDAP_NEXTCLOUD_PASSWORD=<nextcloud-password>
```

### Firewall Rules

**LDAP-Only Server**:
```bash
ufw allow ssh
ufw allow from <mail-server-network> to any port 636 proto tcp comment "LDAPS"
ufw deny 389/tcp comment "Block unencrypted LDAP"
```

**Mail-Only Server**:
```bash
ufw allow ssh
ufw allow 25/tcp comment "SMTP"
ufw allow 465/tcp comment "SMTPS"
ufw allow 587/tcp comment "Submission"
ufw allow 993/tcp comment "IMAPS"
ufw allow 995/tcp comment "POP3S"
ufw allow 80/tcp comment "HTTP"
ufw allow 443/tcp comment "HTTPS"
ufw allow 53 comment "DNS"
```

---

## 7. Migration Guide

### Overview: Monolithic to Split Architecture

**Before Migration**:
```
┌─────────────────────────────────────┐
│          Single Server              │
│  ┌─────────┐    ┌─────────────┐    │
│  │  LDAP   │◄──►│   Mail      │    │
│  │ (local) │    │  Services   │    │
│  └─────────┘    └─────────────┘    │
│       mail.example.com              │
└─────────────────────────────────────┘
```

**After Migration**:
```
┌──────────────────┐         ┌──────────────────┐
│   LDAP Server    │  LDAPS  │   Mail Server    │
│  ldap.example.com│◄───────►│  mail.example.com│
└──────────────────┘         └──────────────────┘
       (NEW)                     (EXISTING)
```

### Migration Strategy: Move LDAP to New Server (Recommended)

**Advantages**:
- Minimal mail disruption
- No mailbox data transfer
- DNS changes not required immediately

**Estimated Downtime**: ~15 minutes

#### Phase 1: Preparation (No Downtime)

**1.1 Backup Current Installation**

```bash
# On existing server
cd /home/user-data
sudo tar czf /root/mailinabox-backup-$(date +%Y%m%d).tar.gz .

# LDAP-specific backup
sudo slapcat -F /home/user-data/ldap/slapd.d -o ldif-wrap=no -b "dc=mailinabox" | \
  xz > /root/ldap-backup-$(date +%Y%m%d).ldif.xz

# Copy configuration
sudo cp /etc/mailinabox.conf /root/
sudo cp /home/user-data/ldap/miab_ldap.conf /root/
```

**1.2 Prepare New LDAP Server**

```bash
# On new LDAP server
hostnamectl set-hostname ldap.example.com
echo "$(curl -s ifconfig.me) ldap.example.com ldap" >> /etc/hosts

apt update && apt install -y curl wget

curl -L https://github.com/downtownallday/mailinabox-ldap/archive/master.tar.gz | tar xz
cd mailinabox-ldap-master
```

#### Phase 2: Deploy LDAP Server (Minimal Downtime)

**2.1 Install LDAP-Only Profile**

```bash
# On new LDAP server
export INSTALL_PROFILE=ldap-only
export PRIMARY_HOSTNAME=ldap.example.com
export NONINTERACTIVE=1
sudo -E ./setup/start-modular.sh
```

**2.2 Restore LDAP Data**

```bash
# Transfer backup
scp root@mail.example.com:/root/ldap-backup-*.ldif.xz /root/

# Restore
sudo systemctl stop slapd
sudo rm -rf /home/user-data/ldap/db/*
xzcat /root/ldap-backup-*.ldif.xz | sudo slapadd -F /home/user-data/ldap/slapd.d
sudo chown -R openldap:openldap /home/user-data/ldap/db/
sudo systemctl start slapd
```

#### Phase 3: Configure Mail Server (Short Downtime)

**⚠️ START MAINTENANCE WINDOW**

**3.1 Stop Mail Services**

```bash
sudo systemctl stop postfix dovecot
```

**3.2 Update LDAP Configuration**

Edit `/home/user-data/ldap/miab_ldap.conf`:

```ini
# Before (localhost)
LDAP_SERVER=127.0.0.1
LDAP_SERVER_PORT=389
LDAP_SERVER_TLS=no
LDAP_URL=ldap://127.0.0.1/

# After (external server)
LDAP_SERVER=ldap.example.com
LDAP_SERVER_PORT=636
LDAP_SERVER_TLS=yes
LDAP_URL=ldaps://ldap.example.com/
```

**3.3 Update Service Configurations**

```bash
# Update Postfix LDAP configs
for f in /etc/postfix/virtual-*.cf /etc/postfix/sender-login-maps-*.cf; do
  sudo sed -i "s|server_host = ldap://127.0.0.1/|server_host = ldaps://ldap.example.com/|g" "$f"
done

# Update Dovecot
sudo sed -i "s|uris = ldap://127.0.0.1/|uris = ldaps://ldap.example.com/|g" \
  /etc/dovecot/dovecot-ldap.conf.ext
```

**3.4 Test & Start Services**

```bash
# Test connection
ldapsearch -x -H ldaps://ldap.example.com/ \
  -D "cn=postfix,ou=Services,dc=mailinabox" \
  -w "postfix-password" \
  -b "ou=Users,dc=mailinabox" "(objectClass=mailUser)" dn

# Start services
sudo systemctl start postfix dovecot
```

**⚠️ END MAINTENANCE WINDOW**

#### Phase 4: Cleanup

```bash
# On mail server
sudo systemctl stop slapd
sudo systemctl disable slapd

# Update mailinabox.conf
sudo sed -i 's/FEATURE_LDAP_LOCAL=true/FEATURE_LDAP_LOCAL=false/' /etc/mailinabox.conf
```

### Rollback Plan

**Quick Rollback (During Migration)**:
```bash
sudo systemctl stop postfix dovecot
sudo cp /home/user-data/ldap/miab_ldap.conf.bak /home/user-data/ldap/miab_ldap.conf
sudo systemctl start slapd postfix dovecot
```

---

## 8. Testing & Validation

### LDAP-Only Profile Tests

**1. Service Status**
```bash
systemctl status slapd
# Expected: active (running)

# Verify management daemon is NOT installed
systemctl status mailinabox 2>&1 | grep -q "could not be found" && echo "OK"

# Verify nginx is NOT installed
systemctl status nginx 2>&1 | grep -q "could not be found" && echo "OK"
```

**2. Network Connectivity**
```bash
nc -zv 127.0.0.1 389   # Internal LDAP
nc -zv 0.0.0.0 636     # External LDAPS
```

**3. TLS Configuration**
```bash
openssl s_client -connect localhost:636 -showcerts </dev/null 2>/dev/null | head -20
```

**4. LDAP Authentication**
```bash
source /home/user-data/ldap/miab_ldap.conf

# Test admin bind
ldapsearch -x -H ldap://127.0.0.1/ -D "$LDAP_ADMIN_DN" -w "$LDAP_ADMIN_PASSWORD" \
  -b "$LDAP_BASE" -s base "(objectclass=*)" dn

# Test service accounts
for account in DOVECOT POSTFIX WEBMAIL MANAGEMENT NEXTCLOUD; do
  eval "dn=\$LDAP_${account}_DN"
  eval "pw=\$LDAP_${account}_PASSWORD"
  echo -n "Testing $account: "
  ldapsearch -x -H ldap://127.0.0.1/ -D "$dn" -w "$pw" \
    -b "$LDAP_USERS_BASE" -s base "(objectclass=*)" dn >/dev/null 2>&1 && echo "OK" || echo "FAIL"
done
```

### Mail-Only Profile Tests

**1. Pre-Flight LDAP Connectivity**
```bash
/usr/local/bin/test-ldap-connection
```

**2. Service Status**
```bash
for service in postfix dovecot nginx; do
  echo -n "$service: "
  systemctl is-active $service
done

# Verify slapd is NOT running
systemctl is-active slapd 2>/dev/null || echo "Not running (correct)"
```

**3. Network Ports**
```bash
for port in 25 465 587 993 995 80 443; do
  echo -n "Port $port: "
  nc -zv localhost $port 2>&1 | grep -q succeeded && echo "OK" || echo "FAIL"
done
```

**4. Postfix LDAP Lookups**
```bash
postmap -q "example.com" ldap:/etc/postfix/virtual-mailbox-domains.cf
postmap -q "user@example.com" ldap:/etc/postfix/virtual-mailbox-maps.cf
```

**5. Dovecot Authentication**
```bash
doveadm auth test user@example.com password
doveadm user user@example.com
```

**6. SMTP/IMAP Tests**
```bash
# SMTP
echo "QUIT" | nc localhost 25

# IMAP TLS
openssl s_client -connect localhost:993 </dev/null 2>/dev/null | head -5
```

**7. Web Interfaces**
```bash
curl -sk -o /dev/null -w "%{http_code}" https://localhost/mail/
curl -sk -o /dev/null -w "%{http_code}" https://localhost/admin/
```

### Automated Test Script

```bash
#!/bin/bash
# test-installation.sh

source /etc/mailinabox.conf

echo "Testing Mail-in-a-Box LDAP Installation"
echo "Profile: $INSTALL_PROFILE"
echo "========================================"

TESTS_PASSED=0
TESTS_FAILED=0

test_service() {
    local name="$1"
    local expected="${2:-active}"
    local status=$(systemctl is-active "$name" 2>/dev/null || echo "inactive")
    if [ "$status" = "$expected" ]; then
        echo "✓ Service $name: $status"
        ((TESTS_PASSED++))
    else
        echo "✗ Service $name: $status (expected: $expected)"
        ((TESTS_FAILED++))
    fi
}

test_port() {
    local port="$1"
    if nc -z -w 2 localhost "$port" 2>/dev/null; then
        echo "✓ Port $port: open"
        ((TESTS_PASSED++))
    else
        echo "✗ Port $port: closed"
        ((TESTS_FAILED++))
    fi
}

echo ""
echo "Service Tests"
echo "-------------"

case "$INSTALL_PROFILE" in
    ldap-only)
        test_service slapd active
        test_service nginx inactive
        test_service mailinabox inactive
        test_service postfix inactive
        ;;
    mail-only)
        test_service slapd inactive
        test_service nginx active
        test_service mailinabox active
        test_service postfix active
        test_service dovecot active
        ;;
    full)
        test_service slapd active
        test_service nginx active
        test_service mailinabox active
        test_service postfix active
        test_service dovecot active
        ;;
esac

echo ""
echo "Port Tests"
echo "----------"

case "$INSTALL_PROFILE" in
    ldap-only)
        test_port 636
        ;;
    mail-only|full)
        test_port 25
        test_port 587
        test_port 993
        test_port 443
        ;;
esac

echo ""
echo "========================================"
echo "Results: $TESTS_PASSED passed, $TESTS_FAILED failed"
[ $TESTS_FAILED -gt 0 ] && exit 1
```

---

## 9. Troubleshooting

### LDAP Connection Issues

```bash
# Check if slapd is listening
ss -tlnp | grep slapd

# Check firewall
ufw status

# Check logs
journalctl -u slapd -n 50

# Test from mail server
nc -zv ldap.example.com 636
openssl s_client -connect ldap.example.com:636
```

### Authentication Failures

```bash
# Enable Dovecot debug logging
echo "auth_debug = yes" >> /etc/dovecot/conf.d/10-logging.conf
systemctl restart dovecot
tail -f /var/log/mail.log

# Test Dovecot auth
doveadm auth test user@example.com password

# Test LDAP lookup manually
ldapsearch -x -H ldaps://ldap.example.com/ \
  -D "cn=dovecot,ou=Services,dc=mailinabox" \
  -w "dovecot-password" \
  -b "ou=Users,dc=mailinabox" \
  "(mail=user@example.com)"
```

### Mail Delivery Issues

```bash
# Check Postfix queue
postqueue -p

# Check Postfix logs
tail -f /var/log/mail.log

# Test domain lookup
postmap -q "example.com" ldap:/etc/postfix/virtual-mailbox-domains.cf

# Test user lookup
postmap -q "user@example.com" ldap:/etc/postfix/virtual-mailbox-maps.cf
```

### TLS Certificate Issues

```bash
# Verify certificate
openssl x509 -in /home/user-data/ssl/ssl_certificate.pem -text -noout

# Test TLS connection
openssl s_client -connect localhost:636 -showcerts

# Verify certificate chain
openssl verify -CAfile /etc/ssl/certs/ca-certificates.crt \
  /home/user-data/ssl/ssl_certificate.pem
```

### Self-Signed Certificates on LDAP

If using self-signed certificates:

```bash
# Option 1: Import CA certificate on mail server
scp root@ldap.example.com:/home/user-data/ssl/ca_certificate.pem \
  /usr/local/share/ca-certificates/ldap-ca.crt
sudo update-ca-certificates

# Option 2: Disable verification (NOT for production)
# Edit /etc/ldap/ldap.conf
TLS_REQCERT never
```

---

## 10. Security Recommendations

### General

1. **TLS Everywhere**: Always use LDAPS (636) for external connections
2. **Strong Passwords**: Service accounts use auto-generated 64-char passwords
3. **Regular Updates**: Keep all system packages updated
4. **Backup Encryption**: Encrypt backup files containing credentials

### LDAP Server

1. **Restrict Access**: Use `LDAP_ALLOWED_NETWORKS` to limit client IPs
2. **Block Plain LDAP**: Never expose port 389 externally
3. **Firewall Rules**:
   ```bash
   ufw allow from <mail-server-ip> to any port 636 proto tcp
   ufw deny 389/tcp
   ```

### Mail Server

1. **Use Valid Certificates**: Use Let's Encrypt for public-facing services
2. **Monitor Logs**: Watch for authentication failures
3. **Service Account Privileges**: Use minimal LDAP permissions per service

### Network

1. **Private Network**: Run LDAP traffic over private network when possible
2. **VPN**: Consider VPN for LDAP traffic over public internet
3. **Network Segmentation**: Isolate LDAP server from public internet

---

## Files Created

### Setup Scripts (`setup/profiles/`)

| File | Purpose |
|------|---------|
| `profile-config.sh` | Profile selection, validation, and feature flags |
| `common.sh` | Shared functions for all profiles |
| `ldap-only.sh` | LDAP-only profile orchestrator |
| `mail-only.sh` | Mail-only profile orchestrator |
| `full.sh` | Full profile orchestrator |

### Entry Point

| File | Purpose |
|------|---------|
| `setup/start-modular.sh` | New entry point with profile selection |

### Configuration

| File | Purpose |
|------|---------|
| `conf/profiles/config.env.sample` | Sample environment configuration |

---

## Future Enhancements

- LDAP replication for high availability
- Multiple mail server load balancing
- Kubernetes/Docker deployment options
- Ansible playbooks for automation
- Monitoring integration (Prometheus/Grafana)

---

## License

This project is released under the GNU Affero General Public License. See [LICENSE](../LICENSE).

Based on [Mail-in-a-Box LDAP](https://github.com/downtownallday/mailinabox-ldap) by downtownallday.
