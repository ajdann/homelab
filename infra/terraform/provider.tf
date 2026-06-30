terraform {
  required_providers {
    proxmox = {
      source  = "Telmate/proxmox"
      version = "3.0.2-rc04"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "3.0.2"
    }
  }
}

provider "proxmox" {
  pm_api_url      = "https://192.168.1.157:8006/api2/json"
  pm_user         = "root@pam"
  pm_password     = trimspace(file("../../secrets/proxmox_api_password"))
  pm_tls_insecure = true
}

provider "helm" {
  kubernetes = {
    config_path = "../../secrets/kubeconfig"
  }
}
