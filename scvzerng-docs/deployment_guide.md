# SeaweedFS 生产部署指南

## 一、下载安装包

### 方法1: 从GitHub Releases下载（推荐）

访问 SeaweedFS 的最新发布页面下载对应平台的二进制文件：

```bash
# Linux amd64
wget https://github.com/seaweedfs/seaweedfs/releases/download/3.79/linux_amd64.tar.gz
tar -zxvf linux_amd64.tar.gz
chmod +x weed

# Linux arm64
wget https://github.com/seaweedfs/seaweedfs/releases/download/3.79/linux_arm64.tar.gz
tar -zxvf linux_arm64.tar.gz
chmod +x weed

# macOS
wget https://github.com/seaweedfs/seaweedfs/releases/download/3.79/darwin_amd64.tar.gz
tar -zxvf darwin_amd64.tar.gz
chmod +x weed

# Windows
# 直接下载 weed.exe 文件
```

### 方法2: 使用Go安装

如果你已经安装了Go环境（Go 1.18+）：

```bash
go install github.com/seaweedfs/seaweedfs/weed@latest
# weed 可执行文件会在 $GOPATH/bin 或 $HOME/go/bin 目录
```

### 方法3: 从源码编译

```bash
git clone https://github.com/seaweedfs/seaweedfs.git
cd seaweedfs/weed
make install
# 可执行文件在 $GOPATH/bin 目录
```

### 方法4: 使用Docker镜像

```bash
docker pull chrislusf/seaweedfs:latest
```

## 二、部署架构说明

### 架构组成

```
┌─────────────┐
│   Client    │
└─────────────┘
      │
      ▼
┌─────────────┐      ┌─────────────┐      ┌─────────────┐
│   Filer     │──────│   Master    │──────│  Volume 1   │
│  (端口8888) │      │  (端口9333) │      │  (端口8080) │
└─────────────┘      └─────────────┘      └─────────────┘
                              │                   │
                              │                   │
                              │           ┌─────────────┐
                              │           │  Volume 2   │
                              │           │  (端口8081) │
                              │           └─────────────┘
                              │                   │
                              │           ┌─────────────┐
                              │           │  Volume 3   │
                              │           │  (端口8082) │
                              │           └─────────────┘
```

### 各组件作用

- **Master Server**: 管理volume服务器、分配file id、维护volume映射表
- **Volume Server**: 存储实际的文件数据，每个volume默认32GB
- **Filer**: 提供文件系统接口（目录、文件路径），支持REST API和S3 API

## 三、详细部署步骤

### 3.1 系统准备

在所有服务器上执行：

```bash
# 创建数据目录
mkdir -p /data/seaweedfs/master
mkdir -p /data/seaweedfs/volume
mkdir -p /data/seaweedfs/filer

# 创建日志目录
mkdir -p /var/log/seaweedfs

# 下载weed可执行文件（假设已下载到 /opt/seaweedfs/）
chmod +x /opt/seaweedfs/weed
```

### 3.2 启动Master Server

#### 在Master服务器上执行：

```bash
# 基本启动命令
/opt/seaweedfs/weed master \
  -ip=<master_ip> \
  -ip.bind=0.0.0.0 \
  -port=9333 \
  -mdir=/data/seaweedfs/master \
  -defaultReplication=001 \
  -garbageThreshold=0.3 \
  -volumeSizeLimitMB=32000

# 参数说明：
# -ip: Master服务器的对外IP地址（其他服务器访问用）
# -ip.bind: 绑定的本地IP（0.0.0.0表示监听所有网卡）
# -port: Master服务端口，默认9333
# -mdir: Master元数据存储目录
# -defaultReplication: 默认副本策略，001表示同rack内复制一份
# -garbageThreshold: 垃圾回收阈值，默认0.3表示30%
# -volumeSizeLimitMB: 单个volume大小限制，默认32000（32GB）
```

#### 使用systemd管理Master（推荐）

创建systemd服务文件 `/etc/systemd/system/seaweedfs-master.service`:

```ini
[Unit]
Description=SeaweedFS Master Server
After=network.target

[Service]
Type=simple
User=root
ExecStart=/opt/seaweedfs/weed master \
  -ip=<master_ip> \
  -ip.bind=0.0.0.0 \
  -port=9333 \
  -mdir=/data/seaweedfs/master \
  -defaultReplication=001 \
  -volumeSizeLimitMB=32000
Restart=on-failure
RestartSec=5
StandardOutput=file:/var/log/seaweedfs/master.log
StandardError=file:/var/log/seaweedfs/master-error.log

[Install]
WantedBy=multi-user.target
```

启动服务：

```bash
systemctl daemon-reload
systemctl enable seaweedfs-master
systemctl start seaweedfs-master
systemctl status seaweedfs-master
```

### 3.3 启动多个Volume Server

#### Volume Server 1 (在同一机器或机器1)

```bash
# 基本启动命令
/opt/seaweedfs/weed volume \
  -ip=<volume1_ip> \
  -ip.bind=0.0.0.0 \
  -port=8080 \
  -dir=/data/seaweedfs/volume1 \
  -max=100 \
  -master=<master_ip>:9333 \
  -dataCenter=dc1 \
  -rack=rack1

# 参数说明：
# -ip: Volume服务器的对外IP地址
# -port: Volume服务端口，默认8080
# -dir: Volume数据存储目录
# -max: 最大volume数量，每个volume 32GB
# -master: Master服务器地址
# -dataCenter: 数据中心名称（用于跨DC复制）
# -rack: 机架名称（用于rack-aware复制）
```

#### Volume Server 2 (在机器2)

```bash
/opt/seaweedfs/weed volume \
  -ip=<volume2_ip> \
  -ip.bind=0.0.0.0 \
  -port=8080 \
  -dir=/data/seaweedfs/volume2 \
  -max=100 \
  -master=<master_ip>:9333 \
  -dataCenter=dc1 \
  -rack=rack2
```

#### Volume Server 3 (在机器3)

```bash
/opt/seaweedfs/weed volume \
  -ip=<volume3_ip> \
  -ip.bind=0.0.0.0 \
  -port=8080 \
  -dir=/data/seaweedfs/volume3 \
  -max=100 \
  -master=<master_ip>:9333 \
  -dataCenter=dc2 \
  -rack=rack1
```

#### 使用systemd管理Volume Server

创建 `/etc/systemd/system/seaweedfs-volume.service`:

```ini
[Unit]
Description=SeaweedFS Volume Server
After=network.target seaweedfs-master.service
Wants=seaweedfs-master.service

[Service]
Type=simple
User=root
ExecStart=/opt/seaweedfs/weed volume \
  -ip=<volume_ip> \
  -ip.bind=0.0.0.0 \
  -port=8080 \
  -dir=/data/seaweedfs/volume \
  -max=100 \
  -master=<master_ip>:9333
Restart=on-failure
RestartSec=5
StandardOutput=file:/var/log/seaweedfs/volume.log
StandardError=file:/var/log/seaweedfs/volume-error.log

[Install]
WantedBy=multi-user.target
```

启动服务：

```bash
systemctl daemon-reload
systemctl enable seaweedfs-volume
systemctl start seaweedfs-volume
systemctl status seaweedfs-volume
```

### 3.4 启动Filer Server

#### 在Filer服务器上执行：

```bash
# 基本启动命令（使用默认的leveldb存储元数据）
/opt/seaweedfs/weed filer \
  -ip=<filer_ip> \
  -ip.bind=0.0.0.0 \
  -port=8888 \
  -master=<master_ip>:9333 \
  -dir=/data/seaweedfs/filer

# 参数说明：
# -ip: Filer服务器的对外IP地址
# -port: Filer服务端口，默认8888
# -master: Master服务器地址
# -dir: Filer默认元数据存储目录（leveldb）
```

#### 使用外部数据库存储Filer元数据（推荐生产环境）

**使用MySQL作为元数据存储：**

```bash
/opt/seaweedfs/weed filer \
  -ip=<filer_ip> \
  -ip.bind=0.0.0.0 \
  -port=8888 \
  -master=<master_ip>:9333 \
  -filer.store=mysql \
  -filer.store.mysql.hostname=<mysql_host> \
  -filer.store.mysql.port=3306 \
  -filer.store.mysql.username=<username> \
  -filer.store.mysql.password=<password> \
  -filer.store.mysql.database=seaweedfs_filer
```

**使用PostgreSQL：**

```bash
/opt/seaweedfs/weed filer \
  -ip=<filer_ip> \
  -ip.bind=0.0.0.0 \
  -port=8888 \
  -master=<master_ip>:9333 \
  -filer.store=postgres \
  -filer.store.postgres.hostname=<postgres_host> \
  -filer.store.postgres.port=5432 \
  -filer.store.postgres.username=<username> \
  -filer.store.postgres.password=<password> \
  -filer.store.postgres.database=seaweedfs_filer
```

**使用Redis：**

```bash
/opt/seaweedfs/weed filer \
  -ip=<filer_ip> \
  -ip.bind=0.0.0.0 \
  -port=8888 \
  -master=<master_ip>:9333 \
  -filer.store=redis \
  -filer.store.redis.address=<redis_host>:6379 \
  -filer.store.redis.password=<password> \
  -filer.store.redis.database=0
```

#### 使用systemd管理Filer

创建 `/etc/systemd/system/seaweedfs-filer.service`:

```ini
[Unit]
Description=SeaweedFS Filer Server
After=network.target seaweedfs-master.service seaweedfs-volume.service
Wants=seaweedfs-master.service seaweedfs-volume.service

[Service]
Type=simple
User=root
ExecStart=/opt/seaweedfs/weed filer \
  -ip=<filer_ip> \
  -ip.bind=0.0.0.0 \
  -port=8888 \
  -master=<master_ip>:9333
Restart=on-failure
RestartSec=5
StandardOutput=file:/var/log/seaweedfs/filer.log
StandardError=file:/var/log/seaweedfs/filer-error.log

[Install]
WantedBy=multi-user.target
```

启动服务：

```bash
systemctl daemon-reload
systemctl enable seaweedfs-filer
systemctl start seaweedfs-filer
systemctl status seaweedfs-filer
```

## 四、验证部署

### 4.1 检查服务状态

```bash
# 检查Master状态
curl http://<master_ip>:9333/cluster/status
curl http://<master_ip>:9333/dir/status

# 查看Volume服务器列表
curl http://<master_ip>:9333/dir/lookup?volumeId=1

# 查看拓扑信息
curl http://<master_ip>:9333/topology/data
```

### 4.2 测试文件上传

```bash
# 分配文件ID
curl http://<master_ip>:9333/dir/assign
# 返回类似：{"count":1,"fid":"3,01637037d6","url":"127.0.0.1:8080","publicUrl":"localhost:8080"}

# 上传文件（使用返回的url和fid）
curl -F file=@/tmp/test.jpg http://<volume_ip>:8080/3,01637037d6

# 通过Filer上传（推荐）
curl -F file=@/tmp/test.jpg http://<filer_ip>:8888/path/to/test.jpg
```

### 4.3 测试文件下载

```bash
# 通过Volume Server直接下载
curl http://<volume_ip>:8080/3,01637037d6

# 通过Filer下载（推荐）
curl http://<filer_ip>:8888/path/to/test.jpg
```

### 4.4 检查Web UI

访问各个服务的Web界面：

- **Master UI**: http://<master_ip>:9333
- **Volume UI**: http://<volume_ip>:8080/ui
- **Filer UI**: http://<filer_ip>:8888

## 五、配置优化建议

### 5.1 Master配置

```bash
# 生产环境推荐参数
weed master \
  -ip=<master_ip> \
  -port=9333 \
  -mdir=/data/master \
  -defaultReplication=010 \
  -garbageThreshold=0.3 \
  -volumeSizeLimitMB=32000 \
  -pulseSeconds=5 \
  -electionTimeout=10s \
  -metricsPort=9324
```

### 5.2 Volume配置

```bash
# 生产环境推荐参数
weed volume \
  -ip=<volume_ip> \
  -port=8080 \
  -dir=/data/volume \
  -max=200 \
  -master=<master_ip>:9333 \
  -dataCenter=dc1 \
  -rack=rack1 \
  -index=leveldb \
  -publicUrl=<public_url> \
  -preStopSeconds=10 \
  -metricsPort=9325
```

### 5.3 Filer配置

```bash
# 生产环境推荐参数（使用MySQL）
weed filer \
  -ip=<filer_ip> \
  -port=8888 \
  -master=<master_ip>:9333 \
  -filer.store=mysql \
  -filer.store.mysql.hostname=<mysql_host> \
  -filer.store.mysql.port=3306 \
  -filer.store.mysql.username=seaweedfs \
  -filer.store.mysql.password=<password> \
  -filer.store.mysql.database=seaweedfs_filer \
  -filer.store.mysql.create_table=true \
  -defaultLevelReplication=010 \
  -metricsPort=9326
```

## 六、副本策略说明

副本策略格式为 `<跨数据中心副本数><跨Rack副本数><同Rack副本数>`：

- `000`: 无副本
- `001`: 同Rack内复制1份（推荐测试环境）
- `010`: 跨Rack但同数据中心复制1份（推荐生产环境）
- `100`: 跨数据中心复制1份
- `200`: 跨数据中心复制2份
- `110`: 跨Rack1份 + 跨数据中心1份

## 七、常见问题处理

### 7.1 Volume Server无法连接Master

检查：
- Master服务是否正常启动
- 防火墙是否开放端口
- IP地址配置是否正确

```bash
# 检查端口连通性
telnet <master_ip> 9333

# 检查防火墙（Linux）
firewall-cmd --add-port=9333/tcp --permanent
firewall-cmd --add-port=8080/tcp --permanent
firewall-cmd --add-port=8888/tcp --permanent
firewall-cmd --reload
```

### 7.2 Filer元数据存储失败

检查：
- 数据库连接是否正常
- 数据库用户权限
- 数据库表是否创建成功

```bash
# MySQL初始化
mysql -u root -p
CREATE DATABASE seaweedfs_filer;
CREATE USER 'seaweedfs'@'%' IDENTIFIED BY 'password';
GRANT ALL PRIVILEGES ON seaweedfs_filer.* TO 'seaweedfs'@'%';
FLUSH PRIVILEGES;
```

### 7.3 Volume空间不足

解决方法：
- 添加新的Volume Server
- 增加现有Volume Server的 `-max` 参数值
- 执行volume重新平衡

```bash
# 重新平衡volume
curl "http://<master_ip>:9333/volume/balance?collection=&dc="
```

## 八、监控和维护

### 8.1 日志查看

```bash
# 查看Master日志
tail -f /var/log/seaweedfs/master.log

# 查看Volume日志
tail -f /var/log/seaweedfs/volume.log

# 查看Filer日志
tail -f /var/log/seaweedfs/filer.log
```

### 8.2 性能监控

使用内置metrics接口：
- Master: http://<master_ip>:9324/metrics
- Volume: http://<volume_ip>:9325/metrics
- Filer: http://<filer_ip>:9326/metrics

### 8.3 数据备份

```bash
# Volume数据备份（复制volume目录）
rsync -av /data/seaweedfs/volume/ /backup/volume/

# Filer元数据备份（数据库备份）
mysqldump -u seaweedfs -p seaweedfs_filer > filer_backup.sql
```

## 九、使用Docker Compose部署（可选）

创建 `seaweedfs-compose.yml`:

```yaml
version: '3.9'

services:
  master:
    image: chrislusf/seaweedfs:latest
    ports:
      - 9333:9333
      - 19333:19333
    command: 'master -ip=master -ip.bind=0.0.0.0'
    volumes:
      - /data/seaweedfs/master:/data

  volume1:
    image: chrislusf/seaweedfs:latest
    ports:
      - 8080:8080
      - 18080:18080
    command: 'volume -ip=volume1 -master="master:9333" -ip.bind=0.0.0.0 -port=8080 -dir=/data -max=100'
    volumes:
      - /data/seaweedfs/volume1:/data
    depends_on:
      - master

  volume2:
    image: chrislusf/seaweedfs:latest
    ports:
      - 8081:8081
      - 18081:18081
    command: 'volume -ip=volume2 -master="master:9333" -ip.bind=0.0.0.0 -port=8081 -dir=/data -max=100'
    volumes:
      - /data/seaweedfs/volume2:/data
    depends_on:
      - master

  volume3:
    image: chrislusf/seaweedfs:latest
    ports:
      - 8082:8082
      - 18082:18082
    command: 'volume -ip=volume3 -master="master:9333" -ip.bind=0.0.0.0 -port=8082 -dir=/data -max=100'
    volumes:
      - /data/seaweedfs/volume3:/data
    depends_on:
      - master

  filer:
    image: chrislusf/seaweedfs:latest
    ports:
      - 8888:8888
      - 18888:18888
    command: 'filer -ip=filer -master="master:9333" -ip.bind=0.0.0.0'
    volumes:
      - /data/seaweedfs/filer:/data
    depends_on:
      - master
      - volume1
      - volume2
      - volume3
```

启动：

```bash
docker compose -f seaweedfs-compose.yml up -d
```

## 十、快速测试脚本

创建完整的测试脚本：

```bash
#!/bin/bash
# seaweedfs_test.sh

MASTER_IP="localhost"
FILER_IP="localhost"

echo "=== SeaweedFS 部署测试 ==="

# 1. 检查Master状态
echo "检查Master状态..."
curl -s http://${MASTER_IP}:9333/cluster/status
echo ""

# 2. 检查Volume服务器
echo "检查Volume服务器..."
curl -s http://${MASTER_IP}:9333/dir/status
echo ""

# 3. 测试上传文件
echo "测试上传文件..."
ASSIGN_RESULT=$(curl -s http://${MASTER_IP}:9333/dir/assign)
echo "分配结果: ${ASSIGN_RESULT}"

FID=$(echo ${ASSIGN_RESULT} | jq -r '.fid')
URL=$(echo ${ASSIGN_RESULT} | jq -r '.url')

echo "上传文件到: http://${URL}/${FID}"
curl -F file=@/etc/hosts http://${URL}/${FID}
echo ""

# 4. 测试下载文件
echo "测试下载文件..."
curl -I http://${URL}/${FID}
echo ""

# 5. 测试Filer上传
echo "测试Filer上传..."
curl -F file=@/etc/hosts http://${FILER_IP}:8888/test/hosts.txt
echo ""

# 6. 测试Filer下载
echo "测试Filer下载..."
curl -I http://${FILER_IP}:8888/test/hosts.txt
echo ""

# 7. 查看Filer目录
echo "查看Filer目录..."
curl -s http://${FILER_IP}:8888/test/?pretty=y
echo ""

echo "=== 测试完成 ==="
```

运行测试：

```bash
chmod +x seaweedfs_test.sh
./seaweedfs_test.sh
```