terraform {
  required_providers {
    netbird = {
      source  = "netbirdio/netbird"
      version = "0.0.11"
    }
    sops = {
      source  = "carlpett/sops"
      version = "1.4.1"
    }
    restapi = {
      source  = "Mastercard/restapi"
      version = "3.0.1"
    }
  }
}

data "sops_file" "secrets" {
  source_file = "secrets.yaml"
}

provider "netbird" {
  management_url = var.management_url
  token          = data.sops_file.secrets.data["netbird_pat"]
}

# NOTE: for what the netbird provider can't manage yet, like exit nodes
provider "restapi" {
  uri                  = "${var.management_url}/api"
  id_attribute         = "id"
  write_returns_object = true
  headers = {
    Authorization = "Token ${data.sops_file.secrets.data["netbird_pat"]}"
    Content-Type  = "application/json"
  }
}
