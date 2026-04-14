#!/bin/bash
set -e

# Mooncake etcd Certificate Expiry Checker
# This script checks certificate expiration dates and sends warnings

# Configuration
CERT_DIR="${CERT_DIR:-./certs}"
CLIENT_CERT="${CERT_DIR}/client.pem"
CA_CERT="${CERT_DIR}/ca.pem"
WARNING_DAYS="${WARNING_DAYS:-30}"  # Warn if certificate expires within this many days

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "=================================="
echo "Mooncake Certificate Expiry Check"
echo "=================================="
echo ""

# Function to check certificate expiry
check_cert_expiry() {
    local cert_file="$1"
    local cert_name="$2"

    if [ ! -f "${cert_file}" ]; then
        echo -e "${RED}✗ ${cert_name} not found: ${cert_file}${NC}"
        return 1
    fi

    # Get expiry date
    local expiry_date=$(openssl x509 -in "${cert_file}" -noout -enddate | cut -d= -f2)
    local expiry_epoch=$(date -d "${expiry_date}" +%s)
    local current_epoch=$(date +%s)
    local days_until_expiry=$(( ($expiry_epoch - $current_epoch) / 86400 ))

    echo -e "${GREEN}✓ ${cert_name}:${NC}"
    echo "  File: ${cert_file}"
    echo "  Expires: ${expiry_date}"
    echo "  Days until expiry: ${days_until_expiry}"

    if [ ${days_until_expiry} -lt 0 ]; then
        echo -e "${RED}  ✗ CERTIFICATE EXPIRED!${NC}"
        return 1
    elif [ ${days_until_expiry} -lt ${WARNING_DAYS} ]; then
        echo -e "${YELLOW}  ⚠ WARNING: Certificate expires in ${days_until_expiry} days!${NC}"
        return 1
    else
        echo -e "${GREEN}  ✓ Certificate is valid${NC}"
        return 0
    fi
}

# Function to check certificate file permissions
check_cert_permissions() {
    local cert_file="$1"
    local cert_name="$2"

    if [ ! -f "${cert_file}" ]; then
        return 0
    fi

    local perms=$(stat -c %a "${cert_file}" 2>/dev/null || stat -f %A "${cert_file}" 2>/dev/null)
    echo "  Permissions: ${perms}"

    # Check if it's a private key
    if [[ "${cert_file}" == *"key"* ]]; then
        if [ "${perms}" != "600" ] && [ "${perms}" != "400" ]; then
            echo -e "${YELLOW}  ⚠ WARNING: Private key should have permissions 600 or 400${NC}"
            return 1
        fi
    fi

    return 0
}

# Main function
main() {
    local exit_code=0

    # Check if openssl is available
    if ! command -v openssl &> /dev/null; then
        echo -e "${RED}Error: openssl is not installed${NC}"
        exit 1
    fi

    # Check CA certificate
    echo "Checking CA certificate..."
    check_cert_expiry "${CA_CERT}" "CA Certificate" || exit_code=$?
    check_cert_permissions "${CA_CERT}" "CA Certificate"
    echo ""

    # Check client certificate
    echo "Checking client certificate..."
    check_cert_expiry "${CLIENT_CERT}" "Client Certificate" || exit_code=$?
    check_cert_permissions "${CLIENT_CERT}" "Client Certificate"
    echo ""

    # Summary
    if [ ${exit_code} -eq 0 ]; then
        echo -e "${GREEN}==================================${NC}"
        echo -e "${GREEN}All certificates are valid and secure!${NC}"
        echo -e "${GREEN}==================================${NC}"
    else
        echo -e "${RED}==================================${NC}"
        echo -e "${RED}Certificate issues detected!${NC}"
        echo -e "${RED}==================================${NC}"
        echo ""
        echo "Actions required:"
        echo "1. Renew expired certificates using: scripts/generate_etcd_certs.sh"
        echo "2. Fix file permissions using: chmod 600 certs/*key.pem"
        echo "3. Update deployed certificates in production"
    fi

    exit ${exit_code}
}

# Run main function
main "$@"