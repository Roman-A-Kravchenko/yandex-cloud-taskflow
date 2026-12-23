output "network_id" {
  value = yandex_vpc_network.main.id
}

output "subnet_ids" {
  value = { for name, subnet in yandex_vpc_subnet.this : name => subnet.id }
}

output "security_group_ids" {
  value = { for name, sg in yandex_vpc_security_group.this : name => sg.id }
}

output "service_account_ids" {
  value = { for name, sa in yandex_iam_service_account.this : name => sa.id }
}

output "secret_ids" {
  description = "Resource identifiers only. No secret payloads."
  value       = { for name, secret in local.secret_readers : name => secret.id }
}
