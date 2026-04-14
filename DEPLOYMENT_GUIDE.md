# Mooncake etcd TLS 生产环境部署指南

## 🚀 完整部署流程

本指南提供在生产环境中部署 Mooncake etcd TLS 证书认证的完整流程。

## 📋 部署前检查清单

### 系统要求
- [ ] 操作系统：Linux (Ubuntu 20.04+, CentOS 8+, RHEL 8+)
- [ ] Go 1.23+ (用于编译 etcd wrapper)
- [ ] OpenSSL (用于证书管理)
- [ ] Docker (用于 etcd 部署，推荐)
- [ ] 至少 2GB 可用内存
- [ ] 50GB 可用磁盘空间

### 网络要求
- [ ] 防火墙允许 etcd 端口 (2379, 2380)
- [ ] DNS 解析正常
- [ ] 网络延迟 < 10ms (同地域)
- [ ] 带宽 >= 1 Gbps

### 安全要求
- [ ] 私钥文件权限设置为 600
- [ ] 证书文件权限设置为 644
- [ ] 加密的密钥存储
- [ ] 证书轮换机制
- [ ] 监控和告警系统

## 🔧 阶段1：证书生成和配置

### 1.1 生成 CA 和服务器证书

```bash
# 创建证书目录
sudo mkdir -p /etc/mooncake/certs
cd /path/to/Mooncake

# 生成 etcd 服务器证书
sudo bash scripts/setup_etcd_server_tls.sh
```

### 1.2 生成客户端证书

```bash
# 生成 Mooncake 客户端证书
sudo bash scripts/generate_etcd_certs.sh
```

### 1.3 配置文件权限

```bash
# 设置正确的文件权限
sudo chmod 600 /etc/mooncake/certs/*key.pem
sudo chmod 644 /etc/mooncake/certs/*.pem

# 设置正确的所有者
sudo chown mooncake:mooncake /etc/mooncake/certs/*
```

## 🏗️ 阶段2：etcd 服务器部署

### 2.1 单节点部署 (开发/测试)

```bash
# 使用提供的启动脚本
cd /etc/mooncake/certs
sudo ./start_etcd_server.sh
```

### 2.2 集群部署 (生产环境)

#### 2.2.1 配置节点1

```bash
#!/bin/bash
# 在 node1.example.com 上执行

ETCD_NAME="etcd1"
DATA_DIR="/var/lib/etcd/node1"
ADVERTISE_CLIENT_URLS="https://node1.example.com:2379"
ADVERTISE_PEER_URLS="http://node1.example.com:2380"

sudo mkdir -p ${DATA_DIR}

sudo docker run -d \
  --name ${ETCD_NAME} \
  --network host \
  -v /etc/mooncake/certs:/etc/etcd:ro \
  -v ${DATA_DIR}:/etcd-data \
  quay.io/coreos/etcd:v3.5.29 \
  /usr/local/bin/etcd \
  --name=${ETCD_NAME} \
  --data-dir=/etcd-data \
  --listen-client-urls=https://0.0.0.0:2379 \
  --advertise-client-urls=${ADVERTISE_CLIENT_URLS} \
  --listen-peer-urls=http://0.0.0.0:2380 \
  --initial-advertise-peer-urls=${ADVERTISE_PEER_URLS} \
  --initial-cluster="etcd1=http://node1.example.com:2380,etcd2=http://node2.example.com:2380,etcd3=http://node3.example.com:2380" \
  --initial-cluster-token="mooncake-prod-cluster" \
  --initial-cluster-state=new \
  --client-cert-auth \
  --trusted-ca-file=/etc/etcd/ca.pem \
  --cert-file=/etc/etcd/server.pem \
  --key-file=/etc/etcd/server-key.pem \
  --log-package-levels=etcdserver=info
```

#### 2.2.2 配置节点2和节点3

在对应的节点上执行类似的命令，修改 `ETCD_NAME`、`ADVERTISE_CLIENT_URLS`、`ADVERTISE_PEER_URLS` 参数。

### 2.3 验证 etcd 集群

```bash
# 检查集群健康状态
docker exec etcd1 etcdctl \
  --endpoints=https://node1.example.com:2379 \
  --cacert /etc/mooncake/certs/ca.pem \
  --cert /etc/mooncake/certs/client.pem \
  --key /etc/mooncake/certs/client-key.pem \
  member list

# 检查集群端点
docker exec etcd1 etcdctl \
  --endpoints=https://node1.example.com:2379 \
  --cacert /etc/mooncake/certs/ca.pem \
  --cert /etc/mooncake/certs/client.pem \
  --key /etc/mooncake/certs/client-key.pem \
  endpoint status --cluster
```

## 🔨 阶段3：Mooncake 配置

### 3.1 创建生产配置

```bash
# 创建配置目录
sudo mkdir -p /etc/mooncake

# 复制并编辑配置模板
sudo cp configs/etcd_config.yaml.example /etc/mooncake/etcd_config.yaml
sudo nano /etc/mooncake/etcd_config.yaml
```

### 3.2 生产配置示例

```yaml
etcd:
  # 生产环境 etcd 集群
  endpoints:
    - "https://etcd1.example.com:2379"
    - "https://etcd2.example.com:2379"
    - "https://etcd3.example.com:2379"

  tls:
    # 证书路径
    ca_cert: "/etc/mooncake/certs/ca.pem"
    client_cert: "/etc/mooncake/certs/client.pem"
    client_key: "/etc/mooncake/certs/client-key.pem"
    
    # 安全设置
    server_name_override: "etcd.example.com"
    insecure_skip_verify: false

  # 性能调优
  dial_timeout: "5s"
  request_timeout: "10s"

# 监控和日志
monitoring:
  enabled: true
  metrics_port: 9090
  log_level: "INFO"
```

### 3.3 配置文件安全

```bash
# 设置配置文件权限
sudo chmod 600 /etc/mooncake/etcd_config.yaml
sudo chown mooncake:mooncake /etc/mooncake/etcd_config.yaml

# 如果配置中包含敏感信息，考虑加密
sudo apt install gpg
gpg --symmetric --cipher-algo AES256 /etc/mooncake/etcd_config.yaml
```

## 🚀 阶段4：Mooncake 部署

### 4.1 编译 Mooncake

```bash
# 确保使用最新的代码
cd /path/to/Mooncake
git pull origin main

# 清理并重新编译
rm -rf build
mkdir build && cd build
export PATH=/home/warren/go/bin:$PATH
cmake .. -DCMAKE_PREFIX_PATH=/home/warren/.local -DUSE_ETCD=ON -DBUILD_UNIT_TESTS=OFF
export CPLUS_INCLUDE_PATH=/home/warren/.local/include:$CPLUS_INCLUDE_PATH
export LIBRARY_PATH=/home/warren/.local/lib:$LIBRARY_PATH
make -j$(nproc)

# 安装
sudo make install
```

### 4.2 系统服务配置

```bash
# 创建 systemd 服务文件
sudo tee /etc/systemd/system/mooncake.target.service > /dev/null <<EOF
[Unit]
Description=Mooncake Distributed LLM Serving
After=network.target etcd.service
Requires=etcd.service

[Service]
Type=oneshot
RemainAfterExit=yes
EOF

# 创建 etcd 服务
sudo tee /etc/systemd/system/etcd.service > /dev/null <<EOF
[Unit]
Description=etcd Distributed Key-Value Store
After=network.target
Requires=docker.service

[Service]
Type=simple
ExecStart=/usr/bin/docker start -a mooncake-etcd-test
ExecStop=/usr/bin/docker stop mooncake-etcd-test
Restart=always
RestartSec=10s

[Install]
WantedBy=multi-user.target
EOF

# 启用并启动服务
sudo systemctl daemon-reload
sudo systemctl enable etcd.service
sudo systemctl start etcd.service
```

## 🧪 阶段5：测试和验证

### 5.1 连接测试

```bash
# 测试 etcd TLS 连接
cd /path/to/Mooncake/build

# 设置环境变量
export LD_LIBRARY_PATH=/usr/local/lib:$LD_LIBRARY_PATH

# 启动测试节点
./mooncake-transfer-engine/example/transfer_engine_bench \
  --mode=target \
  --metadata_server="config:///etc/mooncake/etcd_config.yaml" \
  --protocol=tcp \
  --local_server_name=test_node \
  --logtostderr=true &
TARGET_PID=$!

# 启动发起节点
./mooncake-transfer-engine/example/transfer_engine_bench \
  --mode=initiator \
  --metadata_server="config:///etc/mooncake/etcd_config.yaml" \
  --protocol=tcp \
  --segment_id=test_node \
  --duration=10

# 清理
kill ${TARGET_PID} 2>/dev/null || true
```

### 5.2 性能基准测试

```bash
# 运行性能基准测试
bash scripts/benchmark_etcd_tls.sh -d 60

# 预期结果：
# - TLS 连接建立：50-100ms
# - 数据传输吞吐：1.8-2.0 GB/s (vs 2.0 GB/s 无TLS)
# - 内存开销：10-20MB 增加
```

### 5.3 安全验证

```bash
# 1. 验证加密连接
tcpdump -i any -s 0 -w etcd_tls_test.pcap 'port 2379' &
TCPDUMP_PID=$!

# 运行 Mooncake 操作
# ... 执行一些 etcd 操作

# 停止抓包并分析
kill ${TCPDUMP_PID}
wait ${TCPDUMP_PID} 2>/dev/null || true
tshark -r etcd_tls_test.pcap -V | grep -A 10 "TLS"

# 2. 验证证书链
openssl verify -CAfile /etc/mooncake/certs/ca.pem \
  /etc/mooncake/certs/client.pem

# 3. 验证文件权限
stat -c %a /etc/mooncake/certs/client-key.pem
# 应该显示: 600
```

## 🔒 阶段6：安全加固

### 6.1 启用 etcd 认证 (可选但推荐)

```bash
# 创建 Mooncake 用户
docker exec etcd1 etcdctl user add mooncake --interactive
docker exec etcd1 etcdctl role add mooncake-role
docker exec etcd1 etcdctl role grant-permission mooncake-role \
  --from=true --prefix=true readwrite mooncake/
docker exec etcd1 etcdctl user grant-role mooncake mooncake-role

# 启用认证
docker exec etcd1 etcdctl auth enable
```

### 6.2 防火墙配置

```bash
# 允许 etcd 端口
sudo ufw allow 2379/tcp
sudo ufw allow 2380/tcp

# 限制只允许特定IP访问 (推荐)
sudo ufw allow from 10.0.0.0/8 to any port 2379
sudo ufw allow from 10.0.0.0/8 to any port 2380
```

### 6.3 证书监控

```bash
# 设置证书过期监控
# 添加到 crontab
0 0 * * * /path/to/Mooncake/scripts/check_cert_expiry.sh >> /var/log/mooncake/cert_check.log 2>&1

# 设置自动轮换
0 2 * * 0 /path/to/Mooncake/scripts/rotate_etcd_certs.sh >> /var/log/mooncake/rotation.log 2>&1
```

## 📊 阶段7：监控和维护

### 7.1 日志监控

```bash
# 查看连接日志
journalctl -u mooncake -f | grep -i "tls\|etcd\|certificate"

# 查看 etcd 日志
docker logs -f mooncake-etcd-test | grep -i "tls\|certificate"
```

### 7.2 性能监控

```bash
# 监控 etcd 性能
docker exec etcd1 etcdctl --endpoints=https://localhost:2379 endpoint status

# 监控 Mooncake 连接
netstat -an | grep 2379
```

### 7.3 故障排除

#### 问题1：TLS 握手失败
```
错误信息: "x509: certificate signed by unknown authority"
解决方案:
1. 检查 CA 证书路径配置
2. 验证服务器证书由正确的 CA 签发
3. 确认 server_name_override 配置正确
```

#### 问题2：连接超时
```
错误信息: "context deadline exceeded"
解决方案:
1. 检查网络连接和防火墙设置
2. 增加 dial_timeout 配置值
3. 验证 etcd 服务器 TLS 配置
```

#### 问题3：权限被拒绝
```
错误信息: "permission denied"
解决方案:
1. 检查证书文件权限 (私钥应为 600)
2. 验证文件所有者正确
3. 检查 SELinux/AppArmor 配置
```

## 🔄 阶段8：证书轮换

### 8.1 手动轮换

```bash
# 运行证书轮换脚本
sudo scripts/rotate_etcd_certs.sh

# 重启 Mooncake 服务
sudo systemctl restart mooncake-target
sudo systemctl restart mooncake-initiator
```

### 8.2 自动轮换设置

```bash
# 编辑 crontab
sudo crontab -e

# 添加以下行（每周日凌晨2点轮换证书）
0 2 * * 0 /path/to/Mooncake/scripts/rotate_etcd_certs.sh >> /var/log/mooncake/rotation.log 2>&1
```

## 📈 阶段9：性能优化

### 9.1 连接池配置

```yaml
# 在 etcd_config.yaml 中添加连接池设置
etcd:
  connection_pool:
    max_connections: 100
    max_idle_connections: 10
    idle_timeout: "60s"
```

### 9.2 TLS 会话恢复

```yaml
# 启用 TLS 会话恢复
etcd:
  tls:
    session_resumption: true
    session_timeout: "300s"
```

### 9.3 硬件加速

```bash
# 检查 AES-NI 支持
lscpu | grep aes

# 如果支持，OpenSSL 会自动使用硬件加速
openssl version
```

## 🎯 部署验证清单

### 基础功能验证
- [ ] etcd 服务正常运行
- [ ] Mooncake 可以连接到 etcd
- [ ] TLS 连接建立成功
- [ ] 基本元数据操作正常

### 安全验证
- [ ] 网络流量已加密
- [ ] 证书链验证正常
- [ ] 文件权限设置正确
- [ ] 无中间人攻击风险

### 性能验证
- [ ] 连接建立时间 < 500ms
- [ ] 数据传输性能下降 < 10%
- [ ] 内存开销增加 < 50MB
- [ ] CPU 使用率增加 < 15%

### 可靠性验证
- [ ] 证书轮换不中断服务
- [ ] etcd 主节点切换正常
- [ ] 网络抖动恢复正常
- [ ] 监控和告警工作正常

## 📞 技术支持

### 日志位置
- etcd 日志：`docker logs mooncake-etcd-test`
- Mooncake 日志：`journalctl -u mooncake`
- 证书轮换日志：`/var/log/mooncake/rotation.log`

### 常用命令

```bash
# 检查 etcd 集群状态
docker exec etcd1 etcdctl -w cluster-health

# 检查证书过期
./scripts/check_cert_expiry.sh

# 测试 TLS 连接
openssl s_client -connect etcd1.example.com:2379 \
  -cert /etc/mooncake/certs/client.pem \
  -key /etc/mooncake/certs/client-key.pem \
  -CAfile /etc/mooncake/certs/ca.pem

# 查看连接状态
netstat -antp | grep 2379
```

## 🔧 维护任务

### 每日任务
- 检查服务状态
- 监控错误日志
- 验证证书有效期

### 每周任务
- 备份配置文件
- 检查性能指标
- 测试故障恢复

### 每月任务
- 安全更新检查
- 性能基准测试
- 容量规划评估

### 季度任务
- 证书轮换演练
- 灾难恢复测试
- 架构评估优化

---

**文档版本**: v1.0  
**最后更新**: 2026-04-15  
**维护者**: Mooncake Team  
**反馈**: 请在 GitHub 上报告问题和建议