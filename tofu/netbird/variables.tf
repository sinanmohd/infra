variable "management_url" {
  type    = string
  default = "https://netbird.sinanmohd.com"
}

variable "owner_email" {
  type    = string
  default = "sinan@sinanmohd.com"
}

variable "network_range" {
  description = "IPv4 range, in CIDR, that netbird assigns peer addresses from"
  type        = string
  default     = "100.87.0.0/16"
}

variable "private_services" {
  description = "Names under sinanmohd.com served by the private gateway"
  type        = set(string)
  default = [
    "argocd",
    "grafana",
    "hubble.ovy",
    "kube.ovy",
    "powerdns",
    "rustfs",
    "tekton",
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
