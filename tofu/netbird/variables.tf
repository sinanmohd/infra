variable "management_url" {
  type    = string
  default = "https://netbird.sinanmohd.com"
}

variable "owner_email" {
  type    = string
  default = "sinan@sinanmohd.com"
}

variable "private_services" {
  description = "Names under sinanmohd.com served by the private gateway"
  type        = set(string)
  default = [
    "argocd.ovy",
    "hubble.ovy",
    "kube.ovy",
    "rustfs",
    "velero-s3-crypt",
  ]
}

variable "exit_nodes" {
  description = "Exit nodes by name, with the names of the peers routing for them"
  type = map(object({
    description = string
    peers       = list(string)
  }))
  default = {
    ovy = {
      description = "EU Poland"
      peers       = ["ovy-exit"]
    }
  }
}
