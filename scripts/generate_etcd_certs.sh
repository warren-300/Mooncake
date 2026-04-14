#!/bin/bash
set -e

# Mooncake etcd TLS Certificate Generator
# This script generates CA and client certificates for etcd TLS authentication

# Configuration
CERT_DIR="${CERT_DIR:-./certs}"
CA_CERT="${CERT_DIR}/ca.pem"
CA_KEY="${CERT_DIR}/ca-key.pem"
CLIENT_CERT="${CERT_DIR}/client.pem"
CLIENT_KEY="${CERT_DIR}/client-key.pem"
CLIENT_CN="${CLIENT_CN:-mooncake-client}"
ORG_NAME="${ORG_NAME:-mooncake}"
CERT_VALIDITY="${CERT_VALIDITY:-365}"  # days

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo "=================================="
echo "Mooncake etcd Certificate Generator"
echo "=================================="
echo ""

# Create certificate directory
echo -e "${GREEN}Creating certificate directory: ${CERT_DIR}${NC}"
mkdir -p "${CERT_DIR}"

# Function to generate CA certificate
generate_ca_cert() {
    if [ -f "${CA_CERT}" ] && [ -f "${CA_KEY}" ]; then
        echo -e "${YELLOW}CA certificate already exists at: ${CA_CERT}${NC}"
        read -p "Do you want to regenerate it? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            return 0
        fi
        echo -e "${YELLOW}Removing existing CA certificates...${NC}"
        rm -f "${CA_CERT}" "${CA_KEY}"
    fi

    echo -e "${GREEN}Generating CA certificate...${NC}"
    openssl req -x509 -newkey rsa:4096 -sha256 -days 3650 \
        -keyout "${CA_KEY}" -out "${CA_CERT}" \
        -subj "/CN=Mooncake CA/O=${ORG_NAME}/C=US" \
        -nodes

    if [ $? -eq 0 ]; then
        echo -e "${GREEN}✓ CA certificate generated successfully${NC}"
    else
        echo -e "${RED}✗ Failed to generate CA certificate${NC}"
        exit 1
    fi
}

# Function to generate client certificate
generate_client_cert() {
    if [ -f "${CLIENT_CERT}" ] && [ -f "${CLIENT_KEY}" ]; then
        echo -e "${YELLOW}Client certificate already exists at: ${CLIENT_CERT}${NC}"
        read -p "Do you want to regenerate it? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            return 0
        fi
        echo -e "${YELLOW}Removing existing client certificates...${NC}"
        rm -f "${CLIENT_CERT}" "${CLIENT_KEY}"
    fi

    echo -e "${GREEN}Generating client certificate request...${NC}"
    CLIENT_CSR="${CERT_DIR}/client.csr"
    openssl req -newkey rsa:2048 -sha256 -nodes \
        -keyout "${CLIENT_KEY}" -out "${CLIENT_CSR}" \
        -subj "/CN=${CLIENT_CN}/O=${ORG_NAME}/C=US"

    echo -e "${GREEN}Signing client certificate with CA...${NC}"
    openssl x509 -req -in "${CLIENT_CSR}" -CA "${CA_CERT}" -CAkey "${CA_KEY}" \
        -CAcreateserial -out "${CLIENT_CERT}" -days ${CERT_VALIDITY} \
        -sha256

    # Clean up CSR file
    rm -f "${CLIENT_CSR}"

    if [ $? -eq 0 ]; then
        echo -e "${GREEN}✓ Client certificate generated successfully${NC}"
    else
        echo -e "${RED}✗ Failed to generate client certificate${NC}"
        exit 1
    fi
}

# Function to set proper file permissions
set_permissions() {
    echo -e "${GREEN}Setting file permissions...${NC}"
    chmod 600 "${CLIENT_KEY}" "${CA_KEY}"
    chmod 644 "${CLIENT_CERT}" "${CA_CERT}"
    echo -e "${GREEN}✓ File permissions set${NC}"
}

# Function to display certificate information
display_cert_info() {
    echo ""
    echo -e "${GREEN}Certificate Information:${NC}"
    echo "================================"

    echo -e "${YELLOW}CA Certificate:${NC}"
    openssl x509 -in "${CA_CERT}" -noout -subject -dates
    echo ""

    echo -e "${YELLOW}Client Certificate:${NC}"
    openssl x509 -in "${CLIENT_CERT}" -noout -subject -dates
    echo ""

    echo -e "${GREEN}Generated Files:${NC}"
    echo "================================"
    echo "CA Certificate:     ${CA_CERT}"
    echo "CA Key:            ${CA_KEY}"
    echo "Client Certificate: ${CLIENT_CERT}"
    echo "Client Key:        ${CLIENT_KEY}"
    echo ""

    # Check certificate expiration
    EXPIRY_DATE=$(openssl x509 -in "${CLIENT_CERT}" -noout -enddate | cut -d= -f2)
    echo -e "${GREEN}Certificate expires: ${EXPIRY_DATE}${NC}"
}

# Function to generate example configuration
generate_example_config() {
    local config_file="${CERT_DIR}/etcd_config.yaml.example"
    echo -e "${GREEN}Generating example configuration file...${NC}"

    cat > "${config_file}" <<EOF
# Mooncake etcd TLS Configuration Example
etcd:
  # etcd server endpoints (modify these to match your etcd cluster)
  endpoints:
    - "https://etcd1.example.com:2379"
    - "https://etcd2.example.com:2379"
    - "https://etcd3.example.com:2379"

  # TLS certificate configuration
  tls:
    # CA certificate (for server verification)
    ca_cert: "$(realpath ${CA_CERT})"

    # Client certificate (for client authentication)
    client_cert: "$(realpath ${CLIENT_CERT})"

    # Client private key (must be kept secure!)
    client_key: "$(realpath ${CLIENT_KEY})"

    # Server name override (optional, for SNI)
    server_name_override: "etcd.example.com"

    # Skip CA verification (ONLY for testing!)
    insecure_skip_verify: false

  # Connection timeout
  dial_timeout: "5s"

  # Request timeout
  request_timeout: "10s"
EOF

    echo -e "${GREEN}✓ Example configuration written to: ${config_file}${NC}"
}

# Main execution
main() {
    # Check if openssl is available
    if ! command -v openssl &> /dev/null; then
        echo -e "${RED}Error: openssl is not installed${NC}"
        exit 1
    fi

    # Generate certificates
    generate_ca_cert
    generate_client_cert
    set_permissions
    display_cert_info
    generate_example_config

    echo ""
    echo -e "${GREEN}==================================${NC}"
    echo -e "${GREEN}Certificate generation completed!${NC}"
    echo -e "${GREEN}==================================${NC}"
    echo ""
    echo "Next steps:"
    echo "1. Review the example configuration: ${CERT_DIR}/etcd_config.yaml.example"
    echo "2. Copy and modify it for your environment: cp ${CERT_DIR}/etcd_config.yaml.example /etc/mooncake/etcd_config.yaml"
    echo "3. Configure your etcd server with TLS enabled"
    echo "4. Test the connection with: transfer_engine_bench --metadata_server=config:///etc/mooncake/etcd_config.yaml"
    echo ""
    echo -e "${YELLOW}Security reminders:${NC}"
    echo "- Keep private keys (client-key.pem, ca-key.pem) secure!"
    echo "- Set appropriate file permissions (600 for keys)"
    echo "- Use strong passphrases if encrypting private keys"
    echo "- Rotate certificates before they expire"
}

# Run main function
main "$@"