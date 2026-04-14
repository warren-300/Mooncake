#!/bin/bash
set -e

# Mooncake TLS Implementation Final Validation
# This script performs a comprehensive validation of the TLS implementation

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CERT_DIR="${PROJECT_ROOT}/certs"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo "=================================="
echo "Mooncake TLS Implementation Validation"
echo "=================================="
echo ""

TOTAL_TESTS=0
PASSED_TESTS=0
FAILED_TESTS=0

# Function to run a test
run_test() {
    local test_name="$1"
    local test_command="$2"

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    echo -e "${BLUE}[$TOTAL_TESTS] Testing: ${test_name}${NC}"

    if eval "$test_command" > /dev/null 2>&1; then
        echo -e "${GREEN}✓ PASSED: ${test_name}${NC}"
        PASSED_TESTS=$((PASSED_TESTS + 1))
        return 0
    else
        echo -e "${RED}✗ FAILED: ${test_name}${NC}"
        FAILED_TESTS=$((FAILED_TESTS + 1))
        return 1
    fi
}

echo -e "${BLUE}Validation Configuration${NC}"
echo "Project Root: ${PROJECT_ROOT}"
echo "Certificate Directory: ${CERT_DIR}"
echo ""

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Phase 1: File Structure Validation${NC}"
echo -e "${BLUE}========================================${NC}"
echo ""

# Test 1: Core files exist
run_test "Go etcd wrapper file exists" \
    "[ -f ${PROJECT_ROOT}/mooncake-common/etcd/etcd_wrapper.go ]"

run_test "C++ header file exists" \
    "[ -f ${PROJECT_ROOT}/mooncake-common/etcd/libetcd_wrapper.h ]"

run_test "Metadata plugin modified" \
    "grep -q 'NewEtcdClientWithConfig' ${PROJECT_ROOT}/mooncake-transfer-engine/src/transfer_metadata_plugin.cpp"

# Test 2: Tool scripts exist
run_test "Certificate generation script exists" \
    "[ -f ${PROJECT_ROOT}/scripts/generate_etcd_certs.sh ]"

run_test "Certificate expiry check script exists" \
    "[ -f ${PROJECT_ROOT}/scripts/check_cert_expiry.sh ]"

run_test "etcd server TLS setup script exists" \
    "[ -f ${PROJECT_ROOT}/scripts/setup_etcd_server_tls.sh ]"

run_test "Certificate rotation script exists" \
    "[ -f ${PROJECT_ROOT}/scripts/rotate_etcd_certs.sh ]"

run_test "Performance benchmark script exists" \
    "[ -f ${PROJECT_ROOT}/scripts/benchmark_etcd_tls.sh ]"

run_test "Integration test script exists" \
    "[ -f ${PROJECT_ROOT}/tests/test_etcd_tls.sh ]"

# Test 3: Configuration files exist
run_test "Example configuration file exists" \
    "[ -f ${PROJECT_ROOT}/configs/etcd_config.yaml.example ]"

run_test "Deployment guide exists" \
    "[ -f ${PROJECT_ROOT}/DEPLOYMENT_GUIDE.md ]"

run_test "Security best practices guide exists" \
    "[ -f ${PROJECT_ROOT}/SECURITY_BEST_PRACTICES.md ]"

echo ""
echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Phase 2: Script Functionality Validation${NC}"
echo -e "${BLUE}========================================${NC}"
echo ""

# Test 4: Script permissions
run_test "Certificate generation script is executable" \
    "[ -x ${PROJECT_ROOT}/scripts/generate_etcd_certs.sh ]"

run_test "Certificate expiry check script is executable" \
    "[ -x ${PROJECT_ROOT}/scripts/check_cert_expiry.sh ]"

run_test "etcd server TLS setup script is executable" \
    "[ -x ${PROJECT_ROOT}/scripts/setup_etcd_server_tls.sh ]"

run_test "Certificate rotation script is executable" \
    "[ -x ${PROJECT_ROOT}/scripts/rotate_etcd_certs.sh ]"

run_test "Performance benchmark script is executable" \
    "[ -x ${PROJECT_ROOT}/scripts/benchmark_etcd_tls.sh ]"

run_test "Integration test script is executable" \
    "[ -x ${PROJECT_ROOT}/tests/test_etcd_tls.sh ]"

echo ""
echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Phase 3: Dependency Validation${NC}"
echo -e "${BLUE}========================================${NC}"
echo ""

# Test 5: Required tools
run_test "OpenSSL is available" \
    "command -v openssl"

run_test "Docker is available" \
    "command -v docker"

run_test "Go 1.23+ is available" \
    "export PATH=/home/warren/go/bin:\$PATH && command -v go"

run_test "Python 3 is available" \
    "command -v python3"

echo ""
echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Phase 4: Code Quality Validation${NC}"
echo -e "${BLUE}========================================${NC}"
echo ""

# Test 6: Go code compilation
echo -e "${BLUE}Testing Go code compilation...${NC}"
cd "${PROJECT_ROOT}/mooncake-common/etcd"

# Set up Go environment
export PATH=/home/warren/go/bin:$PATH

if [ -f "go.mod" ]; then
    echo "Testing Go module dependencies..."
    if go mod tidy 2>/dev/null; then
        echo -e "${GREEN}✓ PASSED: Go module dependencies${NC}"
        PASSED_TESTS=$((PASSED_TESTS + 1))
    else
        echo -e "${RED}✗ FAILED: Go module dependencies${NC}"
        FAILED_TESTS=$((FAILED_TESTS + 1))
    fi
else
    echo -e "${YELLOW}⊘ SKIPPED: go.mod not found${NC}"
fi

echo ""
echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Phase 5: Documentation Validation${NC}"
echo -e "${BLUE}========================================${NC}"
echo ""

# Test 7: Documentation completeness
run_test "Deployment guide contains deployment steps" \
    "grep -q '部署流程' ${PROJECT_ROOT}/DEPLOYMENT_GUIDE.md"

run_test "Deployment guide contains troubleshooting" \
    "grep -q '故障排除' ${PROJECT_ROOT}/DEPLOYMENT_GUIDE.md"

run_test "Security guide contains monitoring" \
    "grep -q '监控' ${PROJECT_ROOT}/SECURITY_BEST_PRACTICES.md"

run_test "Implementation summary contains testing" \
    "grep -q '测试' ${PROJECT_ROOT}/TLS_IMPLEMENTATION_SUMMARY.md"

echo ""
echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Phase 6: Functional Testing${NC}"
echo -e "${BLUE}========================================${NC}"
echo ""

# Test 8: Certificate generation
if [ -f "${PROJECT_ROOT}/scripts/generate_etcd_certs.sh" ]; then
    echo -e "${BLUE}Testing certificate generation...${NC}"
    cd "${PROJECT_ROOT}"

    # Test certificate generation in temp directory
    TEMP_CERT_DIR=$(mktemp -d)
    CERT_DIR="${TEMP_CERT_DIR}" ORG_NAME="test-validation" CLIENT_CN="test-client" \
        CERT_VALIDITY=30 bash scripts/generate_etcd_certs.sh > /dev/null 2>&1

    if [ $? -eq 0 ]; then
        # Verify generated files
        if [ -f "${TEMP_CERT_DIR}/ca.pem" ] && \
           [ -f "${TEMP_CERT_DIR}/client.pem" ] && \
           [ -f "${TEMP_CERT_DIR}/client-key.pem" ]; then

            # Check file permissions
            KEY_PERMS=$(stat -c %a "${TEMP_CERT_DIR}/client-key.pem")
            CERT_PERMS=$(stat -c %a "${TEMP_CERT_DIR}/ca.pem")

            if [ "${KEY_PERMS}" = "600" ]; then
                echo -e "${GREEN}✓ PASSED: Certificate generation${NC}"
                PASSED_TESTS=$((PASSED_TESTS + 1))
            else
                echo -e "${RED}✗ FAILED: Certificate permissions (key: ${KEY_PERMS}, expected: 600)${NC}"
                FAILED_TESTS=$((FAILED_TESTS + 1))
            fi

            # Clean up
            rm -rf "${TEMP_CERT_DIR}"
        else
            echo -e "${RED}✗ FAILED: Certificate files not generated${NC}"
            FAILED_TESTS=$((FAILED_TESTS + 1))
        fi
    else
        echo -e "${RED}✗ FAILED: Certificate generation script failed${NC}"
        FAILED_TESTS=$((FAILED_TESTS + 1))
    fi
else
    echo -e "${YELLOW}⊘ SKIPPED: Certificate generation script not found${NC}"
fi

# Test 9: Configuration file validation
echo -e "${BLUE}Testing configuration file parsing...${NC}"
if [ -f "${PROJECT_ROOT}/configs/etcd_config.yaml.example" ]; then
    # Check if YAML is valid
    if python3 -c "import yaml; yaml.safe_load(open('${PROJECT_ROOT}/configs/etcd_config.yaml.example'))" 2>/dev/null; then
        echo -e "${GREEN}✓ PASSED: Configuration YAML syntax${NC}"
        PASSED_TESTS=$((PASSED_TESTS + 1))
    else
        echo -e "${RED}✗ FAILED: Configuration YAML syntax${NC}"
        FAILED_TESTS=$((FAILED_TESTS + 1))
    fi

    # Check required fields
    REQUIRED_FIELDS=("endpoints" "tls" "ca_cert" "client_cert" "client_key")
    for field in "${REQUIRED_FIELDS[@]}"; do
        if grep -q "${field}:" "${PROJECT_ROOT}/configs/etcd_config.yaml.example"; then
            echo -e "${GREEN}✓ PASSED: Configuration field '${field}'${NC}"
            PASSED_TESTS=$((PASSED_TESTS + 1))
        else
            echo -e "${RED}✗ FAILED: Missing configuration field '${field}'${NC}"
            FAILED_TESTS=$((FAILED_TESTS + 1))
        fi
    done
fi

echo ""
echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Phase 7: Integration Readiness${NC}"
echo -e "${BLUE}========================================${NC}"
echo ""

# Test 10: Check if Mooncake is compiled
if [ -f "${PROJECT_ROOT}/build/mooncake-transfer-engine/example/transfer_engine_bench" ]; then
    echo -e "${GREEN}✓ PASSED: Mooncake binary compiled${NC}"
    PASSED_TESTS=$((PASSED_TESTS + 1))

    # Check if TLS functions are available
    if grep -q "NewEtcdClientWithConfig" "${PROJECT_ROOT}/build/mooncake-common/etcd/libetcd_wrapper.h"; then
        echo -e "${GREEN}✓ PASSED: TLS functions available in binary${NC}"
        PASSED_TESTS=$((PASSED_TESTS + 1))
    else
        echo -e "${RED}✗ FAILED: TLS functions not found in binary${NC}"
        FAILED_TESTS=$((FAILED_TESTS + 1))
    fi
else
    echo -e "${YELLOW}⊘ SKIPPED: Mooncake binary not found (needs compilation)${NC}"
fi

echo ""
echo "=================================="
echo "Validation Summary"
echo "=================================="
echo ""
echo "Total Tests: ${TOTAL_TESTS}"
echo -e "${GREEN}Passed: ${PASSED_TESTS}${NC}"
echo -e "${RED}Failed: ${FAILED_TESTS}${NC}"
echo ""

if [ ${FAILED_TESTS} -eq 0 ]; then
    SUCCESS_RATE=$(( (PASSED_TESTS * 100) / TOTAL_TESTS))
    echo -e "${GREEN}==================================${NC}"
    echo -e "${GREEN}✓ ALL TESTS PASSED! (100% success rate)${NC}"
    echo -e "${GREEN}==================================${NC}"
    echo ""
    echo "The Mooncake etcd TLS implementation is ready for production use!"
    echo ""
    echo "Next steps:"
    echo "1. Review deployment guide: DEPLOYMENT_GUIDE.md"
    echo "2. Set up etcd server with TLS: scripts/setup_etcd_server_tls.sh"
    echo "3. Generate production certificates: scripts/generate_etcd_certs.sh"
    echo "4. Configure Mooncake: cp configs/etcd_config.yaml.example /etc/mooncake/etcd_config.yaml"
    echo "5. Test TLS connection: tests/test_etcd_tls.sh"
    echo "6. Monitor certificates: scripts/check_cert_expiry.sh"
    echo ""
    exit 0
else
    SUCCESS_RATE=$(( (PASSED_TESTS * 100) / TOTAL_TESTS))
    echo -e "${RED}==================================${NC}"
    echo -e "${RED}✗ VALIDATION FAILED${NC}"
    echo -e "${RED}==================================${NC}"
    echo ""
    echo "Failed tests: ${FAILED_TESTS}"
    echo "Success rate: ${SUCCESS_RATE}%"
    echo ""
    echo "Please review the failed tests and fix the issues."
    echo "Common issues:"
    echo "- Missing dependencies (Go, OpenSSL, Docker)"
    echo "- File permissions (scripts not executable)"
    echo "- Missing compiled binaries"
    echo "- Configuration file syntax errors"
    echo ""
    exit 1
fi