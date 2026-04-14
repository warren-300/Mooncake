package main

import (
	"fmt"
	"os"
	"testing"
)

func TestLoadEtcdConfig(t *testing.T) {
	// Test loading example configuration
	config, err := LoadEtcdConfig("configs/etcd_config.yaml.example")
	if err != nil {
		t.Fatalf("Failed to load config: %v", err)
	}

	// Validate basic structure
	if config == nil {
		t.Fatal("Config is nil")
	}

	if len(config.Endpoints) == 0 {
		t.Error("No endpoints configured")
	}

	if config.TLS == nil {
		t.Error("TLS configuration is missing")
	}

	// Test TLS config validation
	if config.TLS.CACert == "" {
		t.Error("CA certificate path is empty")
	}

	if config.TLS.ClientCert == "" {
		t.Error("Client certificate path is empty")
	}

	if config.TLS.ClientKey == "" {
		t.Error("Client key path is empty")
	}

	// Validate endpoints
	for _, endpoint := range config.Endpoints {
		if endpoint == "" {
			t.Error("Empty endpoint found")
		}
	}

	t.Logf("Successfully loaded configuration with %d endpoints", len(config.Endpoints))
}

func TestLoadEtcdConfigInvalidFile(t *testing.T) {
	// Test with non-existent file
	_, err := LoadEtcdConfig("nonexistent.yaml")
	if err == nil {
		t.Error("Expected error for non-existent file")
	}

	t.Logf("Correctly returned error for non-existent file: %v", err)
}

func TestLoadEtcdConfigInvalidYAML(t *testing.T) {
	// Create temporary invalid YAML file
	tmpFile := "/tmp/test_invalid_etcd_config.yaml"
	err := os.WriteFile(tmpFile, []byte("invalid: yaml: content: ["), 0644)
	if err != nil {
		t.Fatalf("Failed to create test file: %v", err)
	}
	defer os.Remove(tmpFile)

	_, err = LoadEtcdConfig(tmpFile)
	if err == nil {
		t.Error("Expected error for invalid YAML")
	}

	t.Logf("Correctly returned error for invalid YAML: %v", err)
}

func TestEtcdTLSConfigStructure(t *testing.T) {
	// Test TLS configuration structure
	tlsConfig := &EtcdTLSConfig{
		CACert:             "/path/to/ca.pem",
		ClientCert:         "/path/to/client.pem",
		ClientKey:          "/path/to/client-key.pem",
		ServerNameOverride: "etcd.example.com",
		InsecureSkipVerify: false,
	}

	if tlsConfig.CACert == "" {
		t.Error("CA cert path is empty")
	}

	if tlsConfig.ClientCert == "" {
		t.Error("Client cert path is empty")
	}

	if tlsConfig.ClientKey == "" {
		t.Error("Client key path is empty")
	}

	if tlsConfig.ServerNameOverride == "" {
		t.Error("Server name override is empty")
	}

	if tlsConfig.InsecureSkipVerify {
		t.Error("Insecure skip verify should be false for production")
	}

	t.Log("TLS configuration structure is valid")
}

func TestEtcdConfigYAMLParsing(t *testing.T) {
	// Test YAML parsing with a simple config
	yamlContent := `
etcd:
  endpoints:
    - "https://etcd1.example.com:2379"
    - "https://etcd2.example.com:2379"
  tls:
    ca_cert: "/etc/mooncake/certs/ca.pem"
    client_cert: "/etc/mooncake/certs/client.pem"
    client_key: "/etc/mooncake/certs/client-key.pem"
    server_name_override: "etcd.example.com"
    insecure_skip_verify: false
  dial_timeout: "5s"
`

	tmpFile := "/tmp/test_etcd_config.yaml"
	err := os.WriteFile(tmpFile, []byte(yamlContent), 0644)
	if err != nil {
		t.Fatalf("Failed to create test file: %v", err)
	}
	defer os.Remove(tmpFile)

	config, err := LoadEtcdConfig(tmpFile)
	if err != nil {
		t.Fatalf("Failed to parse valid YAML: %v", err)
	}

	// Validate parsed values
	if len(config.Endpoints) != 2 {
		t.Errorf("Expected 2 endpoints, got %d", len(config.Endpoints))
	}

	if config.Endpoints[0] != "https://etcd1.example.com:2379" {
		t.Errorf("Unexpected first endpoint: %s", config.Endpoints[0])
	}

	if config.TLS == nil {
		t.Fatal("TLS config is nil")
	}

	if config.TLS.CACert != "/etc/mooncake/certs/ca.pem" {
		t.Errorf("Unexpected CA cert path: %s", config.TLS.CACert)
	}

	if config.TLS.ClientCert != "/etc/mooncake/certs/client.pem" {
		t.Errorf("Unexpected client cert path: %s", config.TLS.ClientCert)
	}

	if config.TLS.ClientKey != "/etc/mooncake/certs/client-key.pem" {
		t.Errorf("Unexpected client key path: %s", config.TLS.ClientKey)
	}

	if config.TLS.ServerNameOverride != "etcd.example.com" {
		t.Errorf("Unexpected server name override: %s", config.TLS.ServerNameOverride)
	}

	if config.TLS.InsecureSkipVerify {
		t.Error("Insecure skip verify should be false")
	}

	if config.DialTimeout != "5s" {
		t.Errorf("Unexpected dial timeout: %s", config.DialTimeout)
	}

	t.Log("YAML parsing test passed")
}

// Add this test to test_etcd_wrapper_test.go file
func TestCertificateFileValidation(t *testing.T) {
	// Test with actual generated certificates
	tlsConfig := &EtcdTLSConfig{
		CACert:     "certs/ca.pem",
		ClientCert: "certs/client.pem",
		ClientKey:  "certs/client-key.pem",
	}

	err := validateCertFiles(tlsConfig)
	if err != nil {
		t.Errorf("Certificate validation failed: %v", err)
	}

	t.Log("Certificate file validation passed")
}

func TestMissingCertificateFiles(t *testing.T) {
	// Test with missing certificate files
	tlsConfig := &EtcdTLSConfig{
		CACert:     "nonexistent/ca.pem",
		ClientCert: "nonexistent/client.pem",
		ClientKey:  "nonexistent/client-key.pem",
	}

	err := validateCertFiles(tlsConfig)
	if err == nil {
		t.Error("Expected error for missing certificate files")
	}

	t.Logf("Correctly detected missing certificate files: %v", err)
}

func TestEtcdConfigDefaultTimeout(t *testing.T) {
	// Test YAML parsing without timeout (should default to 5s)
	yamlContent := `
etcd:
  endpoints:
    - "https://etcd.example.com:2379"
  tls:
    ca_cert: "/etc/mooncake/certs/ca.pem"
    client_cert: "/etc/mooncake/certs/client.pem"
    client_key: "/etc/mooncake/certs/client-key.pem"
`

	tmpFile := "/tmp/test_etcd_config_no_timeout.yaml"
	err := os.WriteFile(tmpFile, []byte(yamlContent), 0644)
	if err != nil {
		t.Fatalf("Failed to create test file: %v", err)
	}
	defer os.Remove(tmpFile)

	config, err := LoadEtcdConfig(tmpFile)
	if err != nil {
		t.Fatalf("Failed to parse config: %v", err)
	}

	if config.DialTimeout != "5s" {
		t.Errorf("Expected default timeout '5s', got '%s'", config.DialTimeout)
	}

	t.Log("Default timeout test passed")
}

// Example test that shows expected failure cases
func TestEtcdConfigValidationFailures(t *testing.T) {
	tests := []struct {
		name        string
		yamlContent string
		expectError bool
	}{
		{
			name: "No endpoints",
			yamlContent: `
etcd:
  tls:
    ca_cert: "/etc/mooncake/certs/ca.pem"
    client_cert: "/etc/mooncake/certs/client.pem"
    client_key: "/etc/mooncake/certs/client-key.pem"
`,
			expectError: true,
		},
		{
			name: "No TLS configuration",
			yamlContent: `
etcd:
  endpoints:
    - "https://etcd.example.com:2379"
`,
			expectError: true,
		},
		{
			name: "Empty TLS configuration",
			yamlContent: `
etcd:
  endpoints:
    - "https://etcd.example.com:2379"
  tls: {}
`,
			expectError: true,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			tmpFile := fmt.Sprintf("/tmp/test_etcd_config_%s.yaml", tt.name)
			err := os.WriteFile(tmpFile, []byte(tt.yamlContent), 0644)
			if err != nil {
				t.Fatalf("Failed to create test file: %v", err)
			}
			defer os.Remove(tmpFile)

			_, err = LoadEtcdConfig(tmpFile)
			if tt.expectError && err == nil {
				t.Error("Expected error but got none")
			}
			if !tt.expectError && err != nil {
				t.Errorf("Expected no error but got: %v", err)
			}
		})
	}
}