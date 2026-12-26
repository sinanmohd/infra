terraform {
  required_version = ">= 1.10"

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

  # NOTE:
  #   export AWS_ACCESS_KEY_ID="$(sops decrypt --extract '["resources"]["rustfs-user-opentofu"]["stringData"]["accesskey"]' ../../values/rustfs/secrets.sinan.yaml)"
  #   export AWS_SECRET_ACCESS_KEY="$(sops decrypt --extract '["resources"]["rustfs-user-opentofu"]["stringData"]["secretkey"]' ../../values/rustfs/secrets.sinan.yaml)"
  backend "s3" {
    bucket = "opentofu"
    key    = "netbird/terraform.tfstate"
    region = "us-east-1"
    endpoints = {
      s3 = "https://s3.sinanmohd.com"
    }
    use_path_style = true
    use_lockfile   = true

    # NOTE: skip the aws only checks
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_s3_checksum            = true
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
