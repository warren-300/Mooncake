# Mooncake etcd TLS 安全最佳实践

## 🔐 安全架构设计原则

### 1. 深度防御 (Defense in Depth)
- 网络层：防火墙规则、网络隔离
- 传输层：TLS 加密、证书验证
- 应用层：访问控制、审计日志
- 数据层：加密存储、备份保护

### 2. 最小权限原则
- 只授予必要的访问权限
- 定期审查和撤销权限
- 使用专用服务账户
- 限制管理账户数量

### 3. 安全默认配置
- 默认启用最安全的配置
- 强制使用证书认证
- 禁用不安全的协议和算法
- 自动安全更新和检查

## 🛡️ 证书管理最佳实践

### 证书生命周期管理

#### 证书生成策略
```bash
# 开发环境：短有效期 (30天)
ORG_NAME="mooncake-dev" CLIENT_CN="dev-client" CERT_VALIDITY=30

# 测试环境：中等有效期 (90天)
ORG_NAME="mooncake-test" CLIENT_CN="test-client" CERT_VALIDITY=90

# 生产环境：标准有效期 (365天)
ORG_NAME="mooncake-prod" CLIENT_CN="prod-client" CERT_VALIDITY=365
```

#### 证书分层架构
```
开发环境证书
    ↓ 独立的 CA
测试环境证书
    ↓ 独立的 CA
生产环境证书
    ↓ 独立的 CA + 硬件安全模块
```

#### 证书存储安全
- **私钥加密**：使用 GPG 或硬件安全模块 (HSM)
- **访问控制**：限制私钥文件的访问权限
- **备份策略**：加密备份，异地存储
- **销毁流程**：安全删除过期证书

### 私钥保护

#### 文件系统安全
```bash
# 设置正确的文件权限
chmod 600 /etc/mooncake/certs/client-key.pem
chown mooncake:mooncake /etc/mooncake/certs/client-key.pem

# 使用访问控制列表 (ACL)
setfacl -m u:mooncake:rw /etc/mooncake/certs/client-key.pem
```

#### 加密存储
```bash
# 使用 GPG 加密私钥
gpg --symmetric --cipher-algo AES256 --s2k-digest-algo SHA256 \
    /etc/mooncake/certs/client-key.pem

# 使用时解密
gpg --decrypt /etc/mooncake/certs/client-key.pem.gpg > /tmp/client-key.pem
```

#### 硬件安全模块 (HSM)
```bash
# 配置 etcd wrapper 使用 HSM
# 需要修改 Go 代码以支持 PKCS#11 接口

export PKCS11_MODULE=/usr/lib/softhsm/libpkcs11.so
export PKCS11_PIN=12345678
```

## 🌐 网络安全配置

### 防火墙规则

```bash
# 基础防火墙配置
sudo ufw allow from 10.0.0.0/8 to any port 2379
sudo ufw allow from 10.0.0.0/8 to any port 2380

# 限制访问来源
sudo ufw allow from 192.168.1.0/24 to any port 2379 proto tcp

# 日志记录
sudo ufw logging on
sudo ufw logging level high
```

### 网络隔离

#### 物理隔离
```
[DMZ 网络]
    │
    ├─[负载均衡器]
    │
├───[应用网络]────────────┐
│   │                     │
│ ├─[Mooncake 节点1]     │
│ ├─[Mooncake 节点2]     │
│ └─[Mooncake 节点3]     │
│                      │
└─[数据库网络]─────────┘
    │
[etcd 集群]
```

#### 逻辑隔离
```yaml
# 使用 VLAN 或 VPC 进行网络隔离
etcd_network: 10.0.1.0/24
mooncake_network: 10.0.2.0/24
monitoring_network: 10.0.3.0/24

# 只允许必要的网络流量
mooncake -> etcd: 2379/tcp, 2380/tcp
monitoring -> mooncake: 9090/tcp
```

## 📊 监控和审计

### 安全监控指标

#### 证书监控
```python
# Prometheus 监控指标示例
import subprocess
import datetime

def check_cert_expiry():
    """检查证书过期时间"""
    cert_file = "/etc/mooncake/certs/client.pem"
    result = subprocess.run(
        ["openssl", "x509", "-in", cert_file, "-noout", "-enddate"],
        capture_output=True, text=True
    )
    
    expiry_date = result.stdout.split("=")[1].strip()
    # 计算剩余天数并发送告警
    # 发送到监控系统
    send_alert(expiry_date)

def check_cert_permissions():
    """检查证书文件权限"""
    import os
    import stat

    cert_dir = "/etc/mooncake/certs"
    for file in os.listdir(cert_dir):
        if file.endswith("key.pem"):
            file_path = os.path.join(cert_dir, file)
            perms = stat.filemode(file_path)
            if perms != 0o600:
                send_alert(f"Insecure permissions on {file_path}")
```

#### 连接监控
```bash
# 监控 TLS 连接建立
netstat -antp | grep :2379 | grep ESTABLISHED | wc -l

# 监控失败的连接尝试
grep "TLS handshake failed" /var/log/mooncake/*.log
```

### 审计日志

#### 日志配置
```yaml
# Mooncake 日志配置
logging:
  level: INFO
  security:
    enabled: true
    events:
      - tls_connection_established
      - tls_connection_failed
      - certificate_validated
      - certificate_expired
      - authentication_success
      - authentication_failure
```

#### 日志分析
```bash
# 分析安全事件
grep "TLS" /var/log/mooncake/*.log | \
    grep -E "(failed|expired|invalid)" | \
    awk '{print $1, $2, $3}' | \
    sort | uniq -c
```

## 🚨 安全事件响应

### 证书泄露响应

#### 立即响应 (0-1小时)
```bash
# 1. 撤销泄露的证书
echo "Revoking compromised certificate..."
# 在 etcd 中更新证书信任列表

# 2. 生成新的证书
ORG_NAME="mooncake-emergency" CLIENT_CN="emergency-client" \
CERT_VALIDITY=30 ./scripts/generate_etcd_certs.sh

# 3. 强制轮换证书
./scripts/rotate_etcd_certs.sh --no-restart

# 4. 重启所有服务
sudo systemctl restart mooncake-*
```

#### 深度分析 (1-24小时)
- 分析泄露范围和影响
- 审计访问日志和连接记录
- 更新安全策略和流程
- 通知相关利益方

#### 根本原因修复 (1-7天)
- 改进证书存储和访问控制
- 加强监控和告警机制
- 更新部署和运维流程
- 进行安全培训和演练

### 安全检查清单

#### 每日检查
- [ ] 证书过期监控正常
- [ ] 安全日志无异常
- [ ] 服务运行正常
- [ ] 备份系统正常

#### 每周检查
- [ ] 访问日志审查
- [ ] 网络流量分析
- [ ] 证书轮换测试
- [ ] 安全补丁更新

#### 每月检查
- [ ] 安全评估和渗透测试
- [ ] 证书策略审查
- [ ] 灾难恢复演练
- [ ] 安全培训更新

## 🔧 配置安全

### 敏感信息保护

#### 配置文件加密
```bash
# 加密包含敏感信息的配置文件
gpg --encrypt --recipient admin@mooncake.com \
    /etc/mooncake/etcd_config.yaml

# 使用时解密
gpg --decrypt /etc/mooncake/etcd_config.yaml.gpg > \
    /tmp/etcd_config.yaml
```

#### 环境变量安全
```bash
# 避免在命令行中传递敏感信息
# ❌ 错误做法
./app --password=secret123

# ✅ 正确做法
export APP_PASSWORD=$(cat /etc/mooncake/password.txt)
./app
```

### 配置验证

#### 启动前验证
```bash
# 验证配置文件语法
python3 -c "import yaml; yaml.safe_load(open('etcd_config.yaml'))"

# 验证证书文件
openssl x509 -in /etc/mooncake/certs/client.pem -noout -text | grep -E "Subject:|Issuer:|Not After:"

# 验证文件权限
stat -c "%a" /etc/mooncake/certs/*key.pem
```

## 🌍 多环境部署安全

### 环境隔离策略

#### 开发环境
```yaml
# 安全要求：基础保护
etcd:
  endpoints:
    - "http://localhost:2379"  # 允许 HTTP 用于开发
  tls:
    insecure_skip_verify: true  # 跳过证书验证
    ca_cert: "./dev_certs/ca.pem"
```

#### 测试环境
```yaml
# 安全要求：中等保护
etcd:
  endpoints:
    - "https://test-etcd.example.com:2379"
  tls:
    insecure_skip_verify: false
    ca_cert: "/etc/mooncake/certs/test_ca.pem"
    client_cert: "/etc/mooncake/certs/test_client.pem"
    client_key: "/etc/mooncake/certs/test_client-key.pem"
```

#### 生产环境
```yaml
# 安全要求：最高保护
etcd:
  endpoints:
    - "https://prod-etcd1.example.com:2379"
    - "https://prod-etcd2.example.com:2379"
    - "https://prod-etcd3.example.com:2379"
  tls:
    insecure_skip_verify: false
    ca_cert: "/etc/mooncake/prod_certs/ca.pem"
    client_cert: "/etc/mooncake/prod_certs/client.pem"
    client_key: "/etc/mooncake/prod_certs/client-key.pem"
    server_name_override: "prod-etcd.example.com"
  security:
    enable_audit: true
    log_level: "WARNING"
```

### 凭证管理

#### 密码策略
- 最小长度：16 字符
- 复杂度要求：大小写字母、数字、特殊字符
- 定期轮换：90 天强制轮换
- 避免重复使用凭证

#### 密钥存储
```bash
# 使用密钥管理服务
# HashiCorp Vault 示例
vault kv put mooncake/etcd/password \
  value="production-password"

# 应用启动时获取
APP_PASSWORD=$(vault kv get -field=value mooncake/etcd/password)
```

## 📈 性能与安全平衡

### 安全配置对性能的影响

#### TLS 会话恢复
```yaml
# 性能优化配置
etcd:
  tls:
    session_resumption: true     # 减少握手开销
    session_timeout: "300s"     # 5分钟会话
  connection_pool:
    max_idle_connections: 10    # 连接池大小
    idle_timeout: "60s"          # 空闲连接超时
```

#### 安全验证优化
```yaml
# 减少验证频率的策略
etcd:
  tls:
    enable_ocsp_stapling: true   # OCSP 装订
    ocsp_cache_timeout: "3600s" # 1小时缓存
    cert_revocation_check: "soft" # 软吊销检查
```

## 🔄 持续安全改进

### 定期安全评估

#### 漏洞扫描
```bash
# 使用安全扫描工具
./scripts/security_scan.sh

# 检查已知漏洞
docker scan mooncake:latest
npm audit
```

#### 渗透测试
```bash
# 模拟攻击场景
./scripts/pentest_simulation.sh

# 测试证书注入攻击
./scripts/certificate_attack_test.sh
```

### 安全培训

#### 培训主题
- 证书管理和轮换
- 安全配置最佳实践
- 事件响应流程
- 新威胁防护

#### 演练场景
- 证书泄露响应
- etcd 集群故障恢复
- 网络攻击应对
- 数据恢复流程

---

**最后更新**: 2026-04-15  
**版本**: v1.0  
**维护者**: Mooncake Security Team  
**反馈**: 请在 GitHub 上报告安全问题