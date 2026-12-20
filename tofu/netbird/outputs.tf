output "operator_token" {
  value     = netbird_token.operator.token
  sensitive = true
}

output "proxy_token" {
  value     = jsondecode(restapi_object.proxy_token.create_response).plain_token
  sensitive = true
}
