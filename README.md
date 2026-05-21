# Distributed LLM Worker Mesh Deployment (Azure)

This repository implements a secure, distributed, multi-VM deployment of the `quickstart` Small Language Model (SLM) inferencing prototype. It uses **Terraform** for Infrastructure-as-Code (IaC) to provision a secure network on Microsoft Azure, wires Python and TypeScript workers together over WebSockets using the `iii` engine, and exposes model inference behind an Nginx-backed public API Gateway.

---

## 1. Architecture Overview & Network Hygiene

To comply with strict network security policies, the worker instances hosting the application logic and models run in a **Private Subnet** and have no public IP addresses. They cannot be reached directly from the public internet.

The **API Gateway VM** is placed in the **Public Subnet** and acts as the single entry point. It hosts the `iii` engine and an Nginx reverse proxy. Outbound internet access is enabled for the private subnet VMs using an **Azure NAT Gateway** to allow downloading dependencies (pip, npm) and model weights from Hugging Face.

### Network & RPC Architecture Diagram

```text
========================================================================================
                            AZURE VIRTUAL NETWORK (10.0.0.0/16)
========================================================================================

                 +----------------------------------------------------+
                 |                   PUBLIC SUBNET                    |
                 |                    (10.0.1.0/24)                   |
                 |                                                    |
                 |   +--------------------------------------------+   |
                 |   |          API Gateway VM (VM 1)             |   |
  Public HTTP ---|-->| - Public IP: 20.102.12.34                  |   |
  POST /v1/chat  |   | - Nginx (Reverse Proxy Port 80 -> 3111)    |   |
  /completions   |   | - iii Engine (Ports: 3111, 49134)          |   |
                 |   +-------------------------^------------------+   |
                 |                             |                      |
                 |   +-------------------------v------------------+   |
                 |   |        Azure NAT Gateway (Provides outbound|   |
                 |   |        Internet access to Private Subnet)  |   |
                 |   +-------------------------^------------------+   |
                 +-----------------------------|----------------------+
                                               |
                 +-----------------------------|----------------------+
                 |                   PRIVATE SUBNET                   |
                 |                    (10.0.2.0/24)                   |
                 |                             |                      |
                 |                             |                      |
                 |        +--------------------+--------------------+ |
                 |        |                                         | |
                 |  +-----v------------------+                +-----v------------------+
                 |  | TS Caller Worker (VM 3)|                | Py Inference Worker(VM2|
                 |  | - Private IP: 10.0.2.50|                | - Private IP: 10.0.2.80|
                 |  | - Connects to Engine   |                | - Connects to Engine   |
                 |  |   via WS               |                |   via WS               |
                 |  | - Handles http trigger |                | - Loads Gemma-3-270m   |
                 |  |   & routes requests    |                | - Runs local LLM       |
                 |  +------------------------+                +------------------------+
                 |                                                                     |
                 +---------------------------------------------------------------------+
```

### RPC and Data Flow
1. **Inbound Request**: A client sends a public HTTP `POST` request to `/v1/chat/completions` on Port `80` of the Gateway VM.
2. **Reverse Proxying**: Nginx routes the request to the `iii-engine` HTTP server running on Port `3111`.
3. **Trigger Matching**: The `iii-engine` routes the HTTP request to the TypeScript **Caller Worker (VM 3)** via its WebSocket connection.
4. **Inter-worker RPC**: The Caller Worker triggers `inference::run_inference` through the `iii-engine` WebSocket mesh.
5. **Model Inference**: The `iii-engine` routes the request to the Python **Inference Worker (VM 2)**. The worker applies the tokenizer chat template, executes inference using Gemma-3-270m (GGUF, Q8) via PyTorch/Transformers, and returns the result.
6. **Outbound Response**: The response travels back through: `Inference Worker` -> `iii-engine` -> `Caller Worker` -> `iii-engine` -> `Nginx` -> `Client`.

---

## 2. API Specification & Usage

The API gateway exposes an OpenAI-compatible endpoint for chat completions.

* **Endpoint**: `POST http://<gateway-public-ip>/v1/chat/completions`
* **Content-Type**: `application/json`

### Sample Request Payload

```json
{
  "messages": [
    {
      "role": "user",
      "content": "Explain quantum entanglement in one sentence."
    }
  ]
}
```

### Sample cURL Command

Replace `<gateway-public-ip>` with the actual public IP address output by Terraform:

```bash
curl -X POST http://<gateway-public-ip>/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "messages": [
      {
        "role": "user",
        "content": "Explain quantum entanglement in one sentence."
      }
    ]
  }'
```

### Sample Response Payload

```json
{
  "result": {
    "response": "Quantum entanglement is a physical phenomenon where two or more particles become interconnected, such that the state of one instantaneously influences the state of the other, regardless of the distance separating them.",
    "success": "You've connected two workers and they're interoperating seamlessly, now let's add a few more workers to expand this project's functionality."
  }
}
```

---

## 3. Redeployment Guide (From Scratch)

Follow these steps to deploy the entire stack in a fresh Azure subscription.

### Prerequisites
- Install [Terraform](https://developer.hashicorp.com/terraform/downloads) (>= 1.0.0).
- Install the [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli) and authenticate:
  ```bash
  az login
  ```
- Generate or prepare an SSH public key (default location: `~/.ssh/id_rsa.pub`). You can generate one using:
  ```bash
  ssh-keygen -t rsa -b 4096 -C "azureuser" -f ~/.ssh/id_rsa -N ""
  ```

### Provisioning the Infrastructure
1. Navigate to the `terraform/` directory:
   ```bash
   cd terraform
   ```
2. Initialize Terraform and download the Azure provider:
   ```bash
   terraform init
   ```
3. (Optional) Customize variables in `variables.tf` (e.g. `azure_location`, `admin_username`, or VM sizes).
4. Run plan to preview resources:
   ```bash
   terraform plan
   ```
5. Apply the configuration to provision the network and VMs:
   ```bash
   terraform apply -auto-approve
   ```
6. Take note of the printed outputs:
   - `gateway_public_ip`
   - `api_endpoint`
   - `inference_worker_private_ip`
   - `caller_worker_private_ip`

### Automating Instance Initialization
The provisioning scripts are embedded within the Terraform `custom_data` configurations under `terraform/templates/`:
* `user_data_gateway.sh`: Automatically downloads and installs the `iii` CLI engine, writes `config.yaml` to bind to `0.0.0.0`, registers the systemd unit `iii-engine.service` under user `azureuser`, and installs/configures Nginx as a reverse proxy.
* `user_data_inference.sh`: Installs Python, pip, PyTorch, Transformers, writes the worker code, configures the environment file (`/etc/iii-worker.env` pointing to the gateway's private IP), and registers and starts `iii-inference.service` to load Gemma-3-270m.
* `user_data_caller.sh`: Installs Node.js, npm, runs package installation, configures connection environment, and starts the TypeScript worker service `iii-caller.service` under user `azureuser`.

Once Terraform completes, the systemd services will start up, fetch dependencies, and download the model automatically (this can take 3-5 minutes depending on network throughput for downloading PyTorch and the model weights).

---

## 4. Production Hardening & Scaling Writeup

### Production Hardening Recommendations

Before deploying this mesh to production, the following security and operational enhancements should be implemented:

1. **Transport Layer Security (TLS/HTTPS)**:
   - Expose the API Gateway only over HTTPS (Port 443). Enable SSL/TLS termination on Nginx using certificates from Let's Encrypt (via Certbot) or Azure Key Vault / Azure Application Gateway.
   - Secure the internal WebSocket connections between workers and the engine using Encrypted WebSockets (`wss://`).
2. **API Authentication and Rate Limiting**:
   - Implement bearer token auth (e.g., API keys, JWTs) at the Nginx Gateway or within a dedicated gateway worker to prevent unauthorized access.
   - Configure rate-limiting zones in Nginx to prevent DDoS attacks and fair-share resource allocation.
3. **VPC Network Isolation & Bastion Host / Azure Bastion**:
   - Remove direct SSH ingress (Port 22) from `0.0.0.0/0` on the Gateway VM. Instead, use **Azure Bastion** for secure VM access, or restrict security groups to a specific administrative IP range.
   - Restrict Network Security Group (NSG) rules to only permit WebSocket port `49134` connections explicitly from the private worker subnets.
4. **Structured Logging, Monitoring & Tracing**:
   - Integrate Prometheus and Grafana or Azure Monitor to track VM CPU/Memory usage and token throughput.
   - Connect OpenTelemetry tracing (offered by `iii-observability`) to an exporter like Jaeger or Azure Application Insights to debug latency spikes across the RPC worker chain.

---

### Scaling to a 100x Larger Model (e.g., 27B+ Parameters)

If the model sizes scales up by 100x (e.g., from Gemma-3-270M to a 27B parameter or larger model like Llama-3-70B), the current single CPU instance architecture will suffer from out-of-memory errors and extreme latency. We would redesign the stack as follows:

1. **GPU Acceleration & Scaled Infrastructure**:
   - Shift the Inference Worker VM to GPU-optimized instances (e.g., Azure `NCv3` or `ND` series instances with NVIDIA V100 or A100 GPUs).
   - Use high-bandwidth GPU memory (VRAM) to hold the model weights. A 70B model in 8-bit precision requires ~75GB of VRAM (requiring 8x V100 or 2x A100 GPUs).
2. **Distributed Inference Frameworks**:
   - Replace standard PyTorch/Transformers with specialized high-performance serving engines like **vLLM**, **TGI (Text Generation Inference)**, or **TensorRT-LLM**.
   - These engines support continuous batching, PagedAttention, and KV caching, which increase token throughput by orders of magnitude.
3. **Model Parallelism (Sharding)**:
   - Divide the model across multiple GPUs or VMs using **Tensor Parallelism** (splitting layers horizontally within a single node) and **Pipeline Parallelism** (splitting layers vertically across nodes).
   - Frameworks like Ray or Megatron-LM can orchestrate this partition.
4. **Model Quantization**:
   - Compress the model weights using techniques like GPTQ, AWQ, or FP8/INT4 quantization. This reduces VRAM requirements by 2-4x with minimal impact on accuracy.
5. **Autoscaling Inference Pool**:
   - Run the Inference Workers in a Virtual Machine Scale Set (VMSS) behind a private Load Balancer. Since `iii` workers register dynamically over WebSockets, the engine can load-balance incoming inference requests across multiple active GPU worker nodes.
