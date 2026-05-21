#!/bin/bash
# user_data_gateway.sh - Provision the API Gateway VM on Azure
set -e

# Update package lists
apt-get update -y
apt-get install -y curl git nginx unzip

# Install iii engine
curl -fsSL https://install.iii.dev/iii/main/install.sh | sh
# Ensure iii binary is in path
if [ -f /root/.iii/bin/iii ]; then
  cp /root/.iii/bin/iii /usr/local/bin/iii
fi

# Create directory structure
mkdir -p /opt/iii/data
chown -R azureuser:azureuser /opt/iii

# Write config.yaml to /opt/iii/config.yaml
cat << 'EOF' > /opt/iii/config.yaml
workers:
  - name: iii-observability
    config:
      enabled: true
      service_name: iii
      exporter: memory
      memory_max_spans: 10000
      metrics_enabled: true
      metrics_exporter: memory
      logs_enabled: true
      logs_exporter: memory
      logs_console_output: true
      sampling_ratio: 1.0

  - name: iii-queue
    config:
      adapter:
        name: builtin
  - name: iii-state
    config:
      adapter:
        name: kv
        config:
          store_method: file_based
          file_path: ./data/state_store.db
  - name: iii-http
    config:
      port: 3111
      host: 0.0.0.0
      default_timeout: 60000
      concurrency_request_limit: 1024
      cors:
        allowed_origins:
        - '*'
        allowed_methods:
        - GET
        - POST
        - PUT
        - DELETE
        - OPTIONS
EOF

# Setup systemd service for iii-engine
cat << 'EOF' > /etc/systemd/system/iii-engine.service
[Unit]
Description=iii Engine Daemon
After=network.target

[Service]
Type=simple
User=azureuser
WorkingDirectory=/opt/iii
ExecStart=/usr/local/bin/iii --config /opt/iii/config.yaml
Restart=always
RestartSec=5
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
EOF

# Reload and start iii-engine
systemctl daemon-reload
systemctl enable iii-engine
systemctl start iii-engine

# Configure Nginx as reverse proxy to iii-http (port 3111)
cat << 'EOF' > /etc/nginx/sites-available/default
server {
    listen 80 default_server;
    listen [::]:80 default_server;

    server_name _;

    location / {
        proxy_pass http://127.0.0.1:3111;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host $host;
        proxy_cache_bypass $http_upgrade;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }
}
EOF

# Restart Nginx
systemctl restart nginx
systemctl enable nginx

echo "Gateway provisioned successfully!"
