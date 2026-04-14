# Mooncake etcd TLS 完整部署与使用指南

## 📚 目录

1. [概述](#概述)
2. [架构原理](#架构原理)
3. [快速开始](#快速开始)
4. [证书管理](#证书管理)
5. [部署配置](#部署配置)
6. [使用指南](#使用指南)
7. [证书轮转](#证书轮转)
8. [监控维护](#监控维护)
9. [故障排除](#故障排除)
10. [最佳实践](#最佳实践)

---

## 🎯 概述

### 功能特性

Mooncake etcd TLS 认证功能提供了企业级的安全保障：

- 🔐 **双向TLS认证**: 客户端和服务器相互验证身份
- 🛡️ **加密传输**: 所有网络流量通过TLS加密
- 🔄 **零停机轮转**: 证书更新不影响服务运行
- 📊 **监控告警**: 完整的证书过期监控机制
- 🚀 **自动化工具**: 一键证书生成、检查、轮转

### 安全保障

| 安全特性 | 说明 | 状态 |
|---------|------|------|
| 证书认证 | 只有持有有效证书的客户端才能连接 | ✅ |
| 加密传输 | TLS 1.2+ 协议，防止数据泄露 | ✅ |
| 双向验证 | 客户端验证服务器，服务器验证客户端 | ✅ |
| 中间人防护 | SNI (Server Name Indication) 支持 | ✅ |
| 权限控制 | 基于证书的访问控制 | ✅ |

---

## 🏗️ 架构原理

### 系统架构

```
┌─────────────────────────────────────────────────────────┐
│                  Mooncake 应用层                        │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐ │
│  │Transfer      │  │Mooncake      │  │P2P           │ │
│  │Engine        │  │Store         │  │Store         │ │
│  └──────┬───────┘  └──────┬───────┘  └──────┬───────┘ │
└─────────┼─────────────────┼─────────────────┼──────────┘
          │                 │                 │
          └─────────────────┴─────────────────┘
                            │
              ┌─────────────▼──────────────┐
              │  C++ Metadata Plugin       │
              │  (config:// 支持)           │
              └─────────────┬──────────────┘
                            │
              ┌─────────────▼──────────────┐
              │  Go etcd wrapper           │
              │  (TLS 核心实现)            │
              │  ┌──────────────────────┐  │
              │  │ TLS Configuration    │  │
              │  │ & Validation         │  │
              │  └──────────────────────┘  │
              └─────────────┬──────────────┘
                            │
              ┌─────────────▼──────────────┐
              │   etcd Server              │
              │   (TLS enabled)             │
              │   ┌──────────────────────┐ │
              │   │ --client-cert-auth   │ │
              │   │ --trusted-ca-file    │ │
              │   │ --cert-file          │ │
              │   │ --key-file           │ │
              │   └──────────────────────┘ │
              └─────────────────────────────┘
```

### 数据流程

```
1. 配置加载阶段:
   Mooncake App → 读取 YAML 配置 → 验证证书文件 → 创建 TLS 配置

2. 连接建立阶段:
   客户端发起连接 → TLS 握手 → 双向证书验证 → 建立加密通道

3. 正常运行阶段:
   应用操作 → TLS 加密 → 网络传输 → TLS 解密 → etcd 处理 → 返回结果

4. 证书轮转阶段:
   新证书生成 → 配置更新 → 连接重连 → 旧证书过期 → 服务继续
```

---

## 🚀 快速开始

### 前置要求

```bash
# 系统要求
- Ubuntu 20.04+ / CentOS 8+ / RHEL 8+
- 2GB+ 可用内存
- 50GB+ 可用磁盘空间

# 软件依赖
- Go 1.23+
- OpenSSL
- Docker (推荐)
- Python 3.8+
```

### 5分钟快速部署

#### 1. 生成证书

```bash
# 使用默认配置生成证书
cd /path/to/Mooncake
./scripts/generate_etcd_certs.sh

# 自定义配置生成证书
ORG_NAME="my-company" CLIENT_CN="production-client" \
CERT_VALIDITY=365 ./scripts/generate_etcd_certs.sh
```

**生成的文件**:
```
certs/
├── ca.pem              # CA证书 (信任根)
├── ca-key.pem          # CA私钥 (妥善保管)
├── client.pem          # 客户端证书
└── client-key.pem      # 客户端私钥 (权限600)
```

#### 2. 启动etcd服务器

```bash
# 使用提供的一键启动脚本
./scripts/setup_etcd_server_tls.sh

# 或手动启动 (推荐生产环境)
docker run -d \
  --name mooncake-etcd \
  --network host \
  -v $(pwd)/mooncake-common/etcd/etcd_server_certs:/etcd-certs \
  quay.io/coreos/etcd:v3.5.29 \
  --name etcd-tls \
  --data-dir /etcd-data \
  --listen-client-urls https://0.0.0.0:2379 \
  --advertise-client-urls https://localhost:2379 \
  --client-cert-auth \
  --trusted-ca-file /etcd-certs/ca.pem \
  --cert-file /etcd-certs/server.pem \
  --key-file /etcd-certs/server-key.pem
```

#### 3. 配置Mooncake

```bash
# 复制配置模板
cp configs/etcd_config.yaml.example /etc/mooncake/etcd_config.yaml

# 编辑配置文件
nano /etc/mooncake/etcd_config.yaml
```

**配置示例**:
```yaml
etcd:
  endpoints:
    - "https://localhost:2379"
  tls:
    ca_cert: "/path/to/certs/ca.pem"
    client_cert: "/path/to/certs/client.pem"
    client_key: "/path/to/certs/client-key.pem"
    server_name_override: "localhost"
    insecure_skip_verify: false
  dial_timeout: "5s"
```

#### 4. 启动Mooncake

```bash
# 编译项目
mkdir build && cd build
export PATH=/home/warren/go/bin:$PATH
cmake .. -DUSE_ETCD=ON
make -j$(nproc)

# 启动应用程序
./mooncake-transfer-engine/example/transfer_engine_bench \
  --metadata_server="config:///etc/mooncake/etcd_config.yaml" \
  --protocol=tcp \
  --mode=target
```

---

## 🔐 证书管理

### 证书生命周期

```
证书生成 → 部署使用 → 监控检查 → 到期预警 → 证书轮转 → 新证书部署
   ↓                                                          ↑
   └──────────────────────────────────────────────────────────┘
                        循环往复
```

### 生成证书详解

#### 开发环境证书

```bash
# 短期证书 (30天有效期)
ORG_NAME="mooncake-dev" \
CLIENT_CN="dev-client" \
CERT_VALIDITY=30 \
./scripts/generate_etcd_certs.sh
```

#### 生产环境证书

```bash
# 长期证书 (365天有效期)
ORG_NAME="mooncake-prod" \
CLIENT_CN="prod-client" \
CERT_VALIDITY=365 \
./scripts/generate_etcd_certs.sh
```

#### 证书参数说明

| 参数 | 说明 | 示例 | 建议 |
|-----|------|------|------|
| `ORG_NAME` | 组织名称 | "my-company" | 使用公司或项目名称 |
| `CLIENT_CN` | 客户端通用名称 | "app-client" | 描述具体用途 |
| `CERT_VALIDITY` | 证书有效期 (天) | 365 | 开发30天，生产365天 |
| `CERT_DIR` | 证书目录 | "/etc/mooncake/certs" | 使用绝对路径 |

### 证书验证

```bash
# 验证证书链
openssl verify -CAfile ca.pem client.pem

# 查看证书详情
openssl x509 -in client.pem -noout -text

# 检查证书过期时间
openssl x509 -in client.pem -noout -enddate

# 验证文件权限
stat -c "%a" client-key.pem  # 应该显示: 600
stat -c "%a" client.pem      # 应该显示: 644
```

---

## 📋 部署配置

### etcd服务器配置

#### 单节点部署 (开发/测试)

```bash
#!/bin/bash
# simple_etcd_tls.sh

ETCD_NAME="etcd-dev"
DATA_DIR="/tmp/etcd-data"
CERT_DIR="$(pwd)/etcd_server_certs"

docker run -d \
  --name ${ETCD_NAME} \
  --network host \
  -v ${CERT_DIR}:/etcd-certs \
  -v ${DATA_DIR}:/etcd-data \
  quay.io/coreos/etcd:v3.5.29 \
  /usr/local/bin/etcd \
  --name ${ETCD_NAME} \
  --data-dir /etcd-data \
  --listen-client-urls https://0.0.0.0:2379 \
  --advertise-client-urls https://localhost:2379 \
  --client-cert-auth \
  --trusted-ca-file /etcd-certs/ca.pem \
  --cert-file /etcd-certs/server.pem \
  --key-file /etcd-certs/server-key.pem \
  --log-package-levels=etcdserver=info
```

#### 集群部署 (生产环境)

```bash
#!/bin/bash
# etcd_cluster_tls.sh

# 节点1配置
ETCD_NAME="etcd1"
DATA_DIR="/var/lib/etcd/node1"
ADVERTISE_CLIENT_URLS="https://node1.example.com:2379"

docker run -d \
  --name ${ETCD_NAME} \
  --network host \
  -v /etc/mooncake/certs:/etcd-certs \
  -v ${DATA_DIR}:/etcd-data \
  quay.io/coreos/etcd:v3.5.29 \
  --name=${ETCD_NAME} \
  --data-dir=/etcd-data \
  --listen-client-urls=https://0.0.0.0:2379 \
  --advertise-client-urls=${ADVERTISE_CLIENT_URLS} \
  --listen-peer-urls=http://0.0.0.0:2380 \
  --initial-advertise-peer-urls=http://node1.example.com:2380 \
  --initial-cluster="etcd1=http://node1.example.com:2380,etcd2=http://node2.example.com:2380,etcd3=http://node3.example.com:2380" \
  --initial-cluster-token="mooncake-prod-cluster" \
  --initial-cluster-state=new \
  --client-cert-auth \
  --trusted-ca-file=/etcd-certs/ca.pem \
  --cert-file=/etcd-certs/server.pem \
  --key-file=/etcd-certs/server-key.pem
```

### Mooncake配置

#### 基础配置

```yaml
# /etc/mooncake/etcd_config.yaml
etcd:
  # etcd服务器地址
  endpoints:
    - "https://etcd1.example.com:2379"
    - "https://etcd2.example.com:2379"
    - "https://etcd3.example.com:2379"

  # TLS配置
  tls:
    # CA证书路径
    ca_cert: "/etc/mooncake/certs/ca.pem"

    # 客户端证书路径
    client_cert: "/etc/mooncake/certs/client.pem"

    # 客户端私钥路径
    client_key: "/etc/mooncake/certs/client-key.pem"

    # 服务器名称验证
    server_name_override: "etcd.example.com"

    # 是否跳过验证 (仅测试用)
    insecure_skip_verify: false

  # 连接超时
  dial_timeout: "5s"
  request_timeout: "10s"
```

#### 高可用配置

```yaml
# 生产环境高可用配置
etcd:
  endpoints:
    - "https://etcd1.example.com:2379"
    - "https://etcd2.example.com:2379"
    - "https://etcd3.example.com:2379"

  tls:
    ca_cert: "/etc/mooncake/certs/ca.pem"
    client_cert: "/etc/mooncake/certs/client.pem"
    client_key: "/etc/mooncake/certs/client-key.pem"
    server_name_override: "etcd.example.com"
    insecure_skip_verify: false

  # 连接池配置
  connection_pool:
    max_connections: 100
    max_idle_connections: 10
    idle_timeout: "60s"

  # 性能优化
  dial_timeout: "5s"
  request_timeout: "10s"

# 监控配置
monitoring:
  enabled: true
  metrics_port: 9090
  log_level: "INFO"
```

---

## 📖 使用指南

### 启动应用程序

#### 方式1: 使用配置文件

```bash
# C++ 应用程序
./transfer_engine_bench \
  --metadata_server="config:///etc/mooncake/etcd_config.yaml" \
  --protocol=tcp \
  --mode=target

# Python 应用程序
import mooncake

app = mooncake.Application(
    metadata_server="config:///etc/mooncake/etcd_config.yaml"
)
```

#### 方式2: 环境变量

```bash
# 设置环境变量
export MOONCAKE_ETCD_CONFIG="/etc/mooncake/etcd_config.yaml"

# 启动应用程序
./transfer_engine_bench --metadata_server="config://${MOONCAKE_ETCD_CONFIG}"
```

### 验证连接

#### 检查etcd连接

```bash
# 使用etcdctl验证连接
docker exec mooncake-etcd etcdctl \
  --endpoints=https://localhost:2379 \
  --cacert /etcd-certs/ca.pem \
  --cert /etcd-certs/client.pem \
  --key /etcd-certs/client-key.pem \
  endpoint status

# 检查集群健康状态
docker exec mooncake-etcd etcdctl \
  --endpoints=https://localhost:2379 \
  --cacert /etcd-certs/ca.pem \
  --cert /etcd-certs/client.pem \
  --key /etcd-certs/client-key.pem \
  endpoint health --cluster
```

#### 检查应用程序连接

```bash
# 查看应用程序日志
tail -f /var/log/mooncake/app.log | grep -i "etcd\|tls"

# 检查etcd中的数据
docker exec mooncake-etcd etcdctl \
  --endpoints=https://localhost:2379 \
  --cacert /etcd-certs/ca.pem \
  --cert /etcd-certs/client.pem \
  --key /etcd-certs/client-key.pem \
  get "" --prefix --keys-only
```

### 常见使用场景

#### 场景1: 开发环境快速测试

```bash
# 1. 生成开发证书
ORG_NAME="dev" CLIENT_CN="dev-client" CERT_VALIDITY=30 \
./scripts/generate_etcd_certs.sh

# 2. 启动开发etcd
./scripts/setup_etcd_server_tls.sh

# 3. 创建开发配置
cat > dev_config.yaml <<EOF
etcd:
  endpoints:
    - "https://localhost:2379"
  tls:
    ca_cert: "./certs/server_ca.pem"
    client_cert: "./certs/client.pem"
    client_key: "./certs/client-key.pem"
    server_name_override: "localhost"
    insecure_skip_verify: false
EOF

# 4. 启动应用程序
./transfer_engine_bench \
  --metadata_server="config://./dev_config.yaml" \
  --protocol=tcp \
  --mode=target
```

#### 场景2: 生产环境部署

```bash
# 1. 生成生产证书
sudo mkdir -p /etc/mooncake/certs
sudo ORG_NAME="my-company" \
CLIENT_CN="production-client" \
CERT_VALIDITY=365 \
CERT_DIR="/etc/mooncake/certs" \
./scripts/generate_etcd_certs.sh

# 2. 设置文件权限
sudo chmod 600 /etc/mooncake/certs/*key.pem
sudo chmod 644 /etc/mooncake/certs/*.pem
sudo chown -R mooncake:mooncake /etc/mooncake/certs

# 3. 部署etcd集群
./scripts/setup_etcd_server_tls.sh

# 4. 配置应用程序
sudo cp configs/etcd_config.yaml.example /etc/mooncake/etcd_config.yaml
sudo nano /etc/mooncake/etcd_config.yaml  # 编辑配置

# 5. 启动服务
sudo systemctl start mooncake
sudo systemctl enable mooncake
```

---

## 🔄 证书轮转

### 轮转策略

```
证书轮转类型:
├── 手动轮转 - 运维人员手动执行
├── 计划轮转 - 定时任务自动执行
└── 紧急轮转 - 证书泄露时立即执行

轮转原则:
├── 零停机 - 不影响正在运行的服务
├── 向后兼容 - 新旧证书并存一段时间
└── 安全优先 - 立即撤销泄露的证书
```

### 手动证书轮转

#### 基础轮转流程

```bash
# 1. 备份当前证书
sudo cp -r /etc/mooncake/certs /etc/mooncake/certs.backup.$(date +%Y%m%d)

# 2. 生成新证书
sudo ORG_NAME="my-company" \
CLIENT_CN="new-client-$(date +%Y%m)" \
CERT_VALIDITY=365 \
CERT_DIR="/etc/mooncake/certs" \
./scripts/generate_etcd_certs.sh

# 3. 验证新证书
openssl verify -CAfile /etc/mooncake/certs/ca.pem \
  /etc/mooncake/certs/client.pem

# 4. 重启应用程序
sudo systemctl restart mooncake

# 5. 验证连接
./scripts/check_cert_expiry.sh
```

### 自动证书轮转

#### 设置定时任务

```bash
# 编辑crontab
sudo crontab -e

# 添加每周日凌晨2点自动轮换证书
0 2 * * 0 /path/to/Mooncake/scripts/rotate_etcd_certs.sh >> /var/log/mooncake/cert_rotation.log 2>&1

# 设置证书过期检查 (每天)
0 0 * * * /path/to/Mooncake/scripts/check_cert_expiry.sh >> /var/log/mooncake/cert_check.log 2>&1
```

#### 轮转脚本配置

```bash
# /etc/mooncake/rotation.conf
CERT_DIR="/etc/mooncake/certs"
BACKUP_DIR="/etc/mooncake/certs/backups"
BACKUP_RETENTION="3"  # 保留3个备份
ORG_NAME="my-company"
CLIENT_CN="production-client"
CERT_VALIDITY="365"

# 服务重启配置
RESTART_SERVICES="true"
SERVICES_TO_RESTART="mooncake mooncake-transfer-engine"

# 通知配置
ALERT_EMAIL="admin@example.com"
ALERT_WEBHOOK="https://hooks.example.com/alerts"
```

### 紧急证书轮转

#### 泄露响应流程

```bash
#!/bin/bash
# emergency_rotation.sh

echo "🚨 紧急证书轮转开始..."

# 1. 立即撤销泄露证书
echo "步骤1: 撤销泄露证书"
# 在etcd中更新证书吊销列表
docker exec mooncake-etcd etcdctl \
  --endpoints=https://localhost:2379 \
  --cacert /etc/mooncake/certs/ca.pem \
  --cert /etc/mooncake/certs/admin.pem \
  --key /etc/mooncake/certs/admin-key.pem \
  put /mooncake/security/revoked_certs "$(cat /etc/mooncake/certs/compromised_cert.pem)"

# 2. 生成紧急新证书
echo "步骤2: 生成紧急证书"
ORG_NAME="my-company-emergency" \
CLIENT_CN="emergency-client-$(date +%s)" \
CERT_VALIDITY=30 \
CERT_DIR="/etc/mooncake/certs" \
./scripts/generate_etcd_certs.sh

# 3. 强制重启所有服务
echo "步骤3: 重启服务"
sudo systemctl force-reload mooncake
sudo systemctl force-reload mooncake-transfer-engine

# 4. 验证新证书
echo "步骤4: 验证连接"
if ./scripts/check_cert_expiry.sh | grep -q "OK"; then
    echo "✅ 紧急轮转成功"
else
    echo "❌ 紧急轮转失败，需要人工介入"
    exit 1
fi
```

---

## 📊 监控维护

### 证书过期监控

#### 监控脚本

```bash
#!/bin/bash
# monitor_certs.sh

THRESHOLD_DAYS=30
CERT_FILES=(
  "/etc/mooncake/certs/client.pem"
  "/etc/mooncake/certs/server.pem"
)

for cert_file in "${CERT_FILES[@]}"; do
  if [ -f "$cert_file" ]; then
    expiry_date=$(openssl x509 -in "$cert_file" -noout -enddate | cut -d= -f2)
    expiry_epoch=$(date -d "$expiry_date" +%s)
    current_epoch=$(date +%s)
    days_until_expiry=$(( ($expiry_epoch - $current_epoch) / 86400 ))

    if [ $days_until_expiry -lt $THRESHOLD_DAYS ]; then
      echo "⚠️  警告: 证书 $cert_file 将在 $days_until_expiry 天后过期"
      # 发送告警
      send_alert "证书过期预警" "$cert_file 将在 $days_until_expiry 天后过期"
    fi
  fi
done
```

### 性能监控

#### TLS性能指标

```bash
# 监控TLS连接建立时间
curl -X POST https://monitoring.example.com/metrics \
  -d '{
    "metric": "tls_handshake_time",
    "value": 0.150,
    "unit": "seconds"
  }'

# 监控证书使用情况
docker exec mooncake-etcd etcdctl \
  --endpoints=https://localhost:2379 \
  --cacert /etc/mooncake/certs/ca.pem \
  --cert /etc/mooncake/certs/client.pem \
  --key /etc/mooncake/certs/client-key.pem \
  endpoint status --write-out=table
```

### 日志监控

```bash
# 监控TLS相关日志
journalctl -u mooncake -f | grep -i "tls\|certificate"

# 分析连接错误
grep "TLS handshake failed" /var/log/mooncake/*.log | \
  awk '{print $1, $2, $3}' | sort | uniq -c

# 监控证书验证
grep "certificate verified" /var/log/mooncake/*.log | wc -l
```

---

## 🔧 故障排除

### 常见问题及解决方案

#### 问题1: TLS握手失败

**错误信息**:
```
x509: certificate signed by unknown authority
```

**解决方案**:
```bash
# 1. 检查CA证书路径
cat /etc/mooncake/etcd_config.yaml | grep ca_cert

# 2. 验证CA证书
openssl x509 -in /etc/mooncake/certs/ca.pem -noout -text

# 3. 验证证书链
openssl verify -CAfile /etc/mooncake/certs/ca.pem \
  /etc/mooncake/certs/client.pem

# 4. 检查服务器证书是否由同一CA签发
openssl x509 -in /etc/mooncake/certs/server.pem -noout -issuer
```

#### 问题2: 证书过期

**错误信息**:
```
certificate has expired
```

**解决方案**:
```bash
# 1. 检查证书过期时间
openssl x509 -in /etc/mooncake/certs/client.pem -noout -enddate

# 2. 立即轮换证书
sudo ./scripts/rotate_etcd_certs.sh

# 3. 重启服务
sudo systemctl restart mooncake

# 4. 验证新证书
./scripts/check_cert_expiry.sh
```

#### 问题3: 权限被拒绝

**错误信息**:
```
permission denied
certificate required
```

**解决方案**:
```bash
# 1. 检查文件权限
stat -c "%a" /etc/mooncake/certs/client-key.pem  # 应该是 600
stat -c "%a" /etc/mooncake/certs/client.pem      # 应该是 644

# 2. 修正权限
sudo chmod 600 /etc/mooncake/certs/client-key.pem
sudo chmod 644 /etc/mooncake/certs/client.pem
sudo chown mooncake:mooncake /etc/mooncake/certs/*

# 3. 检查证书文件完整性
openssl x509 -in /etc/mooncake/certs/client.pem -noout -modulus
openssl rsa -in /etc/mooncake/certs/client-key.pem -noout -modulus
```

#### 问题4: 连接超时

**错误信息**:
```
context deadline exceeded
connection timeout
```

**解决方案**:
```bash
# 1. 检查网络连接
ping etcd.example.com
telnet etcd.example.com 2379

# 2. 检查防火墙规则
sudo ufw status | grep 2379
sudo iptables -L -n | grep 2379

# 3. 增加超时时间
# 编辑配置文件
nano /etc/mooncake/etcd_config.yaml
# 修改: dial_timeout: "10s"

# 4. 检查etcd服务状态
docker ps | grep mooncake-etcd
docker logs mooncake-etcd --tail 50
```

### 诊断工具

#### 连接测试脚本

```bash
#!/bin/bash
# diagnose_tls.sh

echo "=== Mooncake etcd TLS 诊断工具 ==="

echo "1. 检查证书文件"
for file in ca.pem client.pem client-key.pem; do
  if [ -f "/etc/mooncake/certs/$file" ]; then
    echo "✓ $file 存在"
    openssl x509 -in "/etc/mooncake/certs/$file" -noout -subject -enddate 2>/dev/null || \
    openssl rsa -in "/etc/mooncake/certs/$file" -noout 2>/dev/null || echo "  格式错误"
  else
    echo "✗ $file 不存在"
  fi
done

echo "2. 检查文件权限"
ls -la /etc/mooncake/certs/

echo "3. 测试TLS连接"
openssl s_client -connect localhost:2379 \
  -cert /etc/mooncake/certs/client.pem \
  -key /etc/mooncake/certs/client-key.pem \
  -CAfile /etc/mooncake/certs/ca.pem \
  </dev/null 2>&1 | head -10

echo "4. 测试etcd连接"
docker exec mooncake-etcd etcdctl \
  --endpoints=https://localhost:2379 \
  --cacert /etc/mooncake/certs/ca.pem \
  --cert /etc/mooncake/certs/client.pem \
  --key /etc/mooncake/certs/client-key.pem \
  endpoint status

echo "5. 检查应用程序日志"
journalctl -u mooncake --since "1 hour ago" | grep -i "etcd\|tls" | tail -10
```

---

## 🏆 最佳实践

### 安全最佳实践

#### 1. 证书管理

```bash
# ✅ 好的做法
- 使用强密码保护私钥
- 定期轮换证书 (每60-90天)
- 分离开发和生产环境CA
- 加密备份证书文件
- 限制证书文件访问权限

# ❌ 不好的做法
- 使用默认证书
- 证书过期不轮换
- 私钥文件权限过于宽松
- 将证书提交到版本控制
- 共享证书环境
```

#### 2. 配置安全

```yaml
# ✅ 生产环境安全配置
etcd:
  tls:
    insecure_skip_verify: false  # 绝不跳过验证
    server_name_override: "exact-hostname"  # 精确匹配主机名
  security:
    enable_audit: true           # 启用审计日志
    log_level: "WARNING"         # 适当日志级别

# ❌ 危险配置
etcd:
  tls:
    insecure_skip_verify: true   # 危险！跳过所有验证
```

#### 3. 运维安全

```bash
# 定期安全检查
./scripts/security_check.sh daily
./scripts/audit_access.sh weekly
./scripts/penetration_test.sh monthly

# 应急响应准备
- 建立证书泄露响应流程
- 准备紧急联系方式
- 定期进行灾难恢复演练
- 维护应急备用证书
```

### 性能优化建议

#### 1. 连接优化

```yaml
# 连接池配置
etcd:
  connection_pool:
    max_connections: 100        # 最大连接数
    max_idle_connections: 10    # 最大空闲连接
    idle_timeout: "60s"         # 空闲超时
```

#### 2. TLS优化

```yaml
# TLS会话恢复
etcd:
  tls:
    session_resumption: true    # 启用会话恢复
    session_timeout: "300s"     # 会话超时
```

#### 3. 监控优化

```bash
# 性能监控指标
- TLS握手时间
- 证书验证时间
- 连接池使用率
- 加密/解密性能
```

### 部署检查清单

#### 部署前检查

```bash
# ✅ 证书检查
- [ ] CA证书和私钥已生成
- [ ] 服务器证书已生成
- [ ] 客户端证书已生成
- [ ] 所有证书权限正确
- [ ] 证书有效期符合要求

# ✅ 配置检查
- [ ] etcd配置文件正确
- [ ] Mooncake配置文件正确
- [ ] 网络连接正常
- [ ] 防火墙规则配置
- [ ] DNS解析正常

# ✅ 功能检查
- [ ] TLS连接测试通过
- [ ] 数据操作测试通过
- [ ] 错误处理测试通过
- [ ] 性能测试通过
```

#### 部署后验证

```bash
# ✅ 运行状态检查
- [ ] etcd服务正常运行
- [ ] Mooncake服务正常运行
- [ ] TLS连接建立成功
- [ ] 数据读写正常
- [ ] 监控指标正常

# ✅ 安全检查
- [ ] 无证书连接被拒绝
- [ ] 错误证书被拒绝
- [ ] 网络流量已加密
- [ ] 日志记录正常
```

---

## 📞 支持与帮助

### 获取帮助

- **文档**: 查看项目的 `/docs` 目录
- **Issues**: 在 GitHub 上提交问题
- **社区**: 加入 Mooncake 社区讨论

### 常用资源

- **部署指南**: `DEPLOYMENT_GUIDE.md`
- **安全实践**: `SECURITY_BEST_PRACTICES.md`
- **实现总结**: `TLS_IMPLEMENTATION_SUMMARY.md`
- **测试报告**: `TLS_TEST_REPORT.md`

---

**文档版本**: v1.0
**最后更新**: 2026-04-15
**维护者**: Mooncake Team
**反馈**: 请在 GitHub 上报告问题和建议

🎉 **恭喜！你已经掌握了 Mooncake etcd TLS 的完整部署和使用方法！**