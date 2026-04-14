#!/bin/bash
set -e

# Mooncake etcd Server TLS Setup Script
# This script configures etcd server with TLS certificates for secure connections

# Configuration
CERT_DIR="${CERT_DIR:-./etcd_server_certs}"
CA_CERT="${CERT_DIR}/ca.pem"
CA_KEY="${CERT_DIR}/ca-key.pem}"
SERVER_CERT="${CERT_DIR}/server.pem"
SERVER_KEY="${CERT_DIR}/server-key.pem}"
SERVER_CN="${SERVER_CN:-localhost}"
ORG_NAME="${ORG_NAME:-mooncake}"
CERT_VALIDITY="${CERT_VALIDITY:-365}"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "=================================="
echo "Mooncake etcd Server TLS Setup"
echo "=================================="
echo ""

# Check if openssl is available
if ! command -v openssl &> /dev/null; then
    echo -e "${RED}Error: openssl is not installed${NC}"
    exit 1
fi

# Check if docker is available
if ! command -v docker &> /dev/null; then
    echo -e "${YELLOW}Warning: docker is not installed. Docker is recommended for etcd deployment.${NC}"
fi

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

# Function to generate server certificate
generate_server_cert() {
    if [ -f "${SERVER_CERT}" ] && [ -f "${SERVER_KEY}" ]; then
        echo -e "${YELLOW}Server certificate already exists at: ${SERVER_CERT}${NC}"
        read -p "Do you want to regenerate it? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            return 0
        fi
        echo -e "${YELLOW}Removing existing server certificates...${NC}"
        rm -f "${SERVER_CERT}" "${SERVER_KEY}"
    fi

    echo -e "${GREEN}Generating server certificate request...${NC}"
    SERVER_CSR="${CERT_DIR}/server.csr"

    # Create server certificate config with SANs
    cat > "${CERT_DIR}/server.conf" <<EOF
[req]
default_bits = 2048
distinguished_name = req_distinguished_name
req_extensions = v3_req
prompt = no

[req_distinguished_name]
C = US
ST = State
L = City
O = ${ORG_NAME}
CN = ${SERVER_CN}

[v3_req]
keyUsage = keyEncipherment, dataEncipherment
extendedKeyUsage = serverAuth
subjectAltName = @alt_names

[alt_names]
DNS.1 = localhost
DNS.2 = *.localhost
DNS.3 = etcd1.example.com
DNS.4 = etcd2.example.com
DNS.5 = etcd3.example.com
IP.1 = 127.0.0.1
IP.2 = ::1
EOF

    # Generate server private key and CSR
    openssl req -newkey rsa:2048 -sha256 -nodes \
        -keyout "${SERVER_KEY}" -out "${SERVER_CSR}" \
        -config "${CERT_DIR}/server.conf"

    echo -e "${GREEN}Signing server certificate with CA...${NC}"
    openssl x509 -req -in "${SERVER_CSR}" -CA "${CA_CERT}" -CAkey "${CA_KEY}" \
        -CAcreateserial -out "${SERVER_CERT}" -days ${CERT_VALIDITY} \
        -sha256 -extfile "${CERT_DIR}/server.conf" -extensions v3_req

    # Clean up CSR file
    rm -f "${SERVER_CSR}" "${CERT_DIR}/server.conf"

    if [ $? -eq 0 ]; then
        echo -e "${GREEN}✓ Server certificate generated successfully${NC}"
    else
        echo -e "${RED}✗ Failed to generate server certificate${NC}"
        exit 1
    fi
}

# Function to set proper file permissions
set_permissions() {
    echo -e "${GREEN}Setting file permissions...${NC}"
    chmod 600 "${SERVER_KEY}" "${CA_KEY}"
    chmod 644 "${SERVER_CERT}" "${CA_CERT}"
    echo -e "${GREEN}✓ File permissions set${NC}"
}

# Function to display certificate information
display_cert_info() {
    echo ""
    echo -e "${GREEN}Server Certificate Information:${NC}"
    echo "================================"

    echo -e "${YELLOW}CA Certificate:${NC}"
    openssl x509 -in "${CA_CERT}" -noout -subject -dates
    echo ""

    echo -e "${YELLOW}Server Certificate:${NC}"
    openssl x509 -in "${SERVER_CERT}" -noout -subject -dates
    openssl x509 -in "${SERVER_CERT}" -noout -ext | grep -A 1 "Subject Alternative Name"
    echo ""

    echo -e "${GREEN}Generated Files:${NC}"
    echo "================================"
    echo "CA Certificate:     ${CA_CERT}"
    echo "CA Key:            ${CA_KEY}"
    echo "Server Certificate: ${SERVER_CERT}"
    echo "Server Key:        ${SERVER_KEY}"
    echo ""

    # Check certificate expiration
    EXPIRY_DATE=$(openssl x509 -in "${SERVER_CERT}" -noout -enddate | cut -d= -f2)
    echo -e "${GREEN}Certificate expires: ${EXPIRY_DATE}${NC}"
}

# Function to create etcd startup script
create_etcd_startup_script() {
    local startup_script="${CERT_DIR}/start_etcd_server.sh"
    echo -e "${GREEN}Creating etcd startup script...${NC}"

    cat > "${startup_script}" <<EOF
#!/bin/bash
set -e

# Mooncake etcd Server Startup Script
# This script starts an etcd server with TLS enabled

SCRIPT_DIR="\$(cd "\$(dirname "\${BASH_SOURCE[0]}")" && pwd")"
CERT_DIR="\${SCRIPT_DIR}"

# etcd configuration
ETCD_NAME="\${ETCD_NAME:-etcd1}"
DATA_DIR="\${DATA_DIR:-/tmp/etcd-data-\${ETCD_NAME}}"
LISTEN_CLIENT_URLS="\${LISTEN_CLIENT_URLS:-https://0.0.0.0:2379}"
ADVERTISE_CLIENT_URLS="\${ADVERTISE_CLIENT_URLS:-https://localhost:2379}"
LISTEN_PEER_URLS="\${LISTEN_PEER_URLS:-http://0.0.0.0:2380}"
INITIAL_ADVERTISE_PEER_URLS="\${INITIAL_ADVERTISE_PEER_URLS:-http://localhost:2380}"

echo "Starting etcd server with TLS..."
echo "Server Name: \${ETCD_NAME}"
echo "Data Directory: \${DATA_DIR}"
echo "Client URLs: \${LISTEN_CLIENT_URLS}"
echo ""

# Create data directory if it doesn't exist
mkdir -p "\${DATA_DIR}"

# Start etcd with TLS
docker run -d \\
  --name "\${ETCD_NAME}" \\
  --network host \\
  -v "\${CERT_DIR}/ca.pem:/etc/etcd/ca.pem:ro" \\
  -v "\${CERT_DIR}/server.pem:/etc/etcd/server.pem:ro" \\
  -v "\${CERT_DIR}/server-key.pem:/etc/etcd/server-key.pem:ro" \\
  -v "\${DATA_DIR}:/etcd-data" \\
  quay.io/coreos/etcd:v3.5.29 \\
  /usr/local/bin/etcd \\
  --name="\${ETCD_NAME}" \\
  --data-dir=/etcd-data \\
  --listen-client-urls="\${LISTEN_CLIENT_URLS}" \\
  --advertise-client-urls="\${ADVERTISE_CLIENT_URLS}" \\
  --listen-peer-urls="\${LISTEN_PEER_URLS}" \\
  --initial-advertise-peer-urls="\${INITIAL_ADVERTISE_PEER_URLS}" \\
  --initial-cluster=" \${ETCD_NAME}= \${INITIAL_ADVERTISE_PEER_URLS}" \\
  --initial-cluster-token="mooncake-etcd-cluster" \\
  --initial-cluster-state="new" \\
  --client-cert-auth \\
  --trusted-ca-file=/etc/etcd/ca.pem \\
  --cert-file=/etc/etcd/server.pem \\
  --key-file=/etc/etcd/server-key.pem \\
  --log-package-levels=etcdserver=info

echo "etcd server started successfully!"
echo ""
echo "To check logs: docker logs \${ETCD_NAME}"
echo "To stop server: docker stop \${ETCD_NAME}"
echo "To remove server: docker rm -v \${ETCD_NAME}"
EOF

    chmod +x "${startup_script}"
    echo -e "${GREEN}✓ Startup script created: ${startup_script}${NC}"
}

# Function to create etcd cluster configuration
create_cluster_config() {
    local cluster_config="${CERT_DIR}/etcd_cluster.yaml"
    echo -e "${GREEN}Creating etcd cluster configuration...${NC}"

    cat > "${cluster_config}" <<EOF
# Mooncake etcd Cluster Configuration
# This file shows how to configure a 3-node etcd cluster with TLS

# Node 1 configuration
NODE1_NAME="etcd1"
NODE1_DATA_DIR="/var/lib/etcd/node1"
NODE1_CLIENT_URLS="https://etcd1.example.com:2379"
NODE1_PEER_URLS="http://etcd1.example.com:2380"

# Node 2 configuration
NODE2_NAME="etcd2"
NODE2_DATA_DIR="/var/lib/etcd/node2"
NODE2_CLIENT_URLS="https://etcd2.example.com:2379"
NODE2_PEER_URLS="http://etcd2.example.com:2380"

# Node 3 configuration
NODE3_NAME="etcd3"
NODE3_DATA_DIR="/var/lib/etcd/node3"
NODE3_CLIENT_URLS="https://etcd3.example.com:2379"
NODE3_PEER_URLS="http://etcd3.example.com:2380"

# Cluster configuration
CLUSTER_TOKEN="mooncake-etcd-cluster"
INITIAL_CLUSTER="\${NODE1_NAME}= \${NODE1_PEER_URLS},\${NODE2_NAME}= \${NODE2_PEER_URLS},\${NODE3_NAME}= \${NODE3_PEER_URLS}"

echo "Example cluster startup commands:"
echo ""
echo "# Node 1:"
echo "docker run -d --name \${NODE1_NAME} --network host \\"
echo "  -v /path/to/certs:/etc/etcd:ro \\"
echo "  -v \${NODE1_DATA_DIR}:/etcd-data \\"
echo "  quay.io/coreos/etcd:v3.5.29 /usr/local/bin/etcd \\"
echo "  --name=\${NODE1_NAME} \\"
echo "  --data-dir=/etcd-data \\"
echo "  --listen-client-urls=https://0.0.0.0:2379 \\"
echo "  --advertise-client-urls=\${NODE1_CLIENT_URLS} \\"
echo "  --listen-peer-urls=\${NODE1_PEER_URLS} \\"
echo "  --initial-advertise-peer-urls=\${NODE1_PEER_URLS} \\"
echo "  --initial-cluster=\${INITIAL_CLUSTER} \\"
echo "  --initial-cluster-token=\${CLUSTER_TOKEN} \\"
echo "  --client-cert-auth \\"
echo "  --trusted-ca-file=/etc/etcd/ca.pem \\"
echo "  --cert-file=/etc/etcd/server.pem \\"
echo "  --key-file=/etc/etcd/server-key.pem"
echo ""
echo "# Repeat similar commands for Node 2 and Node 3"
EOF

    echo -e "${GREEN}✓ Cluster configuration created: ${cluster_config}${NC}"
}

# Function to create client authentication setup
create_client_auth_setup() {
    local auth_script="${CERT_DIR}/setup_etcd_auth.sh"
    echo -e "${GREEN}Creating client authentication setup script...${NC}"

    cat > "${auth_script}" <<EOF
#!/bin/bash
set -e

# Mooncake etcd Client Authentication Setup
# This script configures etcd user authentication (optional but recommended)

echo "Setting up etcd user authentication..."

# Check if etcd is running
if ! docker ps | grep -q mooncake-etcd-test; then
    echo "Error: etcd container is not running"
    echo "Please start etcd first"
    exit 1
fi

# Create Mooncake user
echo "Creating mooncake user..."
docker exec mooncake-etcd-test etcdctl user add mooncake:mooncake123
docker exec mooncake-etcd-test etcdctl role add mooncake-role
docker exec mooncake-etcd-test etcdctl role grant-permission mooncake-role --from=true --prefix=true readwrite mooncake/
docker exec mooncake-etcd-test etcdctl user grant-role mooncake mooncake-role

# Enable authentication
echo "Enabling authentication..."
docker exec mooncake-etcd-test etcdctl auth enable

echo ""
echo "etcd user authentication configured successfully!"
echo ""
echo "User credentials:"
echo "  Username: mooncake"
echo "  Password: mooncake123"
echo ""
echo "To test authentication:"
echo "  docker exec mooncake-etcd-test etcdctl --user=mooncake:mooncake123 get mooncake/"
echo ""
echo "Note: When authentication is enabled, update your Mooncake configuration"
echo "to include username and password in the connection string."
EOF

    chmod +x "${auth_script}"
    echo -e "${GREEN}✓ Auth setup script created: ${auth_script}${NC}"
}

# Function to create verification script
create_verification_script() {
    local verify_script="${CERT_DIR}/verify_etcd_tls.sh"
    echo -e "${GREEN}Creating TLS verification script...${NC}"

    cat > "${verify_script}" <<EOF
#!/bin/bash
set -e

# Mooncake etcd TLS Verification Script
# This script verifies that etcd TLS is configured correctly

CERT_DIR="\$(cd "\$(dirname "\${BASH_SOURCE[0]}")" && pwd")"
CA_CERT="\${CERT_DIR}/ca.pem"
SERVER_CERT="\${CERT_DIR}/server.pem"

echo "=================================="
echo "Mooncake etcd TLS Verification"
echo "=================================="
echo ""

# Check certificate files
echo "1. Checking certificate files..."
if [ ! -f "\${CA_CERT}" ]; then
    echo -e "✗ CA certificate not found: \${CA_CERT}"
    exit 1
fi
echo -e "✓ CA certificate found"

if [ ! -f "\${SERVER_CERT}" ]; then
    echo -e "✗ Server certificate not found: \${SERVER_CERT}"
    exit 1
fi
echo -e "✓ Server certificate found"

# Verify certificate chain
echo ""
echo "2. Verifying certificate chain..."
if openssl verify -CAfile "\${CA_CERT}" "\${SERVER_CERT}" 2>/dev/null; then
    echo -e "✓ Certificate chain is valid"
else
    echo -e "✗ Certificate chain verification failed"
    exit 1
fi

# Check certificate details
echo ""
echo "3. Checking certificate details..."
EXPIRY_DATE=\$(openssl x509 -in "\${SERVER_CERT}" -noout -enddate | cut -d= -f2)
EXPIRY_EPOCH=\$(date -d "\${EXPIRY_DATE}" +%s)
CURRENT_EPOCH=\$(date +%s)
DAYS_UNTIL_EXPIRY=\$(( (\${EXPIRY_EPOCH} - \${CURRENT_EPOCH}) / 86400 ))

echo "   Server certificate expires: \${EXPIRY_DATE}"
echo "   Days until expiry: \${DAYS_UNTIL_EXPIRY}"

if [ \${DAYS_UNTIL_EXPIRY} -lt 30 ]; then
    echo -e "⚠ WARNING: Certificate expires soon!"
fi

# Test TLS connection (if etcd is running)
echo ""
echo "4. Testing TLS connection..."
if docker ps | grep -q mooncake-etcd-test; then
    if echo | openssl s_client -connect localhost:2379 -CAfile "\${CA_CERT}" 2>/dev/null | grep -q "Verify return code: 0"; then
        echo -e "✓ TLS connection test passed"
    else
        echo -e "⚠ TLS connection test failed (etcd may not be properly configured)"
    fi
else
    echo "⊘ etcd container not running, skipping connection test"
fi

echo ""
echo "=================================="
echo "✓ TLS verification completed!"
echo "=================================="
EOF

    chmod +x "${verify_script}"
    echo -e "${GREEN}✓ Verification script created: ${verify_script}${NC}"
}

# Main execution
main() {
    # Generate certificates
    generate_ca_cert
    generate_server_cert
    set_permissions
    display_cert_info

    # Create helper scripts
    create_etcd_startup_script
    create_cluster_config
    create_client_auth_setup
    create_verification_script

    echo ""
    echo -e "${GREEN}==================================${NC}"
    echo -e "${GREEN}etcd Server TLS Setup Completed!${NC}"
    echo -e "${GREEN}==================================${NC}"
    echo ""
    echo "Next steps:"
    echo "1. Review generated certificates in: ${CERT_DIR}"
    echo "2. Test etcd startup: ${CERT_DIR}/start_etcd_server.sh"
    echo "3. Verify TLS configuration: ${CERT_DIR}/verify_etcd_tls.sh"
    echo "4. For production, edit ${CERT_DIR}/start_etcd_server.sh with your configuration"
    echo "5. For multi-node cluster, see ${CERT_DIR}/etcd_cluster.yaml"
    echo ""
    echo -e "${YELLOW}Security reminders:${NC}"
    echo "- Keep CA private key secure and backed up"
    echo "- Use different certificates for different environments"
    echo "- Set appropriate file permissions (600 for private keys)"
    echo "- Monitor certificate expiration and rotate before expiry"
    echo "- Use strong passphrases if encrypting private keys"
}

# Run main function
main "$@"
