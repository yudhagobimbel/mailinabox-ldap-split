#!/bin/bash
#####
##### This file is part of Mail-in-a-Box-LDAP which is released under the
##### terms of the GNU Affero General Public License as published by the
##### Free Software Foundation, either version 3 of the License, or (at
##### your option) any later version. See file LICENSE or go to
##### https://github.com/downtownallday/mailinabox-ldap for full license
##### details.
#####

# This is the entry point for configuring the system.
# Supports three installation profiles:
#   - full:      Mail + LDAP on single server (default)
#   - ldap-only: Standalone LDAP server
#   - mail-only: Mail server with external LDAP
#####################################################

source setup/functions.sh # load our functions
source setup/profiles/profile-config.sh # profile selection and configuration

# Check system setup: Are we running as root on Ubuntu 22.04 on a
# machine with enough memory? Is /tmp mounted with exec.
# If not, this shows an error and exits.
source setup/preflight.sh

# Ensure Python reads/writes files in UTF-8. If the machine
# triggers some other locale in Python, like ASCII encoding,
# Python may not be able to read/write files. This is also
# in the management daemon startup script and the cron script.

if ! locale -a | grep en_US.utf8 > /dev/null; then
    # Generate locale if not exists
    hide_output locale-gen en_US.UTF-8
fi

export LANGUAGE=en_US.UTF-8
export LC_ALL=en_US.UTF-8
export LANG=en_US.UTF-8
export LC_TYPE=en_US.UTF-8

# Fix so line drawing characters are shown correctly in Putty on Windows. See #744.
export NCURSES_NO_UTF8_ACS=1

# Handle profile selection before anything else
select_profile "$@"

# if encryption-at-rest is enabled, make sure the drive is mounted
ehdd/mount.sh

# Recall the last settings used if we're running this a second time.
if [ -f /etc/mailinabox.conf ]; then
	# Check if profile matches
	EXISTING_PROFILE=$(grep "^INSTALL_PROFILE=" /etc/mailinabox.conf 2>/dev/null | cut -d'=' -f2)
	if [ -n "$EXISTING_PROFILE" ] && [ "$EXISTING_PROFILE" != "$INSTALL_PROFILE" ]; then
		echo ""
		echo "WARNING: Existing installation uses profile '$EXISTING_PROFILE'"
		echo "         but you selected profile '$INSTALL_PROFILE'"
		echo ""
		echo "Changing profiles on an existing installation is not supported."
		echo "Please use the same profile or start with a fresh system."
		echo ""
		exit 1
	fi

	# Run any system migrations before proceeding. Since this is a second run,
	# we assume we have Python already installed.
	setup/migrate.py --migrate || exit 1

	# Load the old .conf file to get existing configuration options loaded
	# into variables with a DEFAULT_ prefix.
	cat /etc/mailinabox.conf | sed s/^/DEFAULT_/ > /tmp/mailinabox.prev.conf
	source /tmp/mailinabox.prev.conf
	rm -f /tmp/mailinabox.prev.conf
else
	FIRST_TIME_SETUP=1
fi

# Put a start script in a global location. We tell the user to run 'mailinabox'
# in the first dialog prompt, so we should do this before that starts.
cat > /usr/local/bin/mailinabox << EOF;
#!/bin/bash
cd $PWD
source \$(source ehdd/ehdd_funcs.sh; if hdd_exists; then echo 'ehdd/start-encrypted.sh'; else echo 'setup/start.sh'; fi)
EOF
chmod +x /usr/local/bin/mailinabox

# Ask the user for the PRIMARY_HOSTNAME, PUBLIC_IP, and PUBLIC_IPV6,
# if values have not already been set in environment variables. When running
# non-interactively, be sure to set values for all! Also sets STORAGE_USER and
# STORAGE_ROOT.
source setup/questions.sh

# Run some network checks to make sure setup on this machine makes sense.
# Skip on existing installs since we don't want this to block the ability to
# upgrade, and these checks are also in the control panel status checks.
if [ -z "${DEFAULT_PRIMARY_HOSTNAME:-}" ]; then
if [ -z "${SKIP_NETWORK_CHECKS:-}" ]; then
	source setup/network-checks.sh
fi
fi

# Create the STORAGE_USER and STORAGE_ROOT directory if they don't already exist.
#
# Set the directory and all of its parent directories' permissions to world
# readable since it holds files owned by different processes.
#
# If the STORAGE_ROOT is missing the mailinabox.version file that lists a
# migration (schema) number for the files stored there, assume this is a fresh
# installation to that directory and write the file to contain the current
# migration number for this version of Mail-in-a-Box.
if ! id -u "$STORAGE_USER" >/dev/null 2>&1; then
	useradd -m "$STORAGE_USER"
	# default permissions for new home directories in jammy (ubuntu
	# 22) changed from 0755 to 0750. openldap (slapd.service) runs
	# under its own user account (openldap) and requires access to
	# STORAGE_ROOT
	chmod o+x "$STORAGE_ROOT"
fi
if [ ! -d "$STORAGE_ROOT" ]; then
	mkdir -p "$STORAGE_ROOT"
fi
f=$STORAGE_ROOT
while [[ $f != / ]]; do chmod a+rx "$f"; f=$(dirname "$f"); done;
if [ ! -f "$STORAGE_ROOT/mailinabox-ldap.version" ]; then
	setup/migrate.py --current > "$STORAGE_ROOT/mailinabox-ldap.version"
	chown "$STORAGE_USER:$STORAGE_USER" "$STORAGE_ROOT/mailinabox-ldap.version"
fi

# normalize the directory path for setup mods
LOCAL_MODS_DIR="$(realpath -m "${LOCAL_MODS_DIR:-${DEFAULT_LOCAL_MODS_DIR:-local}}")"

# Configure profile features before writing config
configure_profile_features

# Validate profile configuration (e.g., external LDAP for mail-only)
validate_profile_config || exit 1

# Print profile summary
print_profile_summary

# Save the global options in /etc/mailinabox.conf so that standalone
# tools know where to look for data. The default MTA_STS_MODE setting
# is blank unless set by an environment variable, but see web.sh for
# how that is interpreted.
cat > /etc/mailinabox.conf << EOF;
STORAGE_USER=$STORAGE_USER
STORAGE_ROOT=$STORAGE_ROOT
PRIMARY_HOSTNAME=$PRIMARY_HOSTNAME
PUBLIC_IP=$PUBLIC_IP
PUBLIC_IPV6=$PUBLIC_IPV6
PRIVATE_IP=$PRIVATE_IP
PRIVATE_IPV6=$PRIVATE_IPV6
MTA_STS_MODE=${DEFAULT_MTA_STS_MODE:-enforce}
LOCAL_MODS_DIR=$LOCAL_MODS_DIR
INSTALL_PROFILE=$INSTALL_PROFILE
FEATURE_MAIL=$FEATURE_MAIL
FEATURE_WEBMAIL=$FEATURE_WEBMAIL
FEATURE_ZPUSH=$FEATURE_ZPUSH
FEATURE_NEXTCLOUD=${FEATURE_NEXTCLOUD:-true}
FEATURE_MUNIN=${FEATURE_MUNIN:-true}
FEATURE_DNS=$FEATURE_DNS
FEATURE_LDAP=$FEATURE_LDAP
FEATURE_LDAP_LOCAL=$FEATURE_LDAP_LOCAL
FEATURE_MANAGEMENT=$FEATURE_MANAGEMENT
EOF

# Run profile-specific setup
case "$INSTALL_PROFILE" in
    ldap-only)
        source setup/profiles/ldap-only.sh
        run_ldap_only_setup
        ;;
    mail-only)
        source setup/profiles/mail-only.sh
        run_mail_only_setup
        ;;
    full)
        source setup/profiles/full.sh
        run_full_setup
        
        # Wait for the management daemon to start...
        wait_for_management_daemon progress forever

        # ...and then have it write the DNS and nginx configuration files and start those
        # services.
        tools/dns_update
        tools/web_update

        # Give fail2ban another restart. The log files may not all have been present when
        # fail2ban was first configured, but they should exist now.
        restart_service fail2ban

        # Allow user to run mods after the complete setup finishes
        # This script is run with source so that the script has
        # access to all variables.
        for file in "${LOCAL_MODS_DIR}"/post-install*.sh; do
            [ -e "$file" ] && source "$file"
        done
        ;;
esac

# Done.
echo
echo "-----------------------------------------------"
echo
echo "Your Mail-in-a-Box ($INSTALL_PROFILE profile) is running."
echo
if [ "$INSTALL_PROFILE" = "ldap-only" ]; then
    echo "LDAP Admin interface: https://$PRIMARY_HOSTNAME/"
    echo ""
    echo "Export credentials for mail servers:"
    echo "  sudo /usr/local/bin/export-ldap-credentials"
elif [ "$INSTALL_PROFILE" = "mail-only" ]; then
    echo "Webmail:        https://$PRIMARY_HOSTNAME/mail/"
    echo "Admin Panel:    https://$PRIMARY_HOSTNAME/admin/"
    echo ""
    echo "Test LDAP connection:"
    echo "  sudo /usr/local/bin/test-ldap-connection"
else
    echo "Webmail:        https://$PRIMARY_HOSTNAME/mail/"
    echo "Admin Panel:    https://$PRIMARY_HOSTNAME/admin/"
fi
echo
echo "-----------------------------------------------"
