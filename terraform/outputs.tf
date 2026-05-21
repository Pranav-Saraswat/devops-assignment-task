output "resource_group_name" {
  value       = azurerm_resource_group.rg.name
  description = "Name of the Azure Resource Group"
}

output "gateway_public_ip" {
  value       = azurerm_public_ip.gateway_ip.ip_address
  description = "Public IP address of the API Gateway / Engine VM"
}

output "gateway_private_ip" {
  value       = azurerm_network_interface.gateway_nic.private_ip_address
  description = "Private IP address of the API Gateway / Engine VM"
}

output "inference_worker_private_ip" {
  value       = azurerm_network_interface.inference_nic.private_ip_address
  description = "Private IP address of the Python inference worker VM"
}

output "caller_worker_private_ip" {
  value       = azurerm_network_interface.caller_nic.private_ip_address
  description = "Private IP address of the TypeScript caller worker VM"
}

output "api_endpoint" {
  value       = "http://${azurerm_public_ip.gateway_ip.ip_address}/v1/chat/completions"
  description = "Public endpoint for querying model inference"
}
