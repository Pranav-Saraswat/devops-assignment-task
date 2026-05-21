variable "azure_location" {
  type        = string
  description = "Azure Region to deploy resources"
  default     = "eastus"
}

variable "resource_group_name" {
  type        = string
  description = "Name of the Azure Resource Group"
  default     = "iii-mesh-rg"
}

variable "vnet_cidr" {
  type        = string
  description = "CIDR block for the Virtual Network"
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  type        = string
  description = "CIDR block for the public subnet"
  default     = "10.0.1.0/24"
}

variable "private_subnet_cidr" {
  type        = string
  description = "CIDR block for the private subnet"
  default     = "10.0.2.0/24"
}

variable "gateway_vm_size" {
  type        = string
  description = "VM Size for the API Gateway / Engine VM"
  default     = "Standard_B2s" # 2 vCPUs, 4 GiB RAM
}

variable "caller_vm_size" {
  type        = string
  description = "VM Size for the TypeScript caller worker VM"
  default     = "Standard_B2s" # 2 vCPUs, 4 GiB RAM
}

variable "inference_vm_size" {
  type        = string
  description = "VM Size for the Python inference worker VM"
  default     = "Standard_D4s_v5" # 4 vCPUs, 16 GiB RAM (matching quickstart requirements)
}

variable "admin_username" {
  type        = string
  description = "Administrator username for VMs"
  default     = "azureuser"
}

variable "ssh_public_key_path" {
  type        = string
  description = "Path to the SSH public key file to inject into VMs"
  default     = "~/.ssh/id_rsa.pub"
}
