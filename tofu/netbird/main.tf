data "netbird_user" "owner" {
  email = var.owner_email
}

resource "netbird_account_settings" "this" {
  peer_login_expiration_enabled = true
  peer_login_expiration         = 7 * 24 * 60 * 60
  network_range                 = var.network_range
}

resource "netbird_group" "owner" {
  name = "owner"

  lifecycle {
    ignore_changes = [peers]
  }
}

import {
  to = netbird_user.owner
  id = data.netbird_user.owner.id
}

resource "netbird_user" "owner" {
  is_service_user = false
  role            = "owner"
  auto_groups     = [netbird_group.owner.id]

  # WARN: destroying this deletes the account owner
  lifecycle {
    prevent_destroy = true
  }
}

# NOTE: netbird refuses every name in its zones that it holds no record for,
# instead of passing it on to the public dns. So no zone may cover a name knot
# serves, like ovy.sinanmohd.com and gateway.ovy.sinanmohd.com. The operator's
# records get a subdomain of their own, each private service a zone of its own
resource "netbird_dns_zone" "k8s_ovy" {
  name                = "k8s.ovy.sinanmohd.com"
  domain              = "k8s.ovy.sinanmohd.com"
  enabled             = true
  distribution_groups = [netbird_group.owner.id]
}

resource "netbird_dns_zone" "private_gateway" {
  for_each = var.private_services

  name                = "${each.key}.sinanmohd.com"
  domain              = "${each.key}.sinanmohd.com"
  enabled             = true
  distribution_groups = [netbird_group.owner.id]
}

resource "netbird_dns_record" "private_gateway" {
  for_each = var.private_services

  zone_id = netbird_dns_zone.private_gateway[each.key].id
  name    = netbird_dns_zone.private_gateway[each.key].domain
  type    = "CNAME"
  content = "cilium-gateway-gateway-system-private.gateway-system.${netbird_dns_zone.k8s_ovy.domain}"
}

resource "netbird_group" "private_gateway" {
  name = "private-gateway"

  lifecycle {
    ignore_changes = [peers, resources]
  }
}

data "netbird_group" "all" {
  name = "All"
}

resource "netbird_policy" "owner" {
  name    = "owner"
  enabled = true

  rule {
    name          = "owner to everything"
    action        = "accept"
    enabled       = true
    bidirectional = false
    protocol      = "all"
    sources       = [netbird_group.owner.id]
    destinations = [
      data.netbird_group.all.id,
      netbird_group.private_gateway.id,
    ]
  }
}

data "netbird_peer" "exit_node" {
  for_each = toset(flatten([for exit_node in var.exit_nodes : exit_node.peers]))

  name = each.key
}

# TODO: move to the netbird provider once it has exit nodes
resource "restapi_object" "exit_node" {
  for_each = var.exit_nodes

  path                    = "/exit-nodes"
  ignore_server_additions = true
  data = jsonencode({
    name        = each.key
    description = each.value.description
    enabled     = true
    auto_apply  = true
    peers = [
      for peer in each.value.peers : {
        peer_id = data.netbird_peer.exit_node[peer].id
        enabled = true
        metric  = 9999
      }
    ]
  })
}

# NOTE: netbird wants an exit node as the only rule of its policy
resource "netbird_policy" "owner_exit_node" {
  for_each = var.exit_nodes

  name    = "owner to exit node ${each.key}"
  enabled = true

  rule {
    name          = "owner to exit node ${each.key}"
    action        = "accept"
    enabled       = true
    bidirectional = false
    protocol      = "all"
    sources       = [netbird_group.owner.id]
    destination_resource = {
      type = "exit_node"
      id   = restapi_object.exit_node[each.key].id
    }
  }
}

resource "netbird_user" "operator" {
  name            = "netbird-operator"
  is_service_user = true
  role            = "admin"
}

# NOTE: the operator reads it from the netbird-mgmt-api-key secret in
# values/netbird-resources, refresh that after a replace
resource "netbird_token" "operator" {
  user_id         = netbird_user.operator.id
  name            = "ovy"
  expiration_days = 365
}

# TODO: move to the netbird provider once it has proxy tokens
resource "restapi_object" "proxy_token" {
  path = "/reverse-proxies/proxy-tokens"
  data = jsonencode({
    name       = "ovy"
    expires_in = 0
  })

  # NOTE: tokens can only be listed, not read one by one
  read_path = "/reverse-proxies/proxy-tokens"
  read_search = {
    search_key   = "id"
    search_value = "{id}"
  }
  # NOTE: the list leaves out expires_in, and tokens have no update
  ignore_all_server_changes = true
}
