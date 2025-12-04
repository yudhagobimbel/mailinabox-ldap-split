#!/bin/bash
#####
##### This file is part of Mail-in-a-Box-LDAP which is released under the
##### terms of the GNU Affero General Public License as published by the
##### Free Software Foundation, either version 3 of the License, or (at
##### your option) any later version. See file LICENSE or go to
##### https://github.com/downtownallday/mailinabox-ldap for full license
##### details.
#####

#
# Common Setup Functions
# ----------------------
# Shared logic used by all installation profiles
#

# Ensure common dependencies are installed
install_common_packages() {
    echo "Installing common packages..."
    apt_install \
        curl \
        wget \
        git \
        python3 \
        python3-pip \
        python3-venv \
        ufw \
        fail2ban \
        unattended-upgrades \
        cron \
        ntp \
        ca-certificates
}

# Configure basic system settings shared across all profiles
configure_common_system() {
    echo "Configuring common system settings..."
    
    # Set timezone to UTC
    timedatectl set-timezone UTC 2>/dev/null || true
    
    # Enable unattended security updates
    cat > /etc/apt/apt.conf.d/50unattended-upgrades << 'EOF'
Unattended-Upgrade::Allowed-Origins {
    "${distro_id}:${distro_codename}";
    "${distro_id}:${distro_codename}-security";
    "${distro_id}ESMApps:${distro_codename}-apps-security";
    "${distro_id}ESM:${distro_codename}-infra-security";
};
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Automatic-Reboot "false";
EOF
}

# Setup basic firewall rules common to all profiles
configure_common_firewall() {
    echo "Configuring firewall..."
    
    # Reset UFW to defaults
    ufw --force reset >/dev/null 2>&1
    
    # Default policies
    ufw default deny incoming
    ufw default allow outgoing
    
    # Allow SSH
    ufw allow ssh
    
    # Enable UFW
    ufw --force enable
}

# Write the base mailinabox.conf
write_base_config() {
    cat > /etc/mailinabox.conf << EOF
# Mail-in-a-Box LDAP Configuration
# Generated: $(date)
# Profile: ${INSTALL_PROFILE}

STORAGE_USER=$STORAGE_USER
STORAGE_ROOT=$STORAGE_ROOT
PRIMARY_HOSTNAME=$PRIMARY_HOSTNAME
PUBLIC_IP=$PUBLIC_IP
PUBLIC_IPV6=$PUBLIC_IPV6
PRIVATE_IP=$PRIVATE_IP
PRIVATE_IPV6=$PRIVATE_IPV6
INSTALL_PROFILE=$INSTALL_PROFILE
LOCAL_MODS_DIR=$LOCAL_MODS_DIR

# Feature Flags
FEATURE_MAIL=$FEATURE_MAIL
FEATURE_WEBMAIL=$FEATURE_WEBMAIL
FEATURE_ZPUSH=$FEATURE_ZPUSH
FEATURE_NEXTCLOUD=$FEATURE_NEXTCLOUD
FEATURE_DNS=$FEATURE_DNS
FEATURE_LDAP=$FEATURE_LDAP
FEATURE_LDAP_LOCAL=$FEATURE_LDAP_LOCAL
FEATURE_MANAGEMENT=$FEATURE_MANAGEMENT
FEATURE_MUNIN=${FEATURE_MUNIN:-true}
MTA_STS_MODE=${MTA_STS_MODE:-enforce}
EOF
}

# Create the miab_ldap.conf for external LDAP connections
create_external_ldap_config() {
    local conf_file="$STORAGE_ROOT/ldap/miab_ldap.conf"
    
    # Only create if it doesn't exist and we have environment variables
    if [ -f "$conf_file" ]; then
        echo "Using existing LDAP configuration: $conf_file"
        return 0
    fi
    
    if [ -z "${LDAP_SERVER:-}" ]; then
        echo "Error: LDAP_SERVER not specified for mail-only profile"
        return 1
    fi
    
    mkdir -p "$(dirname "$conf_file")"
    
    cat > "$conf_file" << EOF
# External LDAP Configuration
# Generated: $(date)
# Profile: mail-only

# LDAP Server Connection
LDAP_SERVER="${LDAP_SERVER}"
LDAP_SERVER_PORT="${LDAP_SERVER_PORT:-636}"
LDAP_SERVER_TLS="${LDAP_SERVER_TLS:-yes}"
LDAP_SERVER_STARTTLS="${LDAP_SERVER_STARTTLS:-no}"
LDAP_URL="${LDAP_URL:-ldaps://${LDAP_SERVER}/}"

# LDAP Directory Structure
LDAP_BASE="${LDAP_BASE:-dc=mailinabox}"
LDAP_SERVICES_BASE="${LDAP_SERVICES_BASE:-ou=Services,dc=mailinabox}"
LDAP_CONFIG_BASE="${LDAP_CONFIG_BASE:-ou=Config,dc=mailinabox}"
LDAP_DOMAINS_BASE="${LDAP_DOMAINS_BASE:-ou=domains,ou=Config,dc=mailinabox}"
LDAP_PERMITTED_SENDERS_BASE="${LDAP_PERMITTED_SENDERS_BASE:-ou=permitted-senders,ou=Config,dc=mailinabox}"
LDAP_USERS_BASE="${LDAP_USERS_BASE:-ou=Users,dc=mailinabox}"
LDAP_ALIASES_BASE="${LDAP_ALIASES_BASE:-ou=aliases,ou=Users,dc=mailinabox}"

# Admin Credentials
LDAP_ADMIN_DN="${LDAP_ADMIN_DN:-cn=admin,dc=mailinabox}"
LDAP_ADMIN_PASSWORD="${LDAP_ADMIN_PASSWORD}"

# Service Account Credentials
LDAP_DOVECOT_DN="${LDAP_DOVECOT_DN:-cn=dovecot,ou=Services,dc=mailinabox}"
LDAP_DOVECOT_PASSWORD="${LDAP_DOVECOT_PASSWORD}"
LDAP_POSTFIX_DN="${LDAP_POSTFIX_DN:-cn=postfix,ou=Services,dc=mailinabox}"
LDAP_POSTFIX_PASSWORD="${LDAP_POSTFIX_PASSWORD}"
LDAP_WEBMAIL_DN="${LDAP_WEBMAIL_DN:-cn=webmail,ou=Services,dc=mailinabox}"
LDAP_WEBMAIL_PASSWORD="${LDAP_WEBMAIL_PASSWORD}"
LDAP_MANAGEMENT_DN="${LDAP_MANAGEMENT_DN:-cn=management,ou=Services,dc=mailinabox}"
LDAP_MANAGEMENT_PASSWORD="${LDAP_MANAGEMENT_PASSWORD}"
LDAP_NEXTCLOUD_DN="${LDAP_NEXTCLOUD_DN:-cn=nextcloud,ou=Services,dc=mailinabox}"
LDAP_NEXTCLOUD_PASSWORD="${LDAP_NEXTCLOUD_PASSWORD}"
EOF

    chmod 0640 "$conf_file"
    echo "Created external LDAP configuration: $conf_file"
}

# Verify LDAP connectivity for mail-only profile
verify_ldap_connection() {
    if [ "$INSTALL_PROFILE" != "mail-only" ]; then
        return 0
    fi
    
    source "$STORAGE_ROOT/ldap/miab_ldap.conf"
    
    echo "Verifying LDAP connectivity to $LDAP_SERVER..."
    
    # Test LDAP connection
    if command -v ldapsearch >/dev/null 2>&1; then
        local ldap_uri="$LDAP_URL"
        if ldapsearch -x -H "$ldap_uri" -D "$LDAP_ADMIN_DN" -w "$LDAP_ADMIN_PASSWORD" \
            -b "$LDAP_BASE" -s base "(objectclass=*)" dn >/dev/null 2>&1; then
            echo "  ✓ LDAP connection successful"
            return 0
        else
            echo "  ✗ LDAP connection failed!"
            echo ""
            echo "Please verify:"
            echo "  - LDAP server is running and accessible"
            echo "  - Firewall allows connections to port ${LDAP_SERVER_PORT}"
            echo "  - Credentials are correct"
            echo "  - TLS certificate is valid"
            return 1
        fi
    else
        echo "  Warning: ldapsearch not installed, skipping connection test"
        return 0
    fi
}

# Install LDAP client tools (needed for mail-only)
install_ldap_client() {
    echo "Installing LDAP client tools..."
    apt_install ldap-utils ca-certificates
}

# Import CA certificate for external LDAP
import_ldap_ca_certificate() {
    if [ -z "${LDAP_CA_CERT:-}" ] && [ -z "${LDAP_CA_CERT_FILE:-}" ]; then
        return 0
    fi
    
    echo "Importing LDAP CA certificate..."
    
    local ca_dir="/usr/local/share/ca-certificates/ldap"
    mkdir -p "$ca_dir"
    
    if [ -n "${LDAP_CA_CERT_FILE:-}" ] && [ -f "$LDAP_CA_CERT_FILE" ]; then
        cp "$LDAP_CA_CERT_FILE" "$ca_dir/ldap-ca.crt"
    elif [ -n "${LDAP_CA_CERT:-}" ]; then
        echo "$LDAP_CA_CERT" > "$ca_dir/ldap-ca.crt"
    fi
    
    update-ca-certificates
}
