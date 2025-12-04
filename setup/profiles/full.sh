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
# Full Profile Setup
# ------------------
# This script sets up a complete mail server with local LDAP.
# This is the original behavior of mailinabox-ldap.
#

source setup/functions.sh
source setup/profiles/profile-config.sh
source setup/profiles/common.sh

run_full_setup() {
    echo ""
    echo "========================================"
    echo "  Full Profile Installation"
    echo "========================================"
    echo "  (Mail + LDAP on single server)"
    echo ""
    
    # This is essentially the original start.sh flow
    # with minor additions for profile awareness
    
    # System setup
    source setup/system.sh
    source setup/ssl.sh
    source setup/dns.sh
    
    # LDAP setup (local)
    source setup/ldap.sh
    
    # Mail setup
    source setup/mail-postfix.sh
    source setup/mail-dovecot.sh
    source setup/mail-users.sh
    source setup/dkim.sh
    source setup/spamassassin.sh
    
    # Web services
    source setup/web.sh
    source setup/webmail.sh
    source setup/nextcloud.sh
    source setup/zpush.sh
    
    # Management
    source setup/management.sh
    source setup/management-capture.sh
    source setup/munin.sh
    
    # Configure firewall
    configure_full_firewall
    
    echo ""
    echo "========================================"
    echo "  Full Profile Installation Complete"
    echo "========================================"
    echo ""
}

configure_full_firewall() {
    echo "Configuring firewall for full profile..."
    
    ufw --force reset >/dev/null 2>&1
    ufw default deny incoming
    ufw default allow outgoing
    
    # SSH
    ufw allow ssh
    
    # Mail
    ufw allow 25/tcp comment "SMTP"
    ufw allow 465/tcp comment "SMTPS"
    ufw allow 587/tcp comment "Submission"
    ufw allow 993/tcp comment "IMAPS"
    ufw allow 995/tcp comment "POP3S"
    
    # Web
    ufw allow 80/tcp comment "HTTP"
    ufw allow 443/tcp comment "HTTPS"
    
    # DNS
    ufw allow 53/tcp comment "DNS TCP"
    ufw allow 53/udp comment "DNS UDP"
    
    # Block external LDAP (only localhost)
    ufw deny 389/tcp comment "Block external LDAP"
    ufw deny 636/tcp comment "Block external LDAPS"
    
    ufw --force enable
}

# Run setup if executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    run_full_setup
fi
