#!/bin/sh

###############################################################################
# kPBR (kozian Policy Based Routing) Update Script for OpenWrt
# Version: 1.1
# Description: Automated update script with validation and rollback support
###############################################################################

set -e  # Exit on error

# Configuration
KPBR_CHANNEL=${KPBR_CHANNEL-main}
case "$KPBR_CHANNEL" in
    main|dev) ;;
    *)
        echo "[kPBR] ERROR: KPBR_CHANNEL must be main or dev" >&2
        exit 1
        ;;
esac
REPO_URL="https://raw.githubusercontent.com/kozian/kpbr/refs/heads/${KPBR_CHANNEL}"
NFTSET_PATH="/etc/dnsmasq.d/nftset.conf"
CIDR_PATH="/etc/nftables.d/vpn-cidrs.lst"
WAN_CIDR_PATH="/etc/nftables.d/wan-cidrs.lst"
DNS_PATH="/etc/dnsmasq.d/dns-servers.conf"
NFTSET_FILE=$(basename "$NFTSET_PATH")
CIDR_FILE=$(basename "$CIDR_PATH")
WAN_CIDR_FILE=$(basename "$WAN_CIDR_PATH")
DNS_FILE=$(basename "$DNS_PATH")
LOG_FILE="/var/log/kpbr-update.log"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")

# Backup file names
DNSMASQ_BACKUP_DIR="/etc/dnsmasq.d/backups"
NFTABLES_BACKUP_DIR="/etc/nftables.d/backups"
NFTSET_BACKUP="${DNSMASQ_BACKUP_DIR}/${NFTSET_FILE}_${TIMESTAMP}.bak"
CIDR_BACKUP="${NFTABLES_BACKUP_DIR}/${CIDR_FILE}_${TIMESTAMP}.bak"
WAN_CIDR_BACKUP="${NFTABLES_BACKUP_DIR}/${WAN_CIDR_FILE}_${TIMESTAMP}.bak"
DNS_BACKUP="${DNSMASQ_BACKUP_DIR}/${DNS_FILE}_${TIMESTAMP}.bak"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

###############################################################################
# Helper Functions
###############################################################################

log_to_file() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
}

log_info() {
    local msg="[INFO] $1"
    echo -e "${GREEN}${msg}${NC}"
    log_to_file "$msg"
}

log_error() {
    local msg="[ERROR] $1"
    echo -e "${RED}${msg}${NC}"
    log_to_file "$msg"
}

log_warning() {
    local msg="[WARNING] $1"
    echo -e "${YELLOW}${msg}${NC}"
    log_to_file "$msg"
}

###############################################################################
# Pre-flight checks
###############################################################################

preflight_checks() {
    #log_info "Starting pre-flight checks..."

    # Check if running as root
    if [ "$(id -u)" -ne 0 ]; then
        log_error "This script must be run as root"
        exit 1
    fi

    # Check if kPBR is installed
    if [ ! -f "$NFTSET_PATH" ] || [ ! -f "$CIDR_PATH" ] || [ ! -f "$DNS_PATH" ]; then
        log_error "kPBR does not appear to be installed. Please run install-kpbr.sh first"
        exit 1
    fi

    # Create log file if it doesn't exist
    touch "$LOG_FILE"

    #log_info "Pre-flight checks passed"
}

###############################################################################
# Download new versions
###############################################################################

download_files() {
    #log_info "Downloading new versions from repository..."

    # Download nftset.conf
    log_info "Downloading ${REPO_URL}${NFTSET_PATH}"
    if ! wget -q -O "/tmp/${NFTSET_FILE}.new" "${REPO_URL}${NFTSET_PATH}"; then
        log_error "Failed to download ${NFTSET_FILE}"
        return 1
    fi

    # Download vpn-cidrs.lst
    log_info "Downloading ${REPO_URL}${CIDR_PATH}"
    if ! wget -q -O "/tmp/${CIDR_FILE}.new" "${REPO_URL}${CIDR_PATH}"; then
        log_error "Failed to download ${CIDR_FILE}"
        return 1
    fi

    # Download wan-cidrs.lst
    log_info "Downloading ${REPO_URL}${WAN_CIDR_PATH}"
    if ! wget -q -O "/tmp/${WAN_CIDR_FILE}.new" "${REPO_URL}${WAN_CIDR_PATH}"; then
        log_error "Failed to download ${WAN_CIDR_FILE}"
        return 1
    fi

    # Download dns-servers.conf
    log_info "Downloading ${REPO_URL}${DNS_PATH}"
    if ! wget -q -O "/tmp/${DNS_FILE}.new" "${REPO_URL}${DNS_PATH}"; then
        log_error "Failed to download ${DNS_FILE}"
        return 1
    fi

    log_info "Files downloaded successfully"
    return 0
}

###############################################################################
# Validate versions are different
###############################################################################

check_differences() {
    #log_info "Checking for differences..."

    local has_changes=0

    # Compare nftset.conf
    if ! cmp -s "$NFTSET_PATH" "/tmp/${NFTSET_FILE}.new"; then
        log_info "Changes detected in ${NFTSET_FILE}"
        has_changes=1
    else
        log_info "No changes in ${NFTSET_FILE}"
    fi

    # Compare vpn-cidrs.lst
    if ! cmp -s "$CIDR_PATH" "/tmp/${CIDR_FILE}.new"; then
        log_info "Changes detected in ${CIDR_FILE}"
        has_changes=1
    else
        log_info "No changes in ${CIDR_FILE}"
    fi

    # Compare wan-cidrs.lst
    if ! cmp -s "$WAN_CIDR_PATH" "/tmp/${WAN_CIDR_FILE}.new"; then
        log_info "Changes detected in ${WAN_CIDR_FILE}"
        has_changes=1
    else
        log_info "No changes in ${WAN_CIDR_FILE}"
    fi

    # Compare dns-servers.conf
    if ! cmp -s "$DNS_PATH" "/tmp/${DNS_FILE}.new"; then
        log_info "Changes detected in ${DNS_FILE}"
        has_changes=1
    else
        log_info "No changes in ${DNS_FILE}"
    fi

    if [ $has_changes -eq 0 ]; then
        log_info "All files are up to date."
        cleanup_temp_files
        exit 0
    fi

    return 0
}

###############################################################################
# Create backups
###############################################################################

create_backups() {
    for backup_dir in "$DNSMASQ_BACKUP_DIR" "$NFTABLES_BACKUP_DIR"; do
        if ! mkdir -p "$backup_dir"; then
            log_error "Failed to create backup directory: ${backup_dir}"
            return 1
        fi
    done

    # Backup nftset.conf
    if ! cp "$NFTSET_PATH" "$NFTSET_BACKUP"; then
        log_error "Failed to backup ${NFTSET_FILE}"
        return 1
    fi
    log_info "Backed up to ${NFTSET_BACKUP}"

    # Backup vpn-cidrs.lst
    if ! cp "$CIDR_PATH" "$CIDR_BACKUP"; then
        log_error "Failed to backup ${CIDR_FILE}"
        return 1
    fi
    log_info "Backed up to ${CIDR_BACKUP}"

    # Backup wan-cidrs.lst
    if [ -f "$WAN_CIDR_PATH" ]; then
        if ! cp "$WAN_CIDR_PATH" "$WAN_CIDR_BACKUP"; then
            log_error "Failed to backup ${WAN_CIDR_FILE}"
            return 1
        fi
        log_info "Backed up to ${WAN_CIDR_BACKUP}"
    else
        WAN_CIDR_BACKUP=""
    fi

    # Backup dns-servers.conf
    if ! cp "$DNS_PATH" "$DNS_BACKUP"; then
        log_error "Failed to backup ${DNS_FILE}"
        return 1
    fi
    log_info "Backed up to ${DNS_BACKUP}"

    # Keep only last 5 backups for each file
    cleanup_old_backups

    return 0
}

###############################################################################
# Cleanup old backups
###############################################################################

cleanup_old_backups() {
    log_info "Cleaning old backups (keeping last 5 for each file)..."

    # Cleanup old nftset.conf backups
    ls -t "${DNSMASQ_BACKUP_DIR}/${NFTSET_FILE}_"*.bak 2>/dev/null | tail -n +6 | while read old_backup; do
        rm -f "$old_backup"
        log_info "Removed old backup: ${old_backup}"
    done

    # Cleanup old vpn-cidrs.lst backups
    ls -t "${NFTABLES_BACKUP_DIR}/${CIDR_FILE}_"*.bak 2>/dev/null | tail -n +6 | while read old_backup; do
        rm -f "$old_backup"
        log_info "Removed old backup: ${old_backup}"
    done

    # Cleanup old wan-cidrs.lst backups
    ls -t "${NFTABLES_BACKUP_DIR}/${WAN_CIDR_FILE}_"*.bak 2>/dev/null | tail -n +6 | while read old_backup; do
        rm -f "$old_backup"
        log_info "Removed old backup: ${old_backup}"
    done

    # Cleanup old dns-servers.conf backups
    ls -t "${DNSMASQ_BACKUP_DIR}/${DNS_FILE}_"*.bak 2>/dev/null | tail -n +6 | while read old_backup; do
        rm -f "$old_backup"
        log_info "Removed old backup: ${old_backup}"
    done
}

###############################################################################
# Update files
###############################################################################

update_files() {
    log_info "Updating configuration files..."

    # Update nftset.conf
    if ! cp "/tmp/${NFTSET_FILE}.new" "$NFTSET_PATH"; then
        log_error "Failed to update ${NFTSET_FILE}"
        return 1
    fi
    log_info "Updated ${NFTSET_PATH}"

    # Update vpn-cidrs.lst
    if ! cp "/tmp/${CIDR_FILE}.new" "$CIDR_PATH"; then
        log_error "Failed to update ${CIDR_FILE}"
        return 1
    fi
    log_info "Updated ${CIDR_PATH}"

    # Update wan-cidrs.lst
    if ! cp "/tmp/${WAN_CIDR_FILE}.new" "$WAN_CIDR_PATH"; then
        log_error "Failed to update ${WAN_CIDR_FILE}"
        return 1
    fi
    log_info "Updated ${WAN_CIDR_PATH}"

    # Update dns-servers.conf
    if ! cp "/tmp/${DNS_FILE}.new" "$DNS_PATH"; then
        log_error "Failed to update ${DNS_FILE}"
        return 1
    fi
    log_info "Updated ${DNS_PATH}"

    return 0
}

###############################################################################
# Validate installation
###############################################################################

validate_installation() {
    log_info "Validating installation..."

    # Test dnsmasq configuration
    log_info "Testing dnsmasq configuration..."
    if ! dnsmasq --test 2>&1 | tee -a "$LOG_FILE"; then
        log_error "dnsmasq configuration test failed"
        return 1
    fi
    log_info "dnsmasq configuration is valid"

    log_info "Testing dnsmasq configuration for ${NFTSET_PATH}..."
    if ! dnsmasq --test --conf-file=${NFTSET_PATH} 2>&1 | tee -a "$LOG_FILE"; then
        log_error "dnsmasq ${NFTSET_PATH} test failed"
        return 1
    fi
    log_info "dnsmasq ${NFTSET_PATH} is valid"

    log_info "Testing dnsmasq configuration for ${DNS_PATH}..."
    if ! dnsmasq --test --conf-file=${DNS_PATH} 2>&1 | tee -a "$LOG_FILE"; then
        log_error "dnsmasq ${DNS_PATH} test failed"
        return 1
    fi
    log_info "dnsmasq ${DNS_PATH} is valid"

    # Restart dnsmasq
    log_info "Restarting dnsmasq..."
    if ! /etc/init.d/dnsmasq restart 2>&1 | tee -a "$LOG_FILE"; then
        log_error "Failed to restart dnsmasq"
        return 1
    fi
    log_info "dnsmasq restarted successfully"

    # Test firewall.user script
    log_info "Testing firewall.user script..."
    if [ ! -f /etc/firewall.user ]; then
        log_error "/etc/firewall.user does not exist"
        return 1
    fi

    if [ ! -x /etc/firewall.user ]; then
        log_error "/etc/firewall.user is not executable"
        return 1
    fi

    # Execute firewall.user
    log_info "Executing firewall.user..."
    if ! /etc/firewall.user 2>&1 | tee -a "$LOG_FILE"; then
        log_error "firewall.user execution failed"
        return 1
    fi
    log_info "firewall.user executed successfully"

    log_info "Validation completed successfully"
    return 0
}

###############################################################################
# Rollback on error
###############################################################################

rollback() {
    log_error "Rolling back to previous version..."

    # Restore nftset.conf
    if [ -f "$NFTSET_BACKUP" ]; then
        cp "$NFTSET_BACKUP" "$NFTSET_PATH"
        log_info "Restored ${NFTSET_FILE}"
    fi

    # Restore vpn-cidrs.lst
    if [ -f "$CIDR_BACKUP" ]; then
        cp "$CIDR_BACKUP" "$CIDR_PATH"
        log_info "Restored ${CIDR_FILE}"
    fi

    # Restore wan-cidrs.lst
    if [ -f "$WAN_CIDR_BACKUP" ]; then
        cp "$WAN_CIDR_BACKUP" "$WAN_CIDR_PATH"
        log_info "Restored ${WAN_CIDR_FILE}"
    elif [ -z "$WAN_CIDR_BACKUP" ]; then
        rm -f "$WAN_CIDR_PATH"
    fi

    # Restore dns-servers.conf
    if [ -f "$DNS_BACKUP" ]; then
        cp "$DNS_BACKUP" "$DNS_PATH"
        log_info "Restored ${DNS_FILE}"
    fi

    # Restart services
    log_info "Restarting dnsmasq after rollback..."
    /etc/init.d/dnsmasq restart

    log_info "Executing firewall.user after rollback..."
    /etc/firewall.user

    log_error "Rollback completed. System restored to previous state."
}

###############################################################################
# Cleanup
###############################################################################

cleanup_temp_files() {
    log_info "Cleaning up temporary files..."
    rm -f "/tmp/${NFTSET_FILE}.new"
    rm -f "/tmp/${CIDR_FILE}.new"
    rm -f "/tmp/${WAN_CIDR_FILE}.new"
    rm -f "/tmp/${DNS_FILE}.new"
}

###############################################################################
# Main Update Flow
###############################################################################

main() {
    echo "kPBR Update Script for OpenWrt"

    # Run pre-flight checks
    if ! preflight_checks; then
        log_error "Pre-flight checks failed"
        exit 1
    fi

    # Download new files
    if ! download_files; then
        log_error "Download failed"
        cleanup_temp_files
        exit 1
    fi

    # Check for differences
    check_differences

    # Create backups
    if ! create_backups; then
        log_error "Backup creation failed"
        cleanup_temp_files
        exit 1
    fi

    # Update files
    if ! update_files; then
        log_error "File update failed"
        rollback
        cleanup_temp_files
        exit 1
    fi

    # Validate installation
    if ! validate_installation; then
        log_error "Validation failed"
        rollback
        cleanup_temp_files
        exit 1
    fi

    # Cleanup
    cleanup_temp_files

    log_info "Update completed successfully!"
    log_info "Log file: ${LOG_FILE}"
}

# Run main function
main
