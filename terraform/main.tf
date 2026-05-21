terraform {
  required_version = ">= 1.0.0"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.0"
    }
  }
}

provider "azurerm" {
  features {}
}

# 1. Resource Group
resource "azurerm_resource_group" "rg" {
  name     = var.resource_group_name
  location = var.azure_location
}

# 2. Virtual Network (VNet)
resource "azurerm_virtual_network" "vnet" {
  name                = "iii-mesh-vnet"
  address_space       = [var.vnet_cidr]
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
}

# 3. Public Subnet (for Gateway VM)
resource "azurerm_subnet" "public" {
  name                 = "public-subnet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [var.public_subnet_cidr]
}

# 4. Private Subnet (for Workers)
resource "azurerm_subnet" "private" {
  name                 = "private-subnet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [var.private_subnet_cidr]
}

# 5. Public IP for NAT Gateway
resource "azurerm_public_ip" "nat_ip" {
  name                = "iii-mesh-nat-ip"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

# 6. Azure NAT Gateway (for Private Subnet Outbound Access)
resource "azurerm_nat_gateway" "nat" {
  name                = "iii-mesh-nat-gateway"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  sku_name            = "Standard"
}

# Associate Public IP with NAT Gateway
resource "azurerm_nat_gateway_public_ip_association" "nat_ip_assoc" {
  nat_gateway_id       = azurerm_nat_gateway.nat.id
  public_ip_address_id = azurerm_public_ip.nat_ip.id
}

# Associate NAT Gateway with Private Subnet
resource "azurerm_subnet_nat_gateway_association" "private_nat_assoc" {
  subnet_id      = azurerm_subnet.private.id
  nat_gateway_id = azurerm_nat_gateway.nat.id
}

# 7. Public IP for API Gateway VM
resource "azurerm_public_ip" "gateway_ip" {
  name                = "iii-gateway-public-ip"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

# 8. Network Security Group for API Gateway (Public Subnet)
resource "azurerm_network_security_group" "gateway_nsg" {
  name                = "iii-gateway-nsg"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  # Allow Public HTTP
  security_rule {
    name                       = "allow-http"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  # Allow Public SSH
  security_rule {
    name                       = "allow-ssh"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  # Allow Public iii HTTP
  security_rule {
    name                       = "allow-iii-http"
    priority                   = 120
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "3111"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  # Allow WebSocket Connections from VNet
  security_rule {
    name                       = "allow-websocket-vnet"
    priority                   = 130
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "49134"
    source_address_prefix      = "VirtualNetwork"
    destination_address_prefix = "*"
  }
}

# 9. Network Security Group for Workers (Private Subnet)
resource "azurerm_network_security_group" "worker_nsg" {
  name                = "iii-worker-nsg"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  # Allow Internal traffic from within VNet
  security_rule {
    name                       = "allow-internal-vnet"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "VirtualNetwork"
    destination_address_prefix = "VirtualNetwork"
  }
}

# 10. Network Interfaces
resource "azurerm_network_interface" "gateway_nic" {
  name                = "iii-gateway-nic"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.public.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.gateway_ip.id
  }
}

resource "azurerm_network_interface" "inference_nic" {
  name                = "iii-inference-nic"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.private.id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_network_interface" "caller_nic" {
  name                = "iii-caller-nic"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.private.id
    private_ip_address_allocation = "Dynamic"
  }
}

# Associate NSG with Network Interfaces
resource "azurerm_network_interface_security_group_association" "gateway_nsg_assoc" {
  network_interface_id      = azurerm_network_interface.gateway_nic.id
  network_security_group_id = azurerm_network_security_group.gateway_nsg.id
}

resource "azurerm_network_interface_security_group_association" "inference_nsg_assoc" {
  network_interface_id      = azurerm_network_interface.inference_nic.id
  network_security_group_id = azurerm_network_security_group.worker_nsg.id
}

resource "azurerm_network_interface_security_group_association" "caller_nsg_assoc" {
  network_interface_id      = azurerm_network_interface.caller_nic.id
  network_security_group_id = azurerm_network_security_group.worker_nsg.id
}

# 11. Virtual Machine - API Gateway / Engine
resource "azurerm_linux_virtual_machine" "gateway" {
  name                = "iii-gateway"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  size                = var.gateway_vm_size
  admin_username      = var.admin_username
  network_interface_ids = [
    azurerm_network_interface.gateway_nic.id,
  ]

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(var.ssh_public_key_path)
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts"
    version   = "latest"
  }

  custom_data = base64encode(file("${path.module}/templates/user_data_gateway.sh"))

  tags = {
    Environment = "DevOps Assignment"
  }
}

# 12. Virtual Machine - Python Inference Worker
resource "azurerm_linux_virtual_machine" "inference_worker" {
  name                = "iii-inference"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  size                = var.inference_vm_size
  admin_username      = var.admin_username
  network_interface_ids = [
    azurerm_network_interface.inference_nic.id,
  ]

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(var.ssh_public_key_path)
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts"
    version   = "latest"
  }

  custom_data = base64encode(templatefile("${path.module}/templates/user_data_inference.sh", {
    gateway_private_ip = azurerm_network_interface.gateway_nic.private_ip_address
  }))

  tags = {
    Environment = "DevOps Assignment"
  }

  depends_on = [azurerm_linux_virtual_machine.gateway]
}

# 13. Virtual Machine - TypeScript Caller Worker
resource "azurerm_linux_virtual_machine" "caller_worker" {
  name                = "iii-caller"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  size                = var.caller_vm_size
  admin_username      = var.admin_username
  network_interface_ids = [
    azurerm_network_interface.caller_nic.id,
  ]

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(var.ssh_public_key_path)
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts"
    version   = "latest"
  }

  custom_data = base64encode(templatefile("${path.module}/templates/user_data_caller.sh", {
    gateway_private_ip = azurerm_network_interface.gateway_nic.private_ip_address
  }))

  tags = {
    Environment = "DevOps Assignment"
  }

  depends_on = [azurerm_linux_virtual_machine.gateway]
}
