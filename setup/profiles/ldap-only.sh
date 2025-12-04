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
# LDAP-Only Profile Setup
# -----------------------
# This script sets up a standalone LDAP server that can be used by
# remote mail servers for user authentication and directory services.
#

source setup/functions.sh
source setup/profiles/profile-config.sh
source setup/profiles/common.sh

run_ldap_only_setup() {
    echo ""
    echo "========================================"
    echo "  LDAP-Only Profile Installation"
    echo "========================================"
    echo ""
    
    # Install common packages
    install_common_packages
    
    # Run system setup (hostname, swap, etc.)
    source setup/system.sh
    
    # Setup SSL certificates
    source setup/ssl.sh
    
    # Install and configure OpenLDAP
    source setup/ldap.sh
    
    # Configure LDAP for remote access
    configure_ldap_remote_access
    
    # Configure firewall for LDAP
    configure_ldap_firewall
    
    # Create credential export script
    create_credential_export_script
    
    echo ""
    echo "========================================"
    echo "  LDAP-Only Installation Complete"
    echo "========================================"
    echo ""
    print_ldap_only_summary
}

configure_ldap_remote_access() {
    echo "Configuring LDAP for remote access..."
    
    source /etc/mailinabox.conf
    source "$STORAGE_ROOT/ldap/miab_ldap.conf"
    
    # Determine bind addresses
    local bind_addresses="${LDAP_BIND_ADDRESSES:-0.0.0.0}"
    
    # Configure slapd to listen on external interfaces (LDAPS only)
    # Keep localhost on plain LDAP for local tools
    tools/editconf.py /etc/default/slapd \
        "SLAPD_SERVICES=\"ldap://127.0.0.1:389/ ldaps://${bind_addresses}:636/ ldapi:///\""
    
    # Ensure TLS is properly configured
    # The ssl.sh script should have created certificates
    local cert_file="$STORAGE_ROOT/ssl/ssl_certificate.pem"
    local key_file="$STORAGE_ROOT/ssl/ssl_private_key.pem"
    local ca_file="$STORAGE_ROOT/ssl/ca_certificate.pem"
    
    if [ -f "$cert_file" ] && [ -f "$key_file" ]; then
        echo "Configuring LDAP TLS..."
        
        # Apply TLS configuration to slapd
        ldapmodify -Q -Y EXTERNAL -H ldapi:/// <<EOF 2>/dev/null || true
dn: cn=config
changetype: modify
replace: olcTLSCertificateFile
olcTLSCertificateFile: $cert_file
-
replace: olcTLSCertificateKeyFile
olcTLSCertificateKeyFile: $key_file
-
replace: olcTLSCACertificateFile
olcTLSCACertificateFile: $ca_file
-
replace: olcTLSVerifyClient
olcTLSVerifyClient: never
EOF
    fi
    
    # Restart slapd to apply changes
    systemctl restart slapd
    
    echo "  LDAP configured to accept remote connections on port 636 (LDAPS)"
}

configure_ldap_firewall() {
    echo "Configuring firewall for LDAP server..."
    
    local allowed_networks="${LDAP_ALLOWED_NETWORKS:-}"
    
    # Basic rules
    ufw allow ssh
    
    # LDAPS access
    if [ -n "$allowed_networks" ]; then
        # Restrict to specific networks
        IFS=',' read -ra NETWORKS <<< "$allowed_networks"
        for network in "${NETWORKS[@]}"; do
            ufw allow from "$network" to any port 636 proto tcp comment "LDAPS from $network"
        done
    else
        # Allow from anywhere (not recommended for production)
        ufw allow 636/tcp comment "LDAPS"
        echo "  Warning: LDAPS open to all. Consider setting LDAP_ALLOWED_NETWORKS"
    fi
    
    # Block unencrypted LDAP from external
    ufw deny 389/tcp comment "Block external unencrypted LDAP"
    
    ufw --force enable
}

create_credential_export_script() {
    echo "Creating credential export script..."
    
    cat > /usr/local/bin/export-ldap-credentials << 'SCRIPT'
#!/bin/bash
#
# Export LDAP credentials for mail servers
# Run this on the LDAP server and copy output to mail servers
#

if [ ! -f /etc/mailinabox.conf ]; then
    echo "Error: /etc/mailinabox.conf not found"
    exit 1
fi

source /etc/mailinabox.conf

if [ ! -f "$STORAGE_ROOT/ldap/miab_ldap.conf" ]; then
    echo "Error: LDAP configuration not found"
    exit 1
fi

source "$STORAGE_ROOT/ldap/miab_ldap.conf"

HOSTNAME=$(hostname -f)

cat << EOF
#
# LDAP Credentials Export
# Generated: $(date)
# From server: $HOSTNAME
#
# Copy this to your mail server's \$STORAGE_ROOT/ldap/miab_ldap.conf
# before running the mail-only profile setup.
#

# LDAP Server Connection
LDAP_SERVER="$HOSTNAME"
LDAP_SERVER_PORT="636"
LDAP_SERVER_TLS="yes"
LDAP_SERVER_STARTTLS="no"
LDAP_URL="ldaps://$HOSTNAME/"

# LDAP Directory Structure
LDAP_BASE="$LDAP_BASE"
LDAP_SERVICES_BASE="$LDAP_SERVICES_BASE"
LDAP_CONFIG_BASE="$LDAP_CONFIG_BASE"
LDAP_DOMAINS_BASE="$LDAP_DOMAINS_BASE"
LDAP_PERMITTED_SENDERS_BASE="$LDAP_PERMITTED_SENDERS_BASE"
LDAP_USERS_BASE="$LDAP_USERS_BASE"
LDAP_ALIASES_BASE="$LDAP_ALIASES_BASE"

# Admin Credentials
LDAP_ADMIN_DN="$LDAP_ADMIN_DN"
LDAP_ADMIN_PASSWORD="$LDAP_ADMIN_PASSWORD"

# Service Account Credentials
LDAP_DOVECOT_DN="$LDAP_DOVECOT_DN"
LDAP_DOVECOT_PASSWORD="$LDAP_DOVECOT_PASSWORD"
LDAP_POSTFIX_DN="$LDAP_POSTFIX_DN"
LDAP_POSTFIX_PASSWORD="$LDAP_POSTFIX_PASSWORD"
LDAP_WEBMAIL_DN="$LDAP_WEBMAIL_DN"
LDAP_WEBMAIL_PASSWORD="$LDAP_WEBMAIL_PASSWORD"
LDAP_MANAGEMENT_DN="$LDAP_MANAGEMENT_DN"
LDAP_MANAGEMENT_PASSWORD="$LDAP_MANAGEMENT_PASSWORD"
LDAP_NEXTCLOUD_DN="$LDAP_NEXTCLOUD_DN"
LDAP_NEXTCLOUD_PASSWORD="$LDAP_NEXTCLOUD_PASSWORD"
EOF
SCRIPT

    chmod +x /usr/local/bin/export-ldap-credentials
    
    echo "  Created: /usr/local/bin/export-ldap-credentials"
}

print_ldap_only_summary() {
    source /etc/mailinabox.conf
    
    cat << EOF
LDAP Server Information
-----------------------
Hostname:     $PRIMARY_HOSTNAME
LDAPS Port:   636 (TLS encrypted)

Next Steps
----------
1. Export credentials for your mail server(s):
   
   sudo /usr/local/bin/export-ldap-credentials > ldap-credentials.conf
   
2. Copy ldap-credentials.conf to each mail server

3. On each mail server, run:
   
   mkdir -p /home/user-data/ldap
   cp ldap-credentials.conf /home/user-data/ldap/miab_ldap.conf
   
4. Run mail-only profile setup on mail server(s)

Firewall Rules Applied
----------------------
- SSH:    Allowed
- LDAPS:  Allowed (636/tcp)
- LDAP:   Blocked (389/tcp from external)

User Management
---------------
Users can be managed via:
- CLI tools: ldapadd, ldapmodify, ldapsearch
- Admin panel on connected mail server
- GUI tools: Apache Directory Studio, phpLDAPadmin

Important Files
---------------
- Configuration: /etc/mailinabox.conf
- LDAP Config:   $STORAGE_ROOT/ldap/miab_ldap.conf
- SSL Certs:     $STORAGE_ROOT/ssl/
- LDAP Data:     $STORAGE_ROOT/ldap/db/

EOF
}

# Run setup if executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    run_ldap_only_setup
fi
