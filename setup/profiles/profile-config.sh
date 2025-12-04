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
# Profile Selection and Configuration
# -----------------------------------
# This script handles the selection and loading of installation profiles:
# - ldap-only: Standalone LDAP server
# - mail-only: Mail server with external LDAP
# - full: Combined mail + LDAP (default, original behavior)
#

# Valid profiles
VALID_PROFILES="ldap-only mail-only full"

# Default profile
DEFAULT_PROFILE="full"

select_profile() {
    # Profile can be set via:
    # 1. Command line argument (--profile=xxx)
    # 2. Environment variable (INSTALL_PROFILE=xxx)
    # 3. Interactive menu
    
    local profile="${INSTALL_PROFILE:-}"
    
    # Check command line arguments
    for arg in "$@"; do
        case "$arg" in
            --profile=*)
                profile="${arg#*=}"
                ;;
        esac
    done
    
    # Validate if profile was specified
    if [ -n "$profile" ]; then
        if ! echo "$VALID_PROFILES" | grep -qw "$profile"; then
            echo "Error: Invalid profile '$profile'"
            echo "Valid profiles: $VALID_PROFILES"
            exit 1
        fi
        INSTALL_PROFILE="$profile"
        return 0
    fi
    
    # Interactive selection if running in a terminal
    if [ -t 0 ] && [ -z "${NONINTERACTIVE:-}" ]; then
        echo ""
        echo "========================================"
        echo "  Mail-in-a-Box LDAP - Profile Selection"
        echo "========================================"
        echo ""
        echo "Select installation profile:"
        echo ""
        echo "  1) full       - Complete mail + LDAP on this server (default)"
        echo "  2) ldap-only  - Standalone LDAP directory server"
        echo "  3) mail-only  - Mail server using external LDAP"
        echo ""
        echo -n "Enter choice [1-3] (default: 1): "
        read choice
        
        case "$choice" in
            2|ldap-only)
                INSTALL_PROFILE="ldap-only"
                ;;
            3|mail-only)
                INSTALL_PROFILE="mail-only"
                ;;
            *)
                INSTALL_PROFILE="full"
                ;;
        esac
    else
        # Non-interactive: use default
        INSTALL_PROFILE="$DEFAULT_PROFILE"
    fi
    
    echo ""
    echo "Selected profile: $INSTALL_PROFILE"
    echo ""
}

validate_profile_config() {
    # Validate that required configuration exists for the selected profile
    
    case "$INSTALL_PROFILE" in
        mail-only)
            # Mail-only requires external LDAP configuration
            if [ -z "${LDAP_SERVER:-}" ] && [ ! -f "$STORAGE_ROOT/ldap/miab_ldap.conf" ]; then
                echo ""
                echo "=========================================="
                echo "  Mail-Only Profile Configuration Required"
                echo "=========================================="
                echo ""
                echo "The mail-only profile requires external LDAP connection settings."
                echo ""
                echo "Please provide the following before running setup:"
                echo ""
                echo "Option 1: Set environment variables:"
                echo "  export LDAP_SERVER=ldap.example.com"
                echo "  export LDAP_SERVER_PORT=636"
                echo "  export LDAP_SERVER_TLS=yes"
                echo "  export LDAP_ADMIN_DN=cn=admin,dc=mailinabox"
                echo "  export LDAP_ADMIN_PASSWORD=<password>"
                echo "  # ... (see docs/MAIL_ONLY_SETUP.md for full list)"
                echo ""
                echo "Option 2: Create $STORAGE_ROOT/ldap/miab_ldap.conf"
                echo "  (Copy from your LDAP server's credentials export)"
                echo ""
                return 1
            fi
            ;;
        ldap-only)
            # LDAP-only has no special requirements
            ;;
        full)
            # Full profile has no special requirements
            ;;
    esac
    
    return 0
}

is_ldap_local() {
    # Returns 0 (true) if LDAP is installed locally
    [ "$INSTALL_PROFILE" = "full" ] || [ "$INSTALL_PROFILE" = "ldap-only" ]
}

is_mail_enabled() {
    # Returns 0 (true) if mail services should be installed
    [ "$INSTALL_PROFILE" = "full" ] || [ "$INSTALL_PROFILE" = "mail-only" ]
}

is_ldap_only() {
    [ "$INSTALL_PROFILE" = "ldap-only" ]
}

is_mail_only() {
    [ "$INSTALL_PROFILE" = "mail-only" ]
}

is_full_profile() {
    [ "$INSTALL_PROFILE" = "full" ]
}

# Profile-specific feature flags
configure_profile_features() {
    case "$INSTALL_PROFILE" in
        ldap-only)
            FEATURE_MAIL=false
            FEATURE_WEBMAIL=false
            FEATURE_ZPUSH=false
            FEATURE_NEXTCLOUD=false
            FEATURE_DNS=false
            FEATURE_LDAP=true
            FEATURE_LDAP_LOCAL=true
            FEATURE_MANAGEMENT=true  # Limited to LDAP management
            ;;
        mail-only)
            FEATURE_MAIL=true
            FEATURE_WEBMAIL=true
            FEATURE_ZPUSH=true
            FEATURE_NEXTCLOUD="${FEATURE_NEXTCLOUD:-true}"
            FEATURE_DNS=true
            FEATURE_LDAP=true
            FEATURE_LDAP_LOCAL=false
            FEATURE_MANAGEMENT=true
            ;;
        full)
            FEATURE_MAIL=true
            FEATURE_WEBMAIL=true
            FEATURE_ZPUSH=true
            FEATURE_NEXTCLOUD="${FEATURE_NEXTCLOUD:-true}"
            FEATURE_DNS=true
            FEATURE_LDAP=true
            FEATURE_LDAP_LOCAL=true
            FEATURE_MANAGEMENT=true
            ;;
    esac
    
    # Export for use in other scripts
    export FEATURE_MAIL FEATURE_WEBMAIL FEATURE_ZPUSH FEATURE_NEXTCLOUD
    export FEATURE_DNS FEATURE_LDAP FEATURE_LDAP_LOCAL FEATURE_MANAGEMENT
}

print_profile_summary() {
    echo ""
    echo "========================================"
    echo "  Installation Profile: $INSTALL_PROFILE"
    echo "========================================"
    echo ""
    echo "Components to install:"
    echo "  - LDAP Server (local):  $([ "$FEATURE_LDAP_LOCAL" = "true" ] && echo "Yes" || echo "No (external)")"
    echo "  - Mail Services:        $([ "$FEATURE_MAIL" = "true" ] && echo "Yes" || echo "No")"
    echo "  - Webmail (Roundcube):  $([ "$FEATURE_WEBMAIL" = "true" ] && echo "Yes" || echo "No")"
    echo "  - ActiveSync (Z-Push):  $([ "$FEATURE_ZPUSH" = "true" ] && echo "Yes" || echo "No")"
    echo "  - Nextcloud:            $([ "$FEATURE_NEXTCLOUD" = "true" ] && echo "Yes" || echo "No")"
    echo "  - DNS Server:           $([ "$FEATURE_DNS" = "true" ] && echo "Yes" || echo "No")"
    echo "  - Management Daemon:    $([ "$FEATURE_MANAGEMENT" = "true" ] && echo "Yes" || echo "No")"
    echo ""
}
