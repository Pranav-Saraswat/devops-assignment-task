#!/bin/bash
# user_data_caller.sh - Provision the TypeScript Caller Worker VM on Azure
set -e

# Install Node.js 20 LTS from NodeSource
curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
apt-get install -y nodejs git curl

# Create directory structure
mkdir -p /opt/iii/workers/caller-worker/src
mkdir -p /etc

# Write connection env configuration (Interpolated by Terraform)
cat << 'EOF' > /etc/iii-worker.env
III_URL=ws://${gateway_private_ip}:49134
EOF

# Write package.json
cat << 'EOF' > /opt/iii/workers/caller-worker/package.json
{
  "name": "caller-worker",
  "version": "0.1.0",
  "type": "module",
  "description": "Calls inference::run_inference in the Python worker and returns the result",
  "scripts": {
    "dev": "tsx src/worker.ts",
    "build": "tsc"
  },
  "dependencies": {
    "iii-sdk": "0.11.0"
  },
  "devDependencies": {
    "@types/node": "^20.0.0",
    "tsx": "^4.0.0",
    "typescript": "^5.0.0"
  },
  "license": "Apache-2.0"
}
EOF

# Write tsconfig.json
cat << 'EOF' > /opt/iii/workers/caller-worker/tsconfig.json
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "NodeNext",
    "moduleResolution": "NodeNext",
    "esModuleInterop": true,
    "strict": true,
    "skipLibCheck": true,
    "outDir": "./dist"
  },
  "include": ["src/**/*"]
}
EOF

# Write worker.ts
cat << 'EOF' > /opt/iii/workers/caller-worker/src/worker.ts
import { Logger, registerWorker } from 'iii-sdk';

const iii = registerWorker(process.env.III_URL ?? 'ws://localhost:49134');
const logger = new Logger();

iii.registerFunction(
  'inference::get_response',
  async (payload: { messages: Record<string, any>[] } & Record<string, any>) => {
    logger.info('inference::get_response called in TypeScript', payload);

    const result = await iii.trigger({
      function_id: 'inference::run_inference',
      payload,
    });

    return {
      ...result,
      success:
        "You've connected two workers and they're interoperating seamlessly, now let's add a few more workers to expand this project's functionality.",
    };
  },
);

iii.registerFunction(
  'http::run_inference_over_http',
  async (payload: { body: { messages: Record<string, any>[] } & Record<string, any> }) => {
    const result = await iii.trigger({
      function_id: 'inference::get_response',
      payload: payload.body,
    });
    logger.info("Running http inference...")
    return {
      status_code: 200,
      body: { result },
      headers: { 'Content-Type': 'application/json' },
    };
  },
);

iii.registerTrigger({
  type: 'http',
  function_id: 'http::run_inference_over_http',
  config: { api_path: '/v1/chat/completions', http_method: 'POST' },
});

logger.info('Caller worker started - listening for calls');
EOF

# Install node dependencies
cd /opt/iii/workers/caller-worker
npm install

# Fix permissions
chown -R azureuser:azureuser /opt/iii

# Write systemd service file
cat << 'EOF' > /etc/systemd/system/iii-caller.service
[Unit]
Description=iii Caller Worker (TypeScript)
After=network.target

[Service]
Type=simple
User=azureuser
WorkingDirectory=/opt/iii/workers/caller-worker
EnvironmentFile=/etc/iii-worker.env
ExecStart=/usr/bin/npm run dev
Restart=always
RestartSec=5
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

# Reload systemd and start service
systemctl daemon-reload
systemctl enable iii-caller
systemctl start iii-caller

echo "Caller worker provisioned successfully!"
