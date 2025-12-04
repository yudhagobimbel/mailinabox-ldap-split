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
# Mail-Only Profile Setup
# -----------------------
# This script sets up a mail server that uses an external LDAP server
# for user authentication and directory services.
#

source setup/functions.sh
source setup/profiles/profile-config.sh
source setup/profiles/common.sh

run_mail_only_setup() {
    echo ""
    echo "========================================"
    echo "  Mail-Only Profile Installation"
    echo "========================================"
    echo ""
    
    # Install LDAP client tools first
    install_ldap_client
    
    # Setup external LDAP configuration
    setup_external_ldap_config
    
    # Verify LDAP connectivity before proceeding
    verify_ldap_connection || exit 1
    
    # Import LDAP CA certificate if provided
    import_ldap_ca_certificate
    
    # Install common packages
    install_common_packages
    
    # Run system setup
    source setup/system.sh
    
    # Setup SSL certificates
    source setup/ssl.sh
    
    # Setup DNS
    source setup/dns.sh
    
    # Skip local LDAP installation - use external
    echo "Skipping local LDAP installation (using external LDAP server)"
    
    # Install mail services
    source setup/mail-postfix.sh
    source setup/mail-dovecot.sh
    source setup/mail-users.sh
    source setup/dkim.sh
    source setup/spamassassin.sh
    
    # Install web services
    source setup/web.sh
    source setup/webmail.sh
    
    # Install optional services
    if [ "${FEATURE_NEXTCLOUD:-true}" = "true" ]; then
        source setup/nextcloud.sh
    fi
    
    if [ "${FEATURE_ZPUSH:-true}" = "true" ]; then
        source setup/zpush.sh
    fi
    
    # Setup management daemon
    source setup/management.sh
    source setup/management-capture.sh
    
    # Setup monitoring
    if [ "${FEATURE_MUNIN:-true}" = "true" ]; then
        source setup/munin.sh
    fi
    
    # Configure firewall
    configure_mail_firewall
    
    # Create diagnostic script
    create_ldap_diagnostic_script
    
    echo ""
    echo "========================================"
    echo "  Mail-Only Installation Complete"
    echo "========================================"
    echo ""
    print_mail_only_summary
}

setup_external_ldap_config() {
    echo "Setting up external LDAP configuration..."
    
    source /etc/mailinabox.conf
    
    # Create LDAP config directory
    mkdir -p "$STORAGE_ROOT/ldap"
    
    # Check if configuration already exists
    if [ -f "$STORAGE_ROOT/ldap/miab_ldap.conf" ]; then
        echo "  Using existing configuration: $STORAGE_ROOT/ldap/miab_ldap.conf"
        return 0
    fi
    
    # Create from environment variables
    create_external_ldap_config
}

configure_mail_firewall() {
    echo "Configuring firewall for mail server..."
    
    # Start fresh
    ufw --force reset >/dev/null 2>&1
    ufw default deny incoming
    ufw default allow outgoing
    
    # SSH
    ufw allow ssh
    
    # Mail ports
    ufw allow 25/tcp comment "SMTP"
    ufw allow 465/tcp comment "SMTPS"
    ufw allow 587/tcp comment "Submission"
    ufw allow 993/tcp comment "IMAPS"
    ufw allow 995/tcp comment "POP3S"
    
    # Web
    ufw allow 80/tcp comment "HTTP"
    ufw allow 443/tcp comment "HTTPS"
    
    # DNS (if enabled)
    if [ "${FEATURE_DNS:-true}" = "true" ]; then
        ufw allow 53/tcp comment "DNS TCP"
        ufw allow 53/udp comment "DNS UDP"
    fi
    
    ufw --force enable
}

create_ldap_diagnostic_script() {
    echo "Creating LDAP diagnostic script..."
    
    cat > /usr/local/bin/test-ldap-connection << 'SCRIPT'
#!/bin/bash
#
# Test LDAP connection from mail server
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

echo "LDAP Connection Test"
echo "===================="
echo ""
echo "Server:   $LDAP_SERVER"
echo "Port:     $LDAP_SERVER_PORT"
echo "TLS:      $LDAP_SERVER_TLS"
echo "URL:      $LDAP_URL"
echo "Base DN:  $LDAP_BASE"
echo ""

# Test network connectivity
echo "1. Testing network connectivity..."
if nc -z -w 5 "$LDAP_SERVER" "$LDAP_SERVER_PORT" 2>/dev/null; then
    echo "   ✓ Port $LDAP_SERVER_PORT is reachable"
else
    echo "   ✗ Cannot connect to $LDAP_SERVER:$LDAP_SERVER_PORT"
    echo "   Check firewall and network settings"
    exit 1
fi

# Test LDAP bind with admin
echo ""
echo "2. Testing LDAP bind with admin credentials..."
if ldapsearch -x -H "$LDAP_URL" -D "$LDAP_ADMIN_DN" -w "$LDAP_ADMIN_PASSWORD" \
    -b "$LDAP_BASE" -s base "(objectclass=*)" dn >/dev/null 2>&1; then
    echo "   ✓ Admin bind successful"
else
    echo "   ✗ Admin bind failed"
    echo "   Check LDAP_ADMIN_DN and LDAP_ADMIN_PASSWORD"
    exit 1
fi

# Test service accounts
echo ""
echo "3. Testing service account binds..."

test_service_account() {
    local name="$1"
    local dn="$2"
    local pass="$3"
    
    if ldapsearch -x -H "$LDAP_URL" -D "$dn" -w "$pass" \
        -b "$LDAP_USERS_BASE" -s base "(objectclass=*)" dn >/dev/null 2>&1; then
        echo "   ✓ $name bind successful"
    else
        echo "   ✗ $name bind failed (DN: $dn)"
    fi
}

test_service_account "Dovecot" "$LDAP_DOVECOT_DN" "$LDAP_DOVECOT_PASSWORD"
test_service_account "Postfix" "$LDAP_POSTFIX_DN" "$LDAP_POSTFIX_PASSWORD"
test_service_account "Webmail" "$LDAP_WEBMAIL_DN" "$LDAP_WEBMAIL_PASSWORD"
test_service_account "Management" "$LDAP_MANAGEMENT_DN" "$LDAP_MANAGEMENT_PASSWORD"

# Test user search
echo ""
echo "4. Testing user search..."
USER_COUNT=$(ldapsearch -x -H "$LDAP_URL" -D "$LDAP_POSTFIX_DN" -w "$LDAP_POSTFIX_PASSWORD" \
    -b "$LDAP_USERS_BASE" "(objectClass=mailUser)" dn 2>/dev/null | grep -c "^dn:")
echo "   Found $USER_COUNT mail user(s)"

# Test alias search
echo ""
echo "5. Testing alias search..."
ALIAS_COUNT=$(ldapsearch -x -H "$LDAP_URL" -D "$LDAP_POSTFIX_DN" -w "$LDAP_POSTFIX_PASSWORD" \
    -b "$LDAP_ALIASES_BASE" "(objectClass=mailGroup)" dn 2>/dev/null | grep -c "^dn:")
echo "   Found $ALIAS_COUNT alias(es)"

echo ""
echo "LDAP connection test complete!"
SCRIPT

    chmod +x /usr/local/bin/test-ldap-connection
    
    echo "  Created: /usr/local/bin/test-ldap-connection"
}

print_mail_only_summary() {
    source /etc/mailinabox.conf
    source "$STORAGE_ROOT/ldap/miab_ldap.conf"
    
    cat << EOF
Mail Server Information
-----------------------
Hostname:     $PRIMARY_HOSTNAME
Public IP:    $PUBLIC_IP
LDAP Server:  $LDAP_SERVER

Services Running
----------------
- Postfix (SMTP):     25, 465, 587
- Dovecot (IMAP):     993
- Dovecot (POP3):     995
- nginx (Web):        80, 443
- SpamAssassin
- Roundcube Webmail
- Z-Push (ActiveSync)

LDAP Configuration
------------------
Server:     $LDAP_SERVER:$LDAP_SERVER_PORT
TLS:        $LDAP_SERVER_TLS
Base DN:    $LDAP_BASE

Next Steps
----------
1. Test LDAP connectivity:
   
   sudo /usr/local/bin/test-ldap-connection
   
2. Configure DNS records:
   - MX record pointing to $PRIMARY_HOSTNAME
   - A record for $PRIMARY_HOSTNAME
   - SPF, DKIM, DMARC records
   
3. Test email delivery:
   - Send a test email to an external address
   - Send a test email from an external address
   
4. Access webmail:
   https://$PRIMARY_HOSTNAME/mail/

Important Files
---------------
- Configuration:    /etc/mailinabox.conf
- LDAP Config:      $STORAGE_ROOT/ldap/miab_ldap.conf
- SSL Certs:        $STORAGE_ROOT/ssl/
- Mailboxes:        $STORAGE_ROOT/mail/mailboxes/
- Postfix Config:   /etc/postfix/
- Dovecot Config:   /etc/dovecot/

Troubleshooting
---------------
- Check LDAP connection: sudo /usr/local/bin/test-ldap-connection
- Check mail logs:       sudo journalctl -u postfix -f
- Check IMAP logs:       sudo journalctl -u dovecot -f
- Test SMTP auth:        swaks --to test@example.com --server localhost

EOF
}

# Run setup if executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    run_mail_only_setup
fi
