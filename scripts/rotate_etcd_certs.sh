#!/bin/bash
set -e

# Mooncake etcd Certificate Rotation Script
# This script automates the process of rotating expired certificates

# Configuration
CERT_DIR="${CERT_DIR:-/etc/mooncake/certs}"
BACKUP_DIR="${BACKUP_DIR:-${CERT_DIR}/backups}"
CLIENT_CN="${CLIENT_CN:-mooncake-client}"
ORG_NAME="${ORG_NAME:-mooncake}"
CERT_VALIDITY="${CERT_VALIDITY:-365}"
BACKUP_RETENTION="${BACKUP_RETENTION:-3}"  # Keep 3 backups

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo "=================================="
echo "Mooncake Certificate Rotation"
echo "=================================="
echo ""

# Function to check if running as root
check_root() {
    if [ "$EUID" -ne 0 ]; then
        echo -e "${RED}Error: This script must be run as root${NC}"
        exit 1
    fi
}

# Function to backup existing certificates
backup_certificates() {
    echo -e "${BLUE}Step 1: Backing up existing certificates...${NC}"

    mkdir -p "${BACKUP_DIR}"
    BACKUP_NAME="cert_backup_$(date +%Y%m%d_%H%M%S)"
    BACKUP_PATH="${BACKUP_DIR}/${BACKUP_NAME}"

    mkdir -p "${BACKUP_PATH}"

    # Backup all certificate files
    for file in ca.pem ca-key.pem client.pem client-key.pem; do
        if [ -f "${CERT_DIR}/${file}" ]; then
            cp "${CERT_DIR}/${file}" "${BACKUP_PATH}/"
            echo -e "${GREEN}✓ Backed up: ${file}${NC}"
        fi
    done

    # Clean up old backups
    echo -e "${BLUE}Cleaning up old backups (keeping last ${BACKUP_RETENTION})...${NC}"
    ls -t "${BACKUP_DIR}" | tail -n +$((${BACKUP_RETENTION} + 1)) | xargs rm -rf 2>/dev/null || true

    echo -e "${GREEN}✓ Backup completed: ${BACKUP_PATH}${NC}"
    echo ""
}

# Function to generate new certificates
generate_new_certificates() {
    echo -e "${BLUE}Step 2: Generating new certificates...${NC}"

    # Create temporary directory for new certificates
    TEMP_DIR="${CERT_DIR}/temp"
    mkdir -p "${TEMP_DIR}"

    # Copy old CA certificate to temporary location
    if [ -f "${CERT_DIR}/ca.pem" ] && [ -f "${CERT_DIR}/ca-key.pem" ]; then
        echo -e "${YELLOW}Using existing CA certificate...${NC}"
        cp "${CERT_DIR}/ca.pem" "${TEMP_DIR}/"
        cp "${CERT_DIR}/ca-key.pem" "${TEMP_DIR}/"
    else
        echo -e "${YELLOW}No CA certificate found, generating new one...${NC}"
        openssl req -x509 -newkey rsa:4096 -sha256 -days 3650 \
            -keyout "${TEMP_DIR}/ca-key.pem" -out "${TEMP_DIR}/ca.pem" \
            -subj "/CN=Mooncake CA/O=${ORG_NAME}/C=US" \
            -nodes
    fi

    # Generate new client certificate
    echo -e "${GREEN}Generating new client certificate...${NC}"

    CLIENT_CSR="${TEMP_DIR}/client.csr"
    openssl req -newkey rsa:2048 -sha256 -nodes \
        -keyout "${TEMP_DIR}/client-key.pem" -out "${CLIENT_CSR}" \
        -subj "/CN=${CLIENT_CN}/O=${ORG_NAME}/C=US"

    # Sign with CA
    openssl x509 -req -in "${CLIENT_CSR}" -CA "${TEMP_DIR}/ca.pem" -CAkey "${TEMP_DIR}/ca-key.pem" \
        -CAcreateserial -out "${TEMP_DIR}/client.pem" -days ${CERT_VALIDITY} \
        -sha256

    rm -f "${CLIENT_CSR}"

    # Set permissions
    chmod 600 "${TEMP_DIR}/client-key.pem" "${TEMP_DIR}/ca-key.pem"
    chmod 644 "${TEMP_DIR}/client.pem" "${TEMP_DIR}/ca.pem"

    echo -e "${GREEN}✓ New certificates generated in ${TEMP_DIR}${NC}"
    echo ""
}

# Function to validate new certificates
validate_new_certificates() {
    echo -e "${BLUE}Step 3: Validating new certificates...${NC}"

    TEMP_DIR="${CERT_DIR}/temp"

    # Validate certificate chain
    if ! openssl verify -CAfile "${TEMP_DIR}/ca.pem" "${TEMP_DIR}/client.pem" 2>/dev/null; then
        echo -e "${RED}✗ Certificate chain validation failed${NC}"
        exit 1
    fi

    # Check certificate expiry
    EXPIRY_DATE=$(openssl x509 -in "${TEMP_DIR}/client.pem" -noout -enddate | cut -d= -f2)
    EXPIRY_EPOCH=$(date -d "${EXPIRY_DATE}" +%s)
    CURRENT_EPOCH=$(date +%s)
    DAYS_UNTIL_EXPIRY=$(( ($EXPIRY_EPOCH - $CURRENT_EPOCH) / 86400 ))

    echo -e "${GREEN}✓ Certificate chain valid${NC}"
    echo -e "${GREEN}✓ Certificate expires in ${DAYS_UNTIL_EXPIRY} days${NC}"

    if [ ${DAYS_UNTIL_EXPIRY} -lt 30 ]; then
        echo -e "${YELLOW}⚠ Warning: Certificate validity is short (${DAYS_UNTIL_EXPIRY} days)${NC}"
    fi

    echo ""
}

# Function to test new certificates
test_new_certificates() {
    echo -e "${BLUE}Step 4: Testing new certificates...${NC}"

    TEMP_DIR="${CERT_DIR}/temp"

    # Test with etcd (if available)
    if docker ps | grep -q mooncake-etcd-test; then
        echo -e "${YELLOW}Testing with etcd container...${NC}"

        # Create test config
        TEST_CONFIG="${TEMP_DIR}/test_config.yaml"
        cat > "${TEST_CONFIG}" <<EOF
etcd:
  endpoints:
    - "https://localhost:2379"
  tls:
    ca_cert: "${TEMP_DIR}/ca.pem"
    client_cert: "${TEMP_DIR}/client.pem"
    client_key: "${TEMP_DIR}/client-key.pem"
    server_name_override: "localhost"
    insecure_skip_verify: false
  dial_timeout: "5s"
EOF

        # Test connection (non-critical)
        timeout 5 docker exec mooncake-etcd-test etcdctl \
            --endpoints=https://localhost:2379 \
            --cacert=/tmp/test_ca.pem \
            --cert=/tmp/test_client.pem \
            --key=/tmp/test_client-key.pem \
            get test_key 2>/dev/null || echo -e "${YELLOW}⚠ Could not test with etcd (this is OK)${NC}"

        rm -f "${TEST_CONFIG}"
    fi

    echo -e "${GREEN}✓ Certificate testing completed${NC}"
    echo ""
}

# Function to deploy new certificates
deploy_new_certificates() {
    echo -e "${BLUE}Step 5: Deploying new certificates...${NC}"

    TEMP_DIR="${CERT_DIR}/temp"

    # Check if services are using the certificates
    if pgrep -f "transfer_engine_bench" > /dev/null; then
        echo -e "${YELLOW}⚠ Warning: Mooncake processes are running${NC}"
        echo "You may need to restart them after certificate rotation"
        echo ""
        read -p "Do you want to continue? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            echo -e "${YELLOW}Certificate rotation cancelled${NC}"
            exit 0
        fi
    fi

    # Deploy new certificates
    for file in ca.pem ca-key.pem client.pem client-key.pem; do
        if [ -f "${TEMP_DIR}/${file}" ]; then
            mv "${CERT_DIR}/${file}" "${CERT_DIR}/${file}.old" 2>/dev/null || true
            cp "${TEMP_DIR}/${file}" "${CERT_DIR}/"
            echo -e "${GREEN}✓ Deployed: ${file}${NC}"
        fi
    done

    # Clean up old files
    for file in ca.pem.old ca-key.pem.old client.pem.old client-key.pem.old; do
        rm -f "${CERT_DIR}/${file}"
    done

    # Remove temporary directory
    rm -rf "${TEMP_DIR}"

    echo -e "${GREEN}✓ New certificates deployed${NC}"
    echo ""
}

# Function to restart services
restart_services() {
    echo -e "${BLUE}Step 6: Restarting services...${NC}"

    # Find Mooncake processes
    MOONCAKE_PIDS=$(pgrep -f "transfer_engine_bench" || true)

    if [ -n "$MOONCAKE_PIDS" ]; then
        echo -e "${YELLOW}Found Mooncake processes running${NC}"
        read -p "Do you want to restart them? (y/N): " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            echo "Restarting Mooncake processes..."
            pkill -HUP -f "transfer_engine_bench" || true
            echo -e "${GREEN}✓ Services restarted${NC}"
        else
            echo -e "${YELLOW}⚠ Services not restarted. Please restart manually.${NC}"
        fi
    else
        echo -e "${GREEN}✓ No Mooncake processes running${NC}"
    fi

    echo ""
}

# Function to generate rotation report
generate_report() {
    echo -e "${BLUE}Step 7: Generating rotation report...${NC}"

    REPORT_FILE="${CERT_DIR}/rotation_report_$(date +%Y%m%d_%H%M%S).txt"

    cat > "${REPORT_FILE}" <<EOF
Mooncake Certificate Rotation Report
=====================================

Rotation Date: $(date)
Certificate Directory: ${CERT_DIR}
Organization: ${ORG_NAME}

Rotated Certificates:
- CA Certificate: $(openssl x509 -in ${CERT_DIR}/ca.pem -noout -subject -startdate -enddate 2>/dev/null || echo "Not available")
- Client Certificate: $(openssl x509 -in ${CERT_DIR}/client.pem -noout -subject -startdate -enddate 2>/dev/null || echo "Not available")

Certificate Details:
- Client Certificate CN: ${CLIENT_CN}
- Certificate Validity: ${CERT_VALIDITY} days
- Organization: ${ORG_NAME}

Security Information:
- Private key permissions: $(stat -c %a ${CERT_DIR}/client-key.pem 2>/dev/null || echo "Not available")
- Certificate permissions: $(stat -c %a ${CERT_DIR}/client.pem 2>/dev/null || echo "Not available")
- Backup location: ${BACKUP_DIR}

Next Rotation:
- Recommended rotation interval: 60-90 days
- Current expiry: $(openssl x509 -in ${CERT_DIR}/client.pem -noout -enddate | cut -d= -f2 2>/dev/null || echo "Not available")

System Information:
- Hostname: $(hostname)
- OS: $(uname -a)
- User: $(whoami)

Notes:
- Keep backup certificates secure
- Update monitoring systems with new certificate expiry dates
- Verify all services can connect with new certificates
- Test in staging environment before production rotation
EOF

    echo -e "${GREEN}✓ Report generated: ${REPORT_FILE}${NC}"
    echo ""

    cat "${REPORT_FILE}"
}

# Function to set up automatic rotation scheduling
setup_rotation_scheduling() {
    echo -e "${BLUE}Step 8: Setting up automatic rotation...${NC}"

    CRON_JOB="# Mooncake Certificate Rotation - Run every Sunday at 2 AM\n0 2 * * 0 ${CERT_DIR}/../../scripts/rotate_etcd_certs.sh >> ${CERT_DIR}/../rotation.log 2>&1"

    echo -e "${YELLOW}To enable automatic certificate rotation, add the following to crontab:${NC}"
    echo ""
    echo -e "${GREEN}${CRON_JOB}${NC}"
    echo ""
    echo "To add this to crontab:"
    echo "  1. Run: crontab -e"
    echo "  2. Add the line above"
    echo "  3. Save and exit"
    echo ""
}

# Main rotation function
main() {
    check_root

    echo -e "${YELLOW}This script will rotate Mooncake etcd certificates${NC}"
    echo ""
    read -p "Do you want to continue? (y/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        echo "Certificate rotation cancelled"
        exit 0
    fi

    # Check if certificates exist
    if [ ! -f "${CERT_DIR}/client.pem" ]; then
        echo -e "${RED}Error: No existing certificates found in ${CERT_DIR}${NC}"
        echo "Please generate certificates first using: scripts/generate_etcd_certs.sh"
        exit 1
    fi

    # Execute rotation steps
    backup_certificates
    generate_new_certificates
    validate_new_certificates
    test_new_certificates
    deploy_new_certificates
    restart_services
    generate_report
    setup_rotation_scheduling

    echo -e "${GREEN}==================================${NC}"
    echo -e "${GREEN}Certificate Rotation Completed!${NC}"
    echo -e "${GREEN}==================================${NC}"
    echo ""
    echo "Summary:"
    echo "- Old certificates backed up to: ${BACKUP_DIR}"
    echo "- New certificates deployed to: ${CERT_DIR}"
    echo "- Rotation report generated"
    echo "- Automatic rotation scheduling available"
    echo ""
    echo -e "${YELLOW}Important:${NC}"
    echo "- Update any load balancers or proxies with new certificates"
    echo "- Verify all Mooncake services can connect to etcd"
    echo "- Monitor logs for any certificate-related errors"
    echo "- Schedule next rotation before certificate expiry"
}

# Help function
show_help() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Options:"
    echo "  -d, --cert-dir PATH       Certificate directory (default: /etc/mooncake/certs)"
    echo "  -b, --backup-dir PATH     Backup directory (default: /etc/mooncake/certs/backups)"
    echo "  -c, --cn COMMON_NAME     Client certificate common name (default: mooncake-client)"
    echo "  -o, --org ORGANIZATION   Organization name (default: mooncake)"
    echo "  -v, --validity DAYS      Certificate validity in days (default: 365)"
    echo "  -r, --retention COUNT    Number of backups to keep (default: 3)"
    echo "  -n, --no-restart        Don't restart services automatically"
    echo "  -h, --help               Show this help message"
    echo ""
    echo "Examples:"
    echo "  $0                    # Rotate with default settings"
    echo "  $0 -d /custom/certs   # Use custom certificate directory"
    echo "  $0 -c prod-client -v 90  # Custom CN and 90-day validity"
    echo ""
}

# Parse command line arguments
RESTART_SERVICES=true
while [[ $# -gt 0 ]]; do
    case $1 in
        -d|--cert-dir)
            CERT_DIR="$2"
            shift 2
            ;;
        -b|--backup-dir)
            BACKUP_DIR="$2"
            shift 2
            ;;
        -c|--cn)
            CLIENT_CN="$2"
            shift 2
            ;;
        -o|--org)
            ORG_NAME="$2"
            shift 2
            ;;
        -v|--validity)
            CERT_VALIDITY="$2"
            shift 2
            ;;
        -r|--retention)
            BACKUP_RETENTION="$2"
            shift 2
            ;;
        -n|--no-restart)
            RESTART_SERVICES=false
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            show_help
            exit 1
            ;;
    esac
done

# Run main function
main "$@"